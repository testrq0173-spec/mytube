package app.mytube.mytube

import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.net.ConnectivityManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.speech.RecognizerIntent
import android.util.Rational
import android.view.OrientationEventListener
import androidx.annotation.RequiresApi
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/** Picture-in-picture, links, speech and updates; the rest of the app is in Dart. */
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null
    private var updates: MethodChannel? = null
    private var auto = false
    private var playing = false
    private var aspect = 16.0 / 9
    private var first: String? = null
    private var speech: MethodChannel.Result? = null
    private var upright = true

    private val canPip
        get() = Build.VERSION.SDK_INT >= 26 &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updates = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mytube/update").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "install" -> install(call.arguments as String, result)
                    "quiet" -> result.success(quiet())
                    "unmetered" -> result.success(
                        !(getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager).isActiveNetworkMetered
                    )
                    else -> result.notImplemented()
                }
            }
        }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mytube/window").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "pip" -> {
                        auto = call.argument<Boolean>("auto") == true
                        playing = call.argument<Boolean>("playing") == true
                        aspect = call.argument<Double>("aspect") ?: aspect
                        if (canPip) runCatching { setPictureInPictureParams(params()) }
                        result.success(null)
                    }
                    "enterPip" -> result.success(
                        canPip && runCatching { enterPictureInPictureMode(params()) }.getOrDefault(false)
                    )
                    "firstLink" -> { result.success(first); first = null }
                    "listen" -> listen(result)
                    else -> result.notImplemented()
                }
            }
        }
    }

    /** Whether Android takes a new version without asking: only from the app that installed this one. */
    private fun quiet() = Build.VERSION.SDK_INT >= 31 && runCatching {
        packageManager.canRequestPackageInstalls() &&
            packageManager.getInstallSourceInfo(packageName).installingPackageName == packageName
    }.getOrDefault(false)

    /** Hands a downloaded new version to Android, which asks the viewer if it must. */
    private fun install(path: String, result: MethodChannel.Result) {
        val app = applicationContext
        thread {
            val said = runCatching {
                val installer = app.packageManager.packageInstaller
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
                params.setAppPackageName(app.packageName)
                if (Build.VERSION.SDK_INT >= 31) {
                    params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
                }
                val id = installer.createSession(params)
                installer.openSession(id).use { session ->
                    val file = File(path)
                    session.openWrite("mytube", 0, file.length()).use { out ->
                        file.inputStream().use { it.copyTo(out) }
                        session.fsync(out)
                    }
                    val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                    val back = PendingIntent.getBroadcast(app, id, Intent(INSTALLED).setPackage(app.packageName), flags)
                    session.commit(back.intentSender)
                }
            }
            runOnUiThread { said.fold({ result.success(null) }, { result.error("install", it.message, null) }) }
        }
    }

    private val installed = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (val said = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)?.let { startActivity(it) }
                }
                // Turned down by the viewer: it can still be taken later.
                PackageInstaller.STATUS_SUCCESS, PackageInstaller.STATUS_FAILURE_ABORTED -> {}
                else -> updates?.invokeMethod(
                    "failed", intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: "Android said $said"
                )
            }
        }
    }

    @RequiresApi(26)
    private fun params(): PictureInPictureParams {
        val back = PendingIntent.getBroadcast(
            this, 1, Intent(TOGGLE).setPackage(packageName),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val word = if (playing) "Pause" else "Play"
        val icon = if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        // Android takes no window narrower or wider than this.
        val shape = aspect.coerceIn(0.42, 2.38)
        val b = PictureInPictureParams.Builder()
            .setAspectRatio(Rational((shape * 1000).toInt(), 1000))
            .setActions(listOf(RemoteAction(Icon.createWithResource(this, icon), word, word, back)))
        if (Build.VERSION.SDK_INT >= 31) b.setAutoEnterEnabled(auto).setSeamlessResizeEnabled(true)
        return b.build()
    }

    /** Home was pressed. Newer phones open the small window by themselves. */
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (auto && canPip && Build.VERSION.SDK_INT in 26..30) runCatching { enterPictureInPictureMode(params()) }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("pip", isInPictureInPictureMode)
    }

    private fun listen(result: MethodChannel.Result) {
        speech?.success(null)
        speech = result
        val ask = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_WEB_SEARCH)
        try {
            @Suppress("DEPRECATION") startActivityForResult(ask, SPEECH)
        } catch (e: ActivityNotFoundException) {
            speech = null
            result.success(null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == SPEECH) {
            speech?.success(data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull())
            speech = null
            return
        }
        @Suppress("DEPRECATION") super.onActivityResult(requestCode, resultCode, data)
    }

    private fun linkIn(i: Intent?): String? = when (i?.action) {
        Intent.ACTION_VIEW -> i.dataString
        Intent.ACTION_SEND -> i.getStringExtra(Intent.EXTRA_TEXT)
        else -> null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        linkIn(intent)?.let { channel?.invokeMethod("link", it) }
    }

    private val toggled = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) { channel?.invokeMethod("toggle", null) }
    }

    /** Whether the phone's own auto-rotate is on. */
    private fun turns() = Settings.System.getInt(contentResolver, Settings.System.ACCELEROMETER_ROTATION, 0) == 1

    private lateinit var tilt: OrientationEventListener

    override fun onCreate(savedInstanceState: Bundle?) {
        // Not again when Android brings the app back with the same intent.
        if (savedInstanceState == null) first = linkIn(intent)
        super.onCreate(savedInstanceState)
        val which = IntentFilter(TOGGLE)
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(toggled, which, RECEIVER_NOT_EXPORTED)
        else @Suppress("UnspecifiedRegisterReceiverFlag") registerReceiver(toggled, which)
        val done = IntentFilter(INSTALLED)
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(installed, done, RECEIVER_NOT_EXPORTED)
        else @Suppress("UnspecifiedRegisterReceiverFlag") registerReceiver(installed, done)
        tilt = object : OrientationEventListener(this) {
            override fun onOrientationChanged(degrees: Int) {
                if (degrees == ORIENTATION_UNKNOWN) return
                val now = degrees < 25 || degrees > 335
                if (now && !upright && turns()) channel?.invokeMethod("upright", null)
                if (now || degrees in 60..120 || degrees in 240..300) upright = now
            }
        }
    }

    override fun onStart() { super.onStart(); if (tilt.canDetectOrientation()) tilt.enable() }
    override fun onStop() { tilt.disable(); super.onStop() }

    override fun onDestroy() {
        unregisterReceiver(toggled)
        unregisterReceiver(installed)
        super.onDestroy()
    }

    private companion object {
        const val TOGGLE = "app.mytube.mytube.TOGGLE"
        const val INSTALLED = "app.mytube.mytube.INSTALLED"
        const val SPEECH = 4821
    }
}
