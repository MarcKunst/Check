package nl.marckunst.check

import android.content.Context
import android.content.Intent
import android.graphics.Paint
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var updater: Updater? = null
    private var browsing: MethodChannel.Result? = null

    private val prefs get() = getSharedPreferences("check", Context.MODE_PRIVATE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        channel = MethodChannel(messenger, "check").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "home" -> result.success(prefs.getString("home", null))
                    "setHome" -> {
                        prefs.edit().putString("home", call.arguments as String).apply()
                        result.success(null)
                    }
                    "missingEmoji" -> {
                        // Emoji die deze telefoon nog niet kan tekenen.
                        val paint = Paint()
                        val all = call.arguments<List<String>>().orEmpty()
                        result.success(all.filterNot { paint.hasGlyph(it) })
                    }
                    "share" -> {
                        val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                            .putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                        startActivity(Intent.createChooser(send, null))
                        result.success(null)
                    }
                    "browse" -> {
                        browsing?.success(null)
                        browsing = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(
                            Intent(this@MainActivity, BrowserActivity::class.java)
                                .putExtra(BrowserActivity.LINK, call.arguments as String),
                            BROWSE,
                        )
                    }
                    "takeShared" -> result.success(takeShared())
                    else -> result.notImplemented()
                }
            }
        }
        updater = Updater(this, messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel = null
        updater?.close()
        updater = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.action == Intent.ACTION_SEND) channel?.invokeMethod("shared", null)
    }

    /** Gedeelde tekst, en maar één keer. Uit de lijst van recente apps komt dezelfde intent terug. */
    private fun takeShared(): String? {
        val from = intent ?: return null
        if (from.action != Intent.ACTION_SEND) return null
        if (from.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        setIntent(Intent(Intent.ACTION_MAIN))
        return from.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        updater?.onActivityResult(requestCode)
        if (requestCode == BROWSE) {
            browsing?.success(data?.getStringExtra(BrowserActivity.FOUND))
            browsing = null
        }
    }

    private companion object {
        const val BROWSE = 9
    }
}
