import 'package:ani_dash/core/models/anime/source_model.dart';
import 'package:ani_dash/features/watch/view_model/episode_stream_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('offline playback never inherits online quality or source URLs', () {
    final state = EpisodeDataState.local(
      episode: 7,
      subtitles: [Subtitle(lang: 'None'), Subtitle(lang: 'English')],
      autoEnableSubtitles: true,
    );

    expect(state.selectedEpisode, 7);
    expect(state.selectedSubtitleIdx, 1);
    expect(state.sources, isEmpty);
    expect(state.qualityOptions, isEmpty);
    expect(state.servers, isEmpty);
    expect(state.headers, isNull);
    expect(state.activeProviderKey, isNull);
  });
}
