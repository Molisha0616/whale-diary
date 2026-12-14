import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/entry.dart';
import '../../models/entry_comment.dart';
import '../../models/entry_media.dart';
import '../../services/fish_service.dart';
import '../../store/app_db.dart';
import '../widgets/glass_panel.dart';
import 'video_page.dart';

class RecordPage extends StatefulWidget {
  final int entryId;
  const RecordPage({super.key, required this.entryId});

  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> {
  Entry? _entry;
  List<EntryComment> _comments = [];
  final _input = TextEditingController();
  List<EntryMedia> _media = [];
  bool _loading = true;
  EntryComment? _quote; // 正在引用谁

  @override
  void initState() {
    super.initState();
    _load();
    // 她写完会通知这里重读，轮询在 FishService 里统一管
    FishService.instance.replies.addListener(_onFishReply);
  }

  void _onFishReply() {
    if (mounted) _load();
  }

  @override
  void dispose() {
    FishService.instance.replies.removeListener(_onFishReply);
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final e = await AppDb.instance.entryById(widget.entryId);
    final cs = await AppDb.instance.commentsForEntry(widget.entryId);
    final ms = await AppDb.instance.mediaForEntry(widget.entryId);
    if (!mounted) return;
    setState(() {
      _entry = e;
      _comments = cs;
      _media = ms;
      _loading = false;
    });
  }

  Future<void> _sendComment() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final quoted = _quote;
    final id = await AppDb.instance.insertComment(EntryComment(
      entryId: widget.entryId,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      body: text,
      quoteId: quoted?.id,
    ));
    try {
      await FishService.instance.onCommentAdded(id);
    } catch (_) {
      // 掷骰失败不挡评论
    }
    if (!mounted) return;
    _input.clear();
    setState(() => _quote = null);
    FocusScope.of(context).unfocus();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('记录')),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    children: [
                      if (_entry != null)
                        GlassPanel(
                          padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                DateFormat('yyyy年M月d日 HH:mm').format(
                                  DateTime.fromMillisecondsSinceEpoch(
                                      _entry!.createdAt),
                                ),
                                style: TextStyle(
                                  fontSize: 11,
                                  letterSpacing: 1,
                                  color: Colors.white.withValues(alpha: 0.45),
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (_media.isNotEmpty) ...[
                                _mediaStrip(),
                                const SizedBox(height: 12),
                              ],
                              SelectableText(
                                _entry!.body,
                                style:
                                    const TextStyle(fontSize: 16, height: 1.7),
                              ),
                              if (_entry!.type == 'plan')
                                Padding(
                                  padding: const EdgeInsets.only(top: 16),
                                  child: _planMark(),
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 20),
                      Divider(color: Colors.white.withOpacity(0.08)),
                      const SizedBox(height: 12),
                      if (_comments.isEmpty)
                        Text(
                          '还没有评论',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white.withOpacity(0.3),
                          ),
                        ),
                      ..._comments.map(_commentTile),
                    ],
                  ),
                ),
                _inputBar(),
              ],
            ),
    );
  }

  Widget _planMark() {
    final applied = _entry!.planState != null;
    final day = DateTime.parse(_entry!.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final canMark = !day.isAfter(today); // 只有今天（含更早未确认的补标）才能确认

    if (!canMark) {
      return Text(
        '到了那天再确认',
        style: TextStyle(
          fontSize: 13,
          color: Colors.white.withValues(alpha: 0.35),
        ),
      );
    }

    return Row(
      children: [
        if (!applied) ...[
          OutlinedButton.icon(
            onPressed: () => _mark('done'),
            icon: const Icon(Icons.check, size: 16),
            label: const Text('完成'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF6FCF97),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: () => _mark('undone'),
            icon: const Icon(Icons.close, size: 16),
            label: const Text('未完成'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFEB5757),
            ),
          ),
        ] else
          Text(
            _entry!.planState == 'done' ? '已标记：完成' : '已标记：未完成',
            style: TextStyle(
              fontSize: 13,
              color: _entry!.planState == 'done'
                  ? const Color(0xFF6FCF97)
                  : const Color(0xFFEB5757),
            ),
          ),
      ],
    );
  }

  Future<void> _mark(String state) async {
    await AppDb.instance.setPlanState(_entry!.id!, state);
    _load();
  }

  EntryComment? _byId(int? id) {
    if (id == null) return null;
    for (final c in _comments) {
      if (c.id == id) return c;
    }
    return null;
  }

  String _snippet(String s, int n) =>
      s.length > n ? '${s.substring(0, n)}…' : s;

  Widget _authorTag(EntryComment c) {
    final me = !c.isFish;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: me
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFF4FA3D1).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        me ? '我' : '大肥鱼',
        style: TextStyle(
          fontSize: 11,
          height: 1.2,
          color: me
              ? Colors.white.withValues(alpha: 0.65)
              : const Color(0xFF7FC0E8),
        ),
      ),
    );
  }

  Widget _quoteBox(EntryComment q) {
    final who = q.isFish ? '大肥鱼' : '我';
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: const BoxDecoration(
        color: Color(0x14FFFFFF),
        border: Border(left: BorderSide(color: Color(0xFF58B4E0), width: 2)),
      ),
      child: Text(
        '$who：${_snippet(q.body, 40)}',
        style: TextStyle(
          fontSize: 12,
          height: 1.4,
          color: Colors.white.withValues(alpha: 0.5),
        ),
      ),
    );
  }

  Widget _commentTile(EntryComment c) {
    final q = _byId(c.quoteId);
    return GlassPanel(
      margin: const EdgeInsets.only(bottom: 12),
      radius: 18,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      blur: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _authorTag(c),
              const SizedBox(width: 8),
              Text(
                DateFormat('M月d日 HH:mm').format(
                    DateTime.fromMillisecondsSinceEpoch(c.createdAt)),
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.white.withValues(alpha: 0.35),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => setState(() => _quote = c),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, top: 2, bottom: 2),
                  child: Icon(
                    Icons.format_quote,
                    size: 16,
                    color: Colors.white.withValues(alpha: 0.3),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (q != null) _quoteBox(q),
          Text(c.body, style: const TextStyle(fontSize: 14, height: 1.5)),
        ],
      ),
    );
  }

  Widget _inputBar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0x14FFFFFF))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_quote != null)
              Container(
                margin: const EdgeInsets.only(bottom: 6, right: 4),
                padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF161616),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '引用 ${_quote!.isFish ? '大肥鱼' : '我'}：${_snippet(_quote!.body, 30)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _quote = null),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close,
                          size: 14,
                          color: Colors.white.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    style: const TextStyle(fontSize: 14),
                    onSubmitted: (_) => _sendComment(),
                    decoration: InputDecoration(
                      hintText: _quote == null ? '补一句…' : '回这一句…',
                      hintStyle:
                          TextStyle(color: Colors.white.withOpacity(0.3)),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                      fillColor: const Color(0x12FFFFFF),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                    ),
                  ),
                ),
                InkWell(
                  onTap: _sendComment,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: 38,
                    height: 38,
                    margin: const EdgeInsets.only(left: 6),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF8FE3FF), Color(0xFF58B4E0)],
                      ),
                    ),
                    child: const Icon(Icons.send,
                        size: 18, color: Color(0xFF04121B)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
  Widget _mediaStrip() {
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _media.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final m = _media[i];
          final isVideo = m.kind == 'video';
          return GestureDetector(
            onTap: () {
              if (isVideo) {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => VideoPage(path: m.path),
                ));
              } else {
                _openViewer(i);
              }
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: isVideo
                  ? Container(
                      width: 96,
                      height: 96,
                      color: const Color(0xFF1C1C1C),
                      child: const Icon(Icons.play_circle_outline,
                          size: 28, color: Colors.white70),
                    )
                  : Image.file(
                      File(m.path),
                      width: 96,
                      height: 96,
                      cacheWidth: 288,
                      cacheHeight: 288,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        width: 96,
                        height: 96,
                        color: const Color(0xFF1C1C1C),
                        child: const Icon(Icons.broken_image_outlined,
                            size: 16, color: Colors.white24),
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }

  void _openViewer(int index) {
    Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black,
      pageBuilder: (_, __, ___) => _PhotoViewer(
        paths: _media.map((e) => e.path).toList(),
        initial: index,
      ),
    ));
  }
}
class _PhotoViewer extends StatefulWidget {
  final List<String> paths;
  final int initial;

  const _PhotoViewer({required this.paths, required this.initial});

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _ctrl;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initial;
    _ctrl = PageController(initialPage: widget.initial);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _ctrl,
            itemCount: widget.paths.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (_, i) => InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: Center(
                child: Image.file(
                  File(widget.paths[i]),
                  fit: BoxFit.contain,
                  cacheWidth: 1600, // 大图查看也别按原图解码
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
          if (widget.paths.length > 1)
            Positioned(
              bottom: 28,
              left: 0,
              right: 0,
              child: Text(
                '${_index + 1} / ${widget.paths.length}',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12, color: Colors.white.withValues(alpha: 0.5)),
              ),
            ),
        ],
      ),
    );
  }
}



