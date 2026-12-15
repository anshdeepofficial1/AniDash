package eu.kanade.tachiyomi.animesource.model

import java.io.Serializable

interface SEpisode : Serializable {

    var url: String

    var name: String

    var date_upload: Long

    var episode_number: Float

    var scanlator: String?

    var preview_url: String?
        get() = null
        set(_) {}

    fun copyFrom(other: SEpisode) {
        name = other.name
        url = other.url
        date_upload = other.date_upload
        episode_number = other.episode_number
        scanlator = other.scanlator
        preview_url = other.preview_url
    }

    companion object {
        fun create(): SEpisode {
            return SEpisodeImpl()
        }
    }
}
