package eu.kanade.tachiyomi.animesource.model

data class SAnimeEpisodeUpdate(
    val anime: SAnime,
    val episodes: List<SEpisode>,
)

data class SAnimeSeasonUpdate(
    val anime: SAnime,
    val seasons: List<SAnime>,
)

data class AnimeRelation(
    val url: String = "",
    val title: String = "",
)
