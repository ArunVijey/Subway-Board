package com.arunvijey.subwayboard

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Implemented by an Activity capable of launching the system credential lock screen. */
interface AppAuthHost {
    fun requestDeviceAuth(title: String?, description: String?, callback: (Boolean) -> Unit)
}

/**
 * Small platform calls every engine needs (the app, the widget's quick add
 * and its background worker). They used to come from the path_provider and
 * audioplayers plugins; these few lines replace both, with no JNI library.
 */
object AppChannels {
    fun register(c: Context, messenger: BinaryMessenger) {
        val app = c.applicationContext
        MethodChannel(messenger, "subwayboard/app").setMethodCallHandler { call, result ->
            when (call.method) {
                // Same folders path_provider returned, so existing data is found where it was.
                "docsDir" -> result.success(app.getDir("flutter", Context.MODE_PRIVATE).path)
                "externalDir" -> result.success(app.getExternalFilesDir(null)?.absolutePath)
                "cacheDir" -> result.success(app.cacheDir.path)
                "installApk" -> {
                    val path = call.argument<String>("path")
                    when {
                        path == null -> result.success("failed")
                        !AppUpdate.canInstall(app) -> {
                            AppUpdate.openInstallSetting(app)
                            result.success("permission")
                        }
                        else -> AppUpdate.install(app, path, call.argument<String>("sha256")) { result.success(it) }
                    }
                }
                "chime" -> {
                    Chime.play(app, call.arguments == true)
                    result.success(null)
                }
                "canLock" -> result.success(isDeviceSecure(app))
                "exits" -> result.success(AppExits.read(app))
                "setSecure" -> {
                    val secure = call.arguments == true
                    (c as? Activity)?.window?.let { w ->
                        if (secure) w.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        else w.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                "authenticate" -> {
                    val host = c as? AppAuthHost
                    if (host == null) {
                        result.success(false)
                    } else {
                        host.requestDeviceAuth(call.argument<String>("title"), call.argument<String>("reason")) { ok ->
                            result.success(ok)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isDeviceSecure(c: Context): Boolean {
        val km = c.getSystemService(KeyguardManager::class.java) ?: return false
        return if (Build.VERSION.SDK_INT >= 23) km.isDeviceSecure else @Suppress("DEPRECATION") km.isKeyguardSecure
    }
}

/** The in-app chime: the same sounds the notification channels use (res/raw). */
private object Chime {
    private var player: MediaPlayer? = null
    private var focus: AudioFocusRequest? = null

    private val attrs: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    fun play(c: Context, boarding: Boolean) {
        stop(c)
        val am = c.getSystemService(AudioManager::class.java) ?: return
        val mp = try {
            MediaPlayer.create(c, if (boarding) R.raw.chime_boarding else R.raw.chime_departing, attrs, am.generateAudioSessionId())
        } catch (_: Exception) {
            null
        } ?: return
        // Music playing elsewhere just dips for the chime, then carries on.
        if (Build.VERSION.SDK_INT >= 26) {
            focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK).setAudioAttributes(attrs).build().also { am.requestAudioFocus(it) }
        }
        mp.setOnCompletionListener { stop(c) }
        player = mp
        mp.start()
    }

    private fun stop(c: Context) {
        player?.let {
            try {
                it.stop()
            } catch (_: Exception) {
            }
            it.release()
        }
        player = null
        if (Build.VERSION.SDK_INT >= 26) focus?.let { c.getSystemService(AudioManager::class.java)?.abandonAudioFocusRequest(it) }
        focus = null
    }
}
