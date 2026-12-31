import 'dart:convert';
import 'dart:io';

import '../core/formatter.dart';
import '../core/song.dart';
import '../services/history_store.dart';
import '../services/settings.dart';
import '../services/song_cache.dart';
import '../services/song_repository.dart';

/// Ошибка выполнения инструмента, понятная ИИ-клиенту и пользователю.
class McpBackendException implements Exception {
  McpBackendException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Снимок песни, открытой в окне приложения прямо сейчас.
class CurrentSongSnapshot {
  const CurrentSongSnapshot({
    required this.song,
    required this.result,
    required this.fromCache,
  });

  final Song song;
  final ParseResult result;
  final bool fromCache;
}

class ParsedSongPayload {
  const ParsedSongPayload({
    required this.song,
    required this.result,
    required this.fromCache,
    required this.options,
  });

  final Song song;
  final ParseResult result;
  final bool fromCache;
  final ParseOptions options;

  Map<String, Object?> toStructured() => {
    'id': song.id,
    'title': song.title,
    'artist': song.artist,
    'subtitle': song.subtitle,
    'url': song.url,
    'from_cache': fromCache,
    'chords_protected': song.chordsProtected,
    'output': result.output,
    'stats': {
      'sections_before': result.stats.sectionsBefore,
      'sections_after': result.stats.sectionsAfter,
      'removed_blocks': result.stats.removedBlocks,
      'removed_chord_lines': result.stats.removedChordLines,
    },
    'options': {
      'strip_chords': options.stripChords,
      'remove_duplicates': options.removeDuplicates,
      'keep_sections': options.keepSections,
      'clean_commentary': options.cleanCommentary,
    },
  };
}

class SavedSongPayload {
  const SavedSongPayload({
    required this.parsed,
    required this.path,
    required this.fileName,
    required this.directory,
    required this.bytes,
  });

  final ParsedSongPayload parsed;
  final String path;
  final String fileName;
  final String directory;
  final int bytes;
}

/// Операции, которые MCP-инструменты выполняют поверх приложения.
class McpBackend {
  McpBackend({
    required this.settings,
    required this.repository,
    required this.cache,
    required this.historyStore,
    this.currentSong,
  });

  final AppSettings settings;
  final SongRepository repository;
  final SongCache cache;
  final HistoryStore historyStore;
  final CurrentSongSnapshot? Function()? currentSong;

  /// Опции разбора из настроек приложения (ими уже отформатирована
  /// текущая открытая песня).
  ParseOptions currentOptions() => ParseOptions(
    stripChords: settings.stripChords,
    removeDuplicates: settings.removeDuplicates,
    keepSections: settings.keepSections,
    cleanCommentary: settings.cleanCommentary,
  );

  SongRef _parseQuery(String query) {
    final text = query.trim();
    if (text.isEmpty) {
      throw McpBackendException(
        'Укажите ID или ссылку на песню holychords.pro, например 14660.',
      );
    }
    if (text.length > 500) {
      throw McpBackendException('Слишком длинный запрос — ожидается ID или ссылка.');
    }
    final ref = SongRef.parse(text);
    if (ref == null) {
      throw McpBackendException(
        '«$text» не похоже на ID или ссылку holychords.pro. '
        'Пример: 14660 или https://holychords.pro/14660',
      );
    }
    return ref;
  }

  Future<ParsedSongPayload> parseSong({
    required String query,
    bool? stripChords,
    bool? removeDuplicates,
    bool? keepSections,
    bool? cleanCommentary,
    bool fresh = false,
  }) async {
    final ref = _parseQuery(query);
    final options = ParseOptions(
      stripChords: stripChords ?? settings.stripChords,
      removeDuplicates: removeDuplicates ?? settings.removeDuplicates,
      keepSections: keepSections ?? settings.keepSections,
      cleanCommentary: cleanCommentary ?? settings.cleanCommentary,
    );
    final loaded = await repository.load(
      ref,
      useCache: settings.useCache,
      refresh: fresh,
    );
    final result = LyricsFormatter.format(loaded.song, options);
    return ParsedSongPayload(
      song: loaded.song,
      result: result,
      fromCache: loaded.fromCache,
      options: options,
    );
  }

  Future<SavedSongPayload> saveSong({
    required String query,
    String? fileName,
    String? directory,
    bool? stripChords,
    bool? removeDuplicates,
    bool? keepSections,
    bool? cleanCommentary,
    bool fresh = false,
  }) async {
    final parsed = await parseSong(
      query: query,
      stripChords: stripChords,
      removeDuplicates: removeDuplicates,
      keepSections: keepSections,
      cleanCommentary: cleanCommentary,
      fresh: fresh,
    );

    final requestedDir = (directory ?? '').trim();
    final dirPath = requestedDir.isNotEmpty
        ? requestedDir
        : await settings.resolveSaveDir();
    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final requestedName = (fileName ?? '').trim();
    final String name;
    if (requestedName.isEmpty) {
      name = FileNaming.fileName(parsed.song.title, parsed.song.artist);
    } else {
      var safe = requestedName
          .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '-')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .replaceAll(RegExp(r'[. ]+$'), '');
      if (safe.isEmpty) {
        throw McpBackendException('Недопустимое имя файла.');
      }
      if (safe.length > 140) safe = safe.substring(0, 140).trimRight();
      if (!safe.toLowerCase().endsWith('.txt')) safe = '$safe.txt';
      name = safe;
    }

    final path = '$dirPath${Platform.pathSeparator}$name';
    final text = '${parsed.result.output}\n';
    await File(path).writeAsString(text, flush: true);
    return SavedSongPayload(
      parsed: parsed,
      path: path,
      fileName: name,
      directory: dirPath,
      bytes: utf8.encode(text).length,
    );
  }

  Future<List<Map<String, Object?>>> recentSongs({int limit = 10}) async {
    final out = <Map<String, Object?>>[];
    final history = await historyStore.load();
    for (final e in history) {
      if (!e.ok) continue;
      out.add({
        'id': e.id,
        'title': e.title ?? '',
        'artist': e.artist ?? '',
        'url': SongRef(e.id).url,
        'last_opened': e.at.toIso8601String(),
        'source': 'history',
      });
      if (out.length >= limit) break;
    }
    if (out.isEmpty) {
      final cached = await cache.recent(limit: limit);
      for (final s in cached) {
        out.add({
          'id': s.id,
          'title': s.title,
          'artist': s.artist,
          'url': s.url,
          'cached_at': s.fetchedAt.toIso8601String(),
          'source': 'cache',
        });
      }
    }
    return out;
  }

  CurrentSongSnapshot? getCurrentSong() => currentSong?.call();
}
