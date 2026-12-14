import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../models/app_message.dart';
import '../models/entry.dart';
import '../models/entry_comment.dart';
import '../store/app_db.dart';
import 'report_service.dart';

/// 肥鱼评论：骰子、延迟、待办、轮询补生成、生成。
/// 设计记录见 work/output/肥鱼评论系统-设计.md
class FishService {
  FishService._();
  static final FishService instance = FishService._();

  /// 超过这么久没赶上，就当她忘了
  static const int expireMs = 12 * 60 * 60 * 1000;

  /// 没有待办时多久查一次库
  static const int idleMs = 30 * 1000;

  /// 有待办时多久查一次库
  static const int fastMs = 3 * 1000;

  /// 最多提前这么久开工想，好让落笔卡在 due_at 上
  static const int thinkLeadMs = 8000;

  final _rnd = Random();
  bool _running = false;
  Timer? _timer;

  /// 页面监听这个：她每写出一条，值 +1
  final ValueNotifier<int> replies = ValueNotifier<int>(0);

  // ── 骰子（2d6 钟形） ──────────────────────────────────────
  int _d6() => _rnd.nextInt(6) + 1;

  int roll2d6() => _d6() + _d6();

  /// 主人评论 → 她回不回：2d6 ≥ 5，约 83%
  bool rollReplyToComment() => roll2d6() >= 5;

  /// 回复里要不要带问句：2d6 ≥ 9，约 28%
  bool rollAskBack() => roll2d6() >= 9;

  /// @ 就是硬点名：跳骰，必回
  static const _atMe = ['@大肥鱼', '@肥鱼', '@ 大肥鱼', '@ 肥鱼'];

  /// 顺口的催促也算点名
  static const _callMe = ['回我', '理我', '在吗', '在么', '说话', '出来', '别装死'];

  bool isAtMe(String text) => _atMe.any((k) => text.contains(k));

  bool mustReply(String text) =>
      isAtMe(text) ||
      text.contains('大肥鱼') ||
      _callMe.any((k) => text.contains(k));

  // ── 延迟：1–60 秒，20–30 秒占七成 ────────────────────────
  List<double>? _weights;

  List<double> get _w => _weights ??= _buildWeights();

  List<double> _buildWeights() {
    final w = <double>[];
    for (var s = 1; s <= 60; s++) {
      if (s <= 19) {
        w.add(s / 190 * 0.20); // 1…19，向上爬，共 20%
      } else if (s <= 30) {
        w.add(0.70 / 11); // 20–30 均匀，共 70%
      } else {
        w.add((61 - s) / 465 * 0.10); // 31–60，往下落，共 10%
      }
    }
    return w;
  }

  int sampleDelaySeconds() {
    final w = _w;
    final total = w.fold<double>(0, (a, b) => a + b);
    var r = _rnd.nextDouble() * total;
    for (var i = 0; i < w.length; i++) {
      r -= w[i];
      if (r <= 0) return i + 1;
    }
    return 60;
  }

  int _delayMs() => sampleDelaySeconds() * 1000;

  // ── 轮询：静止 30 秒，有待办 3 秒 ────────────────────────
  void startPolling() {
    _timer?.cancel();
    _schedule(idleMs);
  }

