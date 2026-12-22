import 'package:flutter/material.dart';
import '../core/theme.dart';

class SectionPage extends StatelessWidget {
  const SectionPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.message,
    required this.accent,
  });
  final String title, subtitle, message;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 56, 18, 24),
        children: [
          Text(title, style: type.headlineLarge),
          const SizedBox(height: 4),
          Text(subtitle, style: type.titleMedium?.copyWith(color: Nord.muted)),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Nord.card,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: accent,
                  foregroundColor: Nord.ink,
                  child: Icon(icon),
                ),
                const SizedBox(width: 14),
                Expanded(child: Text(message, style: type.titleLarge)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
