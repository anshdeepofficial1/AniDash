import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:encrypt/encrypt.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:ani_dash/core/utils/app_logger.dart';
import 'package:ani_dash/features/downloads/model/download_item.dart';
import 'package:ani_dash/features/downloads/model/download_status.dart';
import 'package:ani_dash/features/downloads/view_model/downloads_notifier.dart';
import 'package:ani_dash/core/models/settings/download_settings_model.dart';
import 'package:ani_dash/shared/providers/permissions_provider.dart';
import 'package:ani_dash/shared/providers/settings/download_settings_notifier.dart';
import 'package:ani_dash/core/services/notification_service.dart';
import 'package:ani_dash/core/services/aniskip_service.dart';
import 'package:ani_dash/core/models/aniskip/aniskip_result.dart';
import 'package:ani_dash/storage_provider.dart';
import 'package:ani_dash/core/utils/video_utils.dart';

class DownloadService {
  /// Internal header key used to carry a split audio track URL through
  /// [DownloadItem.headers] without changing Hive type adapters.
  static const String externalAudioUrlHeader = '__anidash_audio_url';

  static const MethodChannel _mediaMuxerChannel = MethodChannel(
    'anidash/media_muxer',
  );

  /// Returns a clean HTTP header map with internal `__anidash_*` keys removed.
  static Map<String, String> stripInternalHeaders(
    Map<dynamic, dynamic>? headers,
  ) {
    if (headers == null || headers.isEmpty) return const {};
    final sanitized = <String, String>{};
    headers.forEach((key, value) {
      final k = key.toString();
      if (!k.startsWith('__anidash_') && value != null) {
        sanitized[k] = value.toString();
      }
    });
    return sanitized;
  }

  final Ref ref;
  final DownloadsNotifier _notifier;
  int get _maxConcurrent => _settings.parallelDownloads.clamp(1, 10);

  final List<DownloadItem> _queue = [];
  final Map<String, Isolate> _isolates = {};
  final Map<String, SendPort> _ports = {};
  final Map<String, ReceivePort> _receivePorts = {};
  final Map<String, StreamSubscription<dynamic>> _receiveSubscriptions = {};
  final Map<String, DownloadItem> _waitingForWifi = {};
  final Map<String, DateTime> _lastProgressNotification = {};
  final Map<String, int> _lastNotifiedPercent = {};
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Timer? _networkRetryTimer;

