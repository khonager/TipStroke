package dev.tipstroke.app

import dev.tipstroke.media.StylusActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : StylusActivity() {
    private var tests: BrushTestService.Host? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        tests = BrushTestService.Host(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        tests?.detach()
        tests = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
