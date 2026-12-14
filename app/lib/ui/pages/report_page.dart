import 'package:flutter/material.dart';

class ReportPage extends StatelessWidget {
  final String label;
  final String body;

  const ReportPage({super.key, required this.label, required this.body});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        centerTitle: true,
        title: Text(label, style: const TextStyle(fontSize: 16)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0x12FFFFFF), Color(0x06FFFFFF)],
              ),
              border: Border.all(color: const Color(0x12FFFFFF)),
            ),
            child: SelectableText(
              body,
              style: const TextStyle(fontSize: 15, height: 1.8),
            ),
          ),
        ],
      ),
    );
  }
}
