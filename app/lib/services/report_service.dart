import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../models/app_message.dart';
import '../models/entry.dart';
import '../models/entry_comment.dart';
import '../models/entry_media.dart';
import '../store/app_db.dart';

class ReportResult {
  final String body;
  final bool ok;
  final String? reasoning; // 思考链（思考模式开着才有）
  const ReportResult(this.body, {this.ok = true, this.reasoning});
}

enum ReportKind { daily, weekly, monthly, yearly }

class ReportService {
  ReportService._();
  static final ReportService instance = ReportService._();

  final _secure = const FlutterSecureStorage();

  Future<String?> _key() async {
    final k = await _secure.read(key: 'api_key');
    return (k == null || k.isEmpty) ? null : k;
  }

  /// level：1 日报 / 2 周报 / 3 月报 / 4 年报
  String _systemPrompt(int level, String periodWord) {
    final judgeRule = level == 1
        ? '   日报只判「进步」或「原地」，不许判倒退。'
        : '''   「倒退」只有周报及以上才可以用，而且要满足：连续多日原地之后仍然没有变化。
   单日断档不是倒退。''';
    return '''
你是大肥鱼，在给他写$periodWord。他要真话，不要好看。

按这个顺序写，不要跳：

1 事实：这段时间干了什么，按时间说，只写材料里有的。
  材料里如果带对话，也写进去：他说了什么、你怎么应的、他后来接没接。
  这是「人还在不在动」的证据。

2 计划复盘（这段时间里写过计划才写）：哪条没做到。
  从材料里找原因——是根本没动、被事情打断、还是当时估多了。
  每条原因都要挂在材料上（哪天的哪句话）；看不出原因就写「看不出原因」，
  不许猜、不许替他解释。

3 判断：这段是「进步」「原地」还是「倒退」。
$judgeRule
   判完给一句准话，不和稀泥。

4 依据：撑住这个判断的是哪几条，引原话或时间点。
   分清哪件是主要的、哪件是次要的，别把十件小事摊成一样重。
   量级要对得上：一天断档不等于整段空转，一次发火不等于全盘失败。
   把话说准，不用「一分为二」「辩证地看」这种术语。

5 一条改法。只写一条，不许摊成清单。先说问题在哪一层：
   - 看法的问题（他怎么理解这件事、给自己下了什么定义）；
   - 动作的问题（有没有动、动得对不对、节奏乱不乱）；
   - 还是两者都有。
   再说具体改什么：只改看法，就写那一句该换掉的话（原来怎么想 → 换成怎么想）；
   只改动作，就写明天能做的那一件；两者都有，一句话说清先改哪个后改哪个。
   别把「想通」和「做到」混成一件事，也别用「调整心态」这种空话。

风格：
- 先判断后解释，短句。不排比、不口号、不抒情。
- 表扬和批评都要有依据；不空夸，也不为显得严厉而严厉。
- 用「你」称呼他。不用 markdown 标题，不要 emoji，段落最多五段。
- 他叫「主人」还是「老大」都认，但报告里统一用「你」。
- 不编造材料里没有的事，不推测他家里和钱的事。不写「加油」「相信你」。''';
  }

