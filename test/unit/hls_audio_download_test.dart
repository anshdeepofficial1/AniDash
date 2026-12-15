import 'package:ani_dash/core/services/download_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HLS master playlist audio rendition parsing', () {
    test('selects matching EXT-X-MEDIA TYPE=AUDIO track for chosen variant', () {
      const masterPlaylist = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-low",NAME="English",DEFAULT=YES,URI="audio/low/index.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-hi",NAME="Japanese",LANGUAGE="ja",DEFAULT=NO,AUTOSELECT=YES,URI="audio/ja/index.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-hi",NAME="Hindi, Stereo",LANGUAGE="hi",DEFAULT=YES,AUTOSELECT=YES,URI="audio/hi/index.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,CODECS="avc1.4d401e,mp4a.40.2",AUDIO="audio-low"
video/360p/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=3200000,RESOLUTION=1920x1080,CODECS="avc1.640028,mp4a.40.2",AUDIO="audio-hi"
video/1080p/index.m3u8
''';

      final result = parseHlsMasterPlaylist(
        masterPlaylist,
        'https://cdn.example.test/streams/master.m3u8',
        targetQuality: '1080p',
      );

      expect(result, isNotNull);
      expect(
        result!.selectedVariantUrl,
        'https://cdn.example.test/streams/video/1080p/index.m3u8',
      );
      expect(
        result.selectedAudioUrl,
        'https://cdn.example.test/streams/audio/hi/index.m3u8',
      );
      expect(result.selectedAudioGroupId, 'audio-hi');
    });

    test('leaves audioUrl null when TYPE=AUDIO has no separate URI', () {
      const muxedMaster = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-0",NAME="Original",DEFAULT=YES
#EXT-X-STREAM-INF:BANDWIDTH=2400000,RESOLUTION=1280x720,CODECS="avc1.4d401f,mp4a.40.2",AUDIO="audio-0"
720p.m3u8
''';

      final result = parseHlsMasterPlaylist(
        muxedMaster,
        'https://cdn.example.test/muxed/master.m3u8',
      );

      expect(result, isNotNull);
      expect(result!.selectedVariantUrl, 'https://cdn.example.test/muxed/720p.m3u8');
      expect(result.selectedAudioUrl, isNull);
    });
  });

  group('HLS media playlist map, sequence and encryption parsing', () {
    test('tracks EXT-X-MEDIA-SEQUENCE, EXT-X-MAP and EXT-X-KEY state', () {
      const mediaPlaylist = '''
#EXTM3U
#EXT-X-TARGETDURATION:6
#EXT-X-MEDIA-SEQUENCE:42
#EXT-X-MAP:URI="init.mp4",BYTERANGE="720@0"
#EXT-X-KEY:METHOD=AES-128,URI="keys/seg.key"
#EXTINF:6.000,
seg42.m4s
#EXTINF:5.500,
#EXT-X-BYTERANGE:1024@720
seg43.m4s
#EXT-X-KEY:METHOD=NONE
#EXTINF:4.000,
seg44.m4s
''';

      final parsed = parseHlsMediaPlaylist(
        mediaPlaylist,
        'https://cdn.example.test/v/playlist.m3u8',
      );

      expect(parsed.mediaSequence, 42);
      expect(parsed.segments, hasLength(3));

      final s0 = parsed.segments[0];
      expect(s0.url, 'https://cdn.example.test/v/seg42.m4s');
      expect(s0.sequenceNumber, 42);
      expect(s0.keyUrl, 'https://cdn.example.test/v/keys/seg.key');
      expect(s0.explicitIvHex, isNull);
      expect(s0.initMap?.url, 'https://cdn.example.test/v/init.mp4');
      expect(s0.initMap?.byteRange, '720@0');

      final s1 = parsed.segments[1];
      expect(s1.sequenceNumber, 43);
      expect(s1.byteRange, '1024@720');
      expect(s1.initMap, equals(s0.initMap));

      final s2 = parsed.segments[2];
      expect(s2.sequenceNumber, 44);
      expect(s2.keyUrl, isNull);
    });
  });

  group('DownloadService internal header stripping', () {
    test('removes internal __anidash_* keys before HTTP requests', () {
      final sanitized = DownloadService.stripInternalHeaders({
        'Referer': 'https://example.test/',
        'User-Agent': 'AniDash/4.1.9',
        DownloadService.externalAudioUrlHeader:
            'https://cdn.example.test/audio.m3u8',
      });

      expect(sanitized, {
        'Referer': 'https://example.test/',
        'User-Agent': 'AniDash/4.1.9',
      });
    });
  });
}
