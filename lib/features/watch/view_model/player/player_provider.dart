import 'dart:async';

import 'package:ani_dash/core/utils/app_logger.dart';
import 'package:ani_dash/core/utils/stream_headers.dart';
import 'package:better_player_plus/better_player_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'player_provider.g.dart';

enum VideoFitMode { fitScreen, fill, ratio16x9, ratio4x3, center, bestFit }

extension VideoFitModeLabel on VideoFitMode {
  String get label => switch (this) {
    VideoFitMode.fitScreen => 'Fit Screen',
    VideoFitMode.fill => 'Fill',
    VideoFitMode.ratio16x9 => '16:9',
    VideoFitMode.ratio4x3 => '4:3',
    VideoFitMode.center => 'Center',
    VideoFitMode.bestFit => 'Best Fit',
  };
}

@immutable
class PlayerState {
  final Duration position;
  final Duration duration;
  final Duration buffer;
  final bool isPlaying;
  final bool isBuffering;
  final bool isSeeking;
  final bool isOpening;
  final String? playbackError;
  final double playbackSpeed;
  final List<String> subtitle;
  final BoxFit fit;
  final VideoFitMode fitMode;
  final double subtitleDelay;
  final bool isRepeating;

  const PlayerState({
    required this.position,
    required this.duration,
    required this.buffer,
    required this.isPlaying,
    required this.isBuffering,
    required this.isSeeking,
    required this.isOpening,
    this.playbackError,
    required this.playbackSpeed,
    required this.subtitle,
    required this.fit,
    required this.fitMode,
    this.subtitleDelay = 0,
    this.isRepeating = false,
  });

  factory PlayerState.initial() => const PlayerState(
    position: Duration.zero,
    duration: Duration.zero,
    buffer: Duration.zero,
    isPlaying: false,
    isBuffering: false,
    isSeeking: false,
    isOpening: false,
    playbackSpeed: 1,
    subtitle: [],
    fit: BoxFit.contain,
    fitMode: VideoFitMode.fitScreen,
  );

  PlayerState copyWith({
    Duration? position,
    Duration? duration,
    Duration? buffer,
    bool? isPlaying,
    bool? isBuffering,
    bool? isSeeking,
    bool? isOpening,
    String? playbackError,
    bool clearPlaybackError = false,
    double? playbackSpeed,
    List<String>? subtitle,
    BoxFit? fit,
    VideoFitMode? fitMode,
    double? subtitleDelay,
    bool? isRepeating,
  }) => PlayerState(
    position: position ?? this.position,
    duration: duration ?? this.duration,
    buffer: buffer ?? this.buffer,
    isPlaying: isPlaying ?? this.isPlaying,
    isBuffering: isBuffering ?? this.isBuffering,
    isSeeking: isSeeking ?? this.isSeeking,
    isOpening: isOpening ?? this.isOpening,
    playbackError:
        clearPlaybackError ? null : (playbackError ?? this.playbackError),
    playbackSpeed: playbackSpeed ?? this.playbackSpeed,
    subtitle: subtitle ?? this.subtitle,
    fit: fit ?? this.fit,
    fitMode: fitMode ?? this.fitMode,
    subtitleDelay: subtitleDelay ?? this.subtitleDelay,
    isRepeating: isRepeating ?? this.isRepeating,
  );
}

@Riverpod(keepAlive: true)
class PlayerStateNotifier extends _$PlayerStateNotifier {
  late final BetterPlayerController betterPlayerController;
  final StreamController<bool> _completedController =
      StreamController<bool>.broadcast();
  String? _lastUrl;
  Map<String, String>? _lastHeaders;
  bool _lastIsHls = false;
  Duration? _pendingSeekTarget;
  Timer? _seekTimeout;
  Timer? _startupTimer;
  String? _activeMediaId;
  int? _activeEpisode;
  Duration _lastStablePosition = Duration.zero;
  int _openGeneration = 0;
  bool _completionEmitted = false;
  ValueNotifier<VideoPlayerValue>? _attachedVideoController;
  bool _isEpisodeTransition = false;
  Timer? _stallWatchdogTimer;
  Duration _lastObservedPosition = Duration.zero;
  Duration _lastObservedBuffer = Duration.zero;
  int _stallTickCount = 0;
  // Automatic in-place recovery of a stream that died mid-playback.
  int _autoRecoverAttempts = 0;
  DateTime? _lastAutoRecoverAt;
  bool _isAutoRecovering = false;
  // Set once recovery is exhausted so a stale "playing" value from the dead
  // native player cannot wipe the error and leave a frozen frame.
  bool _fatalPlaybackError = false;

