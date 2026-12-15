package com.aayush262.dartotsu_extension_bridge.aniyomi

import eu.kanade.tachiyomi.PreferenceScreen
import eu.kanade.tachiyomi.animesource.AnimeCatalogueSource
import eu.kanade.tachiyomi.animesource.ConfigurableAnimeSource
import eu.kanade.tachiyomi.animesource.model.AnimesPage
import eu.kanade.tachiyomi.animesource.model.FetchType
import eu.kanade.tachiyomi.animesource.model.SAnime
import eu.kanade.tachiyomi.animesource.model.SEpisode
import eu.kanade.tachiyomi.animesource.model.Video
import eu.kanade.tachiyomi.animesource.online.AnimeHttpSource
import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.awaitSuccess
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.OkHttpClient
import uy.kohesive.injekt.Injekt
import eu.kanade.tachiyomi.animesource.model.AnimeFilterList
import uy.kohesive.injekt.api.get
import java.net.URLEncoder

class AnimeSourceMethods(sourceID: String, langIndex: Int = 0) : AniyomiSourceMethods {

    private val source: AnimeCatalogueSource
    init {
        val manager = Injekt.get<AniyomiExtensionManager>()
        var extension = manager.getOrFetchInstalledAnimeExtensions().find { ext ->
            ext.pkgName == sourceID ||
            ext.pkgName.equals(sourceID, ignoreCase = true) ||
            ext.name.equals(sourceID, ignoreCase = true) ||
            ext.sources.any { s -> s.id.toString() == sourceID || s.name.equals(sourceID, ignoreCase = true) }
        }
        if (extension == null) {
            extension = manager.fetchInstalledAnimeExtensions()?.find { ext ->
                ext.pkgName == sourceID ||
                ext.pkgName.equals(sourceID, ignoreCase = true) ||
                ext.name.equals(sourceID, ignoreCase = true) ||
                ext.sources.any { s -> s.id.toString() == sourceID || s.name.equals(sourceID, ignoreCase = true) }
            }
        }
        val foundExt = extension ?: throw IllegalArgumentException("Anime source with ID '$sourceID' not found.")

        val matchedSource = foundExt.sources.find { it.id.toString() == sourceID || it.name.equals(sourceID, ignoreCase = true) }
        val src = matchedSource ?: foundExt.sources.getOrNull(langIndex) ?: foundExt.sources.firstOrNull()

        source = src as? AnimeHttpSource ?: src as? AnimeCatalogueSource
                ?: throw IllegalArgumentException("Source with ID '$sourceID' is not an AnimeHttpSource or AnimeCatalogueSource")
    }

    override var baseUrl = (source as? AnimeHttpSource)?.baseUrl

    override suspend fun getPopular(page: Int): AnimesPage = source.getPopularAnime(page)

    override suspend fun getLatestUpdates(page: Int): AnimesPage = source.getLatestUpdates(page)


    override suspend fun getSearchResults(query: String, page: Int): AnimesPage {
        val result = source.getSearchAnime(
            page = page,
            query = query,
            filters = try { source.getFilterList() } catch (e: Throwable) { AnimeFilterList() }
        )
        if (result.animes.isNotEmpty() || page > 1) return result

        // Toonstream (msrofficial) still queries `/?s=<query>`, which now renders
        // the landing page on toonstream.us. Fall back to the live JSON search API.
        val sourceIdKey = "${source.javaClass.name} ${baseUrl.orEmpty()}".lowercase()
        if (sourceIdKey.contains("toonstream") && query.isNotBlank()) {
            val apiFallback = searchToonstreamJson(query)
            if (apiFallback.animes.isNotEmpty()) return apiFallback
        }
        return result
    }

    private suspend fun searchToonstreamJson(query: String): AnimesPage {
        return try {
            val client = Injekt.get<OkHttpClient>()
            val json = Injekt.get<Json>()
            val encoded = URLEncoder.encode(query.trim(), "UTF-8")
            val hostBase = (baseUrl?.takeIf { it.isNotBlank() } ?: "https://toonstream.us").trimEnd('/')
            val searchBase = if (hostBase.contains("toonstream.vip")) "https://toonstream.us" else hostBase
            val body = client.newCall(GET("$searchBase/search/all?q=$encoded")).awaitSuccess()
                .use { it.body.string() }
            val root = json.parseToJsonElement(body).jsonObject
            val data = root["data"]?.jsonArray.orEmpty()
            val animes = data.mapNotNull { el ->
                val obj = el.jsonObject
                val title = obj["title"]?.jsonPrimitive?.content?.trim().orEmpty()
                val url = obj["url"]?.jsonPrimitive?.content?.trim().orEmpty()
                if (title.isEmpty() || url.isEmpty()) return@mapNotNull null
                SAnime.create().apply {
                    this.title = title
                    this.url = url
                }
            }
            AnimesPage(animes, false)
        } catch (_: Throwable) {
            AnimesPage(emptyList(), false)
        }
    }

    override suspend fun getDetails(media: SAnime): SAnime = source.getAnimeDetails(media)

    override suspend fun getEpisodeList(media: SAnime): List<SEpisode> {
        if (media.fetch_type == FetchType.Seasons) {
            val seasonEps = collectSeasonEpisodes(media)
            if (seasonEps.isNotEmpty()) return seasonEps
        }
        val direct = try {
            source.getEpisodeList(media)
        } catch (e: Throwable) {
            val seasonEps = collectSeasonEpisodes(media)
            if (seasonEps.isNotEmpty()) return seasonEps
            throw e
        }
        if (direct.isNotEmpty()) return direct
        val seasonEps = collectSeasonEpisodes(media)
        return if (seasonEps.isNotEmpty()) seasonEps else direct
    }

    private suspend fun collectSeasonEpisodes(media: SAnime): List<SEpisode> {
        val seasons = try {
            source.getSeasonList(media)
        } catch (_: Throwable) {
            emptyList()
        }
        if (seasons.isEmpty()) return emptyList()
        val collected = mutableListOf<SEpisode>()
        for (season in seasons) {
            val eps = try {
                if (season.fetch_type == FetchType.Seasons) {
                    collectSeasonEpisodes(season)
                } else {
                    source.getEpisodeList(season)
                }
            } catch (_: Throwable) {
                emptyList()
            }
            collected.addAll(eps)
        }
        return collected
    }

    override suspend fun getVideoList(episode: SEpisode): List<Video> {
        val httpSource = source as? AnimeHttpSource
        if (httpSource != null && httpSource.javaClass.declaredMethods.any { it.name == "getHosterList" }) {
            try {
                val hosters = httpSource.getHosterList(episode)
                if (hosters.isNotEmpty()) {
                    val allVideos = hosters.flatMap { hoster ->
                        val videos = httpSource.getVideoList(hoster)
                        videos.map { it.copy(videoTitle = "${hoster.hosterName} - ${it.videoTitle}") }
                    }
                    if (allVideos.isNotEmpty()) {
                        return allVideos
                    }
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
        return source.getVideoList(episode)
    }

    override suspend fun getChapterList(media: SAnime): List<SEpisode> =
        throw UnsupportedOperationException("Chapters are not supported in anime sources.")

    override suspend fun getPageList(chapter: SChapter): List<Page> =
        throw UnsupportedOperationException("Pages are not supported in anime sources.")

    override fun setupPreferenceScreen(screen: PreferenceScreen) {
        if (source is ConfigurableAnimeSource) {
            source.setupPreferenceScreen(screen)
        } else {
            throw NoPreferenceScreenException("This source does not support preferences.")
        }
    }
}
class NoPreferenceScreenException(message: String) : Exception(message)

