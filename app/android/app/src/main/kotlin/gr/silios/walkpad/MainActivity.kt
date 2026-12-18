package gr.silios.walkpad

import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// The health plugin opens Health Connect's own permission screen through the AndroidX activity-result
// API, which needs a ComponentActivity. With the default FlutterActivity the request silently
// returns "denied" without showing anything.
class MainActivity : FlutterFragmentActivity() {
    // Share sheet for the History export (plain text, so no FileProvider or extra package is needed).
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gr.silios.walkpad/share")
            .setMethodCallHandler { call, result ->
                if (call.method != "text") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_SUBJECT, call.argument<String>("name"))
                    putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                }
                startActivity(Intent.createChooser(send, call.argument<String>("name")))
                result.success(null)
            }
    }
}
