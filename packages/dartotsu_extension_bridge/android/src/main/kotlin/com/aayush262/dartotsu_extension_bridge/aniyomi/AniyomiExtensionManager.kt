package com.aayush262.dartotsu_extension_bridge.aniyomi

import android.content.Context
import com.aayush262.dartotsu_extension_bridge.aniyomi.models.ExtensionJsonObject
import com.aayush262.dartotsu_extension_bridge.aniyomi.models.ExtensionProtobufParser
import com.aayush262.dartotsu_extension_bridge.aniyomi.models.toAnimeExtensions
import com.aayush262.dartotsu_extension_bridge.aniyomi.models.toMangaExtensions
import eu.kanade.tachiyomi.extension.anime.model.AnimeExtension
import eu.kanade.tachiyomi.extension.anime.model.AnimeLoadResult
import eu.kanade.tachiyomi.extension.manga.model.MangaExtension
import eu.kanade.tachiyomi.extension.manga.model.MangaLoadResult
import eu.kanade.tachiyomi.extension.util.ExtensionLoader
import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.awaitSuccess
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient
import uy.kohesive.injekt.Injekt
import uy.kohesive.injekt.api.get
import uy.kohesive.injekt.injectLazy

class AniyomiExtensionManager(var context: Context) {
    var installedAnimeExtensions: List<AnimeExtension.Installed> = emptyList()
    var availableAnimeExtensions: List<AnimeExtension.Available> = emptyList()
    var installedMangaExtensions: List<MangaExtension.Installed> = emptyList()
    var availableMangaExtensions: List<MangaExtension.Available> = emptyList()
    private val json: Json by injectLazy()

    fun getOrFetchInstalledAnimeExtensions(): List<AnimeExtension.Installed> {
        if (installedAnimeExtensions.isEmpty()) {
            fetchInstalledAnimeExtensions()
        }
        return installedAnimeExtensions
    }

    fun getOrFetchInstalledMangaExtensions(): List<MangaExtension.Installed> {
        if (installedMangaExtensions.isEmpty()) {
            fetchInstalledMangaExtensions()
        }
        return installedMangaExtensions
    }

    fun fetchInstalledAnimeExtensions(): List<AnimeExtension.Installed>? {
        val sources = ExtensionLoader.loadAnimeExtensions(context)
        installedAnimeExtensions =
            sources.filterIsInstance<AnimeLoadResult.Success>().map { it.extension }
        return installedAnimeExtensions
    }

    fun fetchInstalledMangaExtensions(): List<MangaExtension.Installed>? {
        val sources = ExtensionLoader.loadMangaExtensions(context)
        installedMangaExtensions =
            sources.filterIsInstance<MangaLoadResult.Success>().map { it.extension }
        return installedMangaExtensions
    }

    suspend fun findAvailableAnimeExtensions(repos: List<String>): List<AnimeExtension.Available> {
        if (repos.isEmpty()) return emptyList()
        return fetchRepos(
            repos = repos,
            parseJson = { objects, repo -> objects.toAnimeExtensions(repo) },
            parseProtobuf = { bytes, repo -> ExtensionProtobufParser.parseAnimeExtensions(bytes, repo) },
        )
            .filter { it.pkgName.isNotEmpty() }
            .also { availableAnimeExtensions = it }
    }

    suspend fun findAvailableMangaExtensions(repos: List<String>): List<MangaExtension.Available> {
        if (repos.isEmpty()) return emptyList()
        return fetchRepos(
            repos = repos,
            parseJson = { objects, repo -> objects.toMangaExtensions(repo) },
            parseProtobuf = { bytes, repo -> ExtensionProtobufParser.parseMangaExtensions(bytes, repo) },
        )
            .filter { it.pkgName.isNotEmpty() }
            .also { availableMangaExtensions = it }
    }

    private suspend fun <T> fetchRepos(
        repos: List<String>,
        parseJson: (List<ExtensionJsonObject>, String) -> List<T>,
        parseProtobuf: (ByteArray, String) -> List<T>,
    ): List<T> {
        val client = Injekt.get<OkHttpClient>()
        return repos.flatMap { repo ->
            fetchSingleRepo(client, repo, parseJson, parseProtobuf)
        }
    }

