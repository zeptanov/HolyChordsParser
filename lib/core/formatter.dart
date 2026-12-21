import 'patterns.dart';
import 'song.dart';

/// Настройки преобразования текста в формат Holyrics.
class ParseOptions {
  const ParseOptions({
    this.stripChords = true,
    this.removeDuplicates = true,
    this.keepSections = true,
    this.cleanCommentary = true,
  });

  /// Убирать строки аккордов и прикладывающие их элементы.
  final bool stripChords;

  /// Убирать полностью совпадающие блоки (а также сразу идущие повторы).
  final bool removeDuplicates;

  /// Оставлять заголовки блоков `##(Припев x2)`.
  final bool keepSections;

  /// Вычищать служебные комментарии вида `<! ... >`.
  final bool cleanCommentary;

  ParseOptions copyWith({
    bool? stripChords,
    bool? removeDuplicates,
    bool? keepSections,
    bool? cleanCommentary,
  }) => ParseOptions(
    stripChords: stripChords ?? this.stripChords,
    removeDuplicates: removeDuplicates ?? this.removeDuplicates,
    keepSections: keepSections ?? this.keepSections,
    cleanCommentary: cleanCommentary ?? this.cleanCommentary,
  );
}

/// Блок песни: заголовок и строки текста.
class Section {
  Section(this.label);

  final String label;
  final List<String> lines = [];

  bool get isEmpty => lines.isEmpty;

  /// Ключ для сравнения дубликатов: без учёта регистра и пробелов.
  String get signature => normalizeText(lines.join('\n'));
}

/// Результат преобразования.
class ParseResult {
  const ParseResult({
    required this.output,
    required this.sections,
    required this.stats,
  });

  final String output;
  final List<Section> sections;
  final ParseStats stats;
}

class ParseStats {
  const ParseStats({
    required this.sectionsBefore,
    required this.sectionsAfter,
    required this.removedBlocks,
    required this.removedChordLines,
  });

  final int sectionsBefore;
  final int sectionsAfter;
  final int removedBlocks;
  final int removedChordLines;
}

/// Преобразование сырого текста holychords в текст для Holyrics.
class LyricsFormatter {
  LyricsFormatter._();

  // ---------------------------------------------------------------------
  // Публичный API
  // ---------------------------------------------------------------------

  static ParseResult format(Song song, ParseOptions options) {
    var raw = song.rawText.trim().isEmpty ? song.lyricsOnly : song.rawText;
    raw = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    final lines = _parseLines(raw, options);
    var sections = _groupSections(lines, options);

    final before = sections.length;
    var removedBlocks = 0;
    if (options.removeDuplicates) {
      final res = _dedupe(sections);
      sections = res.sections;
      removedBlocks = res.removed;
    }

    final out = _render(sections, options);
    return ParseResult(
      output: out,
      sections: sections,
      stats: ParseStats(
        sectionsBefore: before,
        sectionsAfter: sections.length,
        removedBlocks: removedBlocks,
        removedChordLines: lines
            .where((l) => l.kind == RawLineKind.chord)
            .length,
      ),
    );
  }

  // ---------------------------------------------------------------------
  // 1. Разбиение на строки с классификацией
  // ---------------------------------------------------------------------