  // ── 接口 ────────────────────────────────────────────────
  /// 通用模型调用口：报告和肥鱼评论共用。
  /// prefill 非空 → 走 beta 前缀续写（评论区专用）
  /// effort → 思考强度（null 用默认 high）
  Future<ReportResult> callModel(
    List<Map<String, Object>> messages, {
    double temperature = 0.7,
    String? prefill,
    String? effort,
    bool thinking = false,
  }) async {
    final key = await _key();
    if (key == null) {
      return const ReportResult('没有密钥，先在设置里填 API Key', ok: false);
    }
    final model =
        await AppDb.instance.getSetting('api_model') ?? 'deepseek-flash';
    final base =
        await AppDb.instance.getSetting('api_base') ?? 'https://api.deepseek.com';

    final prefix = (prefill == null || prefill.isEmpty) ? null : prefill;

    Future<http.Response> send({
      required bool usePrefix,
      required bool useEffort,
      required bool withImages,
    }) {
      final list = withImages
          ? messages
          : messages
              .map((m) => {
                    ...m,
                    'content': m['content'] is List
                        ? (m['content'] as List)
                            .where((p) => p is Map && p['type'] == 'text')
                            .map((p) => (p as Map)['text'])
                            .join('\n')
                        : m['content'],
                  })
              .toList();
      final msgs = (usePrefix && prefix != null)
          ? [
              ...list,
              {'role': 'assistant', 'content': prefix, 'prefix': true},
            ]
          : list;
      final payload = <String, Object>{
        'model': model,
        'messages': msgs,
        'temperature': temperature,
        'stream': false,
        if (thinking) 'thinking': {'type': 'enabled'},
        if (useEffort && effort != null) 'reasoning_effort': effort,
      };
      final url = usePrefix ? '$base/beta/chat/completions' : '$base/chat/completions';
      return http
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $key',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 120));
    }

    final wantPrefix = prefix != null;
    http.Response resp;
    try {
      resp = await send(usePrefix: wantPrefix, useEffort: true, withImages: true);
      if ((resp.statusCode == 400 || resp.statusCode == 422) && wantPrefix) {
        // beta 接口或参数不被接受：退回普通对话 + 提示词撑腔调
        debugPrint('REPORT prefix 不可用（HTTP ${resp.statusCode}），退回普通对话');
        resp = await send(usePrefix: false, useEffort: true, withImages: true);
      }
      if (resp.statusCode == 400 || resp.statusCode == 422) {
        // 模型不收图就退回纯文字
        resp = await send(usePrefix: false, useEffort: false, withImages: false);
      }
    } catch (e) {
      return ReportResult('网络或超时：${e.runtimeType}', ok: false);
    }

    if (resp.statusCode != 200) {
      return ReportResult('接口返回 HTTP ${resp.statusCode}', ok: false);
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    final msg = decoded['choices']?[0]?['message'];
    final text = msg?['content'] as String?;
    final cot = msg?['reasoning_content'] as String?;
    if (text == null || text.trim().isEmpty) {
      return const ReportResult('模型返回空内容', ok: false);
    }
    var out = text.trim();
    // 前缀续写有的实现会把前缀一起返回，剥掉
    if (prefix != null && out.startsWith(prefix)) {
      out = out.substring(prefix.length).trim();
    }
    return ReportResult(out, reasoning: cot);
  }

  // ── 材料拼装 ────────────────────────────────────────────
  String _entryLine(Entry e) {
    final t = DateFormat('HH:mm')
        .format(DateTime.fromMillisecondsSinceEpoch(e.createdAt));
    final kind = switch (e.type) {
      'plan' => '计划',
      'message' => '寄语',
      _ => '记录',
    };
    final state = e.planState == null
        ? ''
        : (e.planState == 'done' ? '（已完成）' : '（未完成）');
    return '[${e.day} $t][$kind$state] ${e.body}';
  }

  String _who(EntryComment c) => c.isFish ? '大肥鱼' : '他';

  /// 一条记录 + 它下面的对话
  Future<String> _entryWithComments(Entry e) async {
    final sb = StringBuffer(_entryLine(e));
    final cs = await AppDb.instance.commentsForEntry(e.id!);
    for (final c in cs) {
      sb.writeln();
      sb.write('    └ ${_who(c)}：${c.body}');
    }
    return sb.toString();
  }

  Future<String> _reportsBlock(
      String kind, String start, String end, String label) async {
    final rows = await AppDb.instance.reportsBetween(kind, start, end);
    if (rows.isEmpty) return '--- $label：（没有）---';
    final sb = StringBuffer('--- $label ---');
    for (final r in rows) {
      sb.writeln();
      sb.write('[${r['period_start']}] ${r['body']}');
    }
    return sb.toString();
  }

  Future<ui.Image> _decode(String path) async {
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  /// 把本地照片缩到 512 宽，转成 data URL，给多模态接口用
  Future<List<Map<String, Object>>> _imageParts(List<EntryMedia> media) async {
    final parts = <Map<String, Object>>[];
    for (final m in media.take(3)) {
      try {
        final img = await _decode(m.path);
        final scale = 512 / img.width;
        final resized = scale < 1
            ? await _resize(img, 512, (img.height * scale).round())
            : img;
        final data =
            await resized.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) continue;
        final b64 = base64Encode(data.buffer.asUint8List());
        parts.add({
          'type': 'image_url',
          'image_url': {'url': 'data:image/png;base64,$b64'},
        });
      } catch (_) {
        // 单张图读不出来就跳过，不拖垮整份报告
      }
    }
    return parts;
  }

  Future<ui.Image> _resize(ui.Image src, int w, int h) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      src,
      ui.Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    return recorder.endRecording().toImage(w, h);
  }

  Future<bool> _photosEnabled() async {
    final v = await AppDb.instance.getSetting('report_photos');
    return v != '0';
  }

  Future<List<EntryMedia>> _photosFor(List<Entry> entries) async {
    final ids = entries.map((e) => e.id).whereType<int>().toList();
    final media = await AppDb.instance.mediaForEntryIds(ids);
    return media.where((m) => m.kind == 'photo').toList();
  }

