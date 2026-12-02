import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // Registers the Rider Guard native Core Location bridge (PRD §12.4). It is
    // the only Dart-facing surface; acquisition lives in LocationPlugin, which
    // the engine retains for the life of the process so fixes keep arriving
    // while the screen is locked.
    if let registrar = self.registrar(forPlugin: "RiderGuardLocationPlugin") {
      LocationPlugin.register(with: registrar)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