  static List<RawLine> _parseLines(String raw, ParseOptions options) {
    final rawLines = raw.split('\n');
    final result = <RawLine>[];

    for (var i = 0; i < rawLines.length; i++) {
      var line = rawLines[i]
          .replaceAll('\u00A0', ' ')
          .replaceAll(RegExp(r'[ \t]+$'), '');

      // Служебные комментарии `<! ... >` (иногда многострочные).
      if (options.cleanCommentary) {
        if (line.contains('<!')) {
          final start = line.indexOf('<!');
          var candidate = line.substring(start);
          if (candidate.contains('>')) {
            // однострочный — отрезаем
            line = line.substring(0, start).trimRight();
          } else {
            // многострочный: пропускаем строки до закрывающей >
            var j = i;
            while (j < rawLines.length && !rawLines[j].contains('>')) {
              j++;
            }
            // строка с открытием, как правило, пустая по тексту до <!
            line = line.substring(0, start).trimRight();
            i = j;
          }
        }
      }

      if (line.trim().isEmpty) {
        result.add(const RawLine('', RawLineKind.empty));
        continue;
      }

      // Строка-заголовок блока? («ПРИПЕВ:», «1 КУПЛЕТ:», «Бридж 2 x2»)
      final sectionLabel = tryParseSection(line);
      if (sectionLabel != null) {
        result.add(RawLine(line.trim(), RawLineKind.section, sectionLabel));
        continue;
      }

      result.add(RawLine(line, RawLineKind.text));
    }

    // Отметим строки-аккорды (после предварительной чистки).
    for (var i = 0; i < result.length; i++) {
      final l = result[i];
      if (l.kind != RawLineKind.text) continue;
      if (isChordLine(l.text) ||
          isTabLine(l.text) ||
          isBracketChordLine(l.text)) {
        result[i] = RawLine(l.text, RawLineKind.chord);
      }
    }

    // Строки, где аккорды приклеены к тексту в одной колонке:
    // `Am               G` не является текстом, а `Am Dm` на строке без текста — аккорды.
    // Если в строке остались только аккорды и пробелы — это chord.
    for (var i = 0; i < result.length; i++) {
      final l = result[i];
      if (l.kind != RawLineKind.text) continue;
      if (isOnlyChords(l.text)) {
        result[i] = RawLine(l.text, RawLineKind.chord);
      }
    }

    return result;
  }

  // ---------------------------------------------------------------------
  // 2. Группировка в блоки
  // ---------------------------------------------------------------------

  static List<Section> _groupSections(
    List<RawLine> lines,
    ParseOptions options,
  ) {
    final sections = <Section>[];
    Section? current;

    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];

      if (l.kind == RawLineKind.empty) {
        // Пустая строка разделяет строки внутри блока, но не начинает новый блок.
        // Однако между двумя текстовыми строками без заголовка она визуально
        // разделяет куплеты — в Holyrics пустую строку внутри блока сохраняем.
        if (current != null &&
            current.lines.isNotEmpty &&
            current.lines.last.isNotEmpty) {
          current.lines.add('');
        } else if (current != null &&
            current.lines.isNotEmpty &&
            current.lines.last.isEmpty) {
          // несколько пустых подряд — схлопываем
        }
        continue;
      }

      if (l.kind == RawLineKind.section) {
        // «БРИДЖ:» → строка «Бридж» → текст: если заголовок повторяется ещё
        // до первой строки, это название блока, а не текст.
        final sameAsOpen =
            current != null &&
            current.label.isNotEmpty &&
            _baseLabel(current.label) == _baseLabel(l.sectionLabel!) &&
            current.lines.every((x) => x.trim().isEmpty);
        if (sameAsOpen) {
          final cleaned = _cleanLineText(
            l.text,
            stripChords: options.stripChords,
          );
          if (cleaned != null) current.lines.add(cleaned);
          continue;
        }
        if (current != null && !_isMeaningfulOnlyEmpty(current)) {
          sections.add(current);
        }
        current = Section(l.sectionLabel!);
        continue;
      }

      if (l.kind == RawLineKind.chord && options.stripChords) {
        // Пропускаем строку аккордов
        continue;
      }

      if (l.kind == RawLineKind.chord && !options.stripChords) {
        // Аккорды оставляем как есть
        current ??= Section('');
        current.lines.add(l.text.trimRight());
        continue;
      }

