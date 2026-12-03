package com.arunvijey.subwayboard

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build

/**
 * Why the app's process ended lately, as Android recorded it (API 30+):
 * only crashes and "not responding" freezes, for the crash log in
 * Settings → About. Read on the phone, never sent anywhere.
 */
object AppExits {
    /** "crash", "freeze" or null (a normal exit: closed, killed for memory, updated). */
    fun kindOf(reason: Int): String? = when (reason) {
        ApplicationExitInfo.REASON_CRASH, ApplicationExitInfo.REASON_CRASH_NATIVE -> "crash"
        ApplicationExitInfo.REASON_ANR -> "freeze"
        else -> null
    }

    fun read(c: Context): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < 30) return emptyList()
        val am = c.getSystemService(ActivityManager::class.java) ?: return emptyList()
        val exits = try {
            am.getHistoricalProcessExitReasons(null, 0, 32)
        } catch (_: Exception) {
            return emptyList()
        }
        return exits.mapNotNull { e ->
            kindOf(e.reason)?.let { mapOf("at" to e.timestamp, "kind" to it, "what" to (e.description ?: "").take(200)) }
        }
    }
}
