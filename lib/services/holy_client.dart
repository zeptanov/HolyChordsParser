import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/decoder.dart';
import '../core/patterns.dart';
import '../core/song.dart';

/// Ошибка обращения к сайту, пригодная для показа пользователю.
class HolyException implements Exception {
  HolyException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Клиент holychords.pro.
///
/// Сайт защищает текст с аккордами: в HTML отдаёт только слова, а полный
/// текст — зашифрованным в `/song-chords/{id}` с одноразовым пропуском из
/// `/musics/{id}/addView`. Запрос выполняется в том же порядке, что и
/// в браузере: страница → пропуск → зашифрованный текст.
class HolyClient {
  HolyClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 20),
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Duration timeout;

  static const _base = 'https://holychords.pro';

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36';

  /// Заголовки клиентских подсказок Chrome. Сайт отдаёт разный текст под
  /// «браузер» и под «бота», поэтому набор должен совпадать с настоящим
  /// Chrome: UA + Sec-CH-UA + язык.
  static const _clientHints = <String, String>{
    'User-Agent': _ua,
    'Accept-Language': 'ru',
    'sec-ch-ua': '"Not;A=Brand";v="8", "Chromium";v="150"',
    'sec-ch-ua-mobile': '?0',
    'sec-ch-ua-platform': '"Windows"',
  };

  static const _headlessHeaders = <String, String>{
    ..._clientHints,
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,'
        'image/avif,image/webp,image/apng,*/*;q=0.8,'
        'application/signed-exchange;v=b3;q=0.7',
    'Sec-Fetch-Dest': 'document',
    'Sec-Fetch-Mode': 'navigate',
    'Sec-Fetch-Site': 'none',
    'Sec-Fetch-User': '?1',
    'Upgrade-Insecure-Requests': '1',
  };

  static const _xhrHeaders = <String, String>{
    ..._clientHints,
    'Accept': 'application/json, text/javascript, */*; q=0.01',
    'X-Requested-With': 'XMLHttpRequest',
    'Origin': _base,
    'Sec-Fetch-Dest': 'empty',
    'Sec-Fetch-Mode': 'cors',
    'Sec-Fetch-Site': 'same-origin',
    'Priority': 'u=1, i',
  };

  String? _sessionCookie;

  /// Загружает песню по ссылке или ID.
  ///
  /// Основной источник — JSON презентации `/p/{id}/data`: там и слова, и
  /// текст с аккордами (в зашифрованном поле `d` с ключом `k`). HTML-страница
  ///พร้อม `/song-chords` остаются запасным путём.
  Future<Song> fetch(SongRef ref) async {
    final fromPresentation = await _fetchPresentationData(ref.id);
    if (fromPresentation != null) return fromPresentation;
    return _fetchViaPage(ref);
  }

  static const _jsonHeaders = <String, String>{
    ..._clientHints,
    'Accept': 'application/json, text/plain, */*',
  };

  /// Понятное пользователю объяснение сетевой ошибки (особенно на Android,
  /// где причины бывают разными: нет разрешения, нет сети, сбой TLS).
  static String _networkMessage(Object error) {
    final text = error.toString();
    if (text.contains('SocketException')) {
      return 'Нет соединения с holychords.pro. Проверьте интернет.';
    }
    if (text.contains('HandshakeException') ||
        text.contains('TlsException') ||
        text.contains('CERTIFICATE')) {
      return 'Сайт отклонил защищённое соединение. Проверьте дату на '
          'устройстве и повторите попытку.';
    }
    if (text.contains('Failed host lookup') ||
        text.contains('No address associated')) {
      return 'Не удалось найти holychords.pro. Проверьте интернет.';
    }
    return 'Нет соединения с holychords.pro. Проверьте интернет.';
  }

  /// Данные песни из `/p/{id}/data` (тот же JSON, что использует презентация).
  Future<Song?> _fetchPresentationData(int id) async {
    http.Response resp;
    try {
      resp = await _http
          .get(
            Uri.parse('$_base/p/$id/data'),
            headers: {..._jsonHeaders, 'Referer': '$_base/$id'},
          )
          .timeout(timeout);
    } on TimeoutException {
      throw HolyException(
        'Сайт не ответил вовремя. Проверьте интернет и попробуйте ещё раз.',
        code: 'timeout',
      );
    } catch (e) {
      throw HolyException(_networkMessage(e), code: 'network');
    }

    if (resp.statusCode == 404 || resp.statusCode == 410) {
      throw HolyException(
        'Песня №$id не найдена на holychords.pro',
        code: 'not_found',
      );
    }
    if (resp.statusCode != 200) return null;

    Map<String, dynamic> json;
    try {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is! Map<String, dynamic>) return null;
      json = decoded;
    } catch (_) {
      return null;
    }

