package com.aayush262.dartotsu_extension_bridge.aniyomi.models

import eu.kanade.tachiyomi.extension.anime.model.AnimeExtension
import eu.kanade.tachiyomi.extension.anime.model.AvailableAnimeSources
import eu.kanade.tachiyomi.extension.manga.model.AvailableMangaSources
import eu.kanade.tachiyomi.extension.manga.model.MangaExtension
import eu.kanade.tachiyomi.extension.util.ExtensionLoader
import java.io.ByteArrayInputStream
import java.nio.charset.StandardCharsets
import java.util.zip.GZIPInputStream

/**
 * Lightweight wire-format parser for Tachiyomi / Mihon / Aniyomi `index.pb`
 * extension index files (usually gzip-compressed Protobuf).
 */
object ExtensionProtobufParser {

    private data class RawSource(
        val id: Long,
        val name: String,
        val lang: String,
        val baseUrl: String,
    )

    private data class RawExtension(
        val name: String,
        val pkg: String,
        val apkUrl: String,
        val iconUrl: String,
        val libVersionStr: String,
        val versionCode: Long,
        val versionName: String,
        val nsfw: Boolean,
        val mangaSources: List<RawSource>,
        val animeSources: List<RawSource>,
    )

    private class PbReader(private val buf: ByteArray) {
        private var pos = 0

        val hasNext: Boolean get() = pos < buf.size

        fun readVarint(): Long {
            var result = 0L
            var shift = 0
            while (pos < buf.size) {
                val b = buf[pos++].toInt() and 0xFF
                result = result or ((b and 0x7F).toLong() shl shift)
                if ((b and 0x80) == 0) return result
                shift += 7
                if (shift > 63) break
            }
            return result
        }

        fun readBytes(): ByteArray {
            val len = readVarint().toInt().coerceAtLeast(0)
            val end = (pos + len).coerceAtMost(buf.size)
            val out = buf.copyOfRange(pos, end)
            pos = end
            return out
        }

        fun readString(): String = String(readBytes(), StandardCharsets.UTF_8)

        fun skip(wireType: Int) {
            when (wireType) {
                0 -> readVarint()
                1 -> pos = (pos + 8).coerceAtMost(buf.size)
                2 -> {
                    val len = readVarint().toInt().coerceAtLeast(0)
                    pos = (pos + len).coerceAtMost(buf.size)
                }
                5 -> pos = (pos + 4).coerceAtMost(buf.size)
                else -> pos = buf.size
            }
        }
    }

    private fun gunzipIfNeeded(rawBytes: ByteArray): ByteArray {
        if (rawBytes.size >= 2 &&
            rawBytes[0] == 0x1F.toByte() &&
            rawBytes[1] == 0x8B.toByte()
        ) {
            return GZIPInputStream(ByteArrayInputStream(rawBytes)).use { it.readBytes() }
        }
        return rawBytes
    }

    private fun parseSource(bytes: ByteArray): RawSource {
        val r = PbReader(bytes)
        var id = 0L
        var name = ""
        var lang = ""
        var baseUrl = ""
        while (r.hasNext) {
            val tag = r.readVarint().toInt()
            if (tag <= 0) break
            val field = tag ushr 3
            val wire = tag and 7
            when {
                field == 1 && wire == 0 -> id = r.readVarint()
                field == 2 && wire == 2 -> name = r.readString()
                field == 3 && wire == 2 -> lang = r.readString()
                field == 4 && wire == 2 -> baseUrl = r.readString()
                else -> r.skip(wire)
            }
        }
        return RawSource(id = id, name = name, lang = lang, baseUrl = baseUrl)
    }

    private fun parseApkMeta(bytes: ByteArray): Pair<String, String> {
        val r = PbReader(bytes)
        var apkUrl = ""
        var iconUrl = ""
        while (r.hasNext) {
            val tag = r.readVarint().toInt()
            if (tag <= 0) break
            val field = tag ushr 3
            val wire = tag and 7
            when {
                field == 1 && wire == 2 -> apkUrl = r.readString()
                field == 2 && wire == 2 -> iconUrl = r.readString()
                else -> r.skip(wire)
            }
        }
        return Pair(apkUrl, iconUrl)
    }

    private fun parseExtension(bytes: ByteArray): RawExtension? {
        val r = PbReader(bytes)
        var name = ""
        var pkg = ""
        var apkUrl = ""
        var iconUrl = ""
        var libVersionStr = ""
        var versionCode = 0L
        var versionName = ""
        var nsfw = false
        val mangaSources = mutableListOf<RawSource>()
        val animeSources = mutableListOf<RawSource>()

        while (r.hasNext) {
            val tag = r.readVarint().toInt()
            if (tag <= 0) break
            val field = tag ushr 3
            val wire = tag and 7
            when {
                field == 1 && wire == 2 -> name = r.readString()
                field == 2 && wire == 2 -> pkg = r.readString()
                field == 3 && wire == 2 -> {
                    val (a, i) = parseApkMeta(r.readBytes())
                    apkUrl = a
                    iconUrl = i
                }
                field == 4 && wire == 2 -> libVersionStr = r.readString()
                field == 5 && wire == 0 -> versionCode = r.readVarint()
                field == 6 && wire == 2 -> versionName = r.readString()
                field == 7 && wire == 0 -> nsfw = r.readVarint() != 0L
                field == 8 && wire == 2 -> mangaSources.add(parseSource(r.readBytes()))
                field == 9 && wire == 2 -> animeSources.add(parseSource(r.readBytes()))
                else -> r.skip(wire)
            }
        }
        if (pkg.isBlank()) return null
        return RawExtension(
            name = name,
            pkg = pkg,
            apkUrl = apkUrl,
            iconUrl = iconUrl,
            libVersionStr = libVersionStr,
            versionCode = versionCode,
            versionName = versionName,
            nsfw = nsfw,
            mangaSources = mangaSources,
            animeSources = animeSources,
        )
    }

