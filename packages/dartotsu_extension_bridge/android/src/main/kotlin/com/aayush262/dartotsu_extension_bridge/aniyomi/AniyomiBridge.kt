package com.aayush262.dartotsu_extension_bridge.aniyomi

import android.annotation.SuppressLint
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import androidx.preference.CheckBoxPreference
import androidx.preference.EditTextPreference
import androidx.preference.ListPreference
import androidx.preference.MultiSelectListPreference
import androidx.preference.Preference
import androidx.preference.PreferenceCategory
import androidx.preference.PreferenceGroup
import androidx.preference.PreferenceManager
import androidx.preference.SwitchPreferenceCompat
import eu.kanade.tachiyomi.PreferenceScreen
import eu.kanade.tachiyomi.animesource.model.SAnime
import eu.kanade.tachiyomi.animesource.model.SEpisode
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.Headers
import uy.kohesive.injekt.Injekt
import uy.kohesive.injekt.api.get
import java.io.File
import java.io.UnsupportedEncodingException
import java.lang.ref.WeakReference
import java.net.URLDecoder

class AniyomiBridge(private val context: Context) : MethodChannel.MethodCallHandler {
    private var activityRef: WeakReference<Activity>? = null

    fun setActivity(activity: Activity?) {
        activityRef = activity?.let { WeakReference(it) }
    }

    override fun onMethodCall(
        call: MethodCall,
        result: MethodChannel.Result
    ) {
        Log.d("AniyomiBridge", "Method called: ${call.method} with args: ${call.arguments}")
        when (call.method) {
            "getInstalledAnimeExtensions" -> getInstalledAnimeExtensions(call, result)
            "getInstalledMangaExtensions" -> getInstalledMangaExtensions(call, result)
            "fetchAnimeExtensions" -> fetchAnimeExtensions(call, result)
            "fetchMangaExtensions" -> fetchMangaExtensions(call, result)
            "getLatestUpdates" -> getLatestUpdates(call, result)
            "getPopular" -> getPopular(call, result)
            "getDetail" -> getDetail(call, result)
            "getVideoList" -> getVideoList(call, result)
            "getPageList" -> getPageList(call, result)
            "search" -> search(call, result)
            "getPreference" -> getPreference(call, result)
            "saveSourcePreference" -> saveSourcePreference(call, result)
            "canInstallPackages" -> result.success(canRequestPackageInstalls())
            "openInstallPermission" -> openInstallPermission(result)
            "installApk" -> installApk(call, result)
            else -> result.notImplemented()
        }
    }

    private fun getInstalledAnimeExtensions(call: MethodCall, result: MethodChannel.Result) {
        val extensionManager = Injekt.get<AniyomiExtensionManager>()
        try {
            val installedExtensions = extensionManager.fetchInstalledAnimeExtensions()
                ?.map { ext ->
                    mapOf(
                        "id" to ext.pkgName,
                        "name" to ext.name,
                        "lang" to ext.lang,
                        "isNsfw" to ext.isNsfw,
                        "iconUrl" to ext.iconUrl,
                        "version" to ext.versionName,
                        "libVersion" to ext.libVersion,
                        "supportedLanguages" to ext.sources.map { it.lang },
                        "itemType" to 1,
                        "extensionType" to 1,
                        "hasUpdate" to ext.hasUpdate,
                        "isObsolete" to ext.isObsolete,
                        "isUnofficial" to ext.isUnofficial,
                    )
                }
            result.success(installedExtensions)
            Log.d(
                "AniyomiBridge",
                "Method called: ${call.method} returned ${installedExtensions?.size ?: 0} extensions"
            )
        } catch (e: Exception) {
            e.printStackTrace()
            result.error("ERROR", "Failed to get installed extensions: ${e.message}", null)
        }
    }

