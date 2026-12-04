package dev.hyprhole.hyprhole

import android.app.ActivityManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Recents label and colour, so an open desktop window looks like its own app.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hyprhole/system").setMethodCallHandler { call, result ->
            if (call.method != "setTaskDescription") return@setMethodCallHandler result.notImplemented()
            val label = call.argument<String>("label")
            val color = (call.argument<Number>("color")?.toInt() ?: 0) or 0xff000000.toInt() // must be opaque
            setTaskDescription(
                if (Build.VERSION.SDK_INT >= 33) {
                    ActivityManager.TaskDescription.Builder().setLabel(label).setPrimaryColor(color).build()
                } else {
                    @Suppress("DEPRECATION")
                    ActivityManager.TaskDescription(label, null, color)
                }
            )
            result.success(null)
        }
    }
}
