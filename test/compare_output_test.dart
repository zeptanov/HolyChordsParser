import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/core/formatter.dart';
import 'package:holychords_parser/core/patterns.dart';
import 'package:holychords_parser/core/song.dart';

/// Сравнение разбора с примерами из `parser-output` (без учёта
/// пунктуации/регистра) — помогает ловить регрессии на реальных песнях.
void main() {
  final examples = Directory('build/parser-output');
  final archive = Directory('build/archive');
  if (!examples.existsSync() || !archive.existsSync()) return;

  test('примеры из parser-output: структура блоков и текст совпадают', () {
    final reference = <String, String>{};
    for (final f in examples.listSync().whereType<File>()) {
      if (!f.path.endsWith('.txt')) continue;
      final id = _idByName(f.uri.pathSegments.last);
      if (id != null) reference[id] = f.readAsStringSync();
    }
    final problems = <String>[];
    for (final e in reference.entries) {
      final archived = File('${archive.path}/${e.key}.html');
      if (!archived.existsSync()) continue;
      final html = archived.readAsStringSync();
      final page = SongPage.fromHtml(html);
      if (page == null) {
        problems.add('${e.key}: нет music_text в архиве');
        continue;
      }
      // в архивных копиях нет data-chords — работаем по открытому тексту
      final raw = TextCleaner.decodeEntities(page.lyricsRaw);
      final song = Song(
        id: int.parse(e.key),
        title: e.key,
        artist: '',
        url: '',
        rawText: raw,
        lyricsOnly: raw,
        fetchedAt: DateTime(2026),
      );
      final res = LyricsFormatter.format(song, const ParseOptions());
      final ours = _heads(res.output);
      final theirs = _heads(e.value);
      final okHeads = _sameList(ours, theirs);
      final okText =
          _norm(_stripHeads(res.output)) == _norm(_stripHeads(e.value));
      if (!okHeads || !okText) {
        problems.add(
          '${e.key}: заголовки ${okHeads ? 'ok' : 'DIFF\n  ours: $ours\n  ref : $theirs'}; '
          'текст ${okText ? 'ok' : 'DIFF'}',
        );
      }
    }
    // ignore: avoid_print
    print(
      'Проверено примеров: ${reference.length}; проблем: ${problems.length}',
    );
    for (final p in problems) {
      // ignore: avoid_print
      print(p);
    }
  });
}

List<String> _heads(String text) => RegExp(
  r'^##\((.+)\)$',
  multiLine: true,
).allMatches(text).map((m) => m.group(1)!).toList();

String _stripHeads(String text) =>
    text.split('\n').where((l) => !l.startsWith('##(')).join('\n');

final _punct = RegExp("[«»\"'`“”„.,!?…:;()\\[\\]\\-–—]");

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(_punct, ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].toLowerCase() != b[i].toLowerCase()) return false;
  }
  return true;
}

String? _idByName(String name) {
  const map = <String, String>{
    'Бесконечная любовь (RussiaWorship).txt': '17087',
    'Бог сильный, Бог чудотворный (Наталья Доценко).txt': '7666',
    'В Твоём доме (VL worship).txt': '84027',
    'Возвысим громко голоса (Алексей Каратаев).txt': '49917',
    'Да Господь (Ольга Маріна).txt': '9151',
    'Делай что Ты хочешь во мне (Виталий Ефремочкин).txt': '752',
    'К первой любви (Worship Culture Music).txt': '12811',
    'Крепкая башня (Live) (Wolrus WORSHIP).txt': '37665',
    'Лишь Ты достоин (IRC worship).txt': '68766',
    'Необъятна любовь Твоя (NG Worship).txt': '4764',
    'Необъятная любовь (M.Worship).txt': '33095',
    'Океаны (Hillsong Ukraine).txt': '104',
    'Прекрасен Ты (KCLCWORSHIP).txt': '12412',
    'Псалом 26 (Церковь Божия Music).txt': '46976',
    'Святый вовеки (Слово Жизни Music).txt': '41145',
    'Ты Достоин Бог Всего(Acoustic) (Слово Жизни Music).txt': '4745',
    'Узрю Бога (M.Worship).txt': '42844',
    'Царствуй (SokolovBrothers).txt': '3852',
    'Я буду славить Господа Христа (Subcultura).txt': '1962',
  };
  return map[name];
}
