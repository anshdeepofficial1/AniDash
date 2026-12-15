package com.aayush262.dartotsu_extension_bridge

import com.aayush262.dartotsu_extension_bridge.aniyomi.models.ExtensionProtobufParser
import eu.kanade.tachiyomi.extension.util.ExtensionLoader
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets
import java.util.zip.GZIPOutputStream

class ExtensionProtobufParserTest {

    private fun writeVarint(out: ByteArrayOutputStream, value: Long) {
        var v = value
        while (true) {
            if ((v and 0x7FL.inv()) == 0L) {
                out.write(v.toInt())
                return
            }
            out.write(((v.toInt() and 0x7F) or 0x80))
            v = v ushr 7
        }
    }

    private fun writeBytesField(out: ByteArrayOutputStream, fieldNum: Int, bytes: ByteArray) {
        writeVarint(out, ((fieldNum shl 3) or 2).toLong())
        writeVarint(out, bytes.size.toLong())
        out.write(bytes)
    }

    private fun writeStringField(out: ByteArrayOutputStream, fieldNum: Int, value: String) {
        writeBytesField(out, fieldNum, value.toByteArray(StandardCharsets.UTF_8))
    }

    private fun writeVarintField(out: ByteArrayOutputStream, fieldNum: Int, value: Long) {
        writeVarint(out, ((fieldNum shl 3) or 0).toLong())
        writeVarint(out, value)
    }

    @Test
    fun parsesGzippedMangaIndexProtobufLib16() {
        val src = ByteArrayOutputStream().apply {
            writeVarintField(this, 1, 987654L)
            writeStringField(this, 2, "MangaDex")
            writeStringField(this, 3, "en")
            writeStringField(this, 4, "https://mangadex.org")
        }.toByteArray()

        val apkMeta = ByteArrayOutputStream().apply {
            writeStringField(this, 1, "https://github.com/keiyoushi/extensions/releases/download/tag/tachiyomi-all.mangadex-v1.6.7.apk")
            writeStringField(this, 2, "https://cdn.jsdelivr.net/gh/keiyoushi/extensions@repo/icon/eu.kanade.tachiyomi.extension.all.mangadex.png")
        }.toByteArray()

        val ext = ByteArrayOutputStream().apply {
            writeStringField(this, 1, "Tachiyomi: MangaDex")
            writeStringField(this, 2, "eu.kanade.tachiyomi.extension.all.mangadex")
            writeBytesField(this, 3, apkMeta)
            writeStringField(this, 4, "1.6")
            writeVarintField(this, 5, 42L)
            writeStringField(this, 6, "1.6.7")
            writeVarintField(this, 7, 0L)
            writeBytesField(this, 8, src)
        }.toByteArray()

        val wrapper = ByteArrayOutputStream().apply {
            writeBytesField(this, 1, ext)
        }.toByteArray()

        val root = ByteArrayOutputStream().apply {
            writeStringField(this, 1, "Keiyoushi")
            writeBytesField(this, 101, wrapper)
        }.toByteArray()

        val gzOut = ByteArrayOutputStream()
        GZIPOutputStream(gzOut).use { it.write(root) }

        val parsed = ExtensionProtobufParser.parseMangaExtensions(
            gzOut.toByteArray(),
            "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json",
        )
        assertEquals(1, parsed.size)
        val item = parsed.first()
        assertEquals("MangaDex", item.name)
        assertEquals("eu.kanade.tachiyomi.extension.all.mangadex", item.pkgName)
        assertEquals(1.6, item.libVersion, 0.001)
        assertEquals(42L, item.versionCode)
        assertEquals("1.6.7", item.versionName)
        assertEquals("en", item.lang)
        assertEquals(
            "https://github.com/keiyoushi/extensions/releases/download/tag/tachiyomi-all.mangadex-v1.6.7.apk",
            item.apkUrl,
        )
        assertEquals(1, item.sources.size)
        assertEquals("https://mangadex.org", item.sources.first().baseUrl)
    }

    @Test
    fun parsesAnimeLibVersionAndProtobufLib16() {
        val src = ByteArrayOutputStream().apply {
            writeVarintField(this, 1, 12345L)
            writeStringField(this, 2, "Kartoons")
            writeStringField(this, 3, "hi")
            writeStringField(this, 4, "https://kartoons.to")
        }.toByteArray()

        val apkMeta = ByteArrayOutputStream().apply {
            writeStringField(this, 1, "https://cdn.jsdelivr.net/gh/yuzono/anime-repo@repo/apk/aniyomi-all.kartoons-v16.4.apk")
        }.toByteArray()

        val ext = ByteArrayOutputStream().apply {
            writeStringField(this, 1, "Aniyomi: Kartoons")
            writeStringField(this, 2, "eu.kanade.tachiyomi.animeextension.all.kartoons")
            writeBytesField(this, 3, apkMeta)
            writeStringField(this, 4, "16")
            writeVarintField(this, 5, 4L)
            writeStringField(this, 6, "16.4")
            writeVarintField(this, 7, 0L)
            writeBytesField(this, 9, src)
        }.toByteArray()

        val wrapper = ByteArrayOutputStream().apply {
            writeBytesField(this, 1, ext)
        }.toByteArray()

        val root = ByteArrayOutputStream().apply {
            writeBytesField(this, 101, wrapper)
        }.toByteArray()

        val parsed = ExtensionProtobufParser.parseAnimeExtensions(
            root,
            "https://raw.githubusercontent.com/yuzono/anime-repo/repo/index.pb",
        )
        assertEquals(1, parsed.size)
        val item = parsed.first()
        assertEquals("Kartoons", item.name)
        assertEquals(16.0, item.libVersion, 0.001)
        assertTrue(item.apkUrl?.contains("aniyomi-all.kartoons-v16.4.apk") == true)

        assertEquals(1.6, ExtensionLoader.parseLibVersion("1.6.7.2", isManga = true))
        assertEquals(16.0, ExtensionLoader.parseLibVersion("16.4", isManga = false))
        assertNotNull(ExtensionLoader.parseLibVersion("14.37", isManga = false))
    }
}
