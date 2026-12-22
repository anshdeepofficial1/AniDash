import 'dart:math';

/// Explicit season / cour ("part") markers found in a normalized title.
class _SeasonInfo {
  final int? season;
  final int? part;

  const _SeasonInfo(this.season, this.part);

  factory _SeasonInfo.fromNormalized(String normalized) =>
      _SeasonInfo(_extractSeason(normalized), _extractPart(normalized));
}

/// Filters and sorts provider search results by similarity score.
///
/// [guardTitle] is the complete title the caller is really looking for. Search
/// code often probes shortened variants of a title ("Dr. Stone" instead of
/// "Dr. Stone: Science Future Part 2") so that a catalogue search returns
/// something at all. Those variants no longer carry the season / part marker,
/// so scoring them on their own happily accepts the first season (or part 1)
/// with a perfect score and playback opens the wrong episodes. When
/// [guardTitle] is given, its season / part markers decide whether a result is
/// allowed at all, while [title] still drives the similarity score.
List<({T result, double similarity})> getBestMatches<T>({
  required List<T> results,
  required String title,
  required String? Function(T r) nameSelector,
  required String? Function(T r) idSelector,
  double minThreshold = 0.1,
  String? guardTitle,
}) {
  final normalizedQuery = _normalize(title);
  final queryTokens = _tokenize(normalizedQuery);
  final normalizedGuard =
      guardTitle == null ? normalizedQuery : _normalize(guardTitle);
  final gate = _SeasonInfo.fromNormalized(normalizedGuard);
  final guardTokens =
      guardTitle == null ? queryTokens : _tokenize(normalizedGuard);

  return results
      .where((r) => nameSelector(r) != null && idSelector(r) != null)
      .map((r) {
        final targetName = nameSelector(r)!;
        final normalizedTarget = _normalize(targetName);
        final targetTokens = _tokenize(normalizedTarget);
        final targetInfo = _SeasonInfo.fromNormalized(normalizedTarget);

        final score = _calculateHybridScore(
          normalizedQuery,
          normalizedTarget,
          queryTokens,
          targetTokens,
          guardTokens,
          gate,
          targetInfo,
        );

        return (result: r, similarity: score);
      })
      .where((p) => p.similarity > minThreshold)
      .toList()
    ..sort((a, b) => b.similarity.compareTo(a.similarity));
}

/// Whether [candidate] contradicts an explicit season / part marker in
/// [expected]. Titles without markers never conflict. This is a cheap sanity
/// check for previously saved source matches; it deliberately ignores every
/// other kind of difference (language, subtitle, punctuation).
bool titlesAreSeasonCompatible(String expected, String candidate) {
  return !_hasSeasonConflict(
    _SeasonInfo.fromNormalized(_normalize(expected)),
    _SeasonInfo.fromNormalized(_normalize(candidate)),
  );
}

/// Whether [title] names a later season or a cour / part, i.e. whether a bare
/// franchise entry would be the wrong release for it.
bool titleHasSeasonMarker(String title) {
  final info = _SeasonInfo.fromNormalized(_normalize(title));
  return (info.season != null && info.season! > 1) || info.part != null;
}

/// True when the two season / part descriptions cannot refer to the same
/// release.
bool _hasSeasonConflict(_SeasonInfo q, _SeasonInfo t) {
  final qs = q.season;
  final ts = t.season;
  final qp = q.part;
  final tp = t.part;

  // Both name a season and they differ.
  if (qs != null && ts != null && qs != ts) return true;
  // An explicit Season 1 query must not accept a later season.
  if (qs == 1 && ts != null && ts > 1) return true;
  // A Season 2+ query must not accept the base entry / Season 1.
  //
  // An unqualified query is deliberately NOT rejected against a sequel entry:
  // extensions commonly index a franchise as "Title Season 2" while AniList
  // gives the relation its base title (for example Re:ZERO).
  if (qs != null && qs > 1 && (ts == null || ts == 1)) return true;

  // Cour / part handling. A "Part 2" entry is a different set of episodes
  // from the same season's first cour, so they must never stand in for each
  // other (this used to play the previous cour's episodes).
  if (qp != null && tp != null && qp != tp) return true;
  if (qp != null && qp > 1 && tp == null) return true;
  if (tp != null && tp > 1 && qp == null) return true;

  return false;
}

