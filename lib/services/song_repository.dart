import '../core/song.dart';
import 'holy_client.dart';
import 'song_cache.dart';

/// Результат загрузки песни: сама песня и признак, что она взята из кэша.
class LoadedSong {
  const LoadedSong(this.song, {required this.fromCache});

  final Song song;
  final bool fromCache;
}

/// Общая логика получения песни: кэш → сайт. Используется и экраном
/// приложения, и MCP-сервером, чтобы срок жизни кэша был одинаковым.
class SongRepository {
  SongRepository({required this.client, required this.cache});

  final HolyClient client;
  final SongCache cache;

  /// Проверенные песни из встроенного набора: они не устаревают, потому что
  /// сайт защищается от копирования подменой текста.
  static const bundledIds = <int>{
    14660,
    17087,
    7666,
    84027,
    49917,
    9151,
    752,
    12811,
    37665,
    68766,
    4764,
    33095,
    104,
    12412,
    46976,
    41145,
    4745,
    42844,
    3852,
    1962,
  };

  bool isStale(Song s) {
    // Записи, сохранённые старым клиентом (до перехода на /p/{id}/data),
    // могли содержать подменный текст — перезагружаем их с сайта.
    if (s.cacheVersion < Song.currentCacheVersion) return true;
    if (bundledIds.contains(s.id)) return false;
    // Остальной кэш живёт 14 дней: тексты песен меняются редко.
    return DateTime.now().difference(s.fetchedAt).inDays > 14;
  }

  /// Загружает песню по ссылке или ID. [refresh] — принудительно с сайта.
  Future<LoadedSong> load(
    SongRef ref, {
    required bool useCache,
    bool refresh = false,
  }) async {
    if (useCache && !refresh) {
      final cached = await cache.read(ref.id);
      if (cached != null && !isStale(cached)) {
        return LoadedSong(cached, fromCache: true);
      }
    }
    final fresh = await client.fetch(ref);
    if (useCache) await cache.write(fresh);
    return LoadedSong(fresh, fromCache: false);
  }
}