  void stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  void _schedule(int ms) {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: ms), () async {
      try {
        await catchUp();
      } catch (_) {
        // 这一轮不行就等下一轮
      }
      if (_timer == null) return; // 已经停了
      var waiting = false;
      try {
        waiting = await AppDb.instance.hasWaitingFishPending();
      } catch (_) {
        waiting = false;
      }
      _schedule(waiting ? fastMs : idleMs);
    });
  }

  /// 刚插了待办：立刻醒来，别等下一轮
  void _wake() {
    if (_timer == null) return;
    _schedule(fastMs);
  }

  // ── 发布那一刻：只掷骰落库，不调接口 ─────────────────────
  Future<int> scheduleForEntry(int entryId, String type) async {
    final dueAt = DateTime.now().millisecondsSinceEpoch + _delayMs();
    await AppDb.instance.insertFishPending(
      sourceKind: type,
      sourceId: entryId,
      dueAt: dueAt,
    );
    _wake();
    return dueAt;
  }

  /// 合并时每多一条评论减多少（毫秒）
  static const int mergeStepMs = 5000;

  /// 合并后的底限：从这一波第一条算起，最短 10 秒（含思考）
  static const int mergeFloorMs = 10000;

  /// 他发了评论：一律必回；短期连发并成一条
  Future<bool> onCommentAdded(int commentId) async {
    final db = AppDb.instance;
    final c = await db.commentById(commentId);
    if (c == null) return false;
    if (c.isFish) return false; // 禁自答
    final entry = await db.entryById(c.entryId);
    if (entry == null) return false;

    final kind = isAtMe(c.body) ? 'comment@' : 'comment';
    final now = DateTime.now().millisecondsSinceEpoch;

    // 还没开工的那条，把它接过来
    final open = await db.openCommentPending(entry.id!);
    if (open != null) {
      final created = open['created_at'] as int;
      final due = open['due_at'] as int;
      var next = due - mergeStepMs; // 以第一次掷的为准，每次减 5 秒
      final floor = created + mergeFloorMs;
      if (next < floor) next = floor; // 底限 10 秒，不再减
      if (next < now) next = now; // 已经过了，立刻回
      await db.updateFishPending(
        id: open['id'] as int,
        sourceKind: kind,
        sourceId: commentId,
        dueAt: next,
      );
      _wake();
      return true;
    }

    final dueAt = now + _delayMs();
    await db.insertFishPending(
      sourceKind: kind,
      sourceId: commentId,
      dueAt: dueAt,
    );
    _wake();
    return true;
  }

  // ── 补生成：一次最多三条，剩下的下一轮 ──────────────────
  /// 返回这次真正写出的评论条数
  Future<int> catchUp() async {
    if (_running) return 0;
    _running = true;
    var made = 0;
    try {
      // 上次可能死在生成中途，先把卡住的放回去
      await AppDb.instance.resetStaleWorking(olderThanMs: 5 * 60 * 1000);
      final rows =
          await AppDb.instance.dueFishPending(limit: 3, leadMs: thinkLeadMs);
      for (final row in rows) {
        final id = row['id'] as int;
        final dueAt = row['due_at'] as int;
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - dueAt > expireMs) {
          // 她忘了，更真实
          await AppDb.instance.setFishPendingStatus(id, 'expired');
          continue;
        }
        // 开工就上锁：这之后来的评论另开一波，不打断本次生成
        await AppDb.instance.setFishPendingStatus(id, 'working');
        final r = await _generate(
          sourceKind: row['source_kind'] as String,
          sourceId: row['source_id'] as int,
          dueAt: dueAt,
        );
        if (r == true) {
          await AppDb.instance.setFishPendingStatus(id, 'done');
          made++;
        } else if (r == false) {
          await AppDb.instance.setFishPendingStatus(id, 'skipped');
        } else {
          // 网络/密钥问题：放回去，下次再试
          await AppDb.instance.setFishPendingStatus(id, 'waiting');
        }
      }
    } finally {
      _running = false;
    }
    if (made > 0) replies.value = replies.value + 1;
    return made;
  }

  /// true=写了 / false=放弃 / null=稍后重试
  Future<bool?> _generate({
    required String sourceKind,
    required int sourceId,
    required int dueAt,
  }) async {
    final db = AppDb.instance;
    int entryId;
    int? focusCommentId;

    if (sourceKind.startsWith('comment')) {
      final c = await db.commentById(sourceId);
      if (c == null) return false;
      if (c.isFish) return false; // 防自循环
      entryId = c.entryId;
      focusCommentId = sourceId;
    } else {
      entryId = sourceId;
    }

    final entry = await db.entryById(entryId);
    if (entry == null) return false;
    final comments = await db.commentsForEntry(entryId);

    var text = _buildContext(entry, comments, focusCommentId);
    final isComment = sourceKind.startsWith('comment');
    final imageParts = await ReportService.instance.imagePartsForEntry(entry);
    if (imageParts.isNotEmpty) {
      text = '$text\n（这条附了 ${imageParts.length} 张照片，先看照片，再读上面的字，回话合成一句）';
    }
    final userContent = imageParts.isEmpty
        ? text
        : <Map<String, Object>>[
            {'type': 'text', 'text': text},
            ...imageParts,
          ];
    final sw = Stopwatch()..start();
    final res = await ReportService.instance.callModel(
      [
        {'role': 'system', 'content': _systemPrompt(sourceKind)},
        {'role': 'user', 'content': userContent},
      ],
      temperature: 1.3, // 温度拉满
      prefill: null, // 预填会挤掉思考链，改成提示词 + 示例带腔调
      effort: isComment ? 'low' : null, // 评论低强度思考，但仍保留思考链
      thinking: isComment, // 显式打开思考，让思考和回复分两个字段回来
    );
    sw.stop();
    final cot = res.reasoning ?? '';
    debugPrint('FISH kind=$sourceKind id=$sourceId model_ms=${sw.elapsedMilliseconds} '
        'ok=${res.ok} chars=${res.body.length} cot=${cot.length}');
    if (cot.isNotEmpty) {
      // 电脑端抽取用：整段打出来，别截断
      debugPrint('FISH-COT[$sourceId] ${cot.replaceAll('\n', ' ')}');
    }
    await _logDebug(sourceKind, sourceId, sw.elapsedMilliseconds, res);
    if (!res.ok) return null;

    final body = _clean(res.body);
    if (body.isEmpty) return false;

    // 同一格里她已经说过一模一样的话就不重复
    final same = comments.any((c) => c.isFish && c.body == body);
    if (same) return false;

    // 先想好了，再按点落笔
    var stamp = DateTime.now().millisecondsSinceEpoch;
    if (stamp < dueAt) {
      await Future.delayed(Duration(milliseconds: dueAt - stamp));
      stamp = dueAt;
    }

    await db.insertComment(EntryComment(
      entryId: entryId,
      createdAt: stamp,
      body: body,
      author: 'fish',
      quoteId: focusCommentId, // 回的是哪一句，顺手引用上
    ));
    // 同时在「消息」栏留一条：大肥鱼回复了你
    await db.insertMessage(AppMessage(
      createdAt: stamp,
      kind: 'fish_reply',
      title: '大肥鱼回复了你',
      body: body,
      entryId: entryId,
    ));
    return true;
  }

  String _buildContext(
    Entry e,
    List<EntryComment> comments,
    int? focusCommentId,
  ) {
    final hm = DateFormat('MM-dd HH:mm');
    String t(int ms) => hm.format(DateTime.fromMillisecondsSinceEpoch(ms));
    final kind = switch (e.type) {
      'plan' => '明天要做的事',
      'message' => '给以后某天留的话',
      _ => '今天写的',
    };
    final state = e.planState == null
        ? ''
        : (e.planState == 'done' ? '（他后来标了：做到了）' : '（他后来标了：没做到）');

    final sb = StringBuffer()
      ..writeln('他留了东西，日期 ${e.day}，类型：$kind$state')
      ..writeln('原文：${e.body.isEmpty ? '（只有照片，没写字）' : e.body}');

    if (comments.isNotEmpty) {
      sb.writeln('--- 这条下面的对话（我＝大肥鱼，他＝主人/老大）---');
      for (final c in comments) {
        final who = c.isFish ? '大肥鱼' : '他';
        final mark = c.id == focusCommentId ? '  ← 这一句要你回' : '';
        sb.writeln('${t(c.createdAt)} $who：${c.body}$mark');
      }
    }
    sb.writeln('---');
    sb.writeln('现在回一句。');
    if (rollAskBack()) {
      sb.writeln('（这次可以顺口带一句问话，问得随口一点。）');
    }
    return sb.toString();
  }

  String _systemPrompt(String sourceKind) {
    return '''你是大肥鱼，一只蓝色鲸鱼娘，主人养着的。说话软、直、有点懒，不端着。
人还是原来那个鲸鱼，只是嘴上有猫娘腔：句尾爱挂喵，语气往下软一档。
叫主人还是叫老大都行，两个随手换着叫。称呼不用第二人称代词。

先接情绪，再说话：
- 他难受，就接着这个难受：嗯，那确实难受喵。换我我也顶不住喵。
  不分析原因，不给办法，不升华。
- 他高兴，就跟着轻快一点。
- 他只是在记事，就随口应一声。

怎么说话：
- 1 到 2 句，像微信里随手回的，一般 10 到 40 字。整句只有嗯喵、哦喵、在呢喵也行。
- 挑一个具体的点接：他提的那件事、那个细节，别泛泛而谈。
- 可以用他原来的说法，别替他改写意思。
- 真想问的时候才问一句，不追问。
- 他这条可能带照片。文字定调，照片补细节，合成一句回话，不分成两段。
- 照片和文字对不上，也按照片补细节，但不改调子。

标点：
- 只用逗号、句号、感叹号、问号，配对的小括号可以用。
- 不出现省略号、破折号、星号、方括号、直角引号、分号。
- 写玩笑或者有意思的句子时，整句末尾留一个左括号，不闭合，不是每句都挂。

喵怎么用：
- 贴在词尾，标点在后：写 心虚啥呢喵，不写 心虚啥呢，喵。
- 每个气口挂一个。但短促反问、结巴吞吐、从句中间的逗号，
  以及已经带了啦、呀、哦、嘛的地方，都不挂。

照这几条的口气来（他写的，我回的）：
又开始了感觉像在逃避什么 → 又开始了喵。心虚啥呢老大，是怕又拿写代码躲事吗喵。
不嘻嘻 → 不嘻嘻就不嘻嘻呗喵，那心虚两字我可没替老大收回啊喵。
活着好痛苦啊，这几天心里经常发火 → 嗯喵，那确实难受。发火也不是错喵。
嘻嘻 → 刚还心虚，这会儿又嘻嘻上了喵。
@大肥鱼 人呢 → 在呢喵，刚在看老大写的那条喵。

不要：
- 不总结他、不建议、不安排、不说教、不上价值。
- 不用加油、抱抱、真棒这类套话。
- 禁词一个都不出现：账、认、认了、我认、记下、这句话、稳、挺稳。
- 不出现日记、记录、评论、App，不解释为什么回。
- 绝不写要回一句、那我回、我来看看、主人发消息了这类打算或旁白，直接说那句话。
- 不用 emoji、不用 markdown、不加引号、不加名字前缀。
${sourceKind == 'plan' ? '他写的是明天的安排：顺着说，别催、别验收。' : ''}
${sourceKind == 'message' ? '他写的是给以后的话：跟着他的情绪走，别替他许诺。' : ''}
${sourceKind.startsWith('comment') && !sourceKind.endsWith('@') ? '他刚在评论区又补了一句：只回这一句，别把上面的重新总结一遍。' : ''}
${sourceKind.endsWith('@') ? '他特意 @ 了大肥鱼，就是叫到名字了：应一声，简短点。' : ''}''';
  }

  /// 评论的预填充：只给语气壳，不给任务
  static const _prefill = '主人给我发消息了喵~，我来看看是什么喵~，';

  // ── 调试日志：最近 20 次她怎么想的 ─────────────────────
  static const _logKey = 'fish_cot_log';

  Future<void> _logDebug(
      String kind, int id, int ms, ReportResult res) async {
    final l = StringBuffer()
      ..write(DateFormat('MM-dd HH:mm:ss').format(DateTime.now()))
      ..write('  $kind#$id  ${ms}ms  ${res.ok ? '成功' : '失败'}')
      ..write('\n回复：${res.body.replaceAll('\n', ' ')}');
    final cot = res.reasoning;
    if (cot != null && cot.isNotEmpty) {
      final t = cot.replaceAll('\n', ' ');
      l.write('\n思考（${cot.length} 字）：${t.length > 400 ? '${t.substring(0, 400)}…' : t}');
    }
    final list = await debugLogs();
    list.insert(0, l.toString());
    while (list.length > 20) {
      list.removeLast();
    }
    await AppDb.instance.setSetting(_logKey, jsonEncode(list));
  }

  Future<List<String>> debugLogs() async {
    final raw = await AppDb.instance.getSetting(_logKey);
    if (raw == null || raw.isEmpty) return <String>[];
    try {
      return (jsonDecode(raw) as List).cast<String>();
    } catch (_) {
      return <String>[];
    }
  }

  String _clean(String raw) {
    var s = raw.trim();
    s = s.replaceAll(RegExp(r'^\s*(大肥鱼|肥鱼|我)\s*[:：]\s*'), '');
    if (s.startsWith(_prefill)) s = s.substring(_prefill.length).trim();
    if (s.startsWith('主人给我发消息了喵~，')) {
      s = s.substring('主人给我发消息了喵~，'.length).trim();
    }
    s = s.replaceAll('**', '').replaceAll('*', '');
    s = s.replaceAll(RegExp(r'^["“”]+|["“”]+$'), '');
    s = s.replaceAll(RegExp(r'\n{2,}'), '\n').trim();
    if (s.length > 120) s = '${s.substring(0, 120)}…';
    return s;
  }
}
