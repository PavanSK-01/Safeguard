import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import '../alert/alert_engine.dart';
import '../screens/diagnostics_screen.dart';
import '../screens/simulation_screen.dart';
import '../services/monitoring_controller.dart';
import '../settings/app_settings.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Opens the settings sheet. Everything optional lives here so the home screen
/// keeps a single primary action.
Future<void> openSettingsSheet(
  BuildContext context, {
  required AppSettings settings,
  required MonitoringController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => RiderGuardSettingsSheet(
      settings: settings,
      controller: controller,
    ),
  );
}

/// Rider-facing preferences: alert delivery and the three warning stages.
class RiderGuardSettingsSheet extends StatelessWidget {
  const RiderGuardSettingsSheet({
    super.key,
    required this.settings,
    required this.controller,
  });

  final AppSettings settings;
  final MonitoringController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: ListenableBuilder(
          listenable: settings,
          builder: (context, _) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppMetrics.space16,
              0,
              AppMetrics.space16,
              AppMetrics.space24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Settings', style: theme.textTheme.titleLarge),
                const SizedBox(height: 2),
                Text(
                  'Alerts and preferences',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: subtleTextColor(context)),
                ),
                const SizedBox(height: AppMetrics.space16),
                _GroupLabel(text: 'Alerts'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: settings.vibration,
                  onChanged: settings.setVibration,
                  title: const Text('Vibration alerts'),
                  subtitle: const Text('Vibrate on every warning'),
                  secondary: const Icon(Icons.vibration),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: settings.banners,
                  onChanged: settings.setBanners,
                  title: const Text('System notification banners'),
                  subtitle: const Text('Show the warning while Flink is open'),
                  secondary: const Icon(Icons.notifications_active_outlined),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: settings.voice,
                  onChanged: settings.setVoice,
                  title: const Text('Spoken warnings'),
                  subtitle: const Text('Read the warning aloud (optional)'),
                  secondary: const Icon(Icons.record_voice_over_outlined),
                ),
                const Divider(height: AppMetrics.space32),
                _GroupLabel(text: 'Warning stages'),
                const SizedBox(height: AppMetrics.space4),
                Text(
                  'Each stage can run on its own. A closer stage always warns '
                  'even when a farther one is turned off.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: subtleTextColor(context)),
                ),
                const SizedBox(height: AppMetrics.space8),
                _StageTile(
                  title: 'Early warning — 500 m',
                  subtitle: 'Warn well before the zone',
                  value: settings.stageEarly,
                  onChanged: (value) => settings.setStage(AlertBand.early, value),
                ),
                _StageTile(
                  title: 'Approach warning — 200 m',
                  subtitle: 'Warn as you approach the zone',
                  value: settings.stageApproach,
                  onChanged: (value) =>
                      settings.setStage(AlertBand.approach, value),
                ),
                _StageTile(
                  title: 'Immediate warning — 50 m',
                  subtitle: 'Warn at the zone entrance',
                  value: settings.stageImmediate,
                  onChanged: (value) =>
                      settings.setStage(AlertBand.immediate, value),
                ),
                if (kDebugMode) ...[
                  const Divider(height: AppMetrics.space32),
                  _GroupLabel(text: 'Developer'),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.monitor_heart_outlined),
                    title: const Text('Background-location diagnostics'),
                    subtitle: const Text(
                      'Live fix counters for the background spike (debug only)',
                    ),
                    onTap: () {
                      final navigator = Navigator.of(context);
                      navigator.pop();
                      navigator.push(
                        MaterialPageRoute<void>(
                          builder: (_) => DiagnosticsScreen(
                            controller: controller,
                          ),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.science_outlined),
                    title: const Text('Run simulated test ride'),
                    subtitle: const Text(
                      'Synthetic route with invented zones — engine testing only',
                    ),
                    onTap: () {
                      final navigator = Navigator.of(context);
                      navigator.pop();
                      navigator.push(
                        MaterialPageRoute<void>(
                          builder: (_) => SimulationScreen(
                            notifications: controller.notifications,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: AppMetrics.space8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: subtleTextColor(context), letterSpacing: 0.8),
      );
}

class _StageTile extends StatelessWidget {
  const _StageTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      title: Text(title),
      subtitle: Text(subtitle),
      secondary: Icon(
        value ? Icons.notifications_active : Icons.notifications_off_outlined,
        color: value ? AppColors.accent : subtleTextColor(context),
      ),
    );
  }
}
