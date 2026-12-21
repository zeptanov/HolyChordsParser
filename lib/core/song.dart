import 'dart:convert';

import 'patterns.dart';

/// Песня, полученная с holychords.pro, вместе с «сырым» текстом.
class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.url,
    required this.rawText,
    required this.lyricsOnly,
    required this.fetchedAt,
    this.subtitle = '',
    this.chordsProtected = false,
    this.cacheVersion = 1,
  });

  /// Версия формата/источника данных, с которого получена песня.
  /// Записи старых версий считаются устаревшими и перезагружаются с сайта
  /// (раньше сайт мог отдать подменный текст).
  static const currentCacheVersion = 2;

  /// Числовой ID песни на сайте.
  final int id;

  /// Название песни (без автора).
  final String title;

  /// Исполнитель / автор.
  final String artist;

  /// Дополнительная строка, например `(feat. Карен Карагян)`.
  final String subtitle;

  /// Каноническая ссылка.
  final String url;

  /// Полный текст с аккордами (из зашифрованного ответа) либо без них.
  final String rawText;

  /// Безопасный текст без аккордов — из HTML страницы.
  final String lyricsOnly;

  /// Момент получения данных (для срока жизни кэша).
  final DateTime fetchedAt;

  /// Аккорды были защищены и не загрузились — работает только текст.
  final bool chordsProtected;

  /// Версия источника данных (см. [currentCacheVersion]).
  final int cacheVersion;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'subtitle': subtitle,
    'url': url,
    'rawText': rawText,
    'lyricsOnly': lyricsOnly,
    'fetchedAt': fetchedAt.toUtc().toIso8601String(),
    'chordsProtected': chordsProtected,
    'cacheVersion': cacheVersion,
  };

  static Song fromJson(Map<String, Object?> j) => Song(
    id: (j['id'] as num).toInt(),
    title: (j['title'] as String?) ?? '',
    artist: (j['artist'] as String?) ?? '',
    subtitle: (j['subtitle'] as String?) ?? '',
    url: (j['url'] as String?) ?? '',
    rawText: (j['rawText'] as String?) ?? '',
    lyricsOnly: (j['lyricsOnly'] as String?) ?? '',
    fetchedAt:
        DateTime.tryParse((j['fetchedAt'] as String?) ?? '')?.toLocal() ??
        DateTime.fromMillisecondsSinceEpoch(0),
    chordsProtected: (j['chordsProtected'] as bool?) ?? false,
    cacheVersion: (j['cacheVersion'] as num?)?.toInt() ?? 1,
  );

  String encode() => jsonEncode(toJson());

  static Song decode(String s) =>
      Song.fromJson(jsonDecode(s) as Map<String, Object?>);
}

/// Ссылка, введённая пользователем: принимает ID, URL, ссылку с хвостами.
class SongRef {
  const SongRef(this.id);

  final int id;

  String get url => 'https://holychords.pro/$id';

  static final _idOnly = RegExp(r'^\s*(\d{1,8})\s*$');
  static final _urlId = RegExp(r'holychords\.pro/(?:p/)?(\d{1,8})');
  static final _shortId = RegExp(r'^/(?:p/)?(\d{1,8})');
  static final _anyNumber = RegExp(r'(\d{1,8})/?$');

  static SongRef? parse(String input) {
    final s = input.trim();
    if (s.isEmpty) return null;
    final m1 = _idOnly.firstMatch(s);
    if (m1 != null) return SongRef(int.parse(m1.group(1)!));
    var cleaned = s;
    if (!cleaned.contains('://')) {
      cleaned = 'https://$cleaned';
    }
    final uri = Uri.tryParse(cleaned);
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (host.endsWith('holychords.pro') ||
        host == 'holychords.pro' ||
        host == 'www.holychords.pro') {
      final path = uri.path;
      final m = _shortId.firstMatch(path);
      if (m != null) return SongRef(int.parse(m.group(1)!));
      final seg = path.split('/').where((e) => e.isNotEmpty).toList();
      for (final part in seg) {
        if (RegExp(r'^\d{1,8}$').hasMatch(part))
          return SongRef(int.parse(part));
      }
      return null;
    }
    // пользователь вставил «голый» адрес вида holychords.pro/14660 без схемы
    final m2 = _urlId.firstMatch(s);
    if (m2 != null) return SongRef(int.parse(m2.group(1)!));
    final m3 = _anyNumber.firstMatch(s);
    if (m3 != null && s.startsWith('/'))
      return SongRef(int.parse(m3.group(1)!));
    return null;
  }