    private fun parseRawExtensions(rawBytes: ByteArray): List<RawExtension> {
        val bytes = gunzipIfNeeded(rawBytes)
        val root = PbReader(bytes)
        val extensions = mutableListOf<RawExtension>()
        while (root.hasNext) {
            val tag = root.readVarint().toInt()
            if (tag <= 0) break
            val field = tag ushr 3
            val wire = tag and 7
            if (field == 101 && wire == 2) {
                val wrapper = PbReader(root.readBytes())
                while (wrapper.hasNext) {
                    val wTag = wrapper.readVarint().toInt()
                    if (wTag <= 0) break
                    val wField = wTag ushr 3
                    val wWire = wTag and 7
                    if (wField == 1 && wWire == 2) {
                        parseExtension(wrapper.readBytes())?.let { extensions.add(it) }
                    } else {
                        wrapper.skip(wWire)
                    }
                }
            } else {
                root.skip(wire)
            }
        }
        return extensions
    }

    private fun resolveLang(sources: List<RawSource>, pkg: String): String {
        val distinct = sources.map { it.lang.trim() }.filter { it.isNotEmpty() }.distinct()
        return when {
            distinct.size == 1 -> distinct.first()
            distinct.size > 1 -> "all"
            else -> {
                val after = pkg.substringAfter("extension.", "")
                after.substringBefore('.', "all").ifBlank { "all" }
            }
        }
    }

    private fun cleanRepoBase(repository: String): String =
        repository
            .removeSuffix("/index.min.json")
            .removeSuffix("/index.pb")
            .trimEnd('/')

    fun parseAnimeExtensions(rawBytes: ByteArray, repository: String): List<AnimeExtension.Available> {
        val base = cleanRepoBase(repository)
        return parseRawExtensions(rawBytes).mapNotNull { ext ->
            val lib = ext.libVersionStr.toDoubleOrNull()
                ?: ExtensionLoader.parseLibVersion(ext.versionName, isManga = false)
                ?: return@mapNotNull null
            if (lib < ExtensionLoader.ANIME_LIB_VERSION_MIN || lib > ExtensionLoader.ANIME_LIB_VERSION_MAX) {
                return@mapNotNull null
            }
            val sources = ext.animeSources.ifEmpty { ext.mangaSources }
            val apkName = ext.apkUrl.substringAfterLast('/').ifBlank { "${ext.pkg}.apk" }
            val iconUrl = ext.iconUrl.ifBlank { "$base/icon/${ext.pkg}.png" }
            AnimeExtension.Available(
                name = ext.name.substringAfter("Aniyomi: "),
                pkgName = ext.pkg,
                versionName = ext.versionName,
                versionCode = ext.versionCode,
                libVersion = lib,
                lang = resolveLang(sources, ext.pkg),
                isNsfw = ext.nsfw,
                hasReadme = false,
                hasChangelog = false,
                sources = sources.map {
                    AvailableAnimeSources(id = it.id, lang = it.lang, name = it.name, baseUrl = it.baseUrl)
                },
                apkName = apkName,
                iconUrl = iconUrl,
                repository = repository,
                apkUrl = ext.apkUrl.ifBlank { "$base/apk/$apkName" },
            )
        }
    }

    fun parseMangaExtensions(rawBytes: ByteArray, repository: String): List<MangaExtension.Available> {
        val base = cleanRepoBase(repository)
        return parseRawExtensions(rawBytes).mapNotNull { ext ->
            val lib = ext.libVersionStr.toDoubleOrNull()
                ?: ExtensionLoader.parseLibVersion(ext.versionName, isManga = true)
                ?: return@mapNotNull null
            if (lib < ExtensionLoader.MANGA_LIB_VERSION_MIN || lib > ExtensionLoader.MANGA_LIB_VERSION_MAX) {
                return@mapNotNull null
            }
            val sources = ext.mangaSources.ifEmpty { ext.animeSources }
            val apkName = ext.apkUrl.substringAfterLast('/').ifBlank { "${ext.pkg}.apk" }
            val iconUrl = ext.iconUrl.ifBlank { "$base/icon/${ext.pkg}.png" }
            MangaExtension.Available(
                name = ext.name.substringAfter("Tachiyomi: "),
                pkgName = ext.pkg,
                versionName = ext.versionName,
                versionCode = ext.versionCode,
                libVersion = lib,
                lang = resolveLang(sources, ext.pkg),
                isNsfw = ext.nsfw,
                hasReadme = false,
                hasChangelog = false,
                sources = sources.map {
                    AvailableMangaSources(id = it.id, lang = it.lang, name = it.name, baseUrl = it.baseUrl)
                },
                apkName = apkName,
                iconUrl = iconUrl,
                repository = repository,
                apkUrl = ext.apkUrl.ifBlank { "$base/apk/$apkName" },
            )
        }
    }
}
