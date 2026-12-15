package eu.kanade.tachiyomi.source.model

class SMangaUpdate {
    val manga: SManga?
    val chapters: List<SChapter>?
    val getMangaLambda: Any?
    val getChaptersLambda: Any?
    val extraLambda: Any?

    constructor(manga: SManga, chapters: List<SChapter>) {
        this.manga = manga
        this.chapters = chapters
        this.getMangaLambda = null
        this.getChaptersLambda = null
        this.extraLambda = null
    }

    @Suppress("UNUSED_PARAMETER")
    constructor(
        getManga: Function1<*, *>,
        getChapters: Function1<*, *>,
        extra: Function1<*, *>,
    ) {
        this.manga = null
        this.chapters = null
        this.getMangaLambda = getManga
        this.getChaptersLambda = getChapters
        this.extraLambda = extra
    }
}
