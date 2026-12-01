// The update's SHA-256 check: the bytes copied into the installer are the
// bytes hashed, and a release's hash must match before it's installed.
package com.arunvijey.subwayboard

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream

class AppUpdateTest {
    private fun hashOf(bytes: ByteArray): Pair<String, ByteArray> {
        val out = ByteArrayOutputStream()
        val hex = AppUpdate.copyHashing(ByteArrayInputStream(bytes), out)
        return hex to out.toByteArray()
    }

    @Test
    fun hashesKnownValues() {
        // FIPS 180-2 test vectors.
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", hashOf("abc".toByteArray()).first)
        assertEquals("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", hashOf(ByteArray(0)).first)
    }

    @Test
    fun copiesEveryByteItHashes() {
        // Bigger than the 64 KB buffer, so it takes several reads.
        val data = ByteArray(200_000) { (it * 31 % 251).toByte() }
        val (hex, copied) = hashOf(data)
        assertArrayEquals(data, copied)
        val expected = java.security.MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
        assertEquals(expected, hex)
    }

    @Test
    fun checksumMustMatchInAnyCase() {
        val got = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        assertTrue(AppUpdate.checksumOk(got, got))
        assertTrue(AppUpdate.checksumOk(got, got.uppercase()))
        assertFalse(AppUpdate.checksumOk(got, got.replaceFirst('b', 'c')))
        assertFalse(AppUpdate.checksumOk(got, ""))
    }

    @Test
    fun aReleaseWithoutAHashIsNotCheckedHere() {
        // As today: no published hash, no check (refusing those is a separate change).
        assertTrue(AppUpdate.checksumOk("anything", null))
    }
}