/// Calculates a hybrid similarity score based on multiple factors.
double _calculateHybridScore(
  String nQuery,
  String nTarget,
  Set<String> qTokens,
  Set<String> tTokens,
  Set<String> guardTokens,
  _SeasonInfo gate,
  _SeasonInfo targetInfo,
) {
  // Season / part mismatch: never the same release.
  if (_hasSeasonConflict(gate, targetInfo)) {
    return 0.0;
  }

  // Zero / Prequel mismatch (e.g. "Jujutsu Kaisen" vs "Jujutsu Kaisen 0")
  final qHasZero = qTokens.contains('0');
  final tHasZero = tTokens.contains('0');
  if (qHasZero != tHasZero) {
    return 0.0;
  }

  // Movie / Film mismatch
  final qHasMovie = qTokens.contains('movie') || qTokens.contains('film');
  final tHasMovie = tTokens.contains('movie') || tTokens.contains('film');
  if (qHasMovie != tHasMovie && (qHasMovie || tHasMovie)) {
    return 0.0;
  }

  // Exact normalized match
  if (nQuery == nTarget) {
    return 1.2;
  }

  // Jaccard Similarity (token overlap)
  final intersection = qTokens.intersection(tTokens).length;
  final union = qTokens.union(tTokens).length;
  final jaccardScore = union == 0 ? 0.0 : intersection / union;

  // Levenshtein Similarity (edit distance)
  final levenshteinScore = _getLevenshteinSimilarity(nQuery, nTarget);

  // Substring Bonus: if one string is a substring of the other.
  double substringBonus = 0.0;
  if (nQuery.contains(nTarget) || nTarget.contains(nQuery)) {
    substringBonus = 0.1;
  }

  // Season / part Match Bonus: boost if the markers are present and match.
  double seasonBonus = 0.0;
  if (gate.season != null &&
      targetInfo.season != null &&
      gate.season == targetInfo.season) {
    seasonBonus += 0.15;
  }
  if (gate.part != null &&
      targetInfo.part != null &&
      gate.part == targetInfo.part) {
    seasonBonus += 0.1;
  }

  // Subtitle / Movie Distinctive Token Mismatch Penalty
  // e.g. "One Piece Film: Red" vs "One Piece: Stampede"
  const stopWords = {
    'the',
    'a',
    'an',
    'and',
    'or',
    'of',
    'in',
    'on',
    'at',
    'to',
    'for',
    'with',
    'movie',
    'film',
    'special',
    'ova',
    'ona',
    'tv',
    'season',
    'series',
    'part',
    'x',
    'hindi',
    'dub',
    'dubbed',
    'sub',
    'subbed',
    'dual',
    'audio',
    'multi',
    'uncensored',
    'hd',
    'full',
    'all',
    'episodes',
    'complete',
  };
  // A shortened search variant must still be judged against the complete
  // title, otherwise a different arc of the same franchise looks identical.
  final qMeaningful = guardTokens.difference(stopWords);
  final tMeaningful = tTokens.difference(stopWords);

  double subtitlePenalty = 0.0;
  if (qMeaningful.isNotEmpty && tMeaningful.isNotEmpty) {
    final missingInTarget = qMeaningful.difference(tMeaningful);
    final extraInTarget = tMeaningful.difference(qMeaningful);
    if (missingInTarget.isNotEmpty && extraInTarget.isNotEmpty) {
      // Two or more words on each side that do not appear on the other means
      // a different subtitle / arc ("Science Future" vs "New World"), not a
      // spelling variation of the same release, so weigh it much harder.
      final distinctSubtitles =
          missingInTarget.length >= 2 && extraInTarget.length >= 2;
      subtitlePenalty =
          (distinctSubtitles ? 0.9 : 0.35) *
          (missingInTarget.length + extraInTarget.length) /
          (qMeaningful.length + tMeaningful.length);
    }
  }

  // Weighted combination of scores.
  final rawScore =
      (jaccardScore * 0.7) +
      (levenshteinScore * 0.3) +
      substringBonus +
      seasonBonus -
      subtitlePenalty;

  return max(0.0, rawScore);
}