      // Текстовая строка: чистим от служебных пометок и мусора.
      current ??= Section('');
      final cleanedLine = _cleanLineText(
        l.text,
        stripChords: options.stripChords,
      );
      if (cleanedLine != null && cleanedLine.isNotEmpty) {
        current.lines.add(cleanedLine);
      }
    }

    if (current != null && !_isMeaningfulOnlyEmpty(current)) {
      sections.add(current);
    }

    // Убираем ведущие/хвостовые пустые строки и хвостовые пустые блоки
    final cleaned = <Section>[];
    for (final s in sections) {
      final trimmed = _trimEmpty(s.lines);
      if (trimmed.isEmpty) continue;
      final ns = Section(s.label);
      ns.lines.addAll(trimmed);
      cleaned.add(ns);
    }
    return cleaned;
  }

  static bool _isMeaningfulOnlyEmpty(Section s) {
    return s.lines.where((l) => l.trim().isNotEmpty).isEmpty;
  }

  /// Пустые строки не являются содержимым блока Holyrics — убираем их все.
  static List<String> _trimEmpty(List<String> lines) {
    final out = <String>[];
    for (final l in lines) {
      if (l.trim().isEmpty) continue;
      out.add(l);
    }
    return out;
  }

  /// Метки строф песенника, которые могут стоять в начале или конце строки:
  /// `||:` / `:||` (повтор), `|:` / `:|`, `|`, `|1.` / `1.` (вольты),
  /// `•`, `·`, `-`, `–`, `—`, `*` — только как отдельный знак у края.
  static final _leadingMark = RegExp(
    r'^\s*(?:\|\|:|\|:|\|\d+\.?|\|\s*)?[•·*\-\–—]?\s*',
  );
  static final _trailingMark = RegExp(r'\s*(?::\|\||:\||\|\d*\.?|\|\s*)?\s*$');

  /// Строки-«шелуха»: только знаки повтора/разделители, без слов и цифр.
  static final _junkOnly = RegExp(r'^[\s|:•·*\-\–—|\[\]()!\\/_.]+$');

  /// Чистит одну строку текста. Возвращает null, если это мусор.
  static String? _cleanLineText(String s, {bool stripChords = true}) {
    var v = s.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
    if (v.isEmpty) return null;

    // Убираем повторные разделители строф у краёв: «||:», «:||», «|:», «:|».
    if (stripChords) {
      v = v.replaceAll(_leadingMark, '').trim();
      v = v.replaceAll(_trailingMark, '').trim();
    }
    // Строка из одних знаков/цифр — мусор.
    if (v.isEmpty || _junkOnly.hasMatch(v)) return null;
    // Строка без букв (одни цифры, палки, тире) тоже мусор.
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(v)) return null;
    return v;
  }

  // ---------------------------------------------------------------------
  // 3. Удаление дубликатов
  // ---------------------------------------------------------------------

  static _DedupeResult _dedupe(List<Section> sections) {
    final out = <Section>[];
    final seen = <String>{};
    var removed = 0;

    for (final s in sections) {
      final sig = s.signature;
      // Блоки без текста (например, «Интро:» после удаления аккордов) не нужны
      if (sig.isEmpty) continue;

      if (seen.contains(sig)) {
        // Дубликат содержимого удаляем целиком
        removed++;
        continue;
      }
      seen.add(sig);

      // Инструментальные блоки без слов («Проигрыш», «Инструментал»)
      // повторяются между куплетами — в листе Holyrics они не нужны.
      if (s.label.isNotEmpty && _isInstrumentalLabel(s.label)) {
        removed++;
        continue;
      }
      out.add(s);
    }
    return _DedupeResult(out, removed);
  }

  // ---------------------------------------------------------------------
  // 4. Рендер в формат Holyrics
  // ---------------------------------------------------------------------

  static String _render(List<Section> sections, ParseOptions options) {
    final buf = StringBuffer();
    var first = true;
    for (final s in sections) {
      if (!first) buf.write('\n');
      first = false;
      if (options.keepSections && s.label.isNotEmpty) {
        buf.write('##(${s.label})\n');
      }
      final lines = s.lines;
      for (var i = 0; i < lines.length; i++) {
        buf.write(lines[i]);
        buf.write('\n');
      }
    }
    return buf.toString().replaceAll(RegExp(r'\n+$'), '\n').trimRight();
  }

  // ---------------------------------------------------------------------
  // 5. Заголовки блоков
  // ---------------------------------------------------------------------

  static final _sectionWords = RegExp(
    r'^(?:'
    r'куплет|припев|пред[- ]?припев|пре[- ]?припев|пред[- ]?куплет|бридж|бридж\w*|интро|интро\w*|аутро|проигрыш|интерлюдия|инструментал|инструментальный|'
    r'запев|запевка|кода|вступление|переходный|мостик|мост|реприза|финал|концовка|распевка|распев|припевка|куплет|хор|тег|филиал|'
    r'мост|intro|verse|chorus|pre[- ]?chorus|bridge|outro|interlude|instrumental|breakdown|tag|refrain|hook|vamp|turnaround|solo|ending|post[- ]?chorus|introduction'
    r')(?=[\s:.\-–—№#0-9xх×*()!]|$)',
    caseSensitive: false,
    unicode: true,
  );

  static final _bracketLine = RegExp(r'^\s*[\[({](.+?)[\])}]\s*$');
  static final _trailingColon = RegExp(r'\s*:\s*$');

  /// Повтор через x/х/×: «Припев x2», «Бридж 1 x2», «Интро х2».
  static final _repeatX = RegExp(
    r'\s*[:xх×]\s*(\d+)\s*$',
    caseSensitive: false,
  );

  /// Повтор словами: «Припев 2 раза».
  static final _repeatWord = RegExp(
    r'\s+(\d+)\s*(?:раза?|раз)\s*$',
    caseSensitive: false,
  );

  /// Хвост после двоеточия целиком является повтором: «x2», «2раза».
  static final _tailRepeat = RegExp(
    r'^(?:[xх×]\s*)?(\d+)\s*(?:раза?|раз)?$',
    caseSensitive: false,
  );

  /// Распознаёт строку-заголовок блока и возвращает нормализованную метку:
  /// «1 Куплет», «Припев x2», «Бридж 1 x2», «3 Куплет: Модуляция + x1».
  static String? tryParseSection(String line) {
    var s = line.trim();
    if (s.isEmpty) return null;

    // длинные строки явно не заголовки
    if (s.length > 60) return null;

    // Тип 1: [Припев], (Припев), {Припев}
    final bracket = _bracketLine.firstMatch(s);
    if (bracket != null) {
      final inner = bracket.group(1)!.trim();
      if (_looksLikeSectionLabel(inner) && !_isLyricSentence(inner)) {
        return _parseSectionTail(inner);
      }
      return null;
    }

    // Тип 2: двоеточие в конце — «ПРИПЕВ:», «1 КУПЛЕТ:», «Бридж:».
    if (_trailingColon.hasMatch(s)) {
      final body = s.replaceFirst(_trailingColon, '').trim();
      if (_looksLikeSectionLabel(body) && !_isLyricSentence(body)) {
        return _parseSectionTail(body);
      }
      return null;
    }

    // Тип 3: двоеточие внутри — «Бридж 1: x2», «Припев: 2раза»,
    // «3 Куплет: Модуляция + x1». Слева — короткий заголовок, справа — пометка.
    final colon = s.indexOf(':');
    if (colon > 0) {
      final left = s.substring(0, colon).trim();
      final right = s
          .substring(colon + 1)
          .replaceAll(RegExp(r'^[\s:.]+|[\s:.]+$'), '')
          .trim();
      if (right.isNotEmpty &&
          right.length <= 28 &&
          !RegExp(r'^\d+$').hasMatch(right) &&
          _looksLikeSectionLabel(left) &&
          !_isLyricSentence(left)) {
        final base = _normalizeLabel(left);
        final tail = _tailRepeat.firstMatch(right);
        if (tail != null) {
          return '$base x${tail.group(1)}';
        }
        return '$base: ${_normalizeTail(right)}';
      }
    }

    // Тип 4: без двоеточия — «Припев x2», «Бридж 1 x2», «Припев 2 раза».
    var repeat = '';
    var body = s;
    final rx = _repeatX.firstMatch(body);
    final rw = _repeatWord.firstMatch(body);
    if (rx != null) {
      repeat = 'x${rx.group(1)}';
      body = body.substring(0, rx.start).trim();
    } else if (rw != null) {
      repeat = 'x${rw.group(1)}';
      body = body.substring(0, rw.start).trim();
    }

    if (_looksLikeSectionLabel(body) && !_isLyricSentence(body)) {
      final base = _parseSectionTail(body);
      if (base == null) return null;
      return repeat.isEmpty ? base : '$base $repeat';
    }

    return null;
  }

  /// Хвост после двоеточия: пометка вроде «Модуляция + x1» — это не
  /// название блока, поэтому регистр и пробелы приводятся, но слова не
  /// капитализируются.
  static String _normalizeTail(String tail) {
    var s = tail.trim().replaceAll(RegExp(r'\s+'), ' ');
    s = s.replaceAllMapped(
      RegExp(r'[xх×]\s*(\d+)', caseSensitive: false),
      (m) => 'x${m.group(1)}',
    );
    final words = s.split(' ').map((w) {
      final rp = RegExp(r'^x\d+$').firstMatch(w);
      if (rp != null) return w;
      if (_serviceWords.contains(w.toLowerCase())) return w.toLowerCase();
      if (w.length > 1 && w == w.toUpperCase()) {
        final low = w.toLowerCase();
        return low[0].toUpperCase() + low.substring(1);
      }
      return w;
    });
    return words.join(' ');
  }

  /// Разбирает метку без внешнего повтора: «2раза» в хвосте и т. п.
  static String? _parseSectionTail(String rawLabel) {
    var s = rawLabel.trim();
    var repeat = '';
    final rx = _repeatX.firstMatch(s);
    if (rx != null) {
      repeat = 'x${rx.group(1)}';
      s = s.substring(0, rx.start).trim();
    }
    s = s.replaceFirst(_trailingColon, '').trim();
    if (s.isEmpty) return null;

    // Если всё слово — «N раза» / «Nраз», это не заголовок
    final onlyRepeat =
        _tailRepeat.firstMatch(s) != null && s.contains(RegExp(r'\d'));
    if (onlyRepeat && !_looksLikeSectionLabel(s)) return null;

    final base = _normalizeLabel(s);
    return repeat.isEmpty ? base : '$base $repeat';
  }

  static bool _looksLikeSectionLabel(String s) {
    final t = s.trim();
    if (t.isEmpty || t.length > 40) return false;
    // не может быть предложением: ограничение на число слов
    final words = t.split(RegExp(r'\s+'));
    if (words.length > 6) return false;
    return _sectionWords.hasMatch(t) || _isNumberedLabel(t);
  }

  static bool _isNumberedLabel(String s) {
    // «1 куплет», «2-й куплет», «Куплет 2»
    return RegExp(
          r'^\d+\s*[-–]?\s*(й|ой|ый)?\s*',
          caseSensitive: false,
        ).hasMatch(s) &&
        _sectionWords.hasMatch(
          s.replaceFirst(
            RegExp(r'^\d+\s*[-–]?\s*(й|ой|ый)?\s*', caseSensitive: false),
            '',
          ),
        );
  }

  static bool _isLyricSentence(String s) {
    // Строка с двоеточием, похожая на фразу («Господь, в Твоём Доме:» — не заголовок)
    final words = s.split(RegExp(r'\s+'));
    if (words.length >= 5) return true;
    // наличие запятой в середине и нескольких слов — скорее фраза
    if (s.contains(',') && words.length >= 3) return true;
    return false;
  }

  static final _edgeQuotes = RegExp('^[«»"\'‘’“”]+|[«»"\'‘’“”]+\$');

  static String _normalizeLabel(String label) {
    var s = label.trim().replaceAll(RegExp(r'\s+'), ' ');
    // убираем внешние скобки/кавычки/двоеточия
    s = s
        .replaceAll(RegExp(r'^[\s:.\-–—]+'), '')
        .replaceAll(RegExp(r'[\s:.\-–—]+$'), '');
    s = s.replaceAll(_edgeQuotes, '').trim();

    // Пометки, склеенные со словом: «2раза», «x2», «х2».
    s = s.replaceAllMapped(
      RegExp(
        r'(?<=\p{L})(\d+\s*раз(?:а)?)$',
        caseSensitive: false,
        unicode: true,
      ),
      (m) => ' ${m.group(1)}',
    );
    s = s.replaceAllMapped(
      RegExp(r'(?<=\p{L})([xх×]\d+)$', caseSensitive: false, unicode: true),
      (m) => ' ${m.group(0)}',
    );

    // Регистр: слова-маркеры приводятся к виду «Припев», служебные
    // пометки («раза», «модуляция», «x2») — к нижнему регистру.
    s = _normalizeWordCase(s);
    s = s.replaceAllMapped(
      RegExp(r'[xх×]\s*(\d+)', caseSensitive: false),
      (m) => 'x${m.group(1)}',
    );
    s = s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    return s;
  }

  /// «ПРИПЕВ» → «Припев», «1 КУПЛЕТ» → «1 Куплет», «КУПЛЕТ 2» → «Куплет 2»,
  /// «Пред-Припев» → «Пред-Припев» (сохраняем желание автора писать дефис).
  static String _normalizeWordCase(String s) {
    final words = s.split(' ');
    final out = <String>[];
    for (final w in words) {
      final rp = RegExp(r'^[xх×]\s*(\d+)$', caseSensitive: false).firstMatch(w);
      if (rp != null) {
        out.add('x${rp.group(1)}');
        continue;
      }
      final low = w.toLowerCase();
      final isUpper = w == w.toUpperCase() && w != low;
      final isLower = w == low;
      if (isUpper || isLower) {
        // первая буква заглавная, остальные строчные
        final converted = _upperFirst(low);
        out.add(converted);
      } else {
        // смешанный регистр — оставляем как есть
        out.add(_fixKnownMixed(w));
      }
    }
    return out.join(' ');
  }

  static String _fixKnownMixed(String w) {
    final low = w.toLowerCase();
    for (final known in _knownLabels) {
      if (low == known.toLowerCase()) return known;
    }
    // Служебные пометки в хвосте заголовка: «Раза», «Модуляция», «Плюс».
    if (_serviceWords.contains(low)) return low;
    return w;
  }

  static const _serviceWords = <String>{
    'раза',
    'раз',
    'модуляция',
    'плюс',
    'на',
    'с',
    'и',
    'до',
    'по',
    'первый',
    'второй',
    'третий',
    'повтор',
    'часть',
  };

  static const _knownLabels = <String>[
    'Куплет',
    'Припев',
    'Пред-Припев',
    'Предприпев',
    'Бридж',
    'Интро',
    'Аутро',
    'Проигрыш',
    'Инструментал',
    'Инструментальный',
    'Запев',
    'Кода',
    'Вступление',
    'Переходный',
    'Мостик',
    'Мост',
    'Тег',
    'Реприза',
    'Финал',
    'Концовка',
    'Распевка',
    'Хор',
    'Intro',
    'Verse',
    'Chorus',
    'Pre-Chorus',
    'Bridge',
    'Outro',
    'Interlude',
    'Instrumental',
    'Breakdown',
    'Tag',
    'Refrain',
    'Hook',
    'Vamp',
    'Turnaround',
    'Solo',
    'Ending',
  ];

  static String _upperFirst(String s) {
    if (s.isEmpty) return s;
    return s
        .split('-')
        .map((part) {
          if (part.isEmpty) return part;
          return part[0].toUpperCase() + part.substring(1);
        })
        .join('-');
  }

  // ---------------------------------------------------------------------
  // 6. Определение аккордовых строк
  // ---------------------------------------------------------------------

  /// Токены, которые могут быть аккордами.
  static final _chordToken = RegExp(
    r'^(?:'
    // Корень: A…H (включая европейское H = си) + альтерация.
    r'[A-H](?:[#b♯♭]|is|es)?'
    // Качества и расширения: m7, maj7, sus4, add9, dim, 7, 9, m7b5, (#11)…
    // Важно: одиночная цифра после корня (E7, C7, G6) — тоже аккорд.
    r'(?:(?:maj|min|m|M|dim|aug|sus|add|madd|no|omit|°|ø|\+|-|Δ|△|\([^)]*\)|[#b♯♭]?\d+)*)'
    // Обращение: /E, /F#, /H.
    r'(?:/(?:[A-H](?:[#b♯♭]|is|es)?))?'
    r'|N\.?C\.?|x\d+|×\d+|\(\d+\)|\(/\+\)|\d+/\d+|\([A-H][a-zA-Z#b0-9/]*\)' // прочее
    r')$',
    caseSensitive: false,
  );

  /// Мягкая проверка: токен похож на аккорд.
  static final _repeatOnly = RegExp(r'^[xх×]\s*\d+$', caseSensitive: false);
  static final _rhythmOnly = RegExp(r'^[/|:\-–—~=_*.]+([xх×]\s*\d+$)?');

  static bool isChordToken(String raw, {bool strict = true}) {
    final t = raw.trim();
    if (t.isEmpty) return false;
    if (_rhythmOnly.hasMatch(t)) return true; // только разделители ритма
    if (_repeatOnly.hasMatch(t)) return true;
    if (RegExp(r'^\d+/\d+$').hasMatch(t)) return true;
    if (t.startsWith('(') && t.endsWith(')')) {
      final inner = t.substring(1, t.length - 1).trim();
      if (inner.isEmpty) return false;
      if (RegExp(r'^[/\\+]+$|^x\d+$|^×\d+$').hasMatch(inner)) return true;
      return isChordToken(inner, strict: strict);
    }
    if (RegExp(r'^[{}\[\]]+$').hasMatch(t))
      return true; // фигурные скобки ритма
    // токен из одной буквы «x» — не аккорд
    if (t.length == 1 && RegExp(r'[xхXХ]').hasMatch(t)) return false;
    return _chordToken.hasMatch(t);
  }

  /// Строка целиком состоит из аккордов (разделённых пробелами/|/\/ и т.п.).
  static bool isOnlyChords(String line) {
    final t = line.trim();
    if (t.isEmpty) return false;
    // Быстрый отсев: строка должна содержать хотя бы одну латинскую букву аккорда
    // либо быть последовательностью ритмических разделителей (обычно описание аккордов).
    final tokens = _splitKeepingGroups(t);
    if (tokens.isEmpty) return false;
    var chordLike = 0;
    var total = 0;
    var hasLetter = false;
    for (final tok in tokens) {
      if (tok.trim().isEmpty) continue;
      total++;
      if (isChordToken(tok)) {
        chordLike++;
        if (RegExp(r'[A-Ha-hH]').hasMatch(tok)) hasLetter = true;
      }
    }
    if (total == 0) return false;
    return chordLike == total && (hasLetter || total > 2);
  }

  /// Разбивает строку на токены, сохраняя группы в скобках и разделители.
  static List<String> _splitKeepingGroups(String line) {
    final out = <String>[];
    final buf = StringBuffer();
    var depth = 0;
    for (final ch in line.split('')) {
      if (ch == '(') depth++;
      if (ch == ')') depth = depth > 0 ? depth - 1 : 0;
      if (ch == ' ' && depth == 0) {
        if (buf.isNotEmpty) {
          out.add(buf.toString());
          buf.clear();
        }
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty) out.add(buf.toString());
    return out;
  }

  /// Строка с аккордами: в ней есть латинские буквы-аккорды, но нет кириллицы
  /// (по крайней мере, преобладают латинские токены).
  static bool isChordLine(String line) {
    final t = line.trim();
    if (t.isEmpty) return false;
    if (!RegExp(r'[A-GH]').hasMatch(t)) return false;
    if (RegExp(r'[\u0400-\u04FF]').hasMatch(t)) return false;
    return isOnlyChords(t);
  }

  /// Табы (гитарные полосы): много `-` и `|` или `e|---`.
  static bool isTabLine(String line) {
    final t = line.trim();
    if (t.isEmpty) return false;
    if (!RegExp(r'[|\-]').hasMatch(t)) return false;
    final dashes = RegExp('-').allMatches(t).length;
    final pipes = RegExp(r'\|').allMatches(t).length;
    final letters = RegExp(r'[A-Za-zА-Яа-я]').allMatches(t).length;
    return (dashes >= 4 && pipes >= 1 && letters <= 8) ||
        (pipes >= 2 &&
            (dashes + pipes) >= t.length * 0.5 &&
            letters <= t.length * 0.25);
  }

  /// Аккорды в квадратных скобках внутри стиха: «[Am]Текст [G]песни».
  static bool isBracketChordLine(String line) {
    final t = line.trim();
    if (!t.contains('[') || !t.contains(']')) return false;
    final matches = RegExp(r'\[([^\]]+)\]').allMatches(t);
    if (matches.isEmpty) return false;
    var ok = 0;
    for (final m in matches) {
      if (isChordToken(m.group(1)!)) ok++;
    }
    return ok == matches.length && ok > 0;
  }
}

class _DedupeResult {
  _DedupeResult(this.sections, this.removed);
  final List<Section> sections;
  final int removed;
}

final _quoteChars = RegExp('["«»“”„\'`]');

/// Метка без номера и повтора: «1 Бридж x2» → «бридж».
String _baseLabel(String label) {
  return normalizeText(label)
      .replaceFirst(RegExp(r'\s+x\d+$'), '')
      .replaceFirst(RegExp(r'^\d+\s*[-–]?\s*(й|ой|ый)?\s*'), '')
      .replaceFirst(RegExp(r'\s+\d+$'), '')
      .trim();
}

/// Инструментальный блок (проигрыш/инструментал) — без слов для пения.
bool _isInstrumentalLabel(String label) {
  final base = _baseLabel(label);
  return RegExp(
    r'^(?:проигрыш|инструментал\w*|instrumental|interlude|solo|ending|кода)$',
  ).hasMatch(base);
}

/// Нормализация текста для сравнения дубликатов.
String normalizeText(String s) {
  return s
      .toLowerCase()
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\s*\n\s*'), '\n')
      .replaceAll(_quoteChars, '')
      .trim();
}
