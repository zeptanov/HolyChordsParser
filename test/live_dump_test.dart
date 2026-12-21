import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/core/formatter.dart';
import 'package:holychords_parser/core/song.dart';
import 'package:holychords_parser/services/holy_client.dart';

/// Отладочная выгрузка: полностью сырой текст с аккордами для выбранных ID.
/// `flutter test test/live_dump_test.dart --dart-define=LIVE=1 --dart-define=IDS=17087,7666`
void main() {
  const enabled = String.fromEnvironment('LIVE');
  if (enabled.isEmpty) return;

  test('дамп сырого текста', () async {
    const ids = String.fromEnvironment('IDS');
    final list = ids
        .split(',')
        .where((e) => e.isNotEmpty)
        .map(int.parse)
        .toList();
    final client = HolyClient();
    Directory('build/raw').createSync(recursive: true);
    for (final id in list) {
      final song = await client.fetch(SongRef(id));
      File('build/raw/$id.raw.txt').writeAsStringSync(song.rawText);
      File('build/raw/$id.lyrics.txt').writeAsStringSync(song.lyricsOnly);
      final res = LyricsFormatter.format(song, const ParseOptions());
      File('build/raw/$id.out.txt').writeAsStringSync(res.output);
      // ignore: avoid_print
      print(
        '$id dumped: ${song.title} — ${song.artist} (raw ${song.rawText.length} chars)',
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    client.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