  @override
  String toString() => url;
}

/// Разобранный HTML страницы песни.
class SongPage {
  const SongPage({
    required this.musicTextHtml,
    required this.chordsUrl,
    required this.ck,
  });

  final String musicTextHtml;
  final String? chordsUrl;
  final String? ck;

  static SongPage? fromHtml(String html) {
    final m = HolyRegex.musicText.firstMatch(html);
    if (m == null) return null;
    final body = m.group(1) ?? '';
    final openTag = m.group(0)!.substring(0, m.group(0)!.indexOf('>') + 1);
    final chords = HolyRegex.dataChords.firstMatch(openTag)?.group(1);
    final ck = HolyRegex.dataCk.firstMatch(openTag)?.group(1);
    return SongPage(
      musicTextHtml: body,
      chordsUrl: chords == null ? null : TextCleaner.decodeEntities(chords),
      ck: ck,
    );
  }

  String get lyricsRaw =>
      TextCleaner.normalizeBreaks(bodyToText(musicTextHtml));

  /// HTML `<pre>` в обычный текст (без аккордов — они в `data-chord`).
  static String bodyToText(String body) {
    var s = body;
    // подсветка аккордов: <span class="chord" data-chord="Am">Am</span>
    s = s.replaceAllMapped(HolyRegex.chordSpan, (m) => m.group(1)!);
    s = s.replaceAll(HolyRegex.lineBreak, '\n');
    s = s.replaceAll(HolyRegex.blockTag, '\n');
    s = s.replaceAll(HolyRegex.anyTag, '');
    s = TextCleaner.decodeEntities(s);
    return s;
  }
}

/// Метаданные песни, извлечённые из `<title>` страницы.
class SongMeta {
  const SongMeta({
    required this.title,
    required this.artist,
    required this.subtitle,
  });

  final String title;
  final String artist;
  final String subtitle;

  static final _featBrackets = RegExp(r'^(.+)\s+\((feat\.[^)]*)\)$');

  static SongMeta fromTitle(String rawTitle) {
    var t = rawTitle.trim();
    // убираем хвост «| Слова | Аккорды | ...»
    final pipe = t.indexOf('|');
    if (pipe >= 0) t = t.substring(0, pipe).trim();

    final head = _featBrackets.firstMatch(t);
    if (head != null) {
      final base = _splitTitleAndArtist(_cleanText(head.group(1)!));
      return SongMeta(
        title: _cleanTitle(base.title),
        artist: base.artist,
        subtitle: '(${head.group(2)!.trim()})',
      );
    }

    final base = _splitTitleAndArtist(_cleanText(t));
    return SongMeta(
      title: _cleanTitle(base.title),
      artist: base.artist,
      subtitle: '',
    );
  }

