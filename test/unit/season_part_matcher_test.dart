import 'package:flutter_test/flutter_test.dart';
import 'package:ani_dash/helpers/matcher.dart';

class _Entry {
  final String id;
  final String name;

  _Entry(this.id, this.name);
}

List<({_Entry result, double similarity})> _match(
  List<String> names,
  String title, {
  String? guardTitle,
  double minThreshold = 0.1,
}) {
  return getBestMatches<_Entry>(
    results: [for (var i = 0; i < names.length; i++) _Entry('$i', names[i])],
    title: title,
    nameSelector: (r) => r.name,
    idSelector: (r) => r.id,
    guardTitle: guardTitle,
    minThreshold: minThreshold,
  );
}

void main() {
  const catalogue = [
    'Dr. Stone',
    'Dr. Stone: Stone Wars',
    'Dr. Stone: Ryusui',
    'Dr. Stone: New World',
    'Dr. Stone: New World Part 2',
    'Dr. Stone: Science Future',
    'Dr. Stone: Science Future Part 2',
    'Dr. Stone: Science Future Part 3',
  ];
  const fullTitle = 'Dr. STONE: SCIENCE FUTURE Part 2';

  group('season / part matching', () {
    test('full title only accepts the matching part', () {
      final matches = _match(catalogue, fullTitle);
      expect(matches, isNotEmpty);
      expect(matches.first.result.name, 'Dr. Stone: Science Future Part 2');
      expect(
        matches.map((m) => m.result.name),
        isNot(contains('Dr. Stone: Science Future')),
      );
      expect(matches.map((m) => m.result.name), isNot(contains('Dr. Stone')));
    });

    test('shortened search variant cannot fall back to season 1', () {
      // Unguarded, the bare franchise name is an exact (1.2) match.
      final unguarded = _match(catalogue, 'Dr. Stone');
      expect(unguarded.first.result.name, 'Dr. Stone');

      final guarded = _match(catalogue, 'Dr. Stone', guardTitle: fullTitle);
      final names = guarded.map((m) => m.result.name).toList();
      expect(names, isNot(contains('Dr. Stone')));
      expect(names, isNot(contains('Dr. Stone: Stone Wars')));
      expect(names, isNot(contains('Dr. Stone: Science Future')));
      expect(
        guarded.every((m) => m.similarity < 0.75),
        isTrue,
        reason: 'a shortened variant must never count as high confidence',
      );
    });

    test('part 1 title does not accept part 2', () {
      final matches = _match(catalogue, 'Dr. STONE: SCIENCE FUTURE');
      expect(matches.first.result.name, 'Dr. Stone: Science Future');
      expect(
        matches.map((m) => m.result.name),
        isNot(contains('Dr. Stone: Science Future Part 2')),
      );
    });

    test('a different arc with the same part number is penalised', () {
      final matches = _match(
        catalogue,
        'Dr. Stone',
        guardTitle: fullTitle,
        minThreshold: 0.4,
      );
      expect(
        matches.map((m) => m.result.name),
        isNot(contains('Dr. Stone: New World Part 2')),
      );
    });

    test('cour and ordinal spellings are treated as parts', () {
      final matches = _match([
        'Example Anime Second Season Cour 2',
        'Example Anime Season 2',
      ], 'Example Anime Season 2 Part 2');
      expect(matches.length, 1);
      expect(matches.first.result.name, 'Example Anime Second Season Cour 2');
    });

    test('part number is not mistaken for a season number', () {
      final matches = _match([
        'Attack on Titan: The Final Season',
        'Attack on Titan: The Final Season Part 2',
        'Attack on Titan',
      ], 'Attack on Titan: The Final Season Part 2');
      expect(matches.length, 1);
      expect(
        matches.first.result.name,
        'Attack on Titan: The Final Season Part 2',
      );
    });

    test('unqualified title can still resolve a sequel season entry', () {
      final matches = _match([
        'Re:ZERO -Starting Life in Another World- Season 2',
      ], 'Re:ZERO -Starting Life in Another World-');
      expect(matches, isNotEmpty);
    });
  });

  group('saved match helpers', () {
    test('titleHasSeasonMarker', () {
      expect(titleHasSeasonMarker('Dr. STONE: SCIENCE FUTURE Part 2'), isTrue);
      expect(titleHasSeasonMarker('Mob Psycho 100 Season 3'), isTrue);
      expect(titleHasSeasonMarker('Dr. Stone'), isFalse);
      expect(titleHasSeasonMarker('Naruto Season 1'), isFalse);
    });

    test('titlesAreSeasonCompatible', () {
      expect(
        titlesAreSeasonCompatible(
          'Dr. STONE: SCIENCE FUTURE Part 2',
          'Dr. Stone',
        ),
        isFalse,
      );
      expect(
        titlesAreSeasonCompatible(
          'Dr. STONE: SCIENCE FUTURE Part 2',
          'Dr. Stone: Science Future Part 2 (Hindi Dub)',
        ),
        isTrue,
      );
      expect(titlesAreSeasonCompatible('Dr. Stone', 'Any Other Title'), isTrue);
    });
  });
}
