import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Secondary text colour. Rider Guard is dark-only, so this is a single token.
Color subtleTextColor(BuildContext context) => AppColors.textSecondary;

/// A decorative state dot. Always paired with a text label; never the sole
/// carrier of meaning.
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, this.size = 10});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}