  DownloadService(this.ref, this._notifier) {
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      r,
    ) async {
      if (r.contains(ConnectivityResult.none) || _waitingForWifi.isEmpty) {
        return;
      }
      if (_settings.wifiOnly && !r.contains(ConnectivityResult.wifi)) return;
      final pending = _waitingForWifi.values.toList(growable: false);
      _waitingForWifi.clear();
      for (final item in pending) {
        unawaited(startDownload(item));
      }
    });
    Future.microtask(() => cleanTemporaryFiles());
    ref.onDispose(dispose);
  }

  DownloadSettingsModel get _settings => ref.read(downloadSettingsProvider);

  void _scheduleNetworkRetry() {
    _networkRetryTimer ??= Timer(const Duration(seconds: 10), () async {
      _networkRetryTimer = null;
      if (_waitingForWifi.isEmpty) return;
      final connectivity = await Connectivity().checkConnectivity();
      if (_settings.wifiOnly &&
          !connectivity.contains(ConnectivityResult.wifi)) {
        _scheduleNetworkRetry();
        return;
      }
      if (connectivity.contains(ConnectivityResult.none)) {
        _scheduleNetworkRetry();
        return;
      }
      final pending = _waitingForWifi.values.toList(growable: false);
      _waitingForWifi.clear();
      for (final pendingItem in pending) {
        unawaited(startDownload(pendingItem));
      }
    });
  }

  Future<String?> _resolveWritableBasePath(String? requestedPath) async {
    bool isWritable(String dirPath) {
      try {
        final d = Directory(dirPath);
        if (!d.existsSync()) d.createSync(recursive: true);
        final test = File(
          p.join(
            d.path,
            '.anidash_test_${DateTime.now().microsecondsSinceEpoch}',
          ),
        );
        test.writeAsStringSync('ok');
        test.deleteSync();
        return true;
      } catch (e) {
        AppLogger.w('Path $dirPath not writable: $e');
        return false;
      }
    }

    if (requestedPath != null && requestedPath.trim().isNotEmpty) {
      if (isWritable(requestedPath)) return requestedPath;

      // If requestedPath was on removable SD Card (e.g. contains /storage/XXXX-XXXX)
      if (Platform.isAndroid) {
        try {
          final extDirs = await getExternalStorageDirectories();
          if (extDirs != null && extDirs.isNotEmpty) {
            final match = RegExp(
              r'/storage/([A-Fa-f0-9]{4}-[A-Fa-f0-9]{4})',
            ).firstMatch(requestedPath);
            if (match != null) {
              final sdId = match.group(1)!;
              final sdDir =
                  extDirs.where((d) => d.path.contains(sdId)).firstOrNull;
              if (sdDir != null) {
                final appSdTarget = p.join(sdDir.path, 'AniDash');
                if (isWritable(appSdTarget)) return appSdTarget;
              }
            }
            for (final d in extDirs) {
              final appTarget = p.join(d.path, 'AniDash');
              if (isWritable(appTarget)) return appTarget;
            }
          }
        } catch (_) {}
      }
    }

    // Default internal fallback
    try {
      final def = await StorageProvider.getDefaultDirectory();
      if (def != null && isWritable(def.path)) return def.path;
    } catch (_) {}

    return null;
  }

  Future<String?> getDownloadPath() async {
    final requestedCustom =
        (_settings.useCustomPath && _settings.customDownloadPath != null)
            ? _settings.customDownloadPath!
            : null;
    return _resolveWritableBasePath(requestedCustom);
  }

  Future<void> startDownload(DownloadItem item) async {
    if (!VideoUtils.isValidNetworkUrl(item.downloadUrl)) {
      return _fail(
        item,
        'Download source is unavailable. Choose another language or server.',
      );
    }

    List<ConnectivityResult>? connectivity;
    try {
      connectivity = await Connectivity().checkConnectivity();
    } catch (_) {}
    if (_settings.wifiOnly) {
      try {
        if (connectivity != null &&
            !connectivity.contains(ConnectivityResult.wifi)) {
          _waitingForWifi[item.id] = item;
          _notifier.updateDownloadState(
            item.copyWith(
              state: DownloadStatus.queued,
              error: 'Waiting for Wi-Fi (Wi-Fi only enabled)',
            ),
          );
          return;
        }
      } catch (_) {}
    }

    // A connectivity-check host can be blocked by DNS, privacy tools, or a
    // captive network even when the actual video CDN is reachable. Only hold
    // the task when Android reports no network; otherwise let the real request
    // run and use its retry policy as the source of truth.
    if (connectivity?.contains(ConnectivityResult.none) == true) {
      _waitingForWifi[item.id] = item;
      _notifier.updateDownloadState(
        item.copyWith(
          state: DownloadStatus.queued,
          error: 'Waiting for an active internet connection',
        ),
      );
      _scheduleNetworkRetry();
      return;
    }

    if (!await ref
        .read(permissionsProvider.notifier)
        .requestStoragePermission()) {
      return _fail(item, 'Storage permission denied');
    }

    final requestedCustom =
        (_settings.useCustomPath && _settings.customDownloadPath != null)
            ? _settings.customDownloadPath!
            : null;
    final basePath = await _resolveWritableBasePath(requestedCustom);
    if (basePath == null) {
      return _fail(item, 'No writable download directory is available');
    }

    final itemPath = item.filePath;
    String finalPath;
    if (p.isAbsolute(itemPath)) {
      finalPath = itemPath;
    } else {
      final cleanTitle =
          item.animeTitle.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
      String targetDir;
      if (_settings.folderStructure == 'Anime/Episode') {
        targetDir = p.join(
          basePath,
          cleanTitle,
          'Episode ${item.episodeNumber}',
        );
      } else if (_settings.folderStructure == 'Anime') {
        targetDir = p.join(basePath, cleanTitle);
      } else {
        targetDir = basePath;
      }
      try {
        Directory(targetDir).createSync(recursive: true);
      } catch (_) {}
      finalPath = p.join(targetDir, p.basename(itemPath));
    }

    final queuedItem = item.copyWith(
      state: DownloadStatus.queued,
      filePath: finalPath,
      clearError: true,
    );

    _notifier.updateDownloadState(queuedItem);
    if (!_queue.any((queued) => queued.id == queuedItem.id) &&
        !_isolates.containsKey(queuedItem.id)) {
      _queue.add(queuedItem);
    }
    _processQueue();
  }

  void pauseDownload(DownloadItem item) {
    _waitingForWifi.remove(item.id);
    if (_isolates.containsKey(item.id)) {
      _ports[item.id]?.send('cancel');
      _isolates[item.id]?.kill(priority: Isolate.immediate);
      _cleanup(item.id);
    } else {
      _queue.removeWhere((i) => i.id == item.id);
    }
    NotificationService().cancelNotification(item.id.hashCode);
    _notifier.updateDownloadState(item.copyWith(state: DownloadStatus.paused));
  }

  void resumeDownload(DownloadItem item) => startDownload(item);

  Future<void> deleteDownload(DownloadItem item) async {
    pauseDownload(item);
    try {
      final file = File(item.filePath);
      if (await file.exists()) await file.delete();

      // Delete associated temporary directory
      final tempDir = Directory(
        '${p.dirname(item.filePath)}/.temp_${item.id.hashCode}',
      );
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }

      // Delete sidecar subtitle & metadata files
      try {
        final parentDir = file.parent;
        if (await parentDir.exists()) {
          final baseName = p.basenameWithoutExtension(item.filePath);
          final sidecars = parentDir.listSync().where((entity) {
            final name = p.basename(entity.path);
            return name.startsWith(baseName) && entity.path != item.filePath;
          });
          for (final sidecar in sidecars) {
            try {
              sidecar.deleteSync(recursive: true);
            } catch (_) {}
          }
        }
      } catch (_) {}

      if (await file.parent.exists() && file.parent.listSync().isEmpty) {
        await file.parent.delete();
      }
      _notifier.removeDownload(item);
    } catch (e) {
      AppLogger.e('Delete failed: $e');
    }
  }

  Future<int> cleanTemporaryFiles() async {
    int freedBytes = 0;
    try {
      final rootPath = await getDownloadPath();
      if (rootPath == null) return 0;
      final rootDir = Directory(rootPath);
      if (!await rootDir.exists()) return 0;

      await for (final entity in rootDir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is Directory &&
            p.basename(entity.path).startsWith('.temp_')) {
          try {
            await for (final file in entity.list(
              recursive: true,
              followLinks: false,
            )) {
              if (file is File) {
                freedBytes += await file.length();
              }
            }
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (e) {
      AppLogger.e('Error cleaning temporary download files: $e');
    }
    return freedBytes;
  }

  void _processQueue() {
    if (_isolates.length >= _maxConcurrent || _queue.isEmpty) return;
    _spawnIsolate(_queue.removeAt(0));
  }

  Future<void> _spawnIsolate(DownloadItem item) async {
    final receivePort = ReceivePort();
    _receivePorts[item.id] = receivePort;
    _notifier.updateDownloadState(
      item.copyWith(state: DownloadStatus.downloading, clearError: true),
    );

    try {
      final isolate = await Isolate.spawn(
        _downloadWorker,
        _TaskConfig(item, _settings, receivePort.sendPort),
      );

      _isolates[item.id] = isolate;
      _processQueue();

      _receiveSubscriptions[item.id] = receivePort.listen((msg) {
        if (msg is SendPort) {
          _ports[item.id] = msg;
        } else if (msg is DownloadItem) {
          _notifier.updateDownloadState(msg);
          final notifId = item.id.hashCode;
          if (msg.state == DownloadStatus.downloaded) {
            NotificationService().showDownloadCompletedNotification(
              id: notifId,
              animeTitle: msg.animeTitle,
              episodeNumber: msg.episodeNumber,
            );
            unawaited(_saveSidecarMetadata(msg));
            _cleanup(item.id);
          } else if (msg.state == DownloadStatus.downloading) {
            final now = DateTime.now();
            final percent = (msg.progressPercentage * 100).round();
            final lastAt = _lastProgressNotification[item.id];
            if (_lastNotifiedPercent[item.id] != percent &&
                (lastAt == null || now.difference(lastAt).inSeconds >= 1)) {
              _lastProgressNotification[item.id] = now;
              _lastNotifiedPercent[item.id] = percent;
              NotificationService().showDownloadProgressNotification(
                id: notifId,
                animeTitle: msg.animeTitle,
                episodeNumber: msg.episodeNumber,
                progress: msg.progressPercentage,
              );
            }
          }
        } else if (msg is Map && msg['type'] == 'mux_and_complete') {
          final completedItem = msg['item'] as DownloadItem;
          final videoPath = msg['videoPath'] as String;
          final audioPath = msg['audioPath'] as String;
          final tempDirPath = msg['tempDirPath'] as String?;
          unawaited(
            _completeWithAudioMux(
              item.id,
              completedItem,
              videoPath,
              audioPath,
              tempDirPath,
            ),
          );
        } else if (msg is String) {
          if (msg.startsWith('err:')) _fail(item, msg.substring(4));
          if (msg.startsWith('log:')) {
            AppLogger.d('[Isolate] ${msg.substring(4)}');
          }
        }
      });
    } catch (e) {
      _fail(item, 'Isolate Spawn Error: $e');
    }
  }

  Future<void> _completeWithAudioMux(
    String taskId,
    DownloadItem completedItem,
    String videoPath,
    String audioPath,
    String? tempDirPath,
  ) async {
    Future<void> cleanupTempDir() async {
      if (tempDirPath == null) return;
      try {
        final dir = Directory(tempDirPath);
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
    }

    if (!_receivePorts.containsKey(taskId)) {
      await cleanupTempDir();
      return;
    }

    try {
      // The worker initially uses a `.ts` name for HLS downloads. Once a
      // separate audio rendition is present, the native muxer writes an MP4
      // container. Keep the extension aligned with the actual container so
      // ExoPlayer can infer the correct extractor for offline playback.
      final muxedPath = p.setExtension(completedItem.filePath, '.mp4');
      final outputFile = File(muxedPath);
      await outputFile.parent.create(recursive: true);

      if (Platform.isAndroid) {
        final muxed = await _mediaMuxerChannel.invokeMethod<bool>(
          'muxVideoAndAudio',
          <String, String>{
            'videoPath': videoPath,
            'audioPath': audioPath,
            'outputPath': muxedPath,
          },
        );
        if (muxed != true || !await outputFile.exists()) {
          throw Exception('Native audio muxer did not produce output file');
        }
      } else {
        final ffmpeg = await Process.run('ffmpeg', [
          '-y',
          '-i',
          videoPath,
          '-i',
          audioPath,
          '-c',
          'copy',
          '-movflags',
          '+faststart',
          muxedPath,
        ]);
        if (ffmpeg.exitCode != 0 || !await outputFile.exists()) {
          throw Exception(
            'ffmpeg muxing failed (exit ${ffmpeg.exitCode}): ${ffmpeg.stderr}',
          );
        }
      }

      if (!_receivePorts.containsKey(taskId)) {
        if (await outputFile.exists()) {
          await outputFile.delete();
        }
        return;
      }

      final finalSize = await outputFile.length();
      final finalizedItem = completedItem.copyWith(
        filePath: muxedPath,
        state: DownloadStatus.downloaded,
        size: finalSize,
        downloadedBytes: finalSize,
      );
      _notifier.updateDownloadState(finalizedItem);
      NotificationService().showDownloadCompletedNotification(
        id: taskId.hashCode,
        animeTitle: finalizedItem.animeTitle,
        episodeNumber: finalizedItem.episodeNumber,
      );
      unawaited(_saveSidecarMetadata(finalizedItem));
      _cleanup(taskId);
    } catch (e) {
      AppLogger.e('Offline audio muxing failed for ${completedItem.id}: $e');
      if (_receivePorts.containsKey(taskId)) {
        _fail(completedItem, 'Audio muxing failed: $e');
      }
    } finally {
      await cleanupTempDir();
    }
  }

  void _cleanup(String id) {
    _isolates.remove(id);
    _ports.remove(id);
    _receiveSubscriptions.remove(id)?.cancel();
    _receivePorts.remove(id)?.close();
    _lastProgressNotification.remove(id);
    _lastNotifiedPercent.remove(id);
    _processQueue();
  }

  Future<void> _saveSidecarMetadata(DownloadItem item) async {
    try {
      final metaFile = File('${p.withoutExtension(item.filePath)}.meta.json');
      if (await metaFile.exists()) return;

      final data = <String, dynamic>{
        'animeTitle': item.animeTitle,
        'animeId': item.animeId,
        'episodeNumber': item.episodeNumber,
        'episodeTitle': item.episodeTitle,
        'thumbnail': item.thumbnail,
        'quality': item.quality,
        'audioLanguage': item.audioLanguage,
      };

      // Try fetching skip times from AniSkip to store offline
      try {
        final skipService = AniSkipService();
        final malId = int.tryParse(item.animeId ?? '');
        if (malId != null && malId > 0) {
          final skips = await skipService.getSkipTimes(
            malId,
            item.episodeNumber,
            item.durationSeconds ?? 1440,
          );
          if (skips.isNotEmpty) {
            for (final s in skips) {
              if (s.interval != null) {
                if (s.skipType == SkipType.op ||
                    (s.skipType == SkipType.mixed &&
                        s.interval!.startTime <= 300)) {
                  data['intro'] = {
                    'start': s.interval!.startTime.toInt(),
                    'end': s.interval!.endTime.toInt(),
                  };
                } else if (s.skipType == SkipType.ed ||
                    (s.skipType == SkipType.mixed &&
                        s.interval!.startTime > 300)) {
                  data['outro'] = {
                    'start': s.interval!.startTime.toInt(),
                    'end': s.interval!.endTime.toInt(),
                  };
                }
              }
            }
          }
        }
      } catch (e) {
        AppLogger.d('Could not pre-fetch skip times for download metadata: $e');
      }

      await metaFile.writeAsString(jsonEncode(data), flush: true);
      AppLogger.i(
        'Saved offline sidecar metadata for ${item.animeTitle} Ep ${item.episodeNumber}',
      );
    } catch (e) {
      AppLogger.w('Failed to save download sidecar metadata: $e');
    }
  }

  void dispose() {
    _networkRetryTimer?.cancel();
    _connectivitySubscription?.cancel();
    for (final isolate in _isolates.values) {
      isolate.kill(priority: Isolate.immediate);
    }
    for (final subscription in _receiveSubscriptions.values) {
      subscription.cancel();
    }
    for (final port in _receivePorts.values) {
      port.close();
    }
    _isolates.clear();
    _ports.clear();
    _receiveSubscriptions.clear();
    _receivePorts.clear();
  }

  void _fail(DownloadItem item, String reason) {
    AppLogger.e(reason);
    NotificationService().cancelNotification(item.id.hashCode);
    _notifier.updateDownloadState(
      item.copyWith(state: DownloadStatus.failed, error: reason),
    );
    _cleanup(item.id);
  }
}

class _TaskConfig {
  final DownloadItem item;
  final DownloadSettingsModel settings;
  final SendPort port;
  _TaskConfig(this.item, this.settings, this.port);
}

class _WorkerResult {
  final DownloadItem item;
  final String? videoPath;
  final String? audioPath;
  final String? tempDirPath;

  const _WorkerResult({
    required this.item,
    this.videoPath,
    this.audioPath,
    this.tempDirPath,
  });
}

Future<void> _downloadWorker(_TaskConfig task) async {
  final cmdPort = ReceivePort();
  task.port.send(cmdPort.sendPort);

  bool isCancelled = false;
  cmdPort.listen((msg) {
    if (msg == 'cancel') isCancelled = true;
  });

  final ioClient =
      HttpClient()
        ..maxConnectionsPerHost = 24
        ..connectionTimeout = const Duration(seconds: 10)
        ..idleTimeout = const Duration(seconds: 45);
  final client = IOClient(ioClient);
  final item = task.item;
  final isM3U8 = item.isM3U8;
  final cleanHeaders = DownloadService.stripInternalHeaders(item.headers);

  task.port.send('log: Processing as ${isM3U8 ? "M3U8" : "File"}');

  try {
    _WorkerResult? result;
    Object? lastError;
    for (var attempt = 1; attempt <= 3 && !isCancelled; attempt++) {
      try {
        result =
            isM3U8
                ? await _processM3U8(
                  task,
                  cleanHeaders,
                  client,
                  () => isCancelled,
                )
                : await _processFile(
                  task,
                  cleanHeaders,
                  client,
                  () => isCancelled,
                );
        break;
      } catch (error) {
        lastError = error;
        task.port.send('log:Download attempt $attempt failed: $error');
        if (attempt < 3) await Future.delayed(Duration(seconds: attempt));
      }
    }
    if (result == null) throw lastError ?? Exception('Download failed');

    var finalizedItem = result.item;
    if (!isCancelled) {
      finalizedItem = await _downloadSubtitleSidecars(
        finalizedItem,
        client,
        cleanHeaders,
      );
    }

    if (!isCancelled) {
      if (result.videoPath != null && result.audioPath != null) {
        task.port.send({
          'type': 'mux_and_complete',
          'item': finalizedItem,
          'videoPath': result.videoPath!,
          'audioPath': result.audioPath!,
          'tempDirPath': result.tempDirPath,
        });
      } else {
        task.port.send(finalizedItem);
      }
    }
  } catch (e) {
    if (!isCancelled) task.port.send('err:$e');
  } finally {
    client.close();
    Isolate.exit();
  }
}

Future<DownloadItem> _downloadSubtitleSidecars(
  DownloadItem item,
  http.Client client,
  Map<String, String> headers,
) async {
  if (item.subtitles == null || item.subtitles!.isEmpty) return item;
  final localized = <dynamic>[];
  var index = 0;
  var failures = 0;
  for (final raw in item.subtitles!) {
    try {
      final map = Map<String, dynamic>.from(
        raw is String ? jsonDecode(raw) as Map : raw as Map,
      );
      final url = map['url']?.toString();
      if (url == null || url.isEmpty) continue;
      final bytes = await _fetch(url, headers, client);
      if (bytes == null) {
        localized.add(raw);
        failures++;
        continue;
      }
      final uri = Uri.tryParse(url);
      final remoteExt = uri == null ? '' : p.extension(uri.path).toLowerCase();
      final ext =
          const {'.vtt', '.srt', '.ass', '.ssa'}.contains(remoteExt)
              ? remoteExt
              : '.vtt';
      final lang = (map['lang']?.toString() ?? 'subtitle').replaceAll(
        RegExp(r'[^a-zA-Z0-9_-]'),
        '_',
      );
      final sidecar = File(
        '${p.withoutExtension(item.filePath)}.$lang.$index$ext',
      );
      await sidecar.writeAsBytes(bytes, flush: true);
      map['url'] = sidecar.uri.toString();
      localized.add(jsonEncode(map));
      index++;
    } catch (_) {
      localized.add(raw);
      failures++;
    }
  }
  return item.copyWith(
    subtitles: localized,
    error:
        failures == 0
            ? null
            : '$failures offline subtitle file(s) could not be downloaded',
  );
}

Future<_WorkerResult> _processFile(
  _TaskConfig task,
  Map<String, String> headers,
  http.Client client,
  bool Function() isCancelled,
) async {
  final externalAudioUrl =
      task.item.headers[DownloadService.externalAudioUrlHeader]
          ?.toString()
          .trim();
  final hasExternalAudio =
      externalAudioUrl != null &&
      externalAudioUrl.isNotEmpty &&
      externalAudioUrl != task.item.downloadUrl;

  Directory? tempDir;
  String videoOutputPath = task.item.filePath;
  if (hasExternalAudio) {
    tempDir = Directory(
      '${p.dirname(task.item.filePath)}/.temp_${task.item.id.hashCode}',
    );
    await tempDir.create(recursive: true);
    videoOutputPath = p.join(tempDir.path, 'video.tmp');
  }

  final file = File(videoOutputPath);
  await file.parent.create(recursive: true);

  final existing = await file.exists() ? await file.length() : 0;
  final mediaUri = Uri.tryParse(task.item.downloadUrl);
  if (mediaUri == null ||
      !mediaUri.hasAuthority ||
      (mediaUri.scheme != 'http' && mediaUri.scheme != 'https')) {
    throw const FormatException(
      'Cannot download: server returned an invalid media URL',
    );
  }
  final req = http.Request('GET', mediaUri);
  req.headers.addAll(headers);
  if (existing > 0) req.headers['Range'] = 'bytes=$existing-';

  final res = await client.send(req);
  if (res.statusCode >= 400) throw Exception('HTTP ${res.statusCode}');

  int total = existing;
  if (res.statusCode == 200) {
    total = int.tryParse(res.headers['content-length'] ?? '0') ?? 0;
  } else if (res.statusCode == 206) {
    final range = res.headers['content-range']?.split('/').last;
    if (range != null && range != '*') total = int.parse(range);
  }

  final canResume = existing > 0 && res.statusCode == 206;
  final sink = file.openWrite(
    mode: canResume ? FileMode.append : FileMode.write,
  );
  int current = canResume ? existing : 0;
  DateTime lastLog = DateTime.now();

  final throttler = _Throttler(task.settings.speedLimitKBps);

  try {
    await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
      if (isCancelled()) throw Exception("Cancelled");
      sink.add(chunk);
      current += chunk.length;
      await throttler.throttle(chunk.length);

      if (DateTime.now().difference(lastLog).inMilliseconds > 500) {
        task.port.send(
          task.item.copyWith(
            state: DownloadStatus.downloading,
            size: total,
            progress: current,
          ),
        );
        lastLog = DateTime.now();
      }
    }
  } finally {
    await sink.close();
  }

  if (hasExternalAudio && tempDir != null) {
    final audioOutputPath = p.join(tempDir.path, 'audio.tmp');
    await _downloadAudioTrack(
      audioUrl: externalAudioUrl,
      tempDir: tempDir,
      audioOutPath: audioOutputPath,
      headers: headers,
      client: client,
      port: task.port,
      baseItem: task.item.copyWith(state: DownloadStatus.downloading),
      settings: task.settings,
      isCancelled: isCancelled,
    );
    return _WorkerResult(
      item: task.item.copyWith(
        state: DownloadStatus.downloading,
        size: current,
        progress: current,
      ),
      videoPath: videoOutputPath,
      audioPath: audioOutputPath,
      tempDirPath: tempDir.path,
    );
  }

  return _WorkerResult(
    item: task.item.copyWith(
      state: DownloadStatus.downloaded,
      size: current,
      progress: current,
    ),
  );
}

Future<_WorkerResult> _processM3U8(
  _TaskConfig task,
  Map<String, String> headers,
  http.Client client,
  bool Function() isCancelled,
) async {
  final tempDir = Directory(
    '${p.dirname(task.item.filePath)}/.temp_${task.item.id.hashCode}',
  );
  await tempDir.create(recursive: true);

  final playlistUri = Uri.tryParse(task.item.downloadUrl);
  if (playlistUri == null ||
      !playlistUri.hasAuthority ||
      (playlistUri.scheme != 'http' && playlistUri.scheme != 'https')) {
    throw const FormatException('Cannot download: no valid HLS playlist URL');
  }

  final externalAudioUrl =
      task.item.headers[DownloadService.externalAudioUrlHeader]
          ?.toString()
          .trim();

  final resolved = await _resolveHlsMediaTrack(
    task.item.downloadUrl,
    headers,
    client,
    task.port,
    targetQuality: task.item.quality,
  );
  final videoSegments = resolved.segments;
  if (videoSegments.isEmpty) throw Exception("Empty playlist");

  String? effectiveAudioUrl = resolved.audioUrl;
  if ((effectiveAudioUrl == null || effectiveAudioUrl.isEmpty) &&
      externalAudioUrl != null &&
      externalAudioUrl.isNotEmpty) {
    effectiveAudioUrl = externalAudioUrl;
  }
  if (effectiveAudioUrl == task.item.downloadUrl ||
      effectiveAudioUrl == resolved.mediaPlaylistUrl) {
    effectiveAudioUrl = null;
  }

  final hasSeparateAudio =
      effectiveAudioUrl != null && effectiveAudioUrl.isNotEmpty;

  var currentItem = task.item.copyWith(
    state: DownloadStatus.downloading,
    totalSegments: videoSegments.length,
    progress: 0,
  );
  task.port.send(currentItem);

  final videoOutputPath =
      hasSeparateAudio ? p.join(tempDir.path, 'video.tmp') : task.item.filePath;
  final videoResult = await _downloadHlsSegmentsToFile(
    segments: videoSegments,
    tempDir: tempDir,
    segmentPrefix: 'v',
    outputPath: videoOutputPath,
    headers: headers,
    client: client,
    port: task.port,
    baseItem: currentItem,
    settings: task.settings,
    isCancelled: isCancelled,
  );

  if (hasSeparateAudio) {
    final audioOutputPath = p.join(tempDir.path, 'audio.tmp');
    await _downloadAudioTrack(
      audioUrl: effectiveAudioUrl,
      tempDir: tempDir,
      audioOutPath: audioOutputPath,
      headers: headers,
      client: client,
      port: task.port,
      baseItem: currentItem.copyWith(
        progress: videoSegments.length,
        downloadedBytes: videoResult.totalSize,
      ),
      settings: task.settings,
      isCancelled: isCancelled,
    );

    return _WorkerResult(
      item: currentItem.copyWith(
        state: DownloadStatus.downloading,
        size: videoResult.totalSize,
        downloadedBytes: videoResult.totalSize,
        progress: videoSegments.length,
        durationSeconds: videoResult.durationSeconds,
      ),
      videoPath: videoOutputPath,
      audioPath: audioOutputPath,
      tempDirPath: tempDir.path,
    );
  }

  if (await tempDir.exists()) {
    await tempDir.delete(recursive: true);
  }

  return _WorkerResult(
    item: currentItem.copyWith(
      state: DownloadStatus.downloaded,
      size: videoResult.totalSize,
      downloadedBytes: videoResult.totalSize,
      progress: videoSegments.length,
      durationSeconds: videoResult.durationSeconds,
    ),
  );
}

class _ResolvedHlsTrack {
  final String mediaPlaylistUrl;
  final List<HlsPlaylistSegment> segments;
  final String? audioUrl;

  const _ResolvedHlsTrack({
    required this.mediaPlaylistUrl,
    required this.segments,
    this.audioUrl,
  });
}

Future<_ResolvedHlsTrack> _resolveHlsMediaTrack(
  String url,
  Map<String, String> headers,
  http.Client client,
  SendPort port, {
  String? targetQuality,
  String? inheritedAudioUrl,
  int depth = 0,
}) async {
  if (depth > 4) {
    throw Exception('HLS master playlist nesting exceeded maximum depth');
  }
  final bytes = await _fetch(url, headers, client);
  if (bytes == null) throw Exception("Failed to load m3u8");

  final content = utf8.decode(bytes, allowMalformed: true);
  final master = parseHlsMasterPlaylist(
    content,
    url,
    targetQuality: targetQuality,
  );
  if (master != null) {
    return _resolveHlsMediaTrack(
      master.selectedVariantUrl,
      headers,
      client,
      port,
      targetQuality: targetQuality,
      inheritedAudioUrl: master.selectedAudioUrl ?? inheritedAudioUrl,
      depth: depth + 1,
    );
  }

  final media = parseHlsMediaPlaylist(content, url);
  port.send('log:Parsed ${media.segments.length} segments');
  return _ResolvedHlsTrack(
    mediaPlaylistUrl: url,
    segments: media.segments,
    audioUrl: inheritedAudioUrl,
  );
}

class _HlsTrackOutput {
  final int totalSize;
  final int durationSeconds;

  const _HlsTrackOutput({
    required this.totalSize,
    required this.durationSeconds,
  });
}

Future<_HlsTrackOutput> _downloadHlsSegmentsToFile({
  required List<HlsPlaylistSegment> segments,
  required Directory tempDir,
  required String segmentPrefix,
  required String outputPath,
  required Map<String, String> headers,
  required http.Client client,
  required SendPort port,
  required DownloadItem baseItem,
  required DownloadSettingsModel settings,
  required bool Function() isCancelled,
}) async {
  // HLS segments are small. Keep enough requests in flight to saturate fast
  // Wi-Fi while capping concurrency to avoid provider throttling.
  const workerCount = 6;
  int completed = 0;
  int downloadedBytesTotal = 0;
  DateTime lastLog = DateTime.now();

  final keyCache = <String, Uint8List>{};
  for (final segment in segments) {
    final keyUrl = segment.keyUrl;
    if (keyUrl != null && !keyCache.containsKey(keyUrl)) {
      final keyBytes = await _fetch(keyUrl, headers, client);
      if (keyBytes == null) {
        throw Exception('Failed to fetch HLS decryption key');
      }
      keyCache[keyUrl] = keyBytes;
    }
  }

  for (final s in segments) {
    final f = File(p.join(tempDir.path, '${segmentPrefix}_${s.index}.ts'));
    if (f.existsSync()) {
      completed++;
      downloadedBytesTotal += f.lengthSync();
    }
  }

  final throttler = _Throttler(settings.speedLimitKBps);
  var currentItem = baseItem;

  Future<void> downloadOne(HlsPlaylistSegment seg) async {
    final file = File(p.join(tempDir.path, '${segmentPrefix}_${seg.index}.ts'));
    if (await file.exists()) return;

    final bytes = await _fetchSegmentBytes(
      seg.url,
      headers,
      client,
      byteRange: seg.byteRange,
    );
    if (bytes == null) return;
    final key = seg.keyUrl != null ? keyCache[seg.keyUrl!] : null;
    final iv =
        seg.explicitIvHex != null ? _hexToBytes(seg.explicitIvHex!) : null;
    final data =
        key != null ? _decrypt(bytes, key, iv, seg.sequenceNumber) : bytes;
    await file.writeAsBytes(data, flush: false);
    completed++;
    downloadedBytesTotal += data.length;
    await throttler.throttle(data.length);

    if (DateTime.now().difference(lastLog).inMilliseconds > 600) {
      final sampleThreshold = (segments.length * 0.05).ceil().clamp(3, 8);
      if (completed >= sampleThreshold && segmentPrefix == 'v') {
        final estimatedTotalBytes =
            (downloadedBytesTotal / completed * segments.length).round();
        currentItem = currentItem.copyWith(size: estimatedTotalBytes);
      }
      if (segmentPrefix == 'v') {
        port.send(
          currentItem.copyWith(
            progress: completed,
            downloadedBytes: downloadedBytesTotal,
          ),
        );
      }
      lastLog = DateTime.now();
    }
  }

  var nextSegment = 0;
  Future<void> worker() async {
    while (!isCancelled()) {
      final index = nextSegment++;
      if (index >= segments.length) return;
      await downloadOne(segments[index]);
    }
  }

  await Future.wait(List.generate(workerCount, (_) => worker()));
  if (isCancelled()) throw Exception("Cancelled");

  // Never mark a partial HLS file as completed. Retry any failed segments.
  for (int attempt = 0; attempt < 3; attempt++) {
    final missingSegments = <HlsPlaylistSegment>[];
    for (final segment in segments) {
      if (!await File(
        p.join(tempDir.path, '${segmentPrefix}_${segment.index}.ts'),
      ).exists()) {
        missingSegments.add(segment);
      }
    }
    if (missingSegments.isEmpty) break;
    if (isCancelled()) throw Exception("Cancelled");

    if (attempt > 0) {
      port.send(
        'log:Retrying ${missingSegments.length} missing segments (attempt $attempt)...',
      );
      await Future.delayed(Duration(milliseconds: 300 * (attempt + 1)));
    }

    for (final segment in missingSegments) {
      if (isCancelled()) throw Exception("Cancelled");
      await downloadOne(segment);
    }
  }

  final missing = <int>[];
  for (final segment in segments) {
    if (!await File(
      p.join(tempDir.path, '${segmentPrefix}_${segment.index}.ts'),
    ).exists()) {
      missing.add(segment.index);
    }
  }
  if (missing.isNotEmpty) {
    throw Exception(
      'Download incomplete: ${missing.length} of ${segments.length} segments failed after retries',
    );
  }

  final initMapCache = <String, Uint8List>{};
  final output = File(outputPath);
  await output.parent.create(recursive: true);
  final sink = output.openWrite();
  int totalSize = 0;
  HlsInitMap? lastWrittenInitMap;

  try {
    for (final s in segments) {
      if (s.initMap != null && s.initMap != lastWrittenInitMap) {
        final cacheKey = '${s.initMap!.url}|${s.initMap!.byteRange ?? ''}';
        var initBytes = initMapCache[cacheKey];
        if (initBytes == null) {
          initBytes = await _fetchSegmentBytes(
            s.initMap!.url,
            headers,
            client,
            byteRange: s.initMap!.byteRange,
          );
          if (initBytes == null) {
            throw Exception('Failed to load fMP4 initialization segment');
          }
          initMapCache[cacheKey] = initBytes;
        }
        sink.add(initBytes);
        totalSize += initBytes.length;
        lastWrittenInitMap = s.initMap;
      }

      final f = File(p.join(tempDir.path, '${segmentPrefix}_${s.index}.ts'));
      if (await f.exists()) {
        totalSize += await f.length();
        await sink.addStream(f.openRead());
      }
    }
  } finally {
    await sink.close();
  }

  return _HlsTrackOutput(
    totalSize: totalSize,
    durationSeconds: segments.fold<int>(
      0,
      (total, segment) => total + segment.duration.ceil(),
    ),
  );
}

Future<void> _downloadAudioTrack({
  required String audioUrl,
  required Directory tempDir,
  required String audioOutPath,
  required Map<String, String> headers,
  required http.Client client,
  required SendPort port,
  required DownloadItem baseItem,
  required DownloadSettingsModel settings,
  required bool Function() isCancelled,
}) async {
  final audioUri = Uri.tryParse(audioUrl);
  if (audioUri == null ||
      !audioUri.hasAuthority ||
      (audioUri.scheme != 'http' && audioUri.scheme != 'https')) {
    throw FormatException('Invalid audio track URL: $audioUrl');
  }

  final looksLikePlaylist = audioUri.path.toLowerCase().contains('.m3u8');
  if (looksLikePlaylist) {
    final resolved = await _resolveHlsMediaTrack(
      audioUrl,
      headers,
      client,
      port,
    );
    if (resolved.segments.isEmpty) {
      throw Exception('Empty HLS audio playlist');
    }
    await _downloadHlsSegmentsToFile(
      segments: resolved.segments,
      tempDir: tempDir,
      segmentPrefix: 'a',
      outputPath: audioOutPath,
      headers: headers,
      client: client,
      port: port,
      baseItem: baseItem,
      settings: settings,
      isCancelled: isCancelled,
    );
    return;
  }

  final req = http.Request('GET', audioUri);
  req.headers.addAll(headers);
  final res = await client.send(req);
  if (res.statusCode >= 400) {
    throw Exception('Audio track HTTP ${res.statusCode}');
  }

  final contentType = res.headers['content-type']?.toLowerCase() ?? '';
  if (contentType.contains('mpegurl')) {
    final bytes = await res.stream.toBytes();
    final content = utf8.decode(bytes, allowMalformed: true);
    await _downloadAudioPlaylistContent(
      content: content,
      baseUrl: audioUrl,
      tempDir: tempDir,
      audioOutPath: audioOutPath,
      headers: headers,
      client: client,
      port: port,
      baseItem: baseItem,
      settings: settings,
      isCancelled: isCancelled,
    );
    return;
  }

  final outFile = File(audioOutPath);
  IOSink? sink;
  BytesBuilder? playlistBuffer;
  var decidedMode = false;
  final throttler = _Throttler(settings.speedLimitKBps);

  try {
    await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
      if (isCancelled()) throw Exception('Cancelled');
      if (chunk.isEmpty) continue;

      if (!decidedMode) {
        decidedMode = true;
        final preview =
            utf8
                .decode(
                  chunk.length > 64 ? chunk.sublist(0, 64) : chunk,
                  allowMalformed: true,
                )
                .replaceFirst('\ufeff', '')
                .trimLeft();
        if (preview.startsWith('#EXTM3U')) {
          playlistBuffer = BytesBuilder()..add(chunk);
          continue;
        }
        sink = outFile.openWrite();
      }

      if (playlistBuffer != null) {
        playlistBuffer.add(chunk);
      } else if (sink != null) {
        sink.add(chunk);
        await throttler.throttle(chunk.length);
      }
    }
  } finally {
    await sink?.close();
  }

  if (playlistBuffer != null) {
    final content = utf8.decode(
      playlistBuffer.takeBytes(),
      allowMalformed: true,
    );
    await _downloadAudioPlaylistContent(
      content: content,
      baseUrl: audioUrl,
      tempDir: tempDir,
      audioOutPath: audioOutPath,
      headers: headers,
      client: client,
      port: port,
      baseItem: baseItem,
      settings: settings,
      isCancelled: isCancelled,
    );
  }
}

Future<void> _downloadAudioPlaylistContent({
  required String content,
  required String baseUrl,
  required Directory tempDir,
  required String audioOutPath,
  required Map<String, String> headers,
  required http.Client client,
  required SendPort port,
  required DownloadItem baseItem,
  required DownloadSettingsModel settings,
  required bool Function() isCancelled,
}) async {
  final master = parseHlsMasterPlaylist(content, baseUrl);
  final List<HlsPlaylistSegment> segments;
  if (master != null) {
    final resolved = await _resolveHlsMediaTrack(
      master.selectedAudioUrl ?? master.selectedVariantUrl,
      headers,
      client,
      port,
    );
    segments = resolved.segments;
  } else {
    segments = parseHlsMediaPlaylist(content, baseUrl).segments;
  }
  if (segments.isEmpty) {
    throw Exception('Empty HLS audio playlist');
  }
  await _downloadHlsSegmentsToFile(
    segments: segments,
    tempDir: tempDir,
    segmentPrefix: 'a',
    outputPath: audioOutPath,
    headers: headers,
    client: client,
    port: port,
    baseItem: baseItem,
    settings: settings,
    isCancelled: isCancelled,
  );
}

@visibleForTesting
class HlsAudioRendition {
  final String groupId;
  final String name;
  final String language;
  final String uri;
  final bool isDefault;
  final bool isAutoSelect;

  const HlsAudioRendition({
    required this.groupId,
    required this.name,
    required this.language,
    required this.uri,
    required this.isDefault,
    required this.isAutoSelect,
  });
}

@visibleForTesting
class HlsMasterParseResult {
  final String selectedVariantUrl;
  final String? selectedAudioUrl;
  final String? selectedAudioGroupId;

  const HlsMasterParseResult({
    required this.selectedVariantUrl,
    this.selectedAudioUrl,
    this.selectedAudioGroupId,
  });
}

@visibleForTesting
class HlsInitMap {
  final String url;
  final String? byteRange;

  const HlsInitMap({required this.url, this.byteRange});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HlsInitMap && url == other.url && byteRange == other.byteRange;

  @override
  int get hashCode => Object.hash(url, byteRange);
}

@visibleForTesting
class HlsPlaylistSegment {
  final String url;
  final String? keyUrl;
  final String? explicitIvHex;
  final int index;
  final int sequenceNumber;
  final double duration;
  final HlsInitMap? initMap;
  final String? byteRange;

  const HlsPlaylistSegment({
    required this.url,
    this.keyUrl,
    this.explicitIvHex,
    required this.index,
    required this.sequenceNumber,
    required this.duration,
    this.initMap,
    this.byteRange,
  });
}

@visibleForTesting
class HlsMediaParseResult {
  final int mediaSequence;
  final List<HlsPlaylistSegment> segments;

  const HlsMediaParseResult({
    required this.mediaSequence,
    required this.segments,
  });
}

Map<String, String> _parseHlsAttributes(String raw) {
  final attrs = <String, String>{};
  final pattern = RegExp(r'([A-Z0-9-]+)=("([^"]*)"|[^,]*)');
  for (final match in pattern.allMatches(raw)) {
    final key = match.group(1);
    final value = match.group(3) ?? match.group(2)?.trim() ?? '';
    if (key != null && key.isNotEmpty) {
      attrs[key] = value;
    }
  }
  return attrs;
}

class _MasterVariant {
  final String url;
  final int bandwidth;
  final int height;
  final String name;
  final String? audioGroupId;
  final String codecs;
  final String rawInf;

  const _MasterVariant({
    required this.url,
    required this.bandwidth,
    required this.height,
    required this.name,
    required this.audioGroupId,
    required this.codecs,
    required this.rawInf,
  });
}

bool _hasAudioCodec(String codecs) {
  final lower = codecs.toLowerCase();
  return lower.contains('mp4a') ||
      lower.contains('ac-3') ||
      lower.contains('ec-3') ||
      lower.contains('opus') ||
      lower.contains('mp3');
}

/// Parses an HLS master playlist and resolves both the matching video variant
/// and any external `#EXT-X-MEDIA:TYPE=AUDIO` rendition URI.
@visibleForTesting
HlsMasterParseResult? parseHlsMasterPlaylist(
  String playlistContent,
  String baseUrl, {
  String? targetQuality,
}) {
  final lines = LineSplitter.split(playlistContent).toList();
  if (!lines.any((l) => l.trimLeft().startsWith('#EXT-X-STREAM-INF'))) {
    return null;
  }

  final baseUri = Uri.parse(baseUrl);
  final audioRenditions = <HlsAudioRendition>[];
  final variants = <_MasterVariant>[];

  for (int i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.startsWith('#EXT-X-MEDIA:')) {
      final attrs = _parseHlsAttributes(line.substring('#EXT-X-MEDIA:'.length));
      if (attrs['TYPE']?.toUpperCase() == 'AUDIO') {
        final uri = attrs['URI']?.trim() ?? '';
        if (uri.isNotEmpty) {
          audioRenditions.add(
            HlsAudioRendition(
              groupId: attrs['GROUP-ID'] ?? '',
              name: attrs['NAME'] ?? '',
              language: attrs['LANGUAGE'] ?? '',
              uri: baseUri.resolve(uri).toString(),
              isDefault: attrs['DEFAULT']?.toUpperCase() == 'YES',
              isAutoSelect: attrs['AUTOSELECT']?.toUpperCase() == 'YES',
            ),
          );
        }
      }
    } else if (line.startsWith('#EXT-X-STREAM-INF:')) {
      String? variantLine;
      for (int j = i + 1; j < lines.length; j++) {
        final candidate = lines[j].trim();
        if (candidate.isEmpty) continue;
        if (candidate.startsWith('#')) {
          if (candidate.startsWith('#EXT-X-STREAM-INF')) break;
          continue;
        }
        variantLine = candidate;
        break;
      }
      if (variantLine != null) {
        final attrs = _parseHlsAttributes(
          line.substring('#EXT-X-STREAM-INF:'.length),
        );
        final bandwidth = int.tryParse(attrs['BANDWIDTH'] ?? '') ?? 0;
        final resMatch = RegExp(
          r'(\d+)x(\d+)',
        ).firstMatch(attrs['RESOLUTION'] ?? '');
        final height =
            resMatch != null ? int.tryParse(resMatch.group(2) ?? '') ?? 0 : 0;
        variants.add(
          _MasterVariant(
            url: baseUri.resolve(variantLine).toString(),
            bandwidth: bandwidth,
            height: height,
            name: attrs['NAME'] ?? '',
            audioGroupId: attrs['AUDIO'],
            codecs: attrs['CODECS'] ?? '',
            rawInf: line,
          ),
        );
      }
    }
  }

  if (variants.isEmpty) return null;

  _MasterVariant selectedVariant = variants.first;
  final targetHeight =
      int.tryParse((targetQuality ?? '').replaceAll(RegExp(r'[^0-9]'), '')) ??
      0;

  if (targetHeight > 0) {
    final exactHeight =
        variants.where((v) => v.height == targetHeight).toList();
    if (exactHeight.isNotEmpty) {
      selectedVariant = exactHeight.first;
    } else {
      final nameMatch =
          variants
              .where(
                (v) =>
                    v.name.contains('$targetHeight') ||
                    v.rawInf.contains('${targetHeight}p'),
              )
              .toList();
      if (nameMatch.isNotEmpty) {
        selectedVariant = nameMatch.first;
      } else {
        final sorted = [...variants];
        sorted.sort((a, b) {
          if (a.height > 0 && b.height > 0) {
            final diffA = (a.height - targetHeight).abs();
            final diffB = (b.height - targetHeight).abs();
            return diffA.compareTo(diffB);
          }
          return b.bandwidth.compareTo(a.bandwidth);
        });
        selectedVariant = sorted.first;
      }
    }
  } else {
    final sorted = [...variants];
    sorted.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    selectedVariant = sorted.first;
  }

  HlsAudioRendition? selectedAudio;
  final audioGroupId = selectedVariant.audioGroupId;
  if (audioGroupId != null && audioGroupId.isNotEmpty) {
    final groupMatches =
        audioRenditions.where((r) => r.groupId == audioGroupId).toList();
    selectedAudio = _pickPreferredRendition(groupMatches);
  } else if (audioRenditions.isNotEmpty &&
      !_hasAudioCodec(selectedVariant.codecs)) {
    selectedAudio = _pickPreferredRendition(audioRenditions);
  }

  return HlsMasterParseResult(
    selectedVariantUrl: selectedVariant.url,
    selectedAudioUrl: selectedAudio?.uri,
    selectedAudioGroupId: audioGroupId,
  );
}

