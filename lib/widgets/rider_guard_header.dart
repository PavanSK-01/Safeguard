import 'package:flutter/material.dart';

import '../services/monitoring_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Compact product identity: bicycle shield, name and city.
///
/// Deliberately small — the header must not compete with the monitoring card.
class RiderGuardHeader extends StatelessWidget {
  const RiderGuardHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: AppColors.accent.withValues(alpha: 0.35),
              width: AppMetrics.borderWidth,
            ),
          ),
          child: const Icon(
            Icons.directions_bike,
            size: 20,
            color: AppColors.accent,
          ),
        ),
        const SizedBox(width: AppMetrics.space12),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rider Guard',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                ),
              ),
              Text(
                'Krefeld',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: subtleTextColor(context),
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Small state chip. The label always carries the meaning, never colour alone.
class MonitoringStatusBadge extends StatelessWidget {
  const MonitoringStatusBadge({super.key, required this.controller});

  final MonitoringController controller;

  @override
  Widget build(BuildContext context) {
    final (Color color, String label) = switch (controller.monitoringState) {
      MonitoringState.off => (AppColors.textSecondary, 'Off'),
      MonitoringState.ready => (AppColors.accent, 'Ready'),
      MonitoringState.limited => (
          controller.limitationSeverity == ReadinessStatus.blocked
              ? AppColors.danger
              : AppColors.warning,
          'Limited',
        ),
    };
    return Semantics(
      label: 'Monitoring status: $label',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(AppMetrics.badgeRadius),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatusDot(color: color, size: 8),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