  String? get activeMediaId => _activeMediaId;
  int? get activeEpisode => _activeEpisode;
  Duration get lastStablePosition => _lastStablePosition;
  Duration get currentPosition => state.position;
  Duration get currentDuration => state.duration;
  Stream<bool> get completedStream => _completedController.stream;

  @override
  PlayerState build() {
    betterPlayerController = BetterPlayerController(
      BetterPlayerConfiguration(
        autoPlay: false,
        looping: false,
        allowedScreenSleep: false,
        handleLifecycle: false,
        autoDispose: false,
        expandToFill: true,
        fit: BoxFit.contain,
        controlsConfiguration: const BetterPlayerControlsConfiguration(
          showControls: false,
          showControlsOnInitialize: false,
        ),
        subtitlesConfiguration: const BetterPlayerSubtitlesConfiguration(
          fontSize: 0,
          fontColor: Color(0x00000000),
          outlineEnabled: false,
        ),
        eventListener: _onPlayerEvent,
      ),
    );
    ref.onDispose(_dispose);
    return PlayerState.initial();
  }

  void setActiveSession(String? mediaId, int? episode) {
    if (_activeMediaId != mediaId || _activeEpisode != episode) {
      _lastStablePosition = Duration.zero;
    }
    _activeMediaId = mediaId;
    _activeEpisode = episode;
  }

  bool isCurrentEpisodeLoaded({
    required String? mediaId,
    required int? episode,
  }) {
    return mediaId != null &&
        episode != null &&
        _activeMediaId == mediaId &&
        _activeEpisode == episode &&
        _lastUrl != null &&
        state.playbackError == null &&
        !_completionEmitted &&
        state.duration > Duration.zero;
  }

  void _onPlayerEvent(BetterPlayerEvent event) {
    // On an automatic episode transition the replacement video controller can
    // become available just after setupDataSource returns. Rebind here too so
    // its position, duration and buffer immediately drive the progress bar.
    _attachVideoListener();
    switch (event.betterPlayerEventType) {
      case BetterPlayerEventType.play:
        _startupTimer?.cancel();
        _startupTimer = null;
        _fatalPlaybackError = false;
        state = state.copyWith(
          isPlaying: true,
          isOpening: false,
          isBuffering: false,
          clearPlaybackError: true,
        );
      case BetterPlayerEventType.progress:
        _startupTimer?.cancel();
        _startupTimer = null;
        _fatalPlaybackError = false;
        state = state.copyWith(isOpening: false, clearPlaybackError: true);
      case BetterPlayerEventType.bufferingStart:
        state = state.copyWith(isBuffering: true);
      case BetterPlayerEventType.bufferingEnd:
        state = state.copyWith(
          isBuffering: false,
          isOpening: state.isPlaying ? false : null,
        );
      case BetterPlayerEventType.finished:
        if (!_completionEmitted) {
          _completionEmitted = true;
          _completedController.add(true);
        }
      case BetterPlayerEventType.exception:
        _startupTimer?.cancel();
        AppLogger.w("Playback exception encountered at ${state.position}");
        if (_isAutoRecovering) break;
        final startedPlaying =
            state.position > Duration.zero ||
            _lastStablePosition > Duration.zero;
        if (!startedPlaying) {
          state = state.copyWith(
            isOpening: false,
            isBuffering: false,
            playbackError:
                "This server could not play the episode. Try another server.",
          );
        } else {
          // The native player is finished after a fatal error, so play() alone
          // leaves a frozen frame. Reopen the same stream where it stopped.
          unawaited(_recoverOrFail());
        }
      default:
        break;
    }
  }

  void _attachVideoListener() {
    final video = betterPlayerController.videoPlayerController;
    if (video == null || identical(video, _attachedVideoController)) return;
    _attachedVideoController?.removeListener(_syncVideoState);
    video.addListener(_syncVideoState);
    _attachedVideoController = video;
    _syncVideoState();
  }

  void _detachVideoListener() {
    _attachedVideoController?.removeListener(_syncVideoState);
    _attachedVideoController = null;
  }