HlsAudioRendition? _pickPreferredRendition(List<HlsAudioRendition> renditions) {
  if (renditions.isEmpty) return null;
  for (final r in renditions) {
    if (r.isDefault) return r;
  }
  for (final r in renditions) {
    if (r.isAutoSelect) return r;
  }
  return renditions.first;
}

/// Parses an HLS media playlist, preserving `#EXT-X-MEDIA-SEQUENCE`,
/// `#EXT-X-MAP` initialization segments, `#EXT-X-KEY` rotation, and byte ranges.
@visibleForTesting
HlsMediaParseResult parseHlsMediaPlaylist(
  String playlistContent,
  String baseUrl,
) {
  final lines = LineSplitter.split(playlistContent).toList();
  final baseUri = Uri.parse(baseUrl);
  final segments = <HlsPlaylistSegment>[];

  int mediaSequence = 0;
  String? keyUrl;
  String? ivHex;
  HlsInitMap? currentMap;
  String? pendingByteRange;
  int nextByteRangeOffset = 0;
  double pendingDuration = 0.0;

  for (final line in lines) {
    final trim = line.trim();
    if (trim.isEmpty) continue;

    if (trim.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
      mediaSequence =
          int.tryParse(
            trim.substring('#EXT-X-MEDIA-SEQUENCE:'.length).trim(),
          ) ??
          0;
    } else if (trim.startsWith('#EXTINF:')) {
      pendingDuration =
          double.tryParse(trim.substring(8).split(',').first) ?? 0.0;
    } else if (trim.startsWith('#EXT-X-MAP:')) {
      final attrs = _parseHlsAttributes(trim.substring('#EXT-X-MAP:'.length));
      final mapUri = attrs['URI']?.trim() ?? '';
      if (mapUri.isNotEmpty) {
        currentMap = HlsInitMap(
          url: baseUri.resolve(mapUri).toString(),
          byteRange: attrs['BYTERANGE']?.trim(),
        );
      }
    } else if (trim.startsWith('#EXT-X-KEY:')) {
      final attrs = _parseHlsAttributes(trim.substring('#EXT-X-KEY:'.length));
      final method = attrs['METHOD']?.toUpperCase() ?? '';
      if (method == 'NONE') {
        keyUrl = null;
        ivHex = null;
      } else {
        final rawKeyUri = attrs['URI']?.trim();
        if (rawKeyUri != null && rawKeyUri.isNotEmpty) {
          keyUrl = baseUri.resolve(rawKeyUri).toString();
        }
        ivHex = attrs['IV']?.trim();
      }
    } else if (trim.startsWith('#EXT-X-BYTERANGE:')) {
      final rawRange = trim.substring('#EXT-X-BYTERANGE:'.length).trim();
      final parts = rawRange.split('@');
      final length = int.tryParse(parts.first);
      if (length != null) {
        final offset =
            parts.length > 1
                ? int.tryParse(parts[1]) ?? nextByteRangeOffset
                : nextByteRangeOffset;
        pendingByteRange = '$length@$offset';
        nextByteRangeOffset = offset + length;
      }
    } else if (!trim.startsWith('#')) {
      final index = segments.length;
      segments.add(
        HlsPlaylistSegment(
          url: baseUri.resolve(trim).toString(),
          keyUrl: keyUrl,
          explicitIvHex: ivHex,
          index: index,
          sequenceNumber: mediaSequence + index,
          duration: pendingDuration,
          initMap: currentMap,
          byteRange: pendingByteRange,
        ),
      );
      pendingDuration = 0.0;
      pendingByteRange = null;
    }
  }

  return HlsMediaParseResult(mediaSequence: mediaSequence, segments: segments);
}