    final plainText = json['text'] is String
        ? (json['text'] as String).trim()
        : '';
    final d = json['d'];
    final k = json['k'];
    var raw = '';
    var protectedChords = false;
    if (d is String && d.isNotEmpty && k is String && k.isNotEmpty) {
      try {
        raw = ChordPayload.decode(d, k);
      } catch (_) {
        raw = '';
      }
    }
    if (raw.trim().isEmpty) {
      if (plainText.isEmpty) return null;
      raw = plainText;
      protectedChords = true;
    }

    raw = HomoglyphNormalizer.normalize(
      TextCleaner.decodeEntities(TextCleaner.normalizeBreaks(raw)).trimRight(),
    );
    final lyrics = HomoglyphNormalizer.normalize(
      TextCleaner.decodeEntities(
        TextCleaner.normalizeBreaks(plainText.isNotEmpty ? plainText : raw),
      ),
    ).trimRight();

    final title = json['name'] is String ? (json['name'] as String).trim() : '';
    final artist = json['artist'] is String
        ? (json['artist'] as String).trim()
        : '';
    return Song(
      id: id,
      title: title.isNotEmpty ? title : 'Песня $id',
      artist: artist,
      subtitle: '',
      url: '$_base/$id',
      rawText: raw,
      lyricsOnly: lyrics,
      fetchedAt: DateTime.now(),
      chordsProtected: protectedChords,
      cacheVersion: Song.currentCacheVersion,
    );
  }

  /// Запасной путь: HTML страницы → пропуск → зашифрованный `/song-chords`.
  Future<Song> _fetchViaPage(SongRef ref) async {
    final html = await _getPage(ref.id);
    if (html == null) {
      throw HolyException(
        'Песня №${ref.id} не найдена на holychords.pro',
        code: 'not_found',
      );
    }
    final page = SongPage.fromHtml(html);
    if (page == null) {
      throw HolyException(
        'Не удалось разобрать страницу песни №${ref.id}',
        code: 'parse',
      );
    }

    final meta = _metaFromHtml(html, page, ref.id);
    var raw = page.lyricsRaw;
    var protectedChords = false;

    if (page.chordsUrl != null && page.ck != null) {
      try {
        final decoded = await _fetchChords(ref.id, page.chordsUrl!, page.ck!);
        if (decoded.trim().isNotEmpty) raw = decoded;
      } on HolyException catch (e) {
        if (e.code == 'not_found') rethrow;
        // аккорды недоступны — работаем с текстом без них
        protectedChords = true;
      } catch (_) {
        protectedChords = true;
      }
    }

    raw = HomoglyphNormalizer.normalize(
      TextCleaner.decodeEntities(TextCleaner.normalizeBreaks(raw)).trimRight(),
    );

    return Song(
      id: ref.id,
      title: meta.title,
      artist: meta.artist,
      subtitle: meta.subtitle,
      url: '$_base/${ref.id}',
      rawText: raw,
      lyricsOnly: HomoglyphNormalizer.normalize(
        TextCleaner.decodeEntities(page.lyricsRaw),
      ).trimRight(),
      fetchedAt: DateTime.now(),
      chordsProtected: protectedChords,
      cacheVersion: Song.currentCacheVersion,
    );
  }

  /// Возвращает HTML страницы или null, если страницы с песней нет.
  Future<String?> _getPage(int id) async {
    final uri = Uri.parse('$_base/$id');
    try {
      final resp = await _http
          .get(uri, headers: _withCookie(_headlessHeaders))
          .timeout(timeout);
      _rememberCookie(resp);
      if (resp.statusCode == 404 || resp.statusCode == 410) return null;
      if (resp.statusCode >= 400) {
        throw HolyException(
          'Сайт ответил ошибкой ${resp.statusCode}. Попробуйте позже.',
          code: 'http',
        );
      }
      final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (SongPage.fromHtml(html) == null) return null;
      return html;
    } on TimeoutException {
      throw HolyException(
        'Превышено время ожидания ответа сайта',
        code: 'timeout',
      );
    } on HolyException {
      rethrow;
    } catch (e) {
      throw HolyException('Нет соединения с holychords.pro', code: 'network');
    }
  }

  /// Текст с аккордами: пропуск → зашифрованный ответ → декодирование.
  Future<String> _fetchChords(int id, String chordsUrl, String ck) async {
    final url = chordsUrl.startsWith('http') ? chordsUrl : '$_base$chordsUrl';
    final key = ChordPayload.reverseKey(ck);

    HolyException last = HolyException(
      'Не удалось получить аккорды',
      code: 'chords',
    );

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        // 1. Одноразовый пропуск (он же учитывает просмотр).
        final passResp = await _http
            .post(
              Uri.parse('$_base/musics/$id/addView'),
              headers: _withCookie(_xhrHeaders),
            )
            .timeout(timeout);
        _rememberCookie(passResp);
        String? pass;
        if (passResp.statusCode == 200) {
          try {
            final j = jsonDecode(utf8.decode(passResp.bodyBytes));
            if (j is Map && j['p'] is String) pass = j['p'] as String;
          } catch (_) {}
        }
        if (pass == null) {
          last = HolyException(
            'Сайт не выдал пропуск для текста песни',
            code: 'chords',
          );
          continue;
        }

        // 2. Сам зашифрованный текст.
        final sep = url.contains('?') ? '&' : '?';
        final ts = DateTime.now().millisecondsSinceEpoch;
        final finalUrl = '$url${sep}k=$key&p=$pass&_=$ts';
        final resp = await _http
            .get(
              Uri.parse(finalUrl),
              headers: _withCookie({..._xhrHeaders, 'Referer': '$_base/$id'}),
            )
            .timeout(timeout);
        _rememberCookie(resp);

        if (resp.statusCode == 404) {
          throw HolyException(
            'У песни нет текста с аккордами',
            code: 'not_found',
          );
        }
        if (resp.statusCode != 200) {
          last = HolyException(
            'Сайт отклонил запрос аккордов (${resp.statusCode})',
            code: 'chords',
          );
          continue;
        }
        final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
        Map<String, dynamic> json;
        try {
          json = jsonDecode(body) as Map<String, dynamic>;
        } catch (_) {
          last = HolyException('Некорректный ответ сайта', code: 'chords');
          continue;
        }
        final d = json['d'];
        if (d is! String || d.isEmpty) {
          // сервер вернул запасной открытый текст, если он есть
          final plain = json['text'] ?? json['t'];
          if (plain is String && plain.isNotEmpty) return plain;
          last = HolyException('Пустой текст песни', code: 'chords');
          continue;
        }
        return ChordPayload.decode(d, key);
      } on TimeoutException {
        last = HolyException(
          'Превышено время ожидания ответа сайта',
          code: 'timeout',
        );
      } on HolyException {
        rethrow;
      } catch (_) {
        last = HolyException('Ошибка разбора аккордов', code: 'chords');
      }
    }
    throw last;
  }

  Map<String, String> _withCookie(Map<String, String> base) {
    final c = _sessionCookie;
    if (c == null) return base;
    return {...base, 'Cookie': c};
  }

  void _rememberCookie(http.Response resp) {
    final raw = resp.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    // http-пакет на платформе склеивает несколько Set-Cookie через «, »;
    // нам достаточно пары ключ=значение для holychords_session.
    final m = RegExp(r'holychords_session=[^;,\s]+').firstMatch(raw);
    if (m != null) _sessionCookie = m.group(0);
  }

  SongMeta _metaFromHtml(String html, SongPage page, int id) {
    // 1. Структурированный блок на странице: <a>название</a> + <div>артист</div>.
    final media = RegExp(
      r'<div[^>]*class="media-body[^"]*"[^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)</a>[\s\S]*?<div[^>]*class="[^"]*text-muted[^"]*"[^>]*>([\s\S]*?)</div>',
      caseSensitive: false,
    ).firstMatch(html);
    if (media != null) {
      final title = _plain(media.group(1)!);
      final artist = _plain(media.group(2)!);
      if (title.isNotEmpty)
        return SongMeta(title: title, artist: artist, subtitle: '');
    }

    // 2. info_song: «Название Артист» + h1 с названием.
    final info = RegExp(
      '<pre[^>]*class="d-none info_song"[^>]*>([\\s\\S]*?)</pre>',
      caseSensitive: false,
    ).firstMatch(html);
    final h1 = RegExp(
      r'<h1[^>]*>([\s\S]*?)</h1>',
      caseSensitive: false,
    ).firstMatch(html);
    final h1Text = h1 == null ? '' : _plain(h1.group(1)!);
    if (info != null) {
      final txt = _plain(info.group(1)!);
      if (h1Text.isNotEmpty) {
        var artist = '';
        var subtitle = '';
        if (txt.length > h1Text.length && txt.startsWith(h1Text)) {
          artist = txt.substring(h1Text.length).trim();
          // «(feat. …)» из info_song не должен попадать в имя файла
          final feat = RegExp(r'\s*\((feat\.[^)]*)\)\s*$').firstMatch(artist);
          if (feat != null) {
            subtitle = '(${feat.group(1)!.trim()})';
            artist = artist.substring(0, feat.start).trim();
          }
        }
        return SongMeta(title: h1Text, artist: artist, subtitle: subtitle);
      }
      final meta = SongMeta.fromTitle(txt);
      if (meta.title.isNotEmpty) return meta;
    }

    // 3. <title> страницы.
    final titleMatch = RegExp(
      r'<title>([\s\S]*?)</title>',
      caseSensitive: false,
    ).firstMatch(html);
    if (titleMatch != null) {
      final t = TextCleaner.decodeEntities(titleMatch.group(1)!);
      final meta = SongMeta.fromTitle(t);
      if (meta.title.isNotEmpty) return meta;
    }
    return SongMeta(title: 'Песня $id', artist: '', subtitle: '');
  }

  static String _plain(String html) => TextCleaner.collapseSpaces(
    TextCleaner.decodeEntities(html.replaceAll(RegExp(r'<[^>]+>'), ' ')),
  );
  void close() => _http.close();
}