/// Normalizes the string: lowercase, roman numerals to arabic, standardizes seasons, removes special characters.
String _normalize(String input) {
  String s = input.toLowerCase();

  // Replace Roman Numerals (up to 10) using word boundaries to avoid false positives.
  final romanMap = {
    r'\bix\b': '9',
    r'\bviii\b': '8',
    r'\bvii\b': '7',
    r'\bvi\b': '6',
    r'\bv\b': '5',
    r'\biv\b': '4',
    r'\biii\b': '3',
    r'\bii\b': '2',
  };

  romanMap.forEach((regex, replacement) {
    s = s.replaceAll(RegExp(regex), replacement);
  });

  // Spelled-out ordinals ("second season", "2nd cour") -> "2nd season".
  const ordinalWords = {
    'first': '1st',
    'second': '2nd',
    'third': '3rd',
    'fourth': '4th',
    'fifth': '5th',
    'sixth': '6th',
    'seventh': '7th',
    'eighth': '8th',
    'ninth': '9th',
    'tenth': '10th',
  };
  s = s.replaceAllMapped(
    RegExp(
      r'\b(first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth)\s+(season|cour|part)\b',
    ),
    (m) => '${ordinalWords[m.group(1)]} ${m.group(2)}',
  );

  // Normalize season formats (e.g., "s4" -> "season 4", "4th season" -> "season 4").
  s = s.replaceAllMapped(RegExp(r'\bs(\d+)\b'), (m) => 'season ${m.group(1)}');
  s = s.replaceAllMapped(
    RegExp(r'\b(\d+)(?:st|nd|rd|th)?\s+season\b'),
    (m) => 'season ${m.group(1)}',
  );

  // Cour labels are "parts" for matching purposes ("cour 2", "2nd cour",
  // "2nd part" -> "part 2").
  s = s.replaceAllMapped(
    RegExp(r'\b(\d+)(?:st|nd|rd|th)\s+(?:part|cour)\b'),
    (m) => 'part ${m.group(1)}',
  );
  s = s.replaceAllMapped(
    RegExp(r'\b(?:cour|pt\.?)\s*(\d+)\b'),
    (m) => 'part ${m.group(1)}',
  );

  // Strip audio / language tags appended by extensions
  s = s.replaceAll(
    RegExp(
      r'\b(hindi|dubbed|dub|subbed|sub|dual\s+audio|dual|multi\s+audio|multi|uncensored)\b',
    ),
    ' ',
  );

  // Remove non-alphanumeric characters and collapse multiple spaces.
  s = s.replaceAllMapped(
    RegExp(r'×|[^a-z0-9\s]'),
    (m) => m[0] == '×' ? ' x ' : ' ',
  );
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Extracts unique tokens from the normalized string.
Set<String> _tokenize(String normalizedInput) {
  return normalizedInput.split(' ').where((s) => s.isNotEmpty).toSet();
}

/// Extracts a season number if explicitly present or implied at the end of the string.
int? _extractSeason(String normalizedInput) {
  // Explicit "season X" pattern.
  final match = RegExp(r'season\s+(\d+)').firstMatch(normalizedInput);
  if (match != null) {
    return int.tryParse(match.group(1)!);
  }

  // A trailing "part 2" / "episode 5" is not a season number.
  if (RegExp(
    r'\b(?:part|cour|ep|episode|vol|volume|no)\s+\d+$',
  ).hasMatch(normalizedInput)) {
    return null;
  }

  // Implicit number at the end (e.g., "My Hero Academia 4").
  // Filters out years or very large numbers to reduce false positives.
  final endNumberMatch = RegExp(r'\s+(\d+)$').firstMatch(normalizedInput);
  if (endNumberMatch != null) {
    final num = int.tryParse(endNumberMatch.group(1)!);
    if (num != null && num < 100) {
      return num;
    }
  }

  return null;
}

/// Extracts a cour / part number ("part 2", "cour 2", "2nd cour") if present.
int? _extractPart(String normalizedInput) {
  final match = RegExp(r'\bpart\s+(\d+)\b').firstMatch(normalizedInput);
  if (match == null) return null;
  final value = int.tryParse(match.group(1)!);
  return (value != null && value > 0 && value < 20) ? value : null;
}

/// Calculates Levenshtein similarity (0.0 - 1.0).
double _getLevenshteinSimilarity(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0.0;
  final distance = _levenshtein(a, b);
  return 1.0 - (distance / max(a.length, b.length));
}

/// Calculates the Levenshtein edit distance between two strings.
int _levenshtein(String s, String t) {
  if (s == t) return 0;
  if (s.isEmpty) return t.length;
  if (t.isEmpty) return s.length;

  final v0 = List<int>.filled(t.length + 1, 0);
  final v1 = List<int>.filled(t.length + 1, 0);

  for (var i = 0; i <= t.length; i++) {
    v0[i] = i;
  }

  for (var i = 0; i < s.length; i++) {
    v1[0] = i + 1;
    for (var j = 0; j < t.length; j++) {
      final cost = s[i] == t[j] ? 0 : 1;
      v1[j + 1] = min(v1[j] + 1, min(v0[j + 1] + 1, v0[j] + cost));
    }
    for (var j = 0; j < v0.length; j++) {
      v0[j] = v1[j];
    }
  }
  return v1[t.length];
}
