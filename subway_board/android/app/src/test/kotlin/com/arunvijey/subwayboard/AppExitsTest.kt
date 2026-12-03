package com.arunvijey.subwayboard

import android.app.ApplicationExitInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AppExitsTest {
    @Test
    fun crashesAndFreezesAreKept() {
        assertEquals("crash", AppExits.kindOf(ApplicationExitInfo.REASON_CRASH))
        assertEquals("crash", AppExits.kindOf(ApplicationExitInfo.REASON_CRASH_NATIVE))
        assertEquals("freeze", AppExits.kindOf(ApplicationExitInfo.REASON_ANR))
    }

    @Test
    fun normalExitsAreNot() {
        for (r in listOf(
            ApplicationExitInfo.REASON_EXIT_SELF,
            ApplicationExitInfo.REASON_LOW_MEMORY,
            ApplicationExitInfo.REASON_USER_REQUESTED,
            ApplicationExitInfo.REASON_PACKAGE_UPDATED,
            ApplicationExitInfo.REASON_SIGNALED,
        )) assertNull(AppExits.kindOf(r))
    }
}
