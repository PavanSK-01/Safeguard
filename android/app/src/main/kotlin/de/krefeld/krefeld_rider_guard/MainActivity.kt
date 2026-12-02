package de.krefeld.krefeld_rider_guard

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Registers the Rider Guard native location bridge (PRD §12.3). The
        // bridge is the only Dart-facing surface; acquisition itself lives in
        // LocationForegroundService, which outlives the Flutter interface.
        flutterEngine.plugins.add(LocationPlugin())
    }
}
