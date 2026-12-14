import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/app_message.dart';
import '../../store/app_db.dart';
import '../widgets/glass_panel.dart';
import 'record_page.dart';
import 'report_page.dart';

class MessagesPage extends StatefulWidget {
  const MessagesPage({super.key});

  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  List<AppMessage> _messages = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await AppDb.instance.markAllRead();
    final list = await AppDb.instance.messages();
    if (!mounted) return;
    setState(() {
      _messages = list;
      _loading = false;
    });
  }

  String _kindText(String kind) => switch (kind) {
        'plan_unconfirmed' => '计划提醒',
        'fish_reply' => '大肥鱼回复了你',
        'weekly' => '周报',
        'monthly' => '月报',
        'yearly' => '年报',
        'daily' => '日报',
        _ => '提醒',
      };

  bool _isReport(String kind) =>
      kind == 'daily' || kind == 'weekly' || kind == 'monthly' || kind == 'yearly';

  Future<void> _open(AppMessage m) async {
    if (m.entryId != null) {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RecordPage(entryId: m.entryId!),
      ));
      if (mounted) _load();
      return;
    }
    if (_isReport(m.kind)) {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ReportPage(label: _kindText(m.kind), body: m.body),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('消息', style: TextStyle(fontSize: 16)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _messages.isEmpty
              ? Center(
                  child: Text('还没有消息',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.35))),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: _messages.length,
                  itemBuilder: (_, i) => _tile(_messages[i]),
                ),
    );
  }

  Widget _tile(AppMessage m) {
    final kindText = _kindText(m.kind);
    final canJump = m.entryId != null || _isReport(m.kind);
    return GlassPanel(
      margin: const EdgeInsets.only(bottom: 12),
      radius: 22,
      padding: EdgeInsets.zero,
      blur: false,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: canJump ? () => _open(m) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: const BoxDecoration(
                        color: Color(0xFF58B4E0),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      kindText,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF8FE3FF),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      DateFormat('M月d日 HH:mm').format(
                          DateTime.fromMillisecondsSinceEpoch(m.createdAt)),
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.title,
                              style: const TextStyle(fontSize: 15)),
                          const SizedBox(height: 6),
                          Text(
                            m.body,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.55,
                              color: Colors.white.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (canJump)
                      Padding(
                        padding: const EdgeInsets.only(left: 6, top: 2),
                        child: Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: Colors.white.withValues(alpha: 0.3),
                        ),
                      ),
                  ],
                ),
                if (m.kind == 'fish_reply') ...[
                  const SizedBox(height: 10),
                  Text(
                    '—— 大肥鱼',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
