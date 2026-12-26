import 'package:flutter/material.dart';

class DiagnosticRow extends StatelessWidget {
  const DiagnosticRow({
    required this.label,
    required this.good,
    required this.detail,
  });
  final String label;
  final bool good;
  final String detail;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(
          good ? Icons.check_circle_rounded : Icons.error_outline_rounded,
          size: 18,
          color: good ? const Color(0xFF41C98A) : const Color(0xFFFFB84D),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              detail,
              softWrap: true,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