Future<Uint8List?> _fetchSegmentBytes(
  String url,
  Map<String, String> headers,
  http.Client client, {
  String? byteRange,
}) async {
  if (byteRange == null || byteRange.isEmpty) {
    return _fetch(url, headers, client);
  }
  final parts = byteRange.split('@');
  final length = int.tryParse(parts.first);
  final offset = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  if (length == null || length <= 0) {
    return _fetch(url, headers, client);
  }

  final rangeHeaders = <String, String>{
    ...headers,
    'Range': 'bytes=$offset-${offset + length - 1}',
  };
  for (int i = 0; i < 3; i++) {
    try {
      final res = await client
          .get(Uri.parse(url), headers: rangeHeaders)
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 206) {
        return res.bodyBytes;
      }
      if (res.statusCode == 200) {
        final full = res.bodyBytes;
        if (offset < full.length) {
          final end =
              (offset + length) <= full.length ? offset + length : full.length;
          return Uint8List.sublistView(full, offset, end);
        }
        return full;
      }
    } catch (_) {}
    if (i < 2) {
      await Future.delayed(Duration(milliseconds: 250 * (i + 1)));
    }
  }
  return null;
}

Future<Uint8List?> _fetch(
  String url,
  Map<dynamic, dynamic> headers,
  http.Client client,
) async {
  final clean = DownloadService.stripInternalHeaders(headers);
  for (int i = 0; i < 3; i++) {
    try {
      final res = await client
          .get(Uri.parse(url), headers: clean)
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200 || res.statusCode == 206) {
        return res.bodyBytes;
      }
    } catch (_) {}
    if (i < 2) {
      await Future.delayed(Duration(milliseconds: 250 * (i + 1)));
    }
  }
  return null;
}

