package eu.kanade.tachiyomi.source.model

import kotlinx.serialization.json.JsonObject
import java.io.Serializable

interface SChapter : Serializable {

    var url: String

    var name: String

    var date_upload: Long

    var chapter_number: Float

    var scanlator: String?

    var scanlators: List<String>?
        get() = scanlator?.let { listOf(it) }
        set(value) {
            scanlator = value?.firstOrNull()
        }

    var thumbnail: Thumbnail?
        get() = null
        set(_) {}

    var hasMusic: Boolean
        get() = false
        set(_) {}

    var memo: JsonObject?
        get() = null
        set(_) {}

    data class Thumbnail(
        val url: String,
        val aspectRatio: Double = 0.0,
    ) : Serializable

    fun copyFrom(other: SChapter) {
        name = other.name
        url = other.url
        date_upload = other.date_upload
        chapter_number = other.chapter_number
        scanlator = other.scanlator
        scanlators = other.scanlators
        thumbnail = other.thumbnail
        hasMusic = other.hasMusic
        memo = other.memo
    }

    companion object {
        fun create(): SChapter {
            return SChapterImpl()
        }
    }
}
