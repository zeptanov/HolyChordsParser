import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/core/formatter.dart';
import 'package:holychords_parser/core/song.dart';
import 'package:holychords_parser/services/holy_client.dart';

/// Живой тест: тянет настоящие песни с holychords.pro.
/// Запуск: `flutter test test/live_test.dart --dart-define=LIVE=1`.
void main() {
  const enabled = String.fromEnvironment('LIVE');
  const ids = String.fromEnvironment('IDS');
  if (enabled.isEmpty) return;

  test('живой разбор holychords', () async {
    final list = ids.isEmpty
        ? <int>[
            14660,
            29444,
            17087,
            7666,
            84027,
            49917,
            9151,
            752,
            12811,
            37665,
            68766,
            4764,
            33095,
            104,
            12412,
            46976,
            41145,
            4745,
            42844,
            3852,
            1962,
          ]
        : ids.split(',').map(int.parse).toList();

    final client = HolyClient();
    final problems = <String>[];
    for (final id in list) {
      try {
        final song = await client.fetch(SongRef(id));
        final res = LyricsFormatter.format(song, const ParseOptions());
        final leak = res.output
            .split('\n')
            .where((l) => LyricsFormatter.isChordLine(l))
            .toList();
        final bad = <String>[];
        if (song.title.isEmpty) bad.add('пустой title');
        if (song.artist.isEmpty) bad.add('пустой artist');
        if (res.output.isEmpty) bad.add('пустой вывод');
        if (leak.isNotEmpty) bad.add('аккорды в выводе: ${leak.first}');
        if (song.chordsProtected) bad.add('аккорды не получены (только текст)');
        final heads = res.sections
            .map((s) => s.label)
            .where((l) => l.isNotEmpty)
            .join(' | ');
        // ignore: avoid_print
        print(
          '$id ${bad.isEmpty ? 'OK ' : 'WARN'} '
          '«${song.title}» — ${song.artist} '
          '| секций ${res.stats.sectionsAfter} | дублей ${res.stats.removedBlocks} '
          '| $heads${bad.isEmpty ? '' : ' | ${bad.join('; ')}'}',
        );
        if (bad.isNotEmpty) problems.add('$id: ${bad.join('; ')}');
        // import 'dart:io' не нужен: можно смотреть и «сырой» текст по флагу
        const dump = String.fromEnvironment('DUMP');
        if (dump == '$id') {
          // ignore: avoid_print
          print('--- RAW ---\n${song.rawText}\n--- OUT ---\n${res.output}');
        }
      } catch (e) {
        // ignore: avoid_print
        print('$id FAIL: $e');
        problems.add('$id: $e');
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    client.close();
    expect(problems, isEmpty, reason: problems.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
