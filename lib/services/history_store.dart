import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Одна строка истории запросов: успешная песня или неудачный запрос по ID.
class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.at,
    this.title,
    this.artist,
    this.error,
  });

  final int id;
  final String? title;
  final String? artist;
  final String? error;
  final DateTime at;

  bool get ok => title != null && title!.isNotEmpty;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'error': error,
    'at': at.toUtc().toIso8601String(),
  };

  static HistoryEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! num) return null;
    return HistoryEntry(
      id: id.toInt(),
      title: raw['title'] as String?,
      artist: raw['artist'] as String?,
      error: raw['error'] as String?,
      at:
          DateTime.tryParse((raw['at'] as String?) ?? '')?.toLocal() ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Хранение истории запросов в SharedPreferences (JSON-строка).
class HistoryStore {
  static const _key = 'request_history';

  Future<List<HistoryEntry>> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .map(HistoryEntry.fromJson)
          .whereType<HistoryEntry>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(List<HistoryEntry> items) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        _key,
        jsonEncode(items.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }
}
