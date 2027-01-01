package nl.marckunst.check

import android.app.Activity
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import kotlin.concurrent.thread

/**
 * Haalt de nieuwste versie van GitHub en installeert die over de app heen. Android controleert
 * zelf of de nieuwe APK met dezelfde sleutel is ondertekend.
 */
class Updater(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "check/update")
    private val main = Handler(Looper.getMainLooper())
    private var askedPermission: MethodChannel.Result? = null
    private val base: String = activity.packageManager
        .getApplicationInfo(activity.packageName, PackageManager.GET_META_DATA)
        .metaData.getString("nl.marckunst.check.updates")!!

    init {
        onStatus = { status, detail ->
            main.post { channel.invokeMethod("failed", "$status: $detail") }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "version" -> result.success(installed().versionName)
                "check" -> inBackground(result) { check() }
                "allowed" -> allowed(result)
                "install" -> inBackground(result) {
                    install()
                    null
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        onStatus = null
        channel.setMethodCallHandler(null)
    }

    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        thread {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("update", e.toString(), null) }
            }
        }
    }

    private fun installed() = activity.packageManager.getPackageInfo(activity.packageName, 0)

    private fun open(name: String): HttpURLConnection {
        val connection = URL("$base/$name").openConnection() as HttpURLConnection
        connection.connectTimeout = 15_000
        connection.readTimeout = 30_000
        connection.useCaches = false
        return connection
    }

    /** Null als er nog nooit een versie is uitgebracht. */
    private fun latest(): JSONObject? {
        val connection = open("version.json")
        try {
            if (connection.responseCode == 404) return null
            if (connection.responseCode != 200) throw IOException("${connection.responseCode}")
            return JSONObject(connection.inputStream.bufferedReader().readText())
        } finally {
            connection.disconnect()
        }
    }

    /** De naam van de nieuwe versie, of null als je de nieuwste hebt. */
    private fun check(): String? = latest()
        ?.takeIf { it.getLong("code") > installed().longVersionCode }
        ?.getString("name")

    /** Eenmalig: Android wil dat je Check toestaat om apps te installeren. */
    private fun allowed(result: MethodChannel.Result) {
        if (activity.packageManager.canRequestPackageInstalls()) {
            result.success(true)
            return
        }
        askedPermission?.success(false)
        askedPermission = result
        activity.startActivityForResult(
            Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}"),
            ),
            REQUEST,
        )
    }

    fun onActivityResult(requestCode: Int) {
        if (requestCode != REQUEST) return
        askedPermission?.success(activity.packageManager.canRequestPackageInstalls())
        askedPermission = null
    }

    private fun install() {
        val latest = latest() ?: throw IOException("geen versie gevonden")
        val file = File(activity.cacheDir, "update.apk")
        try {
            download(file, latest.getString("sha256"))
            commit(file)
        } finally {
            file.delete()
        }
    }

    private fun download(file: File, sha256: String) {
        val connection = open("check.apk")
        try {
            if (connection.responseCode != 200) throw IOException("${connection.responseCode}")
            val total = connection.contentLengthLong
            val digest = MessageDigest.getInstance("SHA-256")
            var done = 0L
            var shown = -1L
            connection.inputStream.use { input ->
                file.outputStream().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        output.write(buffer, 0, n)
                        digest.update(buffer, 0, n)
                        done += n
                        val percent = if (total > 0) done * 100 / total else 0
                        if (percent != shown) {
                            shown = percent
                            main.post { channel.invokeMethod("progress", percent.toInt()) }
                        }
                    }
                }
            }
            val actual = digest.digest().joinToString("") { "%02x".format(it) }
            if (actual != sha256) throw IOException("download is beschadigd")
        } finally {
            connection.disconnect()
        }
    }

    private fun commit(file: File) {
        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        )
        params.setAppPackageName(activity.packageName)
        params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            session.openWrite("check.apk", 0, file.length()).use { output ->
                file.inputStream().use { it.copyTo(output) }
                session.fsync(output)
            }
            val status = PendingIntent.getBroadcast(
                activity, 2,
                Intent(activity, ActionReceiver::class.java).setAction(ActionReceiver.INSTALL),
                // Android vult de uitslag in, dus deze moet aanpasbaar zijn.
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
            )
            session.commit(status.intentSender)
        }
    }

    companion object {
        private const val REQUEST = 8
        private var onStatus: ((Int, String) -> Unit)? = null

        /** Uitslag van de installatie. Lukt het, dan is de app al vervangen. */
        fun status(context: Context, intent: Intent) {
            val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -1)
            when (status) {
                PackageInstaller.STATUS_SUCCESS -> Unit
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    @Suppress("DEPRECATION")
                    val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
                    context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }
                else -> {
                    onStatus?.invoke(
                        status,
                        intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE).orEmpty(),
                    )
                }
            }
        }
    }
}