    private suspend fun <T> fetchSingleRepo(
        client: OkHttpClient,
        repo: String,
        parseJson: (List<ExtensionJsonObject>, String) -> List<T>,
        parseProtobuf: (ByteArray, String) -> List<T>,
    ): List<T> {
        val trimmed = repo.trim().trimEnd('/')
        if (trimmed.isEmpty()) return emptyList()

        val wantsPbDirectly = trimmed.endsWith(".pb")
        if (wantsPbDirectly) {
            val pbBytes = fetchBytesWithFallback(client, trimmed, "index.pb")
            if (pbBytes != null) {
                runCatching { return parseProtobuf(pbBytes, repo) }.onFailure { it.printStackTrace() }
            }
            return emptyList()
        }

        val indexUrl = if (trimmed.endsWith(".json")) trimmed else "$trimmed/index.min.json"
        val jsonBytes = fetchBytesWithFallback(client, indexUrl, "index.min.json")
        if (jsonBytes != null) {
            val parsedJson = runCatching {
                json.decodeFromString<List<ExtensionJsonObject>>(jsonBytes.decodeToString())
            }.onFailure { it.printStackTrace() }.getOrNull()

            if (parsedJson != null && !isStubIndexJson(parsedJson)) {
                return runCatching { parseJson(parsedJson, repo) }.getOrElse { emptyList() }
            }
        }

        // Repos like Keiyoushi and Yuzono stub `index.min.json` with an
        // "Outdated App" / "Update to Mihon" banner while publishing the real
        // catalog as gzipped Protobuf at `index.pb`.
        val base = trimmed.removeSuffix("/index.min.json").removeSuffix("/index.json").trimEnd('/')
        val pbUrl = "$base/index.pb"
        val pbBytes = fetchBytesWithFallback(client, pbUrl, "index.pb")
        if (pbBytes != null) {
            val parsedPb = runCatching { parseProtobuf(pbBytes, repo) }
                .onFailure { it.printStackTrace() }
                .getOrNull()
            if (!parsedPb.isNullOrEmpty()) return parsedPb
        }
        return emptyList()
    }

    private suspend fun fetchBytesWithFallback(
        client: OkHttpClient,
        url: String,
        fallbackFile: String,
    ): ByteArray? {
        try {
            return client.newCall(GET(url)).awaitSuccess().use { it.body.bytes() }
        } catch (e: Throwable) {
            e.printStackTrace()
            val fallbackBase = fallbackRepoUrl(url) ?: return null
            return try {
                client.newCall(GET("${fallbackBase.trimEnd('/')}/$fallbackFile")).awaitSuccess()
                    .use { it.body.bytes() }
            } catch (e2: Throwable) {
                e2.printStackTrace()
                null
            }
        }
    }

    private fun isStubIndexJson(objects: List<ExtensionJsonObject>): Boolean {
        if (objects.isEmpty()) return true
        if (objects.size > 5) return false
        return objects.all { ext ->
            val name = ext.name.lowercase()
            val pkg = ext.pkg.lowercase()
            val apk = ext.apk.lowercase()
            name.contains("outdated") ||
                name.contains("update to mihon") ||
                name.contains("update to animiru") ||
                pkg.contains("stub") ||
                apk == "stub.apk" ||
                ext.sources.isNullOrEmpty()
        }
    }

    fun registerNewExtension(extension: AnimeExtension.Installed) {
        installedAnimeExtensions += extension
    }

    fun unregisterExtension(extension: AnimeExtension.Installed) {
        installedAnimeExtensions =
            installedAnimeExtensions.filter { it.pkgName != extension.pkgName }
    }

    fun updateExtension(extension: AnimeExtension.Installed) {
        installedAnimeExtensions = installedAnimeExtensions.map {
            if (it.pkgName == extension.pkgName) extension else it
        }
    }

    private fun fallbackRepoUrl(repoUrl: String): String? {
        var fallbackRepoUrl = "https://gcore.jsdelivr.net/gh/"
        val strippedRepoUrl = repoUrl
            .removePrefix("https://")
            .removePrefix("http://")
            .removeSuffix("/")
            .removeSuffix("/index.min.json")
            .removeSuffix("/index.pb")
            .removeSuffix("/index.json")
        val repoUrlParts = strippedRepoUrl.split("/")
        if (repoUrlParts.size < 3) {
            return null
        }
        val repoOwner = repoUrlParts[1]
        val repoName = repoUrlParts[2]
        fallbackRepoUrl += "$repoOwner/$repoName"
        val repoBranch = if (repoUrlParts.size > 3) {
            repoUrlParts[3]
        } else {
            "main"
        }
        fallbackRepoUrl += "@$repoBranch"
        return fallbackRepoUrl
    }
}