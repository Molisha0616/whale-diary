import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/entry.dart';
import '../../services/fish_service.dart';
import '../../services/report_scheduler.dart';
import '../../services/reminder_service.dart';
import '../../store/app_db.dart';
import '../widgets/day_rail.dart';
import '../widgets/entry_card.dart';
import '../widgets/glass_panel.dart';
import '../widgets/report_card.dart';
import 'calendar_page.dart';
import 'compose_page.dart';
import 'messages_page.dart';
import 'past_day_page.dart';
import 'record_page.dart';
import 'report_page.dart';
import 'settings_page.dart';

DateTime dateOnly(DateTime t) => DateTime(t.year, t.month, t.day);
String dayKey(DateTime t) => DateFormat('yyyy-MM-dd').format(t);
String _weekdayCn(DateTime d) =>
    const ['一', '二', '三', '四', '五', '六', '日'][d.weekday - 1];

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late DateTime _selected;
  List<Entry> _entries = [];
  Map<String, List<Entry>> _plansByDay = {};
  Map<int, String> _firstPhoto = {};
  Map<String, Object?>? _dailyReport;
  int _unread = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _selected = dateOnly(DateTime.now());
    // 她写完会通知这里刷新；轮询本身收在 FishService 里
    FishService.instance.replies.addListener(_onFishReply);
    FishService.instance.startPolling();
    _bootstrap();
  }

  void _onFishReply() {
    if (mounted) _reload(silent: true);
  }

  @override
  void dispose() {
    FishService.instance.replies.removeListener(_onFishReply);
    FishService.instance.stopPolling();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await runPlanReminders();
    try {
      await FishService.instance.catchUp();
    } catch (_) {
      // 补评论失败不影响打开 app
    }
    try {
      await ReportScheduler.runOnOpen();
    } catch (_) {
      // 报告补生成失败不影响打开 app
    }
    await _reload();
  }

  Future<void> _reload({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    final today = dateOnly(DateTime.now());
    final tomorrow = today.add(const Duration(days: 1));
    final entries = await AppDb.instance.entriesForDay(dayKey(_selected));
    final todayPlans = await AppDb.instance.plansForDay(dayKey(today));
    final tomorrowPlans = await AppDb.instance.plansForDay(dayKey(tomorrow));
    final unread = await AppDb.instance.unreadCount();
    final photos = await AppDb.instance.firstPhotoMap();
    final daily = await AppDb.instance.reportFor('daily', dayKey(_selected));
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _plansByDay = {
        dayKey(today): todayPlans,
        dayKey(tomorrow): tomorrowPlans,
      };
      _unread = unread;
      _firstPhoto = photos;
      _dailyReport = daily;
      _loading = false;
    });
  }

  Future<void> _openCompose() async {
    final today = dateOnly(DateTime.now());
    final sel = dateOnly(_selected);
    if (sel.isBefore(today)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('过去的日期不能补写，只能在记录里追加评论'),
      ));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ComposePage(day: _selected),
    ));
    _reload();
  }

  Future<void> _openRecord(Entry e) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RecordPage(entryId: e.id!),
    ));
    await runPlanReminders();
    _reload();
  }

  bool get _isInRail {
    final today = dateOnly(DateTime.now());
    final diff = dateOnly(_selected).difference(today).inDays;
    return diff >= -5 && diff <= 1;
  }

  Future<void> _openCalendar() async {
    final picked = await Navigator.of(context).push<DateTime>(
      MaterialPageRoute(builder: (_) => CalendarPage(initial: _selected)),
    );
    if (picked != null) {
      setState(() => _selected = dateOnly(picked));
      _reload();
    }
  }

  Future<void> _openMessages() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const MessagesPage()));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(DateTime.now());
    final days = [1, 0, -1, -2, -3, -4, -5]
        .map((d) => today.add(Duration(days: d)))
        .toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 78,
                      child: DayRail(
                        days: days,
                        selected: _selected,
                        today: today,
                        plansByDay: _plansByDay,
                        onPastToday: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                PastDayPage(day: dateOnly(DateTime.now())),
                          ),
                        ),
                        onSelect: (d) {
                          setState(() => _selected = d);
                          _reload();
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _buildFeed()),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: GestureDetector(
        onTap: _openCompose,
        child: Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF8FE3FF), Color(0xFF58B4E0)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF3CAADC).withValues(alpha: 0.45),
                blurRadius: 26,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: const Icon(Icons.add, color: Color(0xFF04121B), size: 32),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return GlassPanel(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          _headerIcon(
            icon: Icons.calendar_today_outlined,
            tooltip: '日历',
            onTap: _openCalendar,
          ),
          const SizedBox(width: 8),
          _headerIcon(
            icon: Icons.notifications_none,
            tooltip: '消息',
            onTap: _openMessages,
            badge: _unread,
          ),
          const SizedBox(width: 8),
          _headerIcon(
            icon: Icons.settings_outlined,
            tooltip: '设置',
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const SettingsPage()));
              _reload();
            },
          ),
          const Spacer(),
          if (!_isInRail)
            TextButton(
              onPressed: () {
                setState(() => _selected = dateOnly(DateTime.now()));
                _reload();
              },
              child: const Text('回到今天', style: TextStyle(fontSize: 12)),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${_selected.month}.${_selected.day}',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '周${_weekdayCn(_selected)}',
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 1,
                  color: Colors.white.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerIcon({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    int badge = 0,
  }) {
    final btn = InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: const Color(0x0DFFFFFF),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(
          icon,
          size: 18,
          color: Colors.white.withValues(alpha: 0.65),
        ),
      ),
    );
    if (badge <= 0) return Tooltip(message: tooltip, child: btn);
    return Tooltip(
      message: tooltip,
      child: Badge(
        isLabelVisible: badge > 0,
        label: Text('$badge'),
        child: btn,
      ),
    );
  }

  /// 下拉只查她的回复，不重跑日报／周报（不烧 token）
  Future<void> _pullRefresh() async {
    try {
      await FishService.instance.catchUp();
    } catch (_) {
      // 网络不好就算了，不挡下拉
    }
    await _reload(silent: true);
  }

  Widget _buildFeed() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    return RefreshIndicator(
      onRefresh: _pullRefresh,
      color: const Color(0xFF4FA3D1),
      backgroundColor: const Color(0xFF161616),
      child: _feedList(),
    );
  }

  Widget _feedList() {
    final hasReport = _dailyReport != null;
    if (_entries.isEmpty && !hasReport) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 140),
          Center(
            child: Text(
              '这天还没写',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.35)),
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 96),
      itemCount: _entries.length + (hasReport ? 1 : 0),
      itemBuilder: (_, i) {
        if (hasReport && i == _entries.length) {
          final body = _dailyReport!['body'] as String;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ReportCard(
              label: '日报',
              text: body,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ReportPage(label: '日报', body: body),
              )),
            ),
          );
        }
        final e = _entries[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: EntryCard(
            entry: e,
            photoPath: _firstPhoto[e.id],
            onTap: () => _openRecord(e),
          ),
        );
      },
    );
  }
}










