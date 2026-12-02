import 'package:flutter/material.dart';

import 'services/monitoring_controller.dart';
import 'services/notification_service.dart';
import 'settings/app_settings.dart';
import 'theme/app_theme.dart';
import 'widgets/common.dart';
import 'widgets/cycling_permission_card.dart';
import 'widgets/monitoring_status_card.dart';
import 'widgets/readiness_section.dart';
import 'widgets/rider_guard_header.dart';
import 'widgets/settings_sheet.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RiderGuardApp());
}

/// Root of the application. Owns the long-lived services and hands them to the
/// single home screen: open app → tap START MONITORING → return to Flink.
class RiderGuardApp extends StatefulWidget {
  const RiderGuardApp({super.key});

  @override
  State<RiderGuardApp> createState() => _RiderGuardAppState();
}

class _RiderGuardAppState extends State<RiderGuardApp> {
  late final AppSettings _settings;
  late final NotificationService _notifications;
  late final MonitoringController _controller;

  @override
  void initState() {
    super.initState();
    _settings = AppSettings();
    _notifications = NotificationService();
    _controller = MonitoringController(
      notifications: _notifications,
      settings: _settings,
    );
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rider Guard',
      debugShowCheckedModeBanner: false,
      // Rider Guard is a dark utility, opened outdoors and briefly. It is
      // deliberately dark-only so it never glares.
      theme: RiderGuardTheme.dark(),
      darkTheme: RiderGuardTheme.dark(),
      themeMode: ThemeMode.dark,
      home: GuardHome(controller: _controller),
    );
  }
}

/// The one-screen experience. Nothing else is required during a shift.
class GuardHome extends StatelessWidget {
  const GuardHome({super.key, required this.controller});

  final MonitoringController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 68,
            titleSpacing: AppMetrics.screenPadding,
            title: const RiderGuardHeader(),
            actions: [
              MonitoringStatusBadge(controller: controller),
              IconButton(
                onPressed: () => openSettingsSheet(
                  context,
                  settings: controller.settings,
                  controller: controller,
                ),
                icon: const Icon(Icons.tune),
                tooltip: 'Settings and preferences',
              ),
              const SizedBox(width: AppMetrics.space4),
            ],
          ),
          body: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppMetrics.screenPadding,
                AppMetrics.space12,
                AppMetrics.screenPadding,
                AppMetrics.space32,
              ),
              children: [
                MonitoringStatusCard(
                  controller: controller,
                  onToggle: controller.toggle,
                ),
                const SizedBox(height: AppMetrics.space16),
                ReadinessSection(
                  items: controller.readiness,
                  onOpenSystemSettings: controller.openSystemSettings,
                ),
                const SizedBox(height: AppMetrics.space16),
                const CyclingPermissionCard(),
                const SizedBox(height: AppMetrics.space16),
                Text(
                  'For reliable background monitoring, allow location all the '
                  'time and disable battery optimisation for Rider Guard.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: subtleTextColor(context)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