Uint8List _decrypt(Uint8List bytes, Uint8List key, Uint8List? iv, int seq) {
  final effectiveIV = iv ?? _seqToIV(seq);
  final encrypter = Encrypter(AES(Key(key), mode: AESMode.cbc));
  return Uint8List.fromList(
    encrypter.decryptBytes(Encrypted(bytes), iv: IV(effectiveIV)),
  );
}

Uint8List _seqToIV(int seq) {
  final iv = Uint8List(16);
  for (int i = 15; i >= 0; i--) {
    iv[i] = (seq >> (8 * (15 - i))) & 0xFF;
  }
  return iv;
}

Uint8List _hexToBytes(String hex) {
  hex = hex.replaceAll('0x', '');
  if (hex.length % 2 != 0) hex = '0$hex';
  return Uint8List.fromList(
    List.generate(
      hex.length ~/ 2,
      (i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16),
    ),
  );
}

class _Throttler {
  final int limitKBps;
  int _bytesTransferred = 0;
  final DateTime _startTime = DateTime.now();

  _Throttler(this.limitKBps);

  Future<void> throttle(int newBytes) async {
    if (limitKBps <= 0) return;

    _bytesTransferred += newBytes;
    final elapsedMs = DateTime.now().difference(_startTime).inMilliseconds;
    if (elapsedMs == 0) return;

    final expectedMs = (_bytesTransferred / (limitKBps * 1024)) * 1000;

    if (expectedMs > elapsedMs) {
      final waitMs = (expectedMs - elapsedMs).toInt();
      if (waitMs > 10) {
        await Future.delayed(Duration(milliseconds: waitMs));
      }
    }
  }
}
