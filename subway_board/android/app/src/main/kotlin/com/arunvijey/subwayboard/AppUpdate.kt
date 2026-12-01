package com.arunvijey.subwayboard

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.widget.Toast
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest

/**
 * Installs a downloaded release over this app (Settings → Check for updates).
 * The file is checked against the release's SHA-256 first, then handed to
 * Android's installer, which always asks the user to confirm. Android also
 * refuses it unless it's signed with the same key as the installed app.
 */
object AppUpdate {
    /** Whether the user allows this app to install apps (Android 8+ asks per app). */
    fun canInstall(c: Context): Boolean =
        Build.VERSION.SDK_INT < 26 || c.packageManager.canRequestPackageInstalls()

    /** Opens "Install unknown apps" for this app, so the user can allow it. */
    fun openInstallSetting(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        c.startActivity(
            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + c.packageName))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }

    /** Checks and installs [path] off the main thread; [done] gets "started", "checksum" or "failed". */
    fun install(c: Context, path: String, sha256: String?, done: (String) -> Unit) {
        Thread {
            val outcome = try {
                installNow(c, File(path), sha256)
            } catch (e: Exception) {
                Log.w("AppUpdate", "install failed", e)
                "failed"
            }
            Handler(Looper.getMainLooper()).post { done(outcome) }
        }.start()
    }

    /** Copies [input] to [out] and returns the SHA-256 of the bytes copied, as lower-case hex. */
    fun copyHashing(input: InputStream, out: OutputStream): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buf = ByteArray(1 shl 16)
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            digest.update(buf, 0, n)
            out.write(buf, 0, n)
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    /** Whether the file's hash [got] is the release's [want] (any case). No [want]: not checked. */
    fun checksumOk(got: String, want: String?) = want == null || got.equals(want, ignoreCase = true)

    private fun installNow(c: Context, apk: File, sha256: String?): String {
        val installer = c.packageManager.packageInstaller
        val id = installer.createSession(PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL))
        val session = installer.openSession(id)
        try {
            // Hashed while it's copied in, so the bytes checked are the bytes installed.
            val got = apk.inputStream().use { input ->
                session.openWrite("base.apk", 0, apk.length()).use { out ->
                    copyHashing(input, out).also { session.fsync(out) }
                }
            }
            if (!checksumOk(got, sha256)) {
                session.abandon()
                apk.delete()
                return "checksum"
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            val status = PendingIntent.getBroadcast(c, id, Intent(c, UpdateReceiver::class.java), flags)
            session.commit(status.intentSender)
            return "started"
        } catch (e: Exception) {
            session.abandon()
            throw e
        } finally {
            session.close()
        }
    }
}

/** The installer's answer: show its confirm screen, or say why it failed. */
class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                confirm?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)?.let(context::startActivity)
            }
            PackageInstaller.STATUS_SUCCESS -> Unit
            PackageInstaller.STATUS_FAILURE_ABORTED -> Unit // the user said no
            else -> {
                val why = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: "unknown error"
                Toast.makeText(context, "Update not installed: $why", Toast.LENGTH_LONG).show()
            }
        }
    }
}