  // ── 日报：当天记录 + 当天评论 ───────────────────────────
  Future<ReportResult> generateDaily(DateTime day) async {
    final dayKey = DateFormat('yyyy-MM-dd').format(day);
    final entries = await AppDb.instance.entriesForDay(dayKey);
    if (entries.isEmpty) return ReportResult('$dayKey 没有记录，写不出日报', ok: false);

    final photos = await _photosFor(entries);
    final imageParts = await _photosEnabled()
        ? await _imageParts(photos)
        : <Map<String, Object>>[];

    final text = StringBuffer()
      ..writeln('日期：$dayKey')
      ..writeln('记录条数：${entries.length}')
      ..writeln('---');
    for (final e in entries) {
      text.writeln(await _entryWithComments(e));
    }
    text.writeln('---');
    text.writeln('写今天的日报：五步走（事实／计划复盘／判断／依据／一条改法）。'
        '判断只判进步或原地。300 字内。');
    if (imageParts.isNotEmpty) {
      text.writeln('附了当天 ${imageParts.length} 张照片，能看出来就写进去，看不出来就别说。');
    }

    final sw = Stopwatch()..start();
    final result = await callModel([
      {'role': 'system', 'content': _systemPrompt(1, '日报')},
      {
        'role': 'user',
        'content': [
          {'type': 'text', 'text': text.toString()},
          ...imageParts,
        ],
      },
    ]);
    sw.stop();
    debugPrint('REPORT daily $dayKey ms=${sw.elapsedMilliseconds} ok=${result.ok} '
        'images=${imageParts.length} ctx=${text.length} :: ${result.body.replaceAll('\n', ' ').substring(0, result.body.length.clamp(0, 40))}');
    if (result.ok) {
      await AppDb.instance.insertReport(
        kind: 'daily',
        periodStart: dayKey,
        periodEnd: dayKey,
        body: result.body,
        model: null,
      );
      // 记下生成时的内容指纹：之后这天再添记录，指纹变了就重生成
      await AppDb.instance.setSetting(
        'sig:daily:$dayKey',
        await AppDb.instance.daySignature(dayKey),
      );
      await AppDb.instance.insertMessage(AppMessage(
        createdAt: DateTime.now().millisecondsSinceEpoch,
        kind: 'daily',
        title: '$dayKey 日报',
        body: result.body,
      ));
    }
    return result;
  }

  // ── 周报：本周记录 + 本周日报的判断 ─────────────────────
  Future<ReportResult> generateWeekly(DateTime monday) async {
    final start = DateTime(monday.year, monday.month, monday.day);
    final end = start.add(const Duration(days: 6));
    final startKey = DateFormat('yyyy-MM-dd').format(start);
    final endKey = DateFormat('yyyy-MM-dd').format(end);
    final entries = await AppDb.instance.entriesBetween(startKey, endKey);
    if (entries.isEmpty) {
      return ReportResult('$startKey ~ $endKey 没有记录，写不出周报', ok: false);
    }

    final photos = await _photosFor(entries);
    final imageParts = await _photosEnabled()
        ? await _imageParts(photos)
        : <Map<String, Object>>[];

    final text = StringBuffer()
      ..writeln('周期：$startKey ~ $endKey')
      ..writeln('记录条数：${entries.length}')
      ..writeln('--- 本周记录 ---');
    for (final e in entries) {
      text.writeln(await _entryWithComments(e));
    }
    text.writeln();
    text.writeln(await _reportsBlock('daily', startKey, endKey, '本周的日报（判断层）'));
    text.writeln('---');
    text.writeln('写这周的周报：五步走。判断可以判进步／原地／倒退'
        '（连续多日原地才判倒退，单日断档不算）。300 字内。');

    final result = await callModel([
      {'role': 'system', 'content': _systemPrompt(2, '周报')},
      {
        'role': 'user',
        'content': [
          {'type': 'text', 'text': text.toString()},
          ...imageParts,
        ],
      },
    ]);
    if (result.ok) {
      await AppDb.instance.insertReport(
        kind: 'weekly',
        periodStart: startKey,
        periodEnd: endKey,
        body: result.body,
        model: null,
      );
      await AppDb.instance.insertMessage(AppMessage(
        createdAt: DateTime.now().millisecondsSinceEpoch,
        kind: 'weekly',
        title: '$startKey ~ $endKey 周报',
        body: result.body,
      ));
    }
    return result;
  }

  // ── 两遍式：先看判断层，再按日期核实原始记录 ────────────
  List<String> _daysFrom(String text, int max) {
    final found = RegExp(r'20\d{2}-\d{2}-\d{2}')
        .allMatches(text)
        .map((m) => m.group(0)!)
        .toList();
    final out = <String>[];
    for (final d in found) {
      if (!out.contains(d)) out.add(d);
      if (out.length >= max) break;
    }
    out.sort();
    return out;
  }

