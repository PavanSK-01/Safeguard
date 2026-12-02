import 'package:flutter/material.dart';

import '../models/zone.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Krefeld cycling-permission schedule, focused on today.
///
/// The collapsed state answers the only question a rider has mid-shift — when
/// may I ride here today — and the full week is one tap away. The local traffic
/// signs always take priority, so that reminder stays visible at all times.
class CyclingPermissionCard extends StatefulWidget {
  const CyclingPermissionCard({super.key, this.now});

  /// Injectable clock so the card can be tested deterministically.
  final DateTime? now;

  static const String weekdayLine = 'Mon, Tue, Wed, Fri, Sat, Sun';
  static const String weekdayWindow = '19:00 – 09:00';
  static const String thursdayLine = 'Thursday';
  static const String thursdayWindow = '21:00 – 09:00';

  @override
  State<CyclingPermissionCard> createState() => _CyclingPermissionCardState();
}

class _CyclingPermissionCardState extends State<CyclingPermissionCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = widget.now ?? DateTime.now();
    final opening = ZoneEngine.nextOpening(now);
    final permittedNow = ZoneEngine.cyclingPermitted(now);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppMetrics.space16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.schedule_outlined,
                  size: 20,
                  color: AppColors.accent,
                ),
                const SizedBox(width: AppMetrics.space12),
                Expanded(
                  child: Text('Cycling hours',
                      style: theme.textTheme.titleMedium),
                ),
                Semantics(
                  button: true,
                  label: _expanded ? 'Hide full week' : 'Show full week',
                  child: TextButton(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppMetrics.space8,
                      ),
                      minimumSize: const Size(0, AppMetrics.minTouchTarget),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_expanded ? 'Hide full week' : 'Show full week'),
                        Icon(
                          _expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppMetrics.space12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppMetrics.space12),
              decoration: BoxDecoration(
                color: AppColors.surfaceSunken,
                borderRadius: BorderRadius.circular(AppMetrics.secondaryRadius),
                border: Border.all(color: AppColors.outline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Today's cycling hours",
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: subtleTextColor(context)),
                  ),
                  const SizedBox(height: AppMetrics.space4),
                  Text(
                    'Cycling permitted from $opening',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: AppMetrics.space4),
                  Text(
                    permittedNow
                        ? 'Permitted right now'
                        : 'Cycling is currently prohibited',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: permittedNow
                          ? AppColors.accent
                          : AppColors.warning,
                    ),
                  ),
                ],
              ),
            ),
            if (_expanded) ...[
              const SizedBox(height: AppMetrics.space16),
              _WeekRow(
                days: CyclingPermissionCard.weekdayLine,
                window: CyclingPermissionCard.weekdayWindow,
              ),
              const SizedBox(height: AppMetrics.space8),
              _WeekRow(
                days: CyclingPermissionCard.thursdayLine,
                window: CyclingPermissionCard.thursdayWindow,
              ),
            ],
            const SizedBox(height: AppMetrics.space12),
            Text(
              'Thursday differs from the other days. Local traffic signs and '
              'official regulations take priority over this schedule at all '
              'times.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: subtleTextColor(context)),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({required this.days, required this.window});

  final String days;
  final String window;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$days: cycling permitted $window',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Text(days, style: theme.textTheme.bodyLarge),
          ),
          const SizedBox(width: AppMetrics.space12),
          Expanded(
            flex: 2,
            child: Text(
              '$window permitted',
              textAlign: TextAlign.right,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: subtleTextColor(context)),
            ),
          ),
        ],
      ),
    );
  }
}
