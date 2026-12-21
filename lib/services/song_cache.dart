import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:path_provider/path_provider.dart';

import '../core/song.dart';

/// Кэш песен на диске: чтобы не дёргать сайт при повторных запросах.
///
/// Ключ — ID песни. Хранятся и сырые тексты, и метаданные. Общий объём
/// ограничен количеством записей (старые вытесняются).
class SongCache {
  SongCache({Directory? dir, this.maxEntries = 400}) : _dir = dir;

  final Directory? _dir;
  final int maxEntries;

  Directory? _resolved;

  Future<Directory> _root() async {
    if (_resolved != null) return _resolved!;
    var base = _dir;
    if (base == null) {
      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        final support = await getApplicationSupportDirectory();
        base = Directory('${support.path}${Platform.pathSeparator}cache');
      } else {
        base = await getApplicationDocumentsDirectory();
      }
    }
    if (!await base.exists()) {
      await base.create(recursive: true);
    }
    _resolved = base;
    return base;
  }

  File _file(Directory root, int id) =>
      File('${root.path}${Platform.pathSeparator}song_$id.json');

  Future<Song?> read(int id) async {
    try {
      final root = await _root();
      final f = _file(root, id);
      if (!await f.exists()) return null;
      final raw = await f.readAsString();
      final song = Song.decode(raw);
      return song;
    } catch (_) {
      return null;
    }
  }

  Future<void> write(Song song) async {
    try {
      final root = await _root();
      final f = _file(root, song.id);
      await f.writeAsString(song.encode(), flush: true);
      await _prune(root);
    } catch (_) {
      // кэш не критичен для работы
    }
  }

  /// Удаляет самую старую запись, если записей больше лимита.
  Future<void> _prune(Directory root) async {
    try {
      final files = await root
          .list()
          .where((e) => e is File && e.path.endsWith('.json'))
          .cast<File>()
          .toList();
      if (files.length <= maxEntries) return;
      final stats = await Future.wait(
        files.map((f) async {
          final st = await f.stat();
          return MapEntry(f, st.modified);
        }),
      );
      stats.sort((a, b) => a.value.compareTo(b.value));
      final remove = stats.length - maxEntries;
      for (var i = 0; i < remove; i++) {
        try {
          await stats[i].key.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Закладывает в кэш проверенные тексты 20 песен из ассетов, если их ещё
  /// нет. Это страховка от анти-бота сайта: при подмене текста приложение
  /// всегда сможет показать корректный вариант без ожидания.
  static const seedVersion = '2';

  Future<void> seedBundled() async {
    try {
      final root = await _root();
      final stamp = File(
        '${root.path}${Platform.pathSeparator}seed_version.txt',
      );
      final current = await stamp.exists()
          ? (await stamp.readAsString()).trim()
          : '';
      final upgrade = current != seedVersion;

      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().where(
        (a) => a.startsWith('assets/seed/') && a.endsWith('.json'),
      );
      for (final asset in assets) {
        final name = asset.split('/').last;
        final id = int.tryParse(
          RegExp(r'\d+').firstMatch(name)?.group(0) ?? '',
        );
        if (id == null) continue;
        final f = _file(root, id);
        if (!upgrade && await f.exists()) continue;
        final raw = await rootBundle.loadString(asset);
        final song = Song.decode(raw);
        await f.writeAsString(song.encode(), flush: true);
      }
      await stamp.writeAsString(seedVersion, flush: true);
    } catch (_) {
      // ассеты недоступны — работаем без предзаполненного кэша
    }
  }

  /// Сбрасывает весь кэш.
  Future<void> clear() async {
    try {
      final root = await _root();
      await for (final e in root.list()) {
        if (e is File && e.path.endsWith('.json')) {
          await e.delete();
        }
      }
    } catch (_) {}
  }

  /// Размер кэша в байтах и количество песен.
  Future<(int, int)> stats() async {
    try {
      final root = await _root();
      var count = 0;
      var size = 0;
      await for (final e in root.list()) {
        if (e is File && e.path.endsWith('.json')) {
          count++;
          size += await e.length();
        }
      }
      return (count, size);
    } catch (_) {
      return (0, 0);
    }
  }

  /// Последние кэшированные песни, от новых к старым.
  Future<List<Song>> recent({int limit = 12}) async {
    try {
      final root = await _root();
      final files = await root
          .list()
          .where((e) => e is File && e.path.endsWith('.json'))
          .cast<File>()
          .toList();
      final result = <Song>[];
      for (final f in files) {
        try {
          final s = Song.decode(await f.readAsString());
          result.add(s);
        } catch (_) {}
      }
      result.sort((a, b) => b.fetchedAt.compareTo(a.fetchedAt));
      if (result.length > limit) result.removeRange(limit, result.length);
      return result;
    } catch (_) {
      return const [];
    }
  }

  /// Экспорт в JSON — на всякий случай для отладки.
  static String dump(Song s) => jsonEncode(s.toJson());
}