    private fun getInstalledMangaExtensions(call: MethodCall, result: MethodChannel.Result) {
        val extensionManager = Injekt.get<AniyomiExtensionManager>()
        try {
            val installedExtensions = extensionManager.fetchInstalledMangaExtensions()
                ?.map { ext ->
                    mapOf(
                        "id" to ext.pkgName,
                        "name" to ext.name,
                        "lang" to ext.lang,
                        "isNsfw" to ext.isNsfw,
                        "iconUrl" to ext.iconUrl,
                        "version" to ext.versionName,
                        "libVersion" to ext.libVersion,
                        "supportedLanguages" to ext.sources.map { it.lang },
                        "itemType" to 0,
                        "extensionType" to 1,
                        "hasUpdate" to ext.hasUpdate,
                        "isObsolete" to ext.isObsolete,
                        "isUnofficial" to ext.isUnofficial,
                    )
                }
            result.success(installedExtensions)
            Log.d(
                "AniyomiBridge",
                "Method called: ${call.method} returned ${installedExtensions?.size ?: 0} extensions"
            )
        } catch (e: Exception) {
            e.printStackTrace()
            result.error("ERROR", "Failed to get installed extensions: ${e.message}", null)
        }
    }


    private fun fetchAnimeExtensions(call: MethodCall, result: MethodChannel.Result) {
        val extensionManager = Injekt.get<AniyomiExtensionManager>()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val args = call.arguments as? List<*>
                val repos = args?.filterIsInstance<String>() ?: emptyList()
                val availableExtensions = extensionManager.findAvailableAnimeExtensions(repos)

                val mapped = availableExtensions.map { ext ->
                    mapOf(
                        "name" to ext.name,
                        "id" to ext.pkgName,
                        "version" to ext.versionName,
                        "libVersion" to ext.libVersion,
                        "supportedLanguages" to ext.sources.map { it.lang },
                        "lang" to ext.lang,
                        "isNsfw" to ext.isNsfw,
                        "apkName" to ext.apkName,
                        "apkUrl" to ext.apkUrl,
                        "iconUrl" to ext.iconUrl,
                        "itemType" to 1,
                    )
                }
                withContext(Dispatchers.Main) {
                    result.success(mapped)
                    Log.d("AniyomiBridge", "Method called: ${call.method} returned $mapped")
                }
            } catch (e: Exception) {
                e.printStackTrace()
                withContext(Dispatchers.Main) {
                    result.error(
                        "ERROR",
                        "Failed to fetch available extensions: ${e.message}",
                        null
                    )
                }
            }
        }
    }

    private fun fetchMangaExtensions(call: MethodCall, result: MethodChannel.Result) {
        val extensionManager = Injekt.get<AniyomiExtensionManager>()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val args = call.arguments as? List<*>
                val repos = args?.filterIsInstance<String>() ?: emptyList()
                val availableExtensions = extensionManager.findAvailableMangaExtensions(repos)

                val mapped = availableExtensions.map { ext ->
                    mapOf(
                        "name" to ext.name,
                        "id" to ext.pkgName,
                        "version" to ext.versionName,
                        "libVersion" to ext.libVersion,
                        "supportedLanguages" to ext.sources.map { it.lang },
                        "lang" to ext.lang,
                        "apkName" to ext.apkName,
                        "apkUrl" to ext.apkUrl,
                        "isNsfw" to ext.isNsfw,
                        "iconUrl" to ext.iconUrl,
                        "itemType" to 0,
                    )
                }
                Log.d("AniyomiBridge", "Fetched ${mapped.size} manga extensions")
                withContext(Dispatchers.Main) {
                    result.success(mapped)
                    Log.d("AniyomiBridge", "Method called: ${call.method} returned $mapped")
                }
            } catch (e: Exception) {
                e.printStackTrace()
                withContext(Dispatchers.Main) {
                    result.error(
                        "ERROR",
                        "Failed to fetch available extensions: ${e.message}",
                        null
                    )
                }
            }
        }
    }

    private fun getDetail(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: return result.error(
            "INVALID_ARGS",
            "Arguments were null or invalid",
            null
        )

        val sourceId = args["sourceId"] as? String
        val isAnime = args["isAnime"] as? Boolean
        val animeMap = args["media"] as? Map<*, *>

        if (sourceId == null || isAnime == null || animeMap == null) {
            return result.error("INVALID_ARGS", "Missing required parameters", null)
        }

        val anime = SAnime.create().apply {
            title = animeMap["title"] as? String ?: ""
            url = animeMap["url"] as? String ?: return result.error(
                "EMPTY_URL",
                "Url cant be empty",
                null
            )
            thumbnail_url = animeMap["thumbnail_url"] as? String
            description = animeMap["description"] as? String
            artist = animeMap["artist"] as? String
            author = animeMap["author"] as? String
            genre = animeMap["genre"] as? String
        }
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val media = if (isAnime) AnimeSourceMethods(sourceId) else MangaSourceMethods(sourceId)
                val res = media.getDetails(anime)
                try {
                    if (res.url.isBlank()) res.url = anime.url
                } catch (_: UninitializedPropertyAccessException) {
                    res.url = anime.url
                }
                val eps = if (isAnime) media.getEpisodeList(res) else media.getChapterList(res)
                val resultMap = mapOf(
                    "title" to anime.title,
                    "url" to anime.url,
                    "cover" to anime.thumbnail_url,
                    "artist" to res.artist,
                    "author" to res.author,
                    "description" to res.description,
                    "genre" to res.getGenres(),
                    "status" to res.status,
                    "episodes" to eps.map {
                        mapOf(
                            "name" to it.name,
                            "url" to it.url,
                            "date_upload" to it.date_upload.toString(),
                            "episode_number" to it.episode_number.toString(),
                            "scanlator" to it.scanlator
                        )
                    }
                )
                withContext(Dispatchers.Main) {
                    result.success(resultMap)
                    Log.d("AniyomiBridge", "Method called: ${call.method} returned $resultMap")
                }
            } catch (e: Exception) {
                e.printStackTrace()
                withContext(Dispatchers.Main) {
                    result.error(
                        "ERROR",
                        "Failed to get details: ${e.message} ${e.stackTrace}",
                        null
                    )
                }
            }
        }
    }

    private fun getLatestUpdates(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: return result.error(
            "INVALID_ARGS",
            "Arguments were null or invalid",
            null
        )

        val sourceId = args["sourceId"] as? String
        val isAnime = args["isAnime"] as? Boolean
        val page = args["page"] as? Int

        if (sourceId == null || isAnime == null || page == null) {
            return result.error("INVALID_ARGS", "Missing required parameters", null)
        }

        CoroutineScope(Dispatchers.IO).launch {
            try {
                val media = if (isAnime) AnimeSourceMethods(sourceId) else MangaSourceMethods(sourceId)
                val res = media.getLatestUpdates(page)
                val resultMap = mapOf(
                    "list" to res.animes.map {
                        mapOf(
                            "title" to it.title,
                            "url" to it.url,
                            "cover" to it.thumbnail_url,
                            "artist" to it.artist,
                            "author" to it.author,
                            "description" to it.description,
                            "genre" to it.getGenres(),
                            "status" to it.status,
                        )
                    },
                    "hasNextPage" to res.hasNextPage
                )
                withContext(Dispatchers.Main) {
                    result.success(resultMap)
                    Log.d("AniyomiBridge", "Method called: ${call.method} returned $resultMap")
                }
            } catch (e: Exception) {
                e.printStackTrace()
                withContext(Dispatchers.Main) {
                    result.error("ERROR", "Failed to get latest updates: ${e.message}", null)
                }
            }
        }
    }

    private fun getPopular(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: return result.error(
            "INVALID_ARGS",
            "Arguments were null or invalid",
            null
        )

        val sourceId = args["sourceId"] as? String
        val isAnime = args["isAnime"] as? Boolean
        val page = args["page"] as? Int

        if (sourceId == null || isAnime == null || page == null) {
            return result.error("INVALID_ARGS", "Missing required parameters", null)
        }

        CoroutineScope(Dispatchers.IO).launch {
            try {
                val media = if (isAnime) AnimeSourceMethods(sourceId) else MangaSourceMethods(sourceId)
                val res = media.getPopular(page)
                val resultMap = mapOf(
                    "list" to res.animes.map {
                        mapOf(
                            "title" to it.title,
                            "url" to it.url,
                            "cover" to it.thumbnail_url,
                            "artist" to it.artist,
                            "author" to it.author,
                            "description" to it.description,
                            "genre" to it.getGenres(),
                            "status" to it.status,
                        )
                    },
                    "hasNextPage" to res.hasNextPage
                )
                withContext(Dispatchers.Main) {
                    result.success(resultMap)
                    Log.d("AniyomiBridge", "Method called: ${call.method} returned $resultMap")
                }
            } catch (e: Exception) {
                e.printStackTrace()
                withContext(Dispatchers.Main) {
                    result.error("ERROR", "Failed to get popular: ${e.message}", null)
                }
            }
        }
    }

    private fun getVideoList(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: return result.error(
            "INVALID_ARGS",
            "Arguments were null or invalid",
            null
        )

        val sourceId = args["sourceId"] as? String
        val isAnime = args["isAnime"] as? Boolean
        val mediaUrl = args["episode"] as? Map<*, *>

        if (sourceId == null || isAnime == null || mediaUrl == null) {
            return result.error("INVALID_ARGS", "Missing required parameters", null)
        }

        val rawDateUpload = mediaUrl["date_upload"]
        val dateUploadParsed = when (rawDateUpload) {
            is Long -> rawDateUpload
            is Number -> rawDateUpload.toLong()
            is String -> rawDateUpload.toLongOrNull() ?: 0L
            else -> 0L
        }

        val rawEpNum = mediaUrl["episode_number"]
        val epNumParsed = when (rawEpNum) {
            is Float -> rawEpNum
            is Number -> rawEpNum.toFloat()
            is String -> rawEpNum.toFloatOrNull() ?: 0f
            else -> 0f
        }

        val episode = SEpisode.create().apply {
            name = mediaUrl["name"] as? String ?: ""
            url = mediaUrl["url"] as? String ?: return result.error(
                "EMPTY_URL",
                "Url cant be empty",
                null
            )
            date_upload = dateUploadParsed.takeIf { it > 0 } ?: 0L
            episode_number = epNumParsed
            scanlator = mediaUrl["scanlator"] as? String
        }
        fun Headers.toMap(): Map<String, String> =
            names().associateWith { name -> this[name] ?: "" }

        CoroutineScope(Dispatchers.IO).launch {
            try {
                val media = if (isAnime) AnimeSourceMethods(sourceId) else MangaSourceMethods(sourceId)
                val res = media.getVideoList(episode)
                val resultList = res.map { video ->
                    mapOf(
                        "title" to video.videoTitle,
                        "url" to video.videoUrl,
                        "quality" to video.resolution,
                        "headers" to video.headers?.toMap(),
                        "subtitles" to video.subtitleTracks.map { track ->
                            mapOf(
                                "file" to track.url,
                                "label" to track.lang
                            )
                        },
                        "audios" to video.audioTracks.map { track ->
                            mapOf(
                                "file" to track.url,
                                "label" to track.lang
                            )
                        },
                    )
                }
                withContext(Dispatchers.Main) {
                    result.success(resultList)
                    Log.d("AniyomiBridge", "Method called: ${call.method} returned $resultList")

                }
            } catch (e: Exception) {
                e.printStackTrace()
                withContext(Dispatchers.Main) {
                    result.error("ERROR", "Failed to get video list: ${e.message}", null)
                }
            }
        }
    }

    private fun search(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: return result.error(
            "INVALID_ARGS",
            "Arguments were null or invalid",
            null
        )
        val sourceId = args["sourceId"] as? String
        val isAnime = args["isAnime"] as? Boolean
        val query = args["query"] as? String
        val page = args["page"] as? Int
        if (sourceId == null || isAnime == null || query == null || page == null) {
            return result.error("INVALID_ARGS", "Missing required parameters", null)
        }

        CoroutineScope(Dispatchers.IO).launch {
            try {
                val media = if (isAnime) AnimeSourceMethods(sourceId) else MangaSourceMethods(sourceId)
                val res = media.getSearchResults(query, page)
                val resultMap = mapOf(
                    "list" to res.animes.map {
                        mapOf(
                            "title" to it.title,
                            "url" to it.url,
                            "cover" to it.thumbnail_url,
                            "artist" to it.artist,
                            "author" to it.author,
                            "description" to it.description,
                            "genre" to it.getGenres(),
                            "status" to it.status,
                        )
                    },
                    "hasNextPage" to res.hasNextPage
                )
                withContext(Dispatchers.Main) {
                    result.success(resultMap)
                    Log.d("AniyomiBridge", "Method called: ${call.method} returned $resultMap")
                }
            } catch (e: Exception) {
                e.printStackTrace()
                withContext(Dispatchers.Main) {
                    result.error("ERROR", "Failed to search: ${e.message}", null)
                }
            }
        }

    }

    private fun getPageList(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: return result.error(
            "INVALID_ARGS",
            "Arguments were null or invalid",
            null
        )

        val sourceId = args["sourceId"] as? String
        val isAnime = args["isAnime"] as? Boolean
        val mediaUrl = args["episode"] as? Map<*, *>

        if (sourceId == null || isAnime == null || mediaUrl == null) {
            return result.error("INVALID_ARGS", "Missing required parameters", null)
        }

        val rawDateUpload = mediaUrl["date_upload"]
        val dateUploadParsed = when (rawDateUpload) {
            is Long -> rawDateUpload
            is Number -> rawDateUpload.toLong()
            is String -> rawDateUpload.toLongOrNull() ?: 0L
            else -> 0L
        }

        val rawEpNum = mediaUrl["episode_number"]
        val epNumParsed = when (rawEpNum) {
            is Float -> rawEpNum
            is Number -> rawEpNum.toFloat()
            is String -> rawEpNum.toFloatOrNull() ?: 0f
            else -> 0f
        }

        val episode = SChapter.create().apply {
            name = mediaUrl["name"] as? String ?: ""
            url = mediaUrl["url"] as? String ?: return result.error(
                "EMPTY_URL",
                "Url cant be empty",
                null
            )
            date_upload = dateUploadParsed.takeIf { it > 0 } ?: 0L
            chapter_number = epNumParsed
            scanlator = mediaUrl["scanlator"] as? String
        }

        CoroutineScope(Dispatchers.IO).launch {
            try {
                val media = if (isAnime) AnimeSourceMethods(sourceId) else MangaSourceMethods(sourceId)
                val res = media.getPageList(episode)
                val resultList = res.map { chapter ->
                    val (url, headers) = pageToUrlAndHeaders(chapter)
                    mapOf(
                        "url" to url,
                        "headers" to headers.plus(
                            mapOf(
                                "Referer" to "${media.baseUrl}/",
                                "Origin" to media.baseUrl,
                            )
                        ),
                    )
                }
                withContext(Dispatchers.Main) {
                    result.success(resultList)
                    Log.d("AniyomiBridge", "Method called: ${call.method} returned $resultList")
                }
            } catch (e: Exception) {
                e.printStackTrace()
                withContext(Dispatchers.Main) {
                    result.error("ERROR", "Failed to get page list: ${e.message}", null)
                }
            }
        }
    }

    private fun pageToUrlAndHeaders(page: Page): Pair<String, Map<String, String>> {
        var headersMap = emptyMap<String, String>()
        var url = ""

        page.imageUrl?.let {
            url = it
            val splitUrl = it.split("&")
            headersMap = splitUrl.mapNotNull { part ->
                val idx = part.indexOf("=")
                if (idx != -1) {
                    try {
                        val key = URLDecoder.decode(part.substring(0, idx), "UTF-8")
                        val value = URLDecoder.decode(part.substring(idx + 1), "UTF-8")
                        Pair(key, value)
                    } catch (e: UnsupportedEncodingException) {
                        Log.e("AniyomiBridge", "Error decoding URL part: $part", e)
                        null
                    }
                } else {
                    null
                }
            }.toMap()
        }
        return Pair(url, headersMap)
    }

    data class PrefHandlers(
        val pref: Preference,
        val clickListener: Preference.OnPreferenceClickListener? = null,
        val changeListener: Preference.OnPreferenceChangeListener? = null
    )

    var sourcePreferences: MutableMap<String, MutableMap<String, PrefHandlers?>> = mutableMapOf()
    fun saveSourcePreference(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            return result.error("INVALID_ARGS", "Args null", null)
        }

        val sourceId = args["sourceId"] as? String ?: return

        val prefKey = args["key"] as? String ?: return

        val action = args["action"] as? String ?: "change"
        val newValue = args["value"]

        val handlers = sourcePreferences[sourceId]?.get(prefKey) ?: return
        val pref = handlers.pref

        when (action) {
            "click" -> {
                if (handlers.clickListener == null) {
                    Log.d("PrefsDebug", "Click listener is null")
                } else {
                    handlers.clickListener.onPreferenceClick(pref)
                }
            }

            "change" -> {
                val valueForListener = when (pref) {
                    is MultiSelectListPreference -> when (newValue) {
                        is List<*> -> newValue.filterIsInstance<String>().toSet()
                        is Set<*> -> newValue.filterIsInstance<String>()
                        else -> emptySet()
                    }

                    else -> newValue
                }
                handlers.changeListener?.onPreferenceChange(pref,valueForListener)
                when (pref) {
                    is SwitchPreferenceCompat -> pref.isChecked = newValue as Boolean
                    is ListPreference -> pref.value = newValue as String
                    is EditTextPreference -> pref.text = newValue as String
                    is MultiSelectListPreference -> {
                        val newSet = when (newValue) {
                            is List<*> -> newValue.filterIsInstance<String>().toSet()
                            is Set<*> -> newValue.filterIsInstance<String>()
                            else -> emptySet()
                        }
                        pref.values = newSet.toMutableSet()
                    }

                    is CheckBoxPreference -> pref.isChecked = newValue as Boolean
                }

            }

            else -> {
            }
        }

        result.success(true)
    }

    @SuppressLint("RestrictedApi")
    private fun getPreference(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: return result.error(
            "INVALID_ARGS",
            "Arguments were null or invalid",
            null
        )

        val sourceId = args["sourceId"] as? String
        val isAnime = args["isAnime"] as? Boolean

        if (sourceId == null || isAnime == null) {
            return result.error("INVALID_ARGS", "Missing required parameters", null)
        }

        try {
            val media = if (isAnime) AnimeSourceMethods(sourceId) else MangaSourceMethods(sourceId)
            val pm = PreferenceManager(context)
            val screen = pm.createPreferenceScreen(context)

            media.setupPreferenceScreen(screen)

            val map = screen.toDynamicMap(sourceId)

            result.success(map)
        } catch (e: NoPreferenceScreenException) {
            result.success(emptyList<Map<String, Any?>>())
        } catch (e: Exception) {
            e.printStackTrace()
            result.error("ERROR", "Failed to get preference: ${e.message}", null)
        }

    }


    fun PreferenceScreen.toDynamicMap(sourceID: String): List<Map<String, Any?>> {
        val list = mutableListOf<Map<String, Any?>>()
        val clickMap = sourcePreferences.getOrPut(sourceID) { mutableMapOf() }
        fun traverse(prefGroup: PreferenceGroup) {
            for (i in 0 until prefGroup.preferenceCount) {
                val pref = prefGroup.getPreference(i)

                clickMap[pref.key] = PrefHandlers(
                    pref = pref,
                    clickListener = pref.onPreferenceClickListener,
                    changeListener = pref.onPreferenceChangeListener
                )
                val prefMap = mutableMapOf<String, Any?>(
                    "key" to pref.key,
                    "title" to pref.title.toString(),
                    "summary" to pref.summary?.toString(),
                    "enabled" to pref.isEnabled,
                    "type" to when (pref) {
                        is ListPreference -> "list"
                        is MultiSelectListPreference -> "multi_select"
                        is SwitchPreferenceCompat -> "switch"
                        is EditTextPreference -> "text"
                        is CheckBoxPreference -> "checkbox"
                        else -> "other"
                    }
                )
                when (pref) {
                    is ListPreference -> {
                        prefMap["entries"] = pref.entries.map { it.toString() }
                        prefMap["entryValues"] = pref.entryValues.map { it.toString() }
                        prefMap["value"] = pref.value
                    }

                    is MultiSelectListPreference -> {
                        prefMap["entries"] = pref.entries.map { it.toString() }
                        prefMap["entryValues"] = pref.entryValues.map { it.toString() }
                        prefMap["value"] = pref.values.toList()
                    }

                    is SwitchPreferenceCompat -> {
                        prefMap["value"] = pref.isChecked
                    }

                    is EditTextPreference -> {
                        prefMap["value"] = pref.text
                    }

                    is CheckBoxPreference -> {
                        prefMap["value"] = pref.isChecked
                    }

                    else -> {
                        prefMap["value"] = pref.sharedPreferences?.all?.get(pref.key)
                    }
                }
                list.add(prefMap)

                if (pref is PreferenceCategory) {
                    traverse(pref)
                }
            }
        }

        traverse(this)
        return list
    }

    private fun canRequestPackageInstalls(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || context.packageManager.canRequestPackageInstalls()

    private fun openInstallPermission(result: MethodChannel.Result) {
        try {
            val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                data = Uri.parse("package:${context.packageName}")
            }
            val activity = activityRef?.get()
            if (activity != null) {
                activity.startActivity(intent)
            } else {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
            }
            result.success(true)
        } catch (e: Exception) {
            result.error("PERMISSION_INTENT_FAILED", e.message, null)
        }
    }

    private fun getInstalledVersionCode(pkg: String): Long? {
        return try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    pkg,
                    PackageManager.PackageInfoFlags.of(0L)
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(pkg, 0)
            }
            PackageInfoCompat.getLongVersionCode(info)
        } catch (_: Exception) {
            null
        }
    }

    private fun installApk(call: MethodCall, result: MethodChannel.Result) {
        val filePath = call.argument<String>("filePath")
        val requestedPkg = call.argument<String>("packageName")
            ?: call.argument<String>("appId")
        val file = filePath?.let(::File)
        if (file == null || !file.exists() || file.length() == 0L) {
            result.success(
                mapOf(
                    "isSuccess" to false,
                    "errorMessage" to "Downloaded APK file is missing or empty.",
                )
            )
            return
        }
        if (!canRequestPackageInstalls()) {
            result.success(
                mapOf(
                    "isSuccess" to false,
                    "needsPermission" to true,
                    "errorMessage" to "Install unknown apps permission is required.",
                )
            )
            return
        }

        val archiveInfo = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageArchiveInfo(
                    file.path,
                    PackageManager.PackageInfoFlags.of(0L)
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageArchiveInfo(file.path, 0)
            }
        } catch (_: Exception) {
            null
        }
        val targetPkg = archiveInfo?.packageName ?: requestedPkg.orEmpty()
        val targetVersionCode = archiveInfo?.let { PackageInfoCompat.getLongVersionCode(it) }
        val priorVersionCode = if (targetPkg.isNotEmpty()) getInstalledVersionCode(targetPkg) else null

        val uri = try {
            FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
        } catch (e: Exception) {
            result.success(
                mapOf(
                    "isSuccess" to false,
                    "errorMessage" to "Failed to share APK URI: ${e.message}",
                )
            )
            return
        }

        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.queryIntentActivities(
                installIntent,
                PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
            )
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.queryIntentActivities(installIntent, PackageManager.MATCH_DEFAULT_ONLY)
        }
        for (info in resolveInfos) {
            context.grantUriPermission(
                info.activityInfo.packageName,
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
        }

        val pkgSignal = CompletableDeferred<Boolean>()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                val changedPkg = intent?.data?.schemeSpecificPart ?: return
                if (targetPkg.isEmpty() || changedPkg == targetPkg) {
                    pkgSignal.complete(true)
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED)
            addAction(Intent.ACTION_PACKAGE_REPLACED)
            addDataScheme("package")
        }
        ContextCompat.registerReceiver(context, receiver, filter, ContextCompat.RECEIVER_EXPORTED)

        try {
            val activity = activityRef?.get()
            if (activity != null) {
                activity.startActivity(installIntent)
            } else {
                context.startActivity(installIntent)
            }
        } catch (e: Exception) {
            try {
                context.unregisterReceiver(receiver)
            } catch (_: Exception) {}
            result.success(
                mapOf(
                    "isSuccess" to false,
                    "errorMessage" to "Could not launch system installer: ${e.message}",
                )
            )
            return
        }

        CoroutineScope(Dispatchers.IO).launch {
            var installed = false
            try {
                val maxWaitMs = 90_000L
                val pollMs = 350L
                var elapsed = 0L
                var sawUnfocused = false
                var focusedGraceElapsed = 0L

                fun checkInstalledNow(): Boolean {
                    if (pkgSignal.isCompleted) return true
                    if (targetPkg.isEmpty()) return false
                    val currentVersion = getInstalledVersionCode(targetPkg) ?: return false
                    return if (priorVersionCode == null) {
                        true
                    } else if (targetVersionCode != null) {
                        currentVersion >= targetVersionCode &&
                            (currentVersion > priorVersionCode || targetVersionCode == priorVersionCode)
                    } else {
                        true
                    }
                }

                while (elapsed < maxWaitMs) {
                    if (checkInstalledNow()) {
                        installed = true
                        break
                    }
                    val hasFocus = withContext(Dispatchers.Main) {
                        activityRef?.get()?.hasWindowFocus() == true
                    }
                    if (!hasFocus) {
                        sawUnfocused = true
                        focusedGraceElapsed = 0L
                    } else if (sawUnfocused || elapsed >= 2_500L) {
                        // Installer sheet was dismissed or completed asynchronously;
                        // wait briefly for PackageInstaller commit before concluding cancel.
                        focusedGraceElapsed += pollMs
                        if (focusedGraceElapsed >= 3_500L) {
                            installed = checkInstalledNow()
                            break
                        }
                    }
                    delay(pollMs)
                    elapsed += pollMs
                }
            } finally {
                try {
                    context.unregisterReceiver(receiver)
                } catch (_: Exception) {}
            }

            withContext(Dispatchers.Main) {
                if (installed) {
                    result.success(mapOf("isSuccess" to true))
                } else {
                    result.success(
                        mapOf(
                            "isSuccess" to false,
                            "errorMessage" to "Installation did not complete. Tap Install when prompted by Android.",
                        )
                    )
                }
            }
        }
    }
}