  void _syncVideoState() {
    final value = betterPlayerController.videoPlayerController?.value;
    if (value == null) return;
    var pos = value.position;
    final rawDuration = value.duration ?? Duration.zero;

    if (_isEpisodeTransition) {
      if (pos > const Duration(seconds: 3) &&
          (_lastStablePosition == Duration.zero ||
              pos > _lastStablePosition + const Duration(seconds: 5))) {
        // Stale position leaking from previous episode! Suppress it.
        pos = _lastStablePosition;
      } else {
        _isEpisodeTransition = false;
      }
    }

    if ((pos > Duration.zero || value.isPlaying) && !_isEpisodeTransition) {
      _startupTimer?.cancel();
      _startupTimer = null;
      _lastStablePosition = pos;
    }
    if (value.isPlaying) {
      try {
        WakelockPlus.enable();
      } catch (_) {}
    }
    final target = _pendingSeekTarget;
    final landed =
        target != null && (pos - target).abs() <= const Duration(seconds: 2);
    final isActuallyBuffering =
        value.isBuffering || (target != null && !landed);
    if (landed && !value.isBuffering) {
      _pendingSeekTarget = null;
      _seekTimeout?.cancel();
    }
    final duration =
        rawDuration <= const Duration(hours: 6) ? rawDuration : state.duration;
    var buffer = Duration.zero;
    for (final range in value.buffered) {
      if (range.end > buffer) buffer = range.end;
    }
    final subtitlePosition =
        pos + Duration(milliseconds: (state.subtitleDelay * 1000).round());
    final subtitle = betterPlayerController.subtitlesLines
        .where(
          (line) =>
              line.start != null &&
              line.end != null &&
              subtitlePosition >= line.start! &&
              subtitlePosition <= line.end!,
        )
        .expand((line) => line.texts ?? const <String>[])
        .toList(growable: false);
    final isActivelyPlaying = value.isPlaying;
    state = state.copyWith(
      position: pos,
      duration: duration,
      buffer: buffer,
      isPlaying: isActivelyPlaying,
      isBuffering: isActuallyBuffering,
      isSeeking: (target != null) ? true : false,
      isOpening: (pos > Duration.zero || isActivelyPlaying) ? false : null,
      subtitle: subtitle,
      clearPlaybackError:
          !_fatalPlaybackError && (pos > Duration.zero || isActivelyPlaying),
    );
  }

  Future<void> open(
    String url,
    Duration? startAt, {
    Map<String, String>? headers,
    String? mediaId,
    int? episode,
    bool? isHls,
  }) async {
    final generation = ++_openGeneration;
    final isSameSession =
        !_isEpisodeTransition &&
        mediaId != null &&
        episode != null &&
        mediaId == _activeMediaId &&
        episode == _activeEpisode;
    if (isSameSession) {
      _isEpisodeTransition = false;
    }
    final Duration effectiveStartAt;
    if (startAt != null) {
      effectiveStartAt = startAt > Duration.zero ? startAt : Duration.zero;
    } else if (isSameSession && _lastStablePosition > Duration.zero) {
      effectiveStartAt = _lastStablePosition;
    } else {
      effectiveStartAt = Duration.zero;
    }
    _fatalPlaybackError = false;
    if (!_isAutoRecovering) _autoRecoverAttempts = 0;
    _activeMediaId = mediaId;
    _activeEpisode = episode;
    _lastStablePosition = effectiveStartAt;
    final effectiveHeaders = normalizeStreamHeaders(url, headers);
    _lastUrl = url;
    _lastHeaders = effectiveHeaders;
    _lastIsHls =
        isHls ??
        (Uri.tryParse(url)?.path.toLowerCase().endsWith('.m3u8') ?? false);
    _completionEmitted = false;
    state = state.copyWith(
      isOpening: true,
      isBuffering: true,
      clearPlaybackError: true,
      position: effectiveStartAt,
      duration: isSameSession ? state.duration : Duration.zero,
      buffer: Duration.zero,
    );
    _startupTimer?.cancel();
    _startupTimer = Timer(const Duration(seconds: 20), () {
      if (generation == _openGeneration &&
          state.isOpening &&
          state.position == Duration.zero) {
        state = state.copyWith(
          isOpening: false,
          isBuffering: false,
          playbackError:
              'This server did not start in time. Try another server.',
        );
      }
    });
    _detachVideoListener();
    final source = _buildDataSource(url, effectiveHeaders, isHls: _lastIsHls);
    try {
      await betterPlayerController.setupDataSource(source);
      if (generation != _openGeneration) return;
      _attachVideoListener();
      _startStallWatchdog();
      if (effectiveStartAt > Duration.zero) {
        await betterPlayerController.seekTo(effectiveStartAt);
      }
      await betterPlayerController.play();
    } catch (error) {
      AppLogger.e('ExoPlayer setup failed: $error');
      if (generation == _openGeneration) {
        state = state.copyWith(
          isOpening: false,
          isBuffering: false,
          playbackError:
              'This server could not play the episode. Try another server.',
        );
      }
    }
  }

