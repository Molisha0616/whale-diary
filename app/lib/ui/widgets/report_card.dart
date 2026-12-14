import 'package:flutter/material.dart';

/// 日报/月报/年报卡片：左侧强调线、标签加摘要，底色比普通记录更蓝
class ReportCard extends StatelessWidget {
  final String label;
  final String text;
  final VoidCallback onTap;

  const ReportCard({
    super.key,
    required this.label,
    required this.text,
    required this.onTap,
  });

  String get _summary {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.length <= 46) return flat;
    return '${flat.substring(0, 46)}…';
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0x2A58B4E0), Color(0x0AFFFFFF)],
          ),
          border: Border(
            left: BorderSide(color: Color(0xFF58B4E0), width: 3),
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2,
                      color: Color(0xFF8FE3FF),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 30,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                  Expanded(
                    child: Text(
                      _summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.55,
                        color: Colors.white.withValues(alpha: 0.62),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