  /// В `<title>` сайт пишет «АРТИСТ НАЗВАНИЕ» без разделителя, поэтому
  /// ориентируемся на список известных исполнителей и на эвристики.
  static ({String title, String artist}) _splitTitleAndArtist(String text) {
    final sorted = [..._knownArtists]
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final a in sorted) {
      if (text.length > a.length + 1 && text.startsWith('$a ')) {
        return (title: text.substring(a.length + 1).trim(), artist: a);
      }
      if (text.length > a.length + 1 && text.endsWith(' $a')) {
        return (
          title: text.substring(0, text.length - a.length - 1).trim(),
          artist: a,
        );
      }
    }
    // «АРТИСТ — Название» / «Название — АРТИСТ»
    final dash = RegExp(r'\s+[—–-]\s+').firstMatch(text);
    if (dash != null) {
      final left = text.substring(0, dash.start).trim();
      final right = text.substring(dash.end).trim();
      // если справа короткий блок капсом — это, скорее всего, исполнитель
      if (_isLikelyArtist(right) && !_isLikelyArtist(left)) {
        return (title: left, artist: right);
      }
      return (title: left, artist: right);
    }
    // Последний токен капсом (WOLRUS WORSHIP, KCLCWORSHIP, Subcultura …)
    final tokens = text.split(RegExp(r'\s+'));
    if (tokens.length >= 2) {
      var k = 1;
      while (k < tokens.length && k <= 4) {
        final tail = tokens.sublist(tokens.length - k).join(' ');
        final head = tokens.sublist(0, tokens.length - k).join(' ');
        final isCapsTail =
            tail == tail.toUpperCase() && RegExp(r'[A-ZА-Я]').hasMatch(tail);
        if (isCapsTail && head.isNotEmpty) {
          return (title: head, artist: tail);
        }
        k++;
      }
    }
    return (title: text, artist: '');
  }

  static bool _isLikelyArtist(String s) {
    return s.split(RegExp(r'\s+')).length <= 4;
  }

  static const _knownArtists = <String>[
    'Слово жизни Music',
    'Слово Жизни Music',
    'Hillsong Ukraine',
    'Worship Culture Music',
    'NG Worship',
    'M.Worship',
    'VL worship',
    'IRC worship',
    'RussiaWorship',
    'Wolrus WORSHIP',
    'Наталья Доценко',
    'Алексей Каратаев',
    'Ольга Маріна',
    'Ольга Марина',
    'Виталий Ефремочкин',
    'KCLCWORSHIP',
    'Церковь Божия Music',
    'SokolovBrothers',
    'Subcultura',
    'Hillsong',
    'Elevation Worship',
    'Jesus Culture',
    'Bethel Music',
  ];

  static String _cleanText(String s) =>
      TextCleaner.collapseSpaces(TextCleaner.decodeEntities(s));

  static String _cleanTitle(String s) {
    var v = _cleanText(s);
    // отрезаем случайные служебные хвосты
    const tails = ['слова', 'аккорды', 'текст песни', 'chords', 'lyrics'];
    for (final tail in tails) {
      if (v.toLowerCase().endsWith(' $tail')) {
        v = v.substring(0, v.length - tail.length - 1).trim();
      }
    }
    return v;
  }
}

/// Имя файла «название песни (автор).txt» + безопасная для ФС версия.
class FileNaming {
  FileNaming._();

  static final _illegal = RegExp(r'[<>:"/\\|?*\x00-\x1F]');
  static final _badChars = RegExp(r'[<>:"/\\|?*\x00-\x1F]');

  /// Имя без расширения, как его ждут в Holyrics.
  static String baseName(String title, String artist) {
    final t = title.trim();
    final a = artist.trim();
    if (a.isEmpty) return t;
    return '$t ($a)';
  }

  /// Полное имя файла с .txt и заменой запрещённых в Windows символов.
  static String fileName(String title, String artist) {
    var name = baseName(title, artist);
    name = name.replaceAll(_illegal, '-');
    name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    // Windows не любит точки и пробелы в конце имени
    name = name.replaceAll(RegExp(r'[. ]+$'), '');
    if (name.isEmpty) name = 'song';
    // ограничение длины с запасом под путь и .txt
    if (name.length > 140) name = name.substring(0, 140).trimRight();
    return '$name.txt';
  }

  static bool hasIllegalChars(String title, String artist) {
    return _badChars.hasMatch(baseName(title, artist));
  }
}
