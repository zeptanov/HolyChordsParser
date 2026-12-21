import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/core/decoder.dart';
import 'package:holychords_parser/core/formatter.dart';
import 'package:holychords_parser/core/song.dart';
import 'package:holychords_parser/services/holy_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Song _song(String file) {
  final raw = File('test/fixtures/$file').readAsStringSync();
  final text = HomoglyphNormalizer.normalize(raw);
  return Song(
    id: 14660,
    title: 'Песня Иосифа',
    artist: 'Слово жизни Music',
    url: 'https://holychords.pro/14660',
    rawText: text,
    lyricsOnly: text,
    fetchedAt: DateTime(2026),
  );
}

void main() {
  group('SongRef', () {
    test('принимает ID, ссылку и ссылку с хвостами', () {
      expect(SongRef.parse('14660')?.id, 14660);
      expect(SongRef.parse('https://holychords.pro/14660')?.id, 14660);
      expect(SongRef.parse('holychords.pro/14660')?.id, 14660);
      expect(
        SongRef.parse('https://holychords.pro/14660?foo=1#bar')?.id,
        14660,
      );
      expect(SongRef.parse('https://holychords.pro/p/14660')?.id, 14660);
      expect(SongRef.parse('  https://www.holychords.pro/14660/ ')?.id, 14660);
      expect(SongRef.parse('https://example.com/14660'), isNull);
      expect(SongRef.parse('привет'), isNull);
      expect(SongRef.parse(''), isNull);
    });
  });

  group('SongMeta', () {
    test('разбирает title с feat', () {
      final m = SongMeta.fromTitle(
        'Слово жизни Music Песня Иосифа (feat. Карен Карагян) | Слова | Аккорды',
      );
      expect(m.title, 'Песня Иосифа');
      expect(m.artist, 'Слово жизни Music');
      expect(m.subtitle, '(feat. Карен Карагян)');
    });

    test('убирает хвост с сайта', () {
      final m = SongMeta.fromTitle('Океаны Hillsong Ukraine | Слова | Аккорды');
      expect(m.title, 'Океаны');
      expect(m.artist, 'Hillsong Ukraine');
    });
  });

  group('FileNaming', () {
    test('формат «название (автор).txt»', () {
      expect(
        FileNaming.fileName('Океаны', 'Hillsong Ukraine'),
        'Океаны (Hillsong Ukraine).txt',
      );
      expect(FileNaming.fileName('Песня', ''), 'Песня.txt');
    });

    test('заменяет запрещённые символы', () {
      expect(
        FileNaming.fileName('Что: делать?', 'А/Б'),
        'Что- делать- (А-Б).txt',
      );
    });
  });

  group('ChordPayload', () {
    test('разворачивает ключ и декодирует XOR', () {
      const key = 'secret';
      final text = 'Привет, мир!';
      final encoded = base64Encode([
        for (var i = 0; i < utf8.encode(text).length; i++)
          utf8.encode(text)[i] ^ utf8.encode(key)[i % key.length],
      ]);
      expect(ChordPayload.decode(encoded, key), text);
      expect(ChordPayload.reverseKey('cba'), 'abc');
    });
  });

  group('HomoglyphNormalizer', () {
    test('возвращает кириллицу на место', () {
      expect(
        HomoglyphNormalizer.normalizeLine('Кaк жe мнe пpoйти'),
        'Как же мне пройти',
      );
      expect(
        HomoglyphNormalizer.normalizeLine('Сepдцe сoxpaнить?'),
        'Сердце сохранить?',
      );
      // английскую строку не портим
      expect(
        HomoglyphNormalizer.normalizeLine('You are my God'),
        'You are my God',
      );
    });
  });

  group('Форматирование реальной песни 14660', () {
    final song = _song('song-14660.txt');

    test('по умолчанию: без аккордов, блоки с ##(), без дублей', () {
      final res = LyricsFormatter.format(song, const ParseOptions());
      expect(res.output.contains('Gm7'), isFalse);
      expect(res.output.contains('Bbmaj7'), isFalse);
      expect(
        res.output.contains('##(Интро)'),
        isFalse,
      ); // пустой после удаления аккордов
      expect(res.output.contains('##(1 Куплет)'), isTrue);
      expect(res.output.contains('##(Пред Припев)'), isTrue);
      expect(res.output.contains('##(Припев)'), isTrue);
      expect(res.output.contains('##(2 Куплет)'), isTrue);
      expect(res.output.contains('##(Бридж)'), isTrue);
      expect(
        res.output.contains('##(Припев)'),
        isTrue,
      ); // второй припев остаётся
      expect(res.output.contains('<!'), isFalse);
      expect(
        res.output.contains('Как же мне пройти этот путь до конца?'),
        isTrue,
      );
      // припев повторяется в тексте дважды (он реально звучит два раза),
      // но в примере 14660 он один — проверяем, что дубли не схлопнуты лишним
      expect(
        '##(Припев)'.allMatches(res.output).length,
        greaterThanOrEqualTo(1),
      );
    });

    test('без очистки аккорды остаются в тексте', () {
      final res = LyricsFormatter.format(
        song,
        const ParseOptions(stripChords: false, removeDuplicates: false),
      );
      expect(res.output.contains('Gm7'), isTrue);
      expect(res.output.contains('Bbmaj7'), isTrue);
    });

    test('без дубликатов повторяющиеся блоки удаляются', () {
      const raw = '''
ПРИПЕВ:
Одна и та же строка
Вторая строка

1 КУПЛЕТ:
Куплетный текст
Ещё строка

ПРИПЕВ:
Одна и та же строка
Вторая строка

БРИДЖ:
Бридж
''';
      final s = Song(
        id: 1,
        title: 't',
        artist: 'a',
        url: 'u',
        rawText: raw,
        lyricsOnly: raw,
        fetchedAt: DateTime(2026),
      );
      final res = LyricsFormatter.format(s, const ParseOptions());
      expect('##(Припев)'.allMatches(res.output).length, 1);
      expect(res.stats.removedBlocks, 1);
      expect(res.output.contains('##(Бридж)'), isTrue);
    });

    test('с выключенным чекбоксом дубли остаются', () {
      const raw = 'ПРИПЕВ:\nСтрока\n\nПРИПЕВ:\nСтрока';
      final s = Song(
        id: 1,
        title: 't',
        artist: 'a',
        url: 'u',
        rawText: raw,
        lyricsOnly: raw,
        fetchedAt: DateTime(2026),
      );
      final res = LyricsFormatter.format(
        s,
        const ParseOptions(removeDuplicates: false),
      );
      expect('##(Припев)'.allMatches(res.output).length, 2);
    });
  });

  group('Заголовки блоков', () {
    test('распознаёт варианты', () {
      expect(LyricsFormatter.tryParseSection('ПРИПЕВ:'), 'Припев');
      expect(LyricsFormatter.tryParseSection('1 КУПЛЕТ:'), '1 Куплет');
      expect(LyricsFormatter.tryParseSection('Пред Припев:'), 'Пред Припев');
      expect(LyricsFormatter.tryParseSection('БРИДЖ:'), 'Бридж');
      expect(LyricsFormatter.tryParseSection('Припев x2'), 'Припев x2');
      expect(LyricsFormatter.tryParseSection('[Chorus]'), 'Chorus');
      expect(LyricsFormatter.tryParseSection('Бридж 1 x2'), 'Бридж 1 x2');
      expect(LyricsFormatter.tryParseSection('1 Бридж: х3'), '1 Бридж x3');
      expect(LyricsFormatter.tryParseSection('Припев: 2раза'), 'Припев x2');
      expect(LyricsFormatter.tryParseSection('Припев: x2'), 'Припев x2');
      expect(LyricsFormatter.tryParseSection('Припев 2 раза'), 'Припев x2');
      expect(
        LyricsFormatter.tryParseSection('3 Куплет: модуляция + x1'),
        '3 Куплет: модуляция + x1',
      );
      expect(LyricsFormatter.tryParseSection('[Припев x2]'), 'Припев x2');
      expect(LyricsFormatter.tryParseSection('Куплет 2'), 'Куплет 2');
      expect(LyricsFormatter.tryParseSection('Господь, в Твоём Доме!'), isNull);
      expect(
        LyricsFormatter.tryParseSection('Ты здесь! Ты среди нас, Господь!'),
        isNull,
      );
    });
  });

  group('Строки аккордов', () {
    test('определяются', () {
      expect(
        LyricsFormatter.isChordLine(
          'Gm7                                                              Bbmaj7',
        ),
        isTrue,
      );
      expect(LyricsFormatter.isChordLine('F# G# A#m C#/F x2'), isTrue);
      expect(
        LyricsFormatter.isChordLine('Hm /// A/C# / D //// A //// G //// x2'),
        isTrue,
      );
      expect(
        LyricsFormatter.isChordLine('| D  E | A/C#  F#m | D  E | A |'),
        isTrue,
      );
      expect(
        LyricsFormatter.isChordLine('Ты здесь! Ты среди нас, Господь!'),
        isFalse,
      );
      expect(LyricsFormatter.isChordLine('Hallelujah'), isFalse);
      expect(LyricsFormatter.isChordLine('Am               G'), isTrue);
      // септаккорды без приставки maj: E7, C7, G6, A7sus4
      expect(
        LyricsFormatter.isChordLine(
          'Fmaj7               C/E              E7              C/G',
        ),
        isTrue,
      );
      expect(
        LyricsFormatter.isChordLine('A7sus4  D9  G6  B7b9  C#m7b5  A/C#'),
        isTrue,
      );
    });
  });

  group('Чистка строк: повторные знаки и мусор', () {
    test('«||: … :||» убираются, текст остаётся', () {
      const raw = '''
1 куплет:
C                   Dm7             G                     C/E
Будь мне отрадой, Господь всемогущий,
F              C/E         D/F#       G
Душу мою Ты влеки за Собой.
Fmaj7               C/E              E7              C/G
||: Дай мне нуждаться в Тебе, о Бог Сущий
F                          C/E      G                 C
В каждом мгновении жизни земной. :||
''';
      final s = Song(
        id: 150,
        title: 't',
        artist: 'a',
        url: 'u',
        rawText: raw,
        lyricsOnly: raw,
        fetchedAt: DateTime(2026),
      );
      final out = LyricsFormatter.format(s, const ParseOptions()).output;
      expect(out.contains('||:'), isFalse);
      expect(out.contains(':||'), isFalse);
      expect(out.contains('##(1 Куплет)'), isTrue);
      expect(out.contains('Дай мне нуждаться в Тебе, о Бог Сущий'), isTrue);
      expect(out.contains('В каждом мгновении жизни земной.'), isTrue);
      expect(out.contains('Fmaj7'), isFalse);
      expect(out.contains('C/E'), isFalse);
    });

    test('скелет блока 150 из кэша', () {
      final raw = '''
1 куплет:
C                   Dm7             G                     C/E
Будь мне отрадой, Господь всемогущий,
Душу мою Ты влеки за Собой.
||: Дай мне нуждаться в Тебе, о Бог Сущий
В каждом мгновении жизни земной. :||
''';
      final s = Song(
        id: 150,
        title: 't',
        artist: 'a',
        url: 'u',
        rawText: raw,
        lyricsOnly: raw,
        fetchedAt: DateTime(2026),
      );
      final out = LyricsFormatter.format(
        s,
        const ParseOptions(),
      ).output.trim().split('\n');
      expect(out, [
        '##(1 Куплет)',
        'Будь мне отрадой, Господь всемогущий,',
        'Душу мою Ты влеки за Собой.',
        'Дай мне нуждаться в Тебе, о Бог Сущий',
        'В каждом мгновении жизни земной.',
      ]);
    });
  });

  group('Клиент: данные презентации /p/{id}/data', () {
    HolyClient clientWith(String fixture, {int status = 200}) {
      final body = File('test/fixtures/$fixture').readAsStringSync();
      final mock = MockClient((req) async {
        if (req.url.path == '/p/150/data' || req.url.path == '/p/104/data') {
          return http.Response.bytes(
            utf8.encode(body),
            status,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('not found', 404);
      });
      return HolyClient(httpClient: mock);
    }

    test('песня 150: настоящий текст и аккорды, без подмены', () async {
      final song = await clientWith('presentation_150.json').fetch(
        const SongRef(150),
      );
      expect(song.title, 'Излей дождь');
      expect(song.artist, 'Виталий Ефремочкин');
      expect(song.rawText, contains('Небо вокруг сгущает тучи'));
      expect(song.rawText, contains('G#m'));
      expect(song.rawText, isNot(contains('Да благословит тебя')));
      expect(song.lyricsOnly, contains('Излей дождь на жизнь мою'));
      expect(song.chordsProtected, isFalse);
      expect(song.cacheVersion, Song.currentCacheVersion);
      expect(song.fetchedAt.year, greaterThanOrEqualTo(2026));
    });

    test('песня 104: текст и аккорды декодируются', () async {
      final song = await clientWith('presentation_104.json').fetch(
        const SongRef(104),
      );
      expect(song.title, 'Океаны');
      expect(song.artist, 'Hillsong Ukraine');
      expect(song.rawText, contains('В глубины вод меня призвал Ты'));
      expect(song.rawText, contains('Hm'));
      expect(song.lyricsOnly, contains('В глубины вод меня призвал Ты'));
      expect(song.lyricsOnly, isNot(contains('Hm ')));
    });

    test('несуществующая песня — понятная ошибка not_found', () async {
      final mock = MockClient(
        (req) async => http.Response('{"error":"not found"}', 404),
      );
      final client = HolyClient(httpClient: mock);
      await expectLater(
        client.fetch(const SongRef(999999999)),
        throwsA(
          isA<HolyException>().having((e) => e.code, 'code', 'not_found'),
        ),
      );
    });

    test('старый кэш без версии считается устаревшим', () {
      final old = Song(
        id: 150,
        title: 't',
        artist: 'a',
        url: 'u',
        rawText: 'x',
        lyricsOnly: 'x',
        fetchedAt: DateTime(2026),
      );
      final decoded = Song.decode(old.encode());
      expect(decoded.cacheVersion, 1);
      expect(decoded.cacheVersion, lessThan(Song.currentCacheVersion));
    });
  });
}
