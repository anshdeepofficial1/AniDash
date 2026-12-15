package eu.kanade.tachiyomi.animesource.model

/**
 * Stub HTTP server host abstraction introduced in aniyomi extensions-lib 16.
 * Returning 0 lets extensions fall back cleanly to their embedded proxy.
 */
open class HttpServer {
    open val listeningPort: Int = 0
}
