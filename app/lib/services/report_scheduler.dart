import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';

import '../store/app_db.dart';
import 'report_service.dart';

/// 打开 App 时补生成漏掉的报告：日报（次日 01:05）、周报（周一 01:05）、
/// 月报（次月 1 号 01:05）、年报（次年 1 月 1 日后）。
/// 不做后台常驻，HyperOS 也杀不掉它。
class ReportScheduler {
  ReportScheduler._();

  /// 防重入：App 打开时可能被多处触发，同一次别跑两遍
  static bool _running = false;

  static String _key(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  static Future<void> runOnOpen() async {
    if (_running) return;
    _running = true;
    try {
      await _runOnOpen();
    } finally {
      _running = false;
    }
  }

  static Future<void> _runOnOpen() async {
    const secure = FlutterSecureStorage();
    final apiKey = await secure.read(key: 'api_key');
    if (apiKey == null || apiKey.isEmpty) return; // 没配 key 就不折腾

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final earliest = await AppDb.instance.earliestDay();
    if (earliest == null) return;
    final earliestDate = DateTime.parse(earliest);

    // 日报：从最早有记录的一天开始补，不再只回看最近两天。
    // 没生成过 → 生成；生成过但指纹变了 → 重生成。
    final days = await AppDb.instance.daysWithEntriesBetween(
      earliest,
      _key(today.subtract(const Duration(days: 1))),
    );
    for (final dayKey in days) {
      final day = DateTime.parse(dayKey);
      final readyAt = DateTime(day.year, day.month, day.day + 1, 1, 5);
      if (now.isBefore(readyAt)) continue;
      final existing = await AppDb.instance.reportFor('daily', dayKey);
      final sig = await AppDb.instance.daySignature(dayKey);
      final lastSig = await AppDb.instance.getSetting('sig:daily:$dayKey');
      final stale =
          existing != null && !_signatureMatches(lastSig, sig);
      if (existing == null || stale) {
        final r = await ReportService.instance.generateDaily(day);
        if (!r.ok) {
          debugPrint('REPORT catch-up daily $dayKey failed: ${r.body}');
        }
      }
    }

    // 周报：补所有已结束、有记录但没有周报的周。
    var monday = earliestDate.subtract(
      Duration(days: earliestDate.weekday - 1),
    );
    final thisMonday =
        today.subtract(Duration(days: today.weekday - 1));
    while (monday.isBefore(thisMonday)) {
      final sunday = monday.add(const Duration(days: 6));
      final readyAt = DateTime(sunday.year, sunday.month, sunday.day + 1, 1, 5);
      if (!now.isBefore(readyAt)) {
        final startKey = _key(monday);
        final entries = await AppDb.instance.entriesBetween(
          startKey,
          _key(sunday),
        );
        if (entries.isNotEmpty &&
            await AppDb.instance.reportFor('weekly', startKey) == null) {
          final r = await ReportService.instance.generateWeekly(monday);
          if (!r.ok) {
            debugPrint('REPORT catch-up weekly $startKey failed: ${r.body}');
          }
        }
      }
      monday = monday.add(const Duration(days: 7));
    }

    // 月报：补所有已经过完、有记录但没有月报的月份。
    var month = DateTime(earliestDate.year, earliestDate.month, 1);
    while (month.isBefore(DateTime(now.year, now.month, 1))) {
      final nextMonth = DateTime(month.year, month.month + 1, 1);
      final readyAt = nextMonth.add(const Duration(hours: 1, minutes: 5));
      if (!now.isBefore(readyAt)) {
        final startKey = _key(month);
        final entries = await AppDb.instance.entriesBetween(
          startKey,
          _key(nextMonth.subtract(const Duration(days: 1))),
        );
        if (entries.isNotEmpty &&
            await AppDb.instance.reportFor('monthly', startKey) == null) {
          final r = await ReportService.instance
              .generateMonthly(month.year, month.month);
          if (!r.ok) {
            debugPrint('REPORT catch-up monthly $startKey failed: ${r.body}');
          }
        }
      }
      month = nextMonth;
    }

    // 年报：补所有已经过完、有记录但没有年报的年份。
    for (var year = earliestDate.year; year < now.year; year++) {
      final readyAt = DateTime(year + 1, 1, 1, 1, 5);
      if (now.isBefore(readyAt)) continue;
      final entries = await AppDb.instance.entriesBetween(
        '$year-01-01',
        '$year-12-31',
      );
      if (entries.isEmpty) continue;
      final startKey = '$year-01-01';
      if (await AppDb.instance.reportFor('yearly', startKey) == null) {
        final r = await ReportService.instance.generateYearly(year);
        if (!r.ok) {
          debugPrint('REPORT catch-up yearly $year failed: ${r.body}');
        }
      }
    }
  }

  /// v1.1.1 的日报指纹含评论数，格式是“条数:最大id:评论数”；
  /// 1.2.1 起评论不算，只看前两段。老指纹按前两段核对，避免误判过期。
  static bool _signatureMatches(String? saved, String current) {
    if (saved == null) return false;
    if (saved == current) return true;
    final parts = saved.split(':');
    return parts.length == 3 && '${parts[0]}:${parts[1]}' == current;
  }
}