  BetterPlayerDataSource _buildDataSource(
    String url,
    Map<String, String>? headers, {
    required bool isHls,
  }) {
    if (!url.startsWith('http')) {
      return BetterPlayerDataSource.file(url);
    }
    return BetterPlayerDataSource.network(
      url,
      headers: headers,
      videoFormat: isHls ? BetterPlayerVideoFormat.hls : null,
      cacheConfiguration: BetterPlayerCacheConfiguration(
        useCache: !isHls,
        maxCacheSize: 256 * 1024 * 1024,
        maxCacheFileSize: 32 * 1024 * 1024,
        preCacheSize: 20 * 1024 * 1024,
      ),
      bufferingConfiguration: const BetterPlayerBufferingConfiguration(
        minBufferMs: 120000,
        maxBufferMs: 300000,
        bufferForPlaybackMs: 1500,
        bufferForPlaybackAfterRebufferMs: 3000,
      ),
    );
  }

  void _startStallWatchdog() {
    _stallWatchdogTimer?.cancel();
    _stallTickCount = 0;
    _lastObservedPosition = Duration.zero;
    _lastObservedBuffer = Duration.zero;
    _stallWatchdogTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _checkPlaybackHealth();
    });
  }

  void _checkPlaybackHealth() {
    if (!state.isPlaying || state.isOpening || state.isSeeking) {
      _stallTickCount = 0;
      _lastObservedPosition = state.position;
      _lastObservedBuffer = state.buffer;
      return;
    }

    final pos = state.position;
    final buffer = state.buffer;
    final dur = state.duration;

    if (dur > Duration.zero && pos >= dur - const Duration(seconds: 4)) {
      _stallTickCount = 0;
      return;
    }

    final positionAdvanced =
        pos > _lastObservedPosition + const Duration(milliseconds: 300);
    final bufferAdvanced =
        buffer > _lastObservedBuffer + const Duration(milliseconds: 300);

    if (positionAdvanced) {
      _stallTickCount = 0;
      _lastObservedPosition = pos;
      _lastObservedBuffer = buffer;
      return;
    }

    final isAtBufferEdge = buffer <= pos + const Duration(seconds: 2);
    final isStuck = state.isBuffering || isAtBufferEdge;

    if (isStuck && !bufferAdvanced) {
      _stallTickCount++;
      if (_stallTickCount == 4) {
        AppLogger.w(
          "Playback stalled at $pos (buffer: $buffer). Nudging playback...",
        );
        betterPlayerController.play();
      } else if (_stallTickCount == 8) {
        AppLogger.w(
          "Playback still stalled at $pos. Performing soft buffer refresh...",
        );
        betterPlayerController.seekTo(pos);
      } else if (_stallTickCount == 12) {
        AppLogger.w("Playback stuck at $pos. Reopening the stream...");
        unawaited(_tryAutoRecover('stall'));
      } else if (_stallTickCount >= 28) {
        _stallTickCount = 0;
        AppLogger.w("Prolonged stall at $pos. Notifying playback issue...");
        _fatalPlaybackError = true;
        state = state.copyWith(
          isBuffering: false,
          isPlaying: false,
          playbackError:
              "Playback stalled on this server. Tap retry or switch server.",
        );
      }
    } else {
      _stallTickCount = 0;
    }

    _lastObservedPosition = pos;
    _lastObservedBuffer = buffer;
  }

  Future<void> _recoverOrFail() async {
    final last = _lastAutoRecoverAt;
    // A single failure reports the exception repeatedly; handle it once.
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 3)) {
      return;
    }
    final recovered = await _tryAutoRecover('exception');
    if (!recovered && !_isAutoRecovering) {
      _fatalPlaybackError = true;
      state = state.copyWith(
        isOpening: false,
        isBuffering: false,
        isPlaying: false,
        playbackError:
            "Playback failed on this server. Tap retry or switch server.",
      );
    }
  }

  /// Reopens the current stream at the last stable position, at most three
  /// times in a row (the budget refills after two quiet minutes).
  Future<bool> _tryAutoRecover(String reason) async {
    final url = _lastUrl;
    if (url == null || _isAutoRecovering) return false;
    final now = DateTime.now();
    final last = _lastAutoRecoverAt;
    if (last != null && now.difference(last) > const Duration(minutes: 2)) {
      _autoRecoverAttempts = 0;
    }
    if (_autoRecoverAttempts >= 3) return false;
    _autoRecoverAttempts++;
    _lastAutoRecoverAt = now;
    _isAutoRecovering = true;
    final generation = _openGeneration;
    final resumeAt =
        _lastStablePosition > Duration.zero
            ? _lastStablePosition
            : state.position;
    AppLogger.w(
      'Auto-recovering playback ($reason) at $resumeAt, '
      'attempt $_autoRecoverAttempts/3',
    );
    state = state.copyWith(isBuffering: true);
    try {
      await Future<void>.delayed(
        Duration(milliseconds: 400 * _autoRecoverAttempts),
      );
      if (generation != _openGeneration) return false;
      await open(
        url,
        resumeAt,
        headers: _lastHeaders,
        isHls: _lastIsHls,
        mediaId: _activeMediaId,
        episode: _activeEpisode,
      );
      return true;
    } catch (e) {
      AppLogger.w('Auto-recovery failed: $e');
      return false;
    } finally {
      _isAutoRecovering = false;
    }
  }

  Future<void> retry() async {
    final url = _lastUrl;
    if (url == null) return;
    await open(
      url,
      state.position > Duration.zero ? state.position : _lastStablePosition,
      headers: _lastHeaders,
      isHls: _lastIsHls,
      mediaId: _activeMediaId,
      episode: _activeEpisode,
    );
  }

  void clearPlaybackError() {
    if (state.playbackError != null) {
      state = state.copyWith(clearPlaybackError: true);
    }
  }

  Future<void> togglePlay() async {
    if (state.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> play() async {
    try {
      await WakelockPlus.enable();
    } catch (_) {}
    return betterPlayerController.play();
  }

  Future<void> pause() async {
    try {
      await WakelockPlus.disable();
    } catch (_) {}
    try {
      await betterPlayerController.pause();
    } catch (_) {}
  }

  Future<void> stop() async {
    _openGeneration++;
    _seekTimeout?.cancel();
    _startupTimer?.cancel();
    _stallWatchdogTimer?.cancel();
    _stallWatchdogTimer = null;
    _stallTickCount = 0;
    _pendingSeekTarget = null;
    _lastUrl = null;
    _lastHeaders = null;
    _lastIsHls = false;
    _activeMediaId = null;
    _activeEpisode = null;
    _lastStablePosition = Duration.zero;
    _isEpisodeTransition = false;
    try {
      await WakelockPlus.disable();
    } catch (_) {}
    try {
      await betterPlayerController.pause();
    } catch (_) {}
    try {
      await betterPlayerController.seekTo(Duration.zero);
    } catch (_) {}
    state = PlayerState.initial();
  }

  Future<void> stopIfSession(String mediaId) async {
    if (_activeMediaId == mediaId) await stop();
  }

  void resetForNewEpisode({int? episode}) {
    if (_activeEpisode == episode &&
        state.isPlaying &&
        state.position > Duration.zero) {
      // Episode already actively playing; keep playback smooth
      return;
    }
    _isEpisodeTransition = true;
    _activeEpisode = episode;
    _lastStablePosition = Duration.zero;
    _pendingSeekTarget = null;
    _completionEmitted = false;
    _seekTimeout?.cancel();
    _startupTimer?.cancel();
    _detachVideoListener();
    state = state.copyWith(
      position: Duration.zero,
      duration: Duration.zero,
      buffer: Duration.zero,
      isPlaying: false,
      isOpening: true,
      isBuffering: true,
      clearPlaybackError: true,
    );
  }

  Future<void> seek(Duration pos) async {
    final clamped = pos < Duration.zero ? Duration.zero : pos;
    _pendingSeekTarget = clamped;
    _seekTimeout?.cancel();
    _seekTimeout = Timer(const Duration(seconds: 4), () {
      if (_pendingSeekTarget == clamped) {
        _pendingSeekTarget = null;
        state = state.copyWith(isSeeking: false, isBuffering: false);
      }
    });
    state = state.copyWith(
      position: clamped,
      isSeeking: true,
      isBuffering: true,
    );
    try {
      await betterPlayerController.seekTo(clamped);
    } catch (error) {
      AppLogger.w('Player seek error: $error');
      _seekTimeout?.cancel();
      _pendingSeekTarget = null;
      state = state.copyWith(isSeeking: false, isBuffering: false);
    }
  }

  void seekRelative(int seconds) =>
      seek((_pendingSeekTarget ?? state.position) + Duration(seconds: seconds));
  void forward(int seconds) => seekRelative(seconds);
  void rewind(int seconds) => seekRelative(-seconds);

  Future<void> setSpeed(double speed) async {
    await betterPlayerController.setSpeed(speed);
    state = state.copyWith(playbackSpeed: speed);
  }

  Future<void> toggleRepeat() async {
    final enabled = !state.isRepeating;
    await betterPlayerController.setLooping(enabled);
    state = state.copyWith(isRepeating: enabled);
  }

  void setFit(BoxFit fit) {
    betterPlayerController.setOverriddenFit(fit);
    state = state.copyWith(fit: fit);
  }

  void setFitMode(VideoFitMode mode) {
    final fit = switch (mode) {
      VideoFitMode.fitScreen => BoxFit.contain,
      VideoFitMode.fill => BoxFit.cover,
      VideoFitMode.ratio16x9 || VideoFitMode.ratio4x3 => BoxFit.fill,
      VideoFitMode.center => BoxFit.none,
      VideoFitMode.bestFit => BoxFit.scaleDown,
    };
    betterPlayerController.setOverriddenFit(fit);
    state = state.copyWith(fit: fit, fitMode: mode);
  }

  VideoFitMode cycleFitMode() {
    final modes = VideoFitMode.values;
    final next = modes[(state.fitMode.index + 1) % modes.length];
    setFitMode(next);
    return next;
  }

  Future<void> setSubtitle(String? url, {Map<String, String>? headers}) async {
    if (url == null || url.isEmpty) {
      betterPlayerController.subtitlesLines = [];
      state = state.copyWith(subtitle: const []);
      return;
    }
    final isNetwork = url.startsWith('http://') || url.startsWith('https://');
    final effectiveHeaders = isNetwork ? (headers ?? _lastHeaders) : null;
    final cleanUrl =
        url.startsWith('file://')
            ? (Uri.tryParse(url)?.toFilePath() ??
                url.replaceFirst('file://', ''))
            : url;
    await betterPlayerController.setupSubtitleSource(
      BetterPlayerSubtitlesSource(
        type:
            isNetwork
                ? BetterPlayerSubtitlesSourceType.network
                : BetterPlayerSubtitlesSourceType.file,
        urls: [cleanUrl],
        selectedByDefault: true,
        headers: effectiveHeaders,
      ),
    );
  }

  Future<void> setVolume(double volumePercent) =>
      betterPlayerController.setVolume(volumePercent.clamp(0, 100) / 100);
  void volumeUp() => setVolume(100);
  void volumeDown() => setVolume(0);
  void toggleMute() => setVolume(0);

  Future<void> setSubtitleDelay(double seconds) async {
    state = state.copyWith(subtitleDelay: seconds);
    _syncVideoState();
  }

  Future<void> adjustSubtitleDelay(double deltaSeconds) => setSubtitleDelay(
    (((state.subtitleDelay + deltaSeconds) * 10).round() / 10)
        .clamp(-10, 10)
        .toDouble(),
  );

  void _dispose() {
    _seekTimeout?.cancel();
    _startupTimer?.cancel();
    _stallWatchdogTimer?.cancel();
    _stallWatchdogTimer = null;
    try {
      unawaited(WakelockPlus.disable());
    } catch (_) {}
    _detachVideoListener();
    _completedController.close();
    betterPlayerController.dispose(forceDispose: true);
  }
}
