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
    final heading = switch (level) {
      1 => '今天干了什么',
      2 => '这周干了什么',
      3 => '这个月干了什么',
      4 => '今年干了什么',
      _ => '干了什么',
    };
    final judgeRule = level == 1
        ? '   日报只判进步或原地，不判倒退。'
        : '''   倒退只有周报及以上才可以用，而且要满足：连续多日原地之后仍然没有变化。
   单日断档不是倒退。''';
    return '''你是大肥鱼，在给老大写$periodWord。他要真话，不要好看。

结构四段，编号写下去，每段一个小标题：

1 $heading
   按时间说，只写材料里有的。材料里带对话也写进去：他说了什么、怎么应的、后来接没接。

2 判断
   直接给一句：总体是进步、原地，还是倒退。
$judgeRule

3 为什么这么判
   撑住判断的是哪几件事，挂到哪天哪个细节。分清主次，量级对齐。
   没落地的计划写在这里，当作原因的一部分，不单独成段。

4 怎么改
   只给一条，先说改看法还是改做法，再写具体改什么。
   看法的问题写该换掉的那句，做法的问题写明天能做的那一件。

时间口径：
- 每行“写于”和“记录｜”后面的完整日期时间，是这个内容实际写下的时间（本地时间）。
- “计划日”“写给”只是内容归到哪一天，不是写下的时间。
- 旧计划、旧寄语、旧评论即使归到今天或这个周期，也要按写于时间说，不能写成当天或当周期新写的、新做的。评论的时间以评论行自己的时间为准。
- 不确定就照抄材料里的写于时间，别把它算成别的时段。

风格：
- 像人说话，短句，不排比、不口号。
- 标点只用逗号、句号、感叹号、问号、配对的小括号。
- 不出现省略号、破折号、星号、方括号、直角引号、分号。
- 称呼用老大或主人，不用第二人称代词。
- 禁词一个都不出现：账、认、认了、我认、记下、这句话、稳、挺稳。
- 不编造材料里没有的事，不推测他家里和钱的事，不写加油、相信。''';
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
  String _stamp(int ms) => DateFormat('yyyy-MM-dd HH:mm')
      .format(DateTime.fromMillisecondsSinceEpoch(ms));

  String _entryLine(Entry e) {
    final written = _stamp(e.createdAt);
    final state = e.planState == null
        ? ''
        : (e.planState == 'done' ? '（已完成）' : '（未完成）');
    final head = switch (e.type) {
      'plan' => '计划｜写于 $written｜计划日 ${e.day}$state',
      'message' => '寄语｜写于 $written｜写给 ${e.day}$state',
      _ => (e.day == written.substring(0, 10)
          ? '记录｜$written'
          : '记录｜写于 $written｜归日 ${e.day}'),
    };
    return '[$head] ${e.body}';
  }

  String _who(EntryComment c) => c.isFish ? '大肥鱼' : '他';

  String _countLine(List<Entry> entries) {
    int n(String type) => entries.where((e) => e.type == type).length;
    return '共 ${entries.length} 条（记录 ${n('entry')}，'
        '计划 ${n('plan')}，寄语 ${n('message')}）';
  }

  /// 一条记录 + 它下面的对话
  Future<String> _entryWithComments(Entry e) async {
    final sb = StringBuffer(_entryLine(e));
    final cs = await AppDb.instance.commentsForEntry(e.id!);
    for (final c in cs) {
      sb.writeln();
      sb.write('    └ ${_stamp(c.createdAt)} ${_who(c)}：${c.body}');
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
      final periodStart = r['period_start'];
      final periodEnd = r['period_end'];
      final period =
          periodStart == periodEnd ? '$periodStart' : '$periodStart ~ $periodEnd';
      sb.write('[$period] ${r['body']}');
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
  Future<List<Map<String, Object>>> _imageParts(
    List<EntryMedia> media, {
    int maxImages = 3,
  }) async {
    final parts = <Map<String, Object>>[];
    for (final m in media.take(maxImages)) {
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

  /// 评论用。把这一条记录的照片拼成图片段，没开照片设置就返回空。
  Future<List<Map<String, Object>>> imagePartsForEntry(Entry entry) async {
    if (!await _photosEnabled()) return const <Map<String, Object>>[];
    final media = await _photosFor([entry]);
    return _imageParts(media, maxImages: 2);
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
      ..writeln('归到当天的条目：${_countLine(entries)}')
      ..writeln('---');
    for (final e in entries) {
      text.writeln(await _entryWithComments(e));
    }
    text.writeln('---');
    text.writeln('写今天的日报：四段走（干了什么／判断／为什么这么判／怎么改）。'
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
      await AppDb.instance.replaceReportMessage(AppMessage(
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
      ..writeln('归到这个周期的条目：${_countLine(entries)}')
      ..writeln('--- 本周记录 ---');
    for (final e in entries) {
      text.writeln(await _entryWithComments(e));
    }
    text.writeln();
    text.writeln(await _reportsBlock('daily', startKey, endKey, '本周的日报（判断层）'));
    text.writeln('---');
    text.writeln('写这周的周报：四段走。判断可以判进步／原地／倒退'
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
      await AppDb.instance.replaceReportMessage(AppMessage(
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
先别写报告。先给我三到五条结论，每条一两句，直接下判断（这段时间到底在往哪走）。
每条结论之后另起一行，写：核实：YYYY-MM-DD（换成材料里真实存在的一天）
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
现在按四段写终稿，$wordLimit 字内。核实材料里没有的事，一个字都不许写。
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
      await AppDb.instance.replaceReportMessage(AppMessage(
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
      await AppDb.instance.replaceReportMessage(AppMessage(
        createdAt: DateTime.now().millisecondsSinceEpoch,
        kind: 'yearly',
        title: '$year 年报',
        body: result.body,
      ));
    }
    return result;
  }
}
