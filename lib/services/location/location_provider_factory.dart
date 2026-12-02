import 'package:flutter/foundation.dart';

import 'location_provider.dart';
import 'native_location_provider.dart';
import 'plugin_location_provider.dart';

/// Chooses the [LocationProvider] for the current platform.
///
/// On Android and iOS the native provider is used: it owns the acquisition
/// session inside the platform, so monitoring survives the Flutter interface
/// being closed and the screen being locked, and re-attaching observes the
/// same session instead of starting a second one (PRD §12.2, §12.3, §12.4).
///
/// Everywhere else — desktop development and widget tests — the geolocator
/// adapter is used, because no native channel is registered there.
LocationProvider defaultLocationProvider() {
  if (kIsWeb) return PluginLocationProvider();
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
      return NativeLocationProvider();
    case TargetPlatform.macOS:
    case TargetPlatform.windows:
    case TargetPlatform.linux:
    case TargetPlatform.fuchsia:
      return PluginLocationProvider();
  }
}