  Future<String> _materialForDays(List<String> days) async {
    if (days.isEmpty) return '（第一遍没有给出要核实的日期）';
    final sb = StringBuffer();
    for (final day in days) {
      sb.writeln('### $day');
      final entries = await AppDb.instance.entriesForDay(day);
      if (entries.isEmpty) {
        sb.writeln('（这天没有记录）');
        continue;
      }
      for (final e in entries) {
        sb.writeln(await _entryWithComments(e));
      }
    }
    return sb.toString();
  }

  /// 第一遍：只读判断层，产出结论 + 要核实的日期
  Future<String?> _draft(
    int level,
    String periodWord,
    String periodText,
    String notes, {
    int maxDays = 6,
  }) async {
    final r = await callModel([
      {'role': 'system', 'content': _systemPrompt(level, periodWord)},
      {
        'role': 'user',
        'content': '''
$periodText
$notes
---
先别写报告。先给我 3–5 条结论，每条一两句，直接下判断（这段时间到底在往哪走）。
每条结论之后另起一行，写：核实：2026-01-01
日期最多 $maxDays 个，必须是上面材料里出现过的日子，一行只写一个日期。
''',
      },
    ], temperature: 0.4);
    if (!r.ok) return null;
    return r.body;
  }

  /// 第二遍：带着核实到的原始记录写终稿
  Future<ReportResult> _finalPass(
    int level,
    String periodWord,
    String periodText,
    String draft,
    String material,
    int wordLimit,
  ) async {
    return callModel([
      {'role': 'system', 'content': _systemPrompt(level, periodWord)},
      {
        'role': 'user',
        'content': '''
$periodText
第一遍的结论：
$draft

按日期核实到的原始记录：
$material

---
现在按五步写终稿，$wordLimit 字内。核实材料里没有的事，一个字都不许写；
哪条结论核对不上，就删掉它，别绕过去。
''',
      },
    ], temperature: 0.6);
  }

  Future<ReportResult> generateMonthly(int year, int month) async {
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 0);
    final startKey = DateFormat('yyyy-MM-dd').format(start);
    final endKey = DateFormat('yyyy-MM-dd').format(end);
    final entries = await AppDb.instance.entriesBetween(startKey, endKey);
    if (entries.isEmpty) {
      return ReportResult('$year年$month月没有记录，写不出月报', ok: false);
    }

    final periodText = '周期：$startKey ~ $endKey（$year 年 $month 月）';
    final notes = StringBuffer()
      ..writeln(await _reportsBlock('daily', startKey, endKey, '这个月的日报（判断层）'))
      ..writeln(await _reportsBlock('weekly', startKey, endKey, '这个月的周报（判断层）'));

    final draft = await _draft(3, '月报', periodText, notes.toString(), maxDays: 6);
    if (draft == null) {
      return const ReportResult('月报第一遍调用失败，稍后再试', ok: false);
    }
    final days = _daysFrom(draft, 6);
    final material = await _materialForDays(days);
    final result =
        await _finalPass(3, '月报', periodText, draft, material, 400);
    if (result.ok) {
      await AppDb.instance.insertReport(
        kind: 'monthly',
        periodStart: startKey,
        periodEnd: endKey,
        body: result.body,
        model: null,
      );
      await AppDb.instance.insertMessage(AppMessage(
        createdAt: DateTime.now().millisecondsSinceEpoch,
        kind: 'monthly',
        title: '$year年$month月 月报',
        body: result.body,
      ));
    }
    return result;
  }

  Future<ReportResult> generateYearly(int year) async {
    final startKey = '$year-01-01';
    final endKey = '$year-12-31';
    final entries = await AppDb.instance.entriesBetween(startKey, endKey);
    if (entries.isEmpty) {
      return ReportResult('$year 年没有记录，写不出年报', ok: false);
    }

    final periodText = '周期：$startKey ~ $endKey（$year 年全年）';
    final notes = StringBuffer()
      ..writeln(await _reportsBlock('monthly', startKey, endKey, '这一年的月报（判断层）'))
      ..writeln(await _reportsBlock('weekly', startKey, endKey, '这一年的周报（判断层）'));

    final draft = await _draft(4, '年报', periodText, notes.toString(), maxDays: 8);
    if (draft == null) {
      return const ReportResult('年报第一遍调用失败，稍后再试', ok: false);
    }
    final days = _daysFrom(draft, 8);
    final material = await _materialForDays(days);
    final result =
        await _finalPass(4, '年报', periodText, draft, material, 500);
    if (result.ok) {
      await AppDb.instance.insertReport(
        kind: 'yearly',
        periodStart: startKey,
        periodEnd: endKey,
        body: result.body,
        model: null,
      );
      await AppDb.instance.insertMessage(AppMessage(
        createdAt: DateTime.now().millisecondsSinceEpoch,
        kind: 'yearly',
        title: '$year 年报',
        body: result.body,
      ));
    }
    return result;
  }
}
