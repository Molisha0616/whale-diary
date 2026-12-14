import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/entry.dart';
import 'glass_panel.dart';

class EntryCard extends StatelessWidget {
  final Entry entry;
  final String? photoPath;
  final VoidCallback onTap;

  const EntryCard({
    super.key,
    required this.entry,
    required this.onTap,
    this.photoPath,
  });

  @override
  Widget build(BuildContext context) {
    final time = DateFormat('HH:mm').format(
      DateTime.fromMillisecondsSinceEpoch(entry.createdAt),
    );
    final isPlan = entry.type == 'plan';
    final isMessage = entry.type == 'message';
    final typeLabel = isPlan ? '计划' : (isMessage ? '寄语' : '记录');

    return GlassPanel(
      radius: 24,
      padding: EdgeInsets.zero,
      blur: false,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      time,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                    ),
                    const SizedBox(width: 8),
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
                      typeLabel,
                      style: TextStyle(
                        fontSize: 11,
                        color: isMessage
                            ? const Color(0xFFF0B46A)
                            : Colors.white.withValues(alpha: 0.55),
                      ),
                    ),
                    if (entry.planState != null) ...[
                      const SizedBox(width: 6),
                      Icon(
                        entry.planState == 'done'
                            ? Icons.check_circle_outline
                            : Icons.cancel_outlined,
                        size: 14,
                        color: entry.planState == 'done'
                            ? const Color(0xFF6FCF97)
                            : const Color(0xFFEB5757),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 9),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (photoPath != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.file(
                          File(photoPath!),
                          width: 64,
                          height: 64,
                          cacheWidth: 192,
                          cacheHeight: 192,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox(
                            width: 64,
                            height: 64,
                            child: Icon(Icons.broken_image_outlined, size: 16),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                        entry.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          height: 1.65,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
