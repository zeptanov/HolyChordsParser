import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Нормализация «двойников» латиницы в кириллице.
///
/// holychords.pro отдаёт текст с подменой части кириллических букв на
/// визуально одинаковые латинские (`Кaк жe`). Для строк, где уже есть
/// кириллица, возвращаем буквы на место. Чисто латинские строки (английский
/// текст, аккорды, ссылки) не трогаем.
class HomoglyphNormalizer {
  HomoglyphNormalizer._();

  static const _latToCyr = <String, String>{
    'a': 'а',
    'e': 'е',
    'o': 'о',
    'p': 'р',
    'c': 'с',
    'y': 'у',
    'x': 'х',
    'k': 'к',
    'm': 'м',
    't': 'т',
    'b': 'в',
    'h': 'н',
    'u': 'и',
    'r': 'г',
    'n': 'п',
    'g': 'д',
    'j': 'о',
    'q': 'я',
    'w': 'ш',
    'z': 'з',
    'l': 'л',
    'i': 'і',
    's': 'ѕ',
    'v': 'в',
    'f': 'ф',
    'd': 'д',
    'A': 'А',
    'B': 'В',
    'E': 'Е',
    'K': 'К',
    'M': 'М',
    'H': 'Н',
    'O': 'О',
    'P': 'Р',
    'C': 'С',
    'T': 'Т',
    'X': 'Х',
    'Y': 'У',
    'U': 'И',
    'J': 'О',
    'W': 'Ш',
    'Z': 'З',
    'L': 'Л',
    'F': 'Ф',
    'D': 'Д',
    'G': 'Д',
    'N': 'П',
  };

  static final _cyr = RegExp(r'[\u0400-\u04FF]');
  static final _hasLatinLetter = RegExp(r'[A-Za-z]');

  /// Нужна ли нормализация строке (есть кириллица и есть латиница-двойник).
  static bool needsNormalization(String line) =>
      _cyr.hasMatch(line) && _hasLatinLetter.hasMatch(line);

  static String _composeDiacritics(String s) => s
      .replaceAll('е\u0308', 'ё')
      .replaceAll('Е\u0308', 'Ё')
      .replaceAll('и\u0306', 'й')
      .replaceAll('И\u0306', 'Й');

  /// Нормализует одну строку.
  static String normalizeLine(String line) {
    line = _composeDiacritics(line);
    if (!needsNormalization(line)) return line;
    final buf = StringBuffer();
    for (final rune in line.runes) {
      final ch = String.fromCharCode(rune);
      buf.write(_latToCyr[ch] ?? ch);
    }
    // Двойник мог быть латинской e с комбинируемым диакритиком — собираем ё/й
    // уже после замены латиницы на кириллицу.
    return _composeDiacritics(buf.toString());
  }

  /// Нормализует весь текст построчно.
  static String normalize(String text) {
    return text.split('\n').map(normalizeLine).join('\n');
  }
}

/// Декодирование ответа `/song-chords/{id}`.
class ChordPayload {
  ChordPayload._();

  /// `d` — base64 от XOR-закодированного UTF-8 текста, ключ — параметр `k`.
  static String decode(String base64Data, String key) {
    final bytes = base64Decode(base64Data);
    final keyBytes = utf8.encode(key);
    if (keyBytes.isEmpty) {
      throw const FormatException('Пустой ключ декодирования');
    }
    final out = Uint8List(bytes.length);
    for (var i = 0; i < bytes.length; i++) {
      out[i] = bytes[i] ^ keyBytes[i % keyBytes.length];
    }
    return utf8.decode(out, allowMalformed: true);
  }

  /// Ключ `k` — перевёрнутый `data-ck`.
  static String reverseKey(String ck) => ck.split('').reversed.join();

  /// Проверяет, что base64 выглядит правдоподобно (для тестов и кэша).
  static bool looksLikeBase64(String s) {
    final t = s.trim();
    if (t.length < 8) return false;
    return RegExp(r'^[A-Za-z0-9+/=\s]+$').hasMatch(t);
  }
}

/// Утилита для лёгкого «перемешивания» — используется только в декоративных
/// элементах интерфейса (стабильные орнаменты по ID песни).
class StableRandom {
  StableRandom(int seed) : _state = seed == 0 ? 1 : seed;
  int _state;

  int nextInt(int max) {
    if (max <= 1) return 0;
    _state = (_state * 1103515245 + 12345) & 0x7fffffff;
    return _state % max;
  }

  double nextDouble() => nextInt(1 << 30) / (1 << 30);

  static int seedOf(String s) {
    var h = 2166136261;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 16777619) & 0xffffffff;
    }
    return h == 0 ? 1 : h;
  }

  static int clamp(int v, int lo, int hi) => math.min(hi, math.max(lo, v));
}
