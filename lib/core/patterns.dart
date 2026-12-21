/// Регулярки и константы для разбора страниц holychords.pro.
class HolyRegex {
  HolyRegex._();

  /// Каноническая ссылка на песню в `<link rel="canonical">`.
  static final canonical = RegExp(
    r'''<link[^>]+rel=["']canonical["'][^>]+href=["']([^"']+)["']''',
    caseSensitive: false,
  );

  static final canonicalAlt = RegExp(
    r'''<link[^>]+href=["']([^"']+)["'][^>]+rel=["']canonical["']''',
    caseSensitive: false,
  );

  /// Блок с текстом песни: `<pre id="music_text" ... data-chords="..." data-ck="...">`.
  static final musicText = RegExp(
    r'''<pre[^>]*\bid=["']music_text["'][^>]*>([\s\S]*?)</pre>''',
    caseSensitive: false,
  );

  static final dataChords = RegExp(
    r'''data-chords=["']([^"']+)["']''',
    caseSensitive: false,
  );

  static final dataCk = RegExp(
    r'''data-ck=["']([^"']+)["']''',
    caseSensitive: false,
  );

  /// `<span>` или любой другой тег с атрибутом `data-chord`.
  static final chordSpan = RegExp(
    r'''<span[^>]*data-chord=["']([^"']+)["'][^>]*>[\s\S]*?</span>''',
    caseSensitive: false,
  );

  /// Блочные/инлайновые теги строк.
  static final lineBreak = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final blockTag = RegExp(
    r'</?(?:p|div|section|li|tr|h[1-6])[^>]*>',
    caseSensitive: false,
  );
  static final anyTag = RegExp(r'<[^>]+>');

  /// HTML-сущности.
  static final htmlEntity = RegExp(
    r'&(#x[0-9a-fA-F]+|#\d+|nbsp|amp|lt|gt|quot|apos|laquo|raquo|hellip|ndash|mdash|rsquo|lsquo|ldquo|rdquo|copy|reg|deg);',
  );
}

/// Публичные помощники, не зависящие от парсера.
class TextCleaner {
  TextCleaner._();

  static const _entityMap = <String, String>{
    'nbsp': ' ',
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'laquo': '«',
    'raquo': '»',
    'hellip': '…',
    'ndash': '–',
    'mdash': '—',
    'rsquo': "'",
    'lsquo': '‘',
    'ldquo': '“',
    'rdquo': '”',
    'copy': '©',
    'reg': '®',
    'deg': '°',
  };

  static String decodeEntities(String s) {
    return s.replaceAllMapped(HolyRegex.htmlEntity, (m) {
      final name = m.group(1)!;
      if (name.startsWith('#x') || name.startsWith('#X')) {
        final code = int.tryParse(name.substring(2), radix: 16);
        return code == null ? m.group(0)! : String.fromCharCode(code);
      }
      if (name.startsWith('#')) {
        final code = int.tryParse(name.substring(1));
        return code == null ? m.group(0)! : String.fromCharCode(code);
      }
      return _entityMap[name] ?? m.group(0)!;
    });
  }

  /// Нормализует переводы строк и убирает невидимые символы.
  static String normalizeBreaks(String s) {
    return s
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\u200B', '')
        .replaceAll('\uFEFF', '');
  }

  /// Схлопывает пробелы до одного, но не трогает переводы строк.
  static String collapseSpaces(String s) {
    return s.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  }

  /// Убирает хвостовые пробелы в каждой строке.
  static String rtrimLines(String s) {
    return s
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'[ \t]+$'), ''))
        .join('\n');
  }
}

/// Вид строки при разборе.
enum RawLineKind { empty, section, chord, text, junk }

/// Разобранная строка исходника.
class RawLine {
  const RawLine(this.text, this.kind, [this.sectionLabel]);

  final String text;
  final RawLineKind kind;
  final String? sectionLabel;

  @override
  String toString() => '$kind:${text.isEmpty ? '∅' : text}';
}
