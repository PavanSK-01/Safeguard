import 'package:flutter/material.dart';

import '../services/monitoring_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// The monitoring card. It has exactly three honest states:
///
/// * **off** — monitoring is not running; one prominent start action.
/// * **ready** — monitoring runs and the app can reliably decide zone alerts.
/// * **limited** — monitoring runs but alerts cannot be trusted right now, with
///   the concrete reason shown. It never claims protection in this state.
class MonitoringStatusCard extends StatelessWidget {
  const MonitoringStatusCard({
    super.key,
    required this.controller,
    required this.onToggle,
  });

  final MonitoringController controller;
  final Future<void> Function() onToggle;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppMetrics.space20),
        child: switch (controller.monitoringState) {
          MonitoringState.off => _Off(
              busy: controller.initializing,
              onStart: onToggle,
            ),
          MonitoringState.ready => _Ready(
              controller: controller,
              onStop: onToggle,
            ),
          MonitoringState.limited => _Limited(
              controller: controller,
              onStop: onToggle,
            ),
        },
      ),
    );
  }
}

class _Off extends StatelessWidget {
  const _Off({required this.busy, required this.onStart});

  final bool busy;
  final Future<void> Function() onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Monitoring is off', style: theme.textTheme.headlineSmall),
        const SizedBox(height: AppMetrics.space8),
        Text(
          'Start monitoring before your delivery shift to enable '
          'pedestrian-zone alerts.',
          style: theme.textTheme.bodyLarge
              ?.copyWith(color: subtleTextColor(context)),
        ),
        const SizedBox(height: AppMetrics.space20),
        MonitoringActionButton.primary(
          label: 'START MONITORING',
          icon: Icons.play_arrow_rounded,
          onPressed: busy ? null : () => onStart(),
        ),
      ],
    );
  }
}

class _Ready extends StatelessWidget {
  const _Ready({required this.controller, required this.onStop});

  final MonitoringController controller;
  final Future<void> Function() onStop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accuracy = controller.accuracyMeters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 7),
              child: StatusDot(color: AppColors.accent, size: 11),
            ),
            const SizedBox(width: AppMetrics.space12),
            Expanded(
              child: Text('Zone alerts ready', style: theme.textTheme.headlineSmall),
            ),
          ],
        ),
        const SizedBox(height: AppMetrics.space16),
        _CheckLine(
          icon: Icons.gps_fixed,
          label: 'GPS connected',
          color: AppColors.accent,
          trailing: accuracy == null
              ? null
              : '±${accuracy.round()} m',
        ),
        _CheckLine(
          icon: Icons.verified_outlined,
          label: 'Street database verified',
          color: AppColors.accent,
        ),
        _CheckLine(
          icon: Icons.shield_moon_outlined,
          label: 'Background monitoring running',
          color: AppColors.accent,
        ),
        const SizedBox(height: AppMetrics.space20),
        MonitoringActionButton.secondary(
          label: 'STOP MONITORING',
          icon: Icons.stop_rounded,
          onPressed: () => onStop(),
        ),
      ],
    );
  }
}

class _Limited extends StatelessWidget {
  const _Limited({required this.controller, required this.onStop});

  final MonitoringController controller;
  final Future<void> Function() onStop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocked =
        controller.limitationSeverity == ReadinessStatus.blocked;
    final color = blocked ? AppColors.danger : AppColors.warning;
    final reason = controller.limitationReason ?? 'Alerts are unavailable.';
    final icon = blocked ? Icons.gpp_bad_outlined : Icons.gpp_maybe_outlined;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: StatusDot(color: color, size: 11),
            ),
            const SizedBox(width: AppMetrics.space12),
            Expanded(
              child: Text(
                'Monitoring running — limited',
                style: theme.textTheme.headlineSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppMetrics.space8),
        Text(
          'Pedestrian-zone alerts are currently unavailable.',
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: AppMetrics.space16),
        Container(
          padding: const EdgeInsets.all(AppMetrics.space12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(AppMetrics.secondaryRadius),
            border: Border.all(color: color.withValues(alpha: 0.45)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: AppMetrics.space12),
              Expanded(
                child: Text(
                  reason,
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppMetrics.space20),
        MonitoringActionButton.secondary(
          label: 'STOP MONITORING',
          icon: Icons.stop_rounded,
          onPressed: () => onStop(),
        ),
      ],
    );
  }
}

/// A verified-looking status line inside the ready card.
class _CheckLine extends StatelessWidget {
  const _CheckLine({
    required this.icon,
    required this.label,
    required this.color,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final Color color;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppMetrics.space4),
      child: Row(
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: AppMetrics.space12),
          Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
          if (trailing != null)
            Text(
              trailing!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: subtleTextColor(context),
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

/// The single monitoring action. There is never more than one primary button.
class MonitoringActionButton extends StatelessWidget {
  const MonitoringActionButton._({
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.primary,
  });

  const MonitoringActionButton.primary({
    Key? key,
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
  }) : this._(label: label, icon: icon, onPressed: onPressed, primary: true);

  const MonitoringActionButton.secondary({
    Key? key,
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
  }) : this._(label: label, icon: icon, onPressed: onPressed, primary: false);

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    if (primary) {
      return SizedBox(
        width: double.infinity,
        height: AppMetrics.primaryActionHeight,
        child: FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 22),
          label: Text(label),
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      height: AppMetrics.minTouchTarget,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label),
      ),
    );
  }
}
