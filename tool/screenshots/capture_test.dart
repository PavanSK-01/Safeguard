// Screenshot harness for the Krefeld Rider Guard UI refinement.
//
// This renders the real application widgets with the production theme at a
// phone size and writes PNGs into screenshots/. It is not part of the normal
// test suite and only runs when explicitly requested:
//
//   flutter test tool/screenshots/capture_test.dart
//
// The four required states are produced: Home (off), Home (ready),
// Home (limited) and the Settings sheet.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/main.dart';
import 'package:krefeld_rider_guard/services/monitoring_controller.dart';
import 'package:krefeld_rider_guard/services/notification_service.dart';
import 'package:krefeld_rider_guard/settings/app_settings.dart';
import 'package:krefeld_rider_guard/theme/app_theme.dart';

/// Loads the bundled DM Sans weights so the screenshots use the real typography.
Future<void> _loadFonts() async {
  final loader = FontLoader('DMSans');
  for (final weight in <String>['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// A controller whose read-only state is fixed so every UI state can be shown.
class _PreviewController extends MonitoringController {
  _PreviewController({
    required super.notifications,
    required super.settings,
    required this.state,
    this.accuracy,
    this.severity = ReadinessStatus.warning,
    this.reason,
    this.items = const <ReadinessItem>[],
  });

  final MonitoringState state;
  final double? accuracy;
  final ReadinessStatus severity;
  final String? reason;
  final List<ReadinessItem> items;

  @override
  MonitoringState get monitoringState => state;
  @override
  bool get initializing => false;
  @override
  double? get accuracyMeters => accuracy;
  @override
  ReadinessStatus get limitationSeverity => severity;
  @override
  String? get limitationReason => reason;
  @override
  List<ReadinessItem> get readiness => items;
}

const List<ReadinessItem> _readyItems = <ReadinessItem>[
  ReadinessItem(
    label: 'GPS',
    detail: 'Location services available',
    status: ReadinessStatus.ready,
  ),
  ReadinessItem(
    label: 'Location permission',
    detail: 'Granted',
    status: ReadinessStatus.ready,
  ),
  ReadinessItem(
    label: 'Background location',
    detail: 'Allowed all the time',
    status: ReadinessStatus.ready,
  ),
  ReadinessItem(
    label: 'Notifications',
    detail: 'System banners enabled',
    status: ReadinessStatus.ready,
  ),
  ReadinessItem(
    label: 'Zone geometry',
    detail: 'Zone geometry verified — 12 restricted areas loaded.',
    status: ReadinessStatus.ready,
  ),
];

const List<ReadinessItem> _limitedItems = <ReadinessItem>[
  ReadinessItem(
    label: 'GPS',
    detail: 'Location services unavailable',
    status: ReadinessStatus.blocked,
  ),
  ReadinessItem(
    label: 'Location permission',
    detail: 'Granted',
    status: ReadinessStatus.ready,
  ),
  ReadinessItem(
    label: 'Background location',
    detail: 'Allowed all the time',
    status: ReadinessStatus.ready,
  ),
  ReadinessItem(
    label: 'Notifications',
    detail: 'System banners enabled',
    status: ReadinessStatus.ready,
  ),
  ReadinessItem(
    label: 'Zone geometry',
    detail: 'Zone geometry verified — 12 restricted areas loaded.',
    status: ReadinessStatus.ready,
  ),
];

void main() {
  final key = GlobalKey();

  Future<void> pump(WidgetTester tester, MonitoringController controller) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: RiderGuardTheme.dark(),
          home: GuardHome(controller: controller),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    // Encoding and disk writes only complete on the real event loop, so the
    // whole capture has to run inside runAsync(); in the fake-async zone of a
    // widget test these futures never finish.
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('screenshots/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
    });
  }

  setUp(() async {
    await _loadFonts();
  });

  testWidgets('home off', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final controller = _PreviewController(
      notifications: NotificationService(),
      settings: AppSettings(),
      state: MonitoringState.off,
      items: _limitedItems,
    );
    await pump(tester, controller);
    await capture(tester, 'home_off');
  });

  testWidgets('home ready', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final controller = _PreviewController(
      notifications: NotificationService(),
      settings: AppSettings(),
      state: MonitoringState.ready,
      accuracy: 8,
      items: _readyItems,
    );
    await pump(tester, controller);
    await capture(tester, 'home_ready');
  });

  testWidgets('home limited', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final controller = _PreviewController(
      notifications: NotificationService(),
      settings: AppSettings(),
      state: MonitoringState.limited,
      severity: ReadinessStatus.warning,
      reason: 'GPS signal lost.',
      items: _limitedItems,
    );
    await pump(tester, controller);
    await capture(tester, 'home_limited');
  });

  testWidgets('settings sheet', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final controller = _PreviewController(
      notifications: NotificationService(),
      settings: AppSettings(),
      state: MonitoringState.ready,
      accuracy: 8,
      items: _readyItems,
    );
    await pump(tester, controller);
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await capture(tester, 'settings_sheet');
  });
}
