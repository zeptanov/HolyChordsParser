import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/version.dart';

/// Доступное обновление с GitHub Releases.
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.assetName,
    required this.downloadUrl,
    required this.releaseUrl,
    this.notes = '',
  });

  final String version;
  final String assetName;
  final String downloadUrl;
  final String releaseUrl;
  final String notes;
}

class UpdateException implements Exception {
  UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Разбирает версию вида «1.4.0», «v1.4», «1.4.0+6» в три числа.
List<int>? parseVersion(String raw) {
  var s = raw.trim();
  if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
  s = s.split('+').first.split('-').first;
  final m = RegExp(r'^(\d+)(?:\.(\d+))?(?:\.(\d+))?$').firstMatch(s);
  if (m == null) return null;
  return [
    int.parse(m.group(1)!),
    int.parse(m.group(2) ?? '0'),
    int.parse(m.group(3) ?? '0'),
  ];
}

/// Версия в каноническом виде «MAJOR.MINOR.PATCH» или null.
String? normalizeVersion(String raw) {
  final p = parseVersion(raw);
  if (p == null) return null;
  return '${p[0]}.${p[1]}.${p[2]}';
}

/// Сравнивает две версии: -1 (a < b), 0 (равны) или 1 (a > b).
int compareVersions(String a, String b) {
  final pa = parseVersion(a);
  final pb = parseVersion(b);
  if (pa == null || pb == null) {
    if (pa == null && pb == null) return 0;
    return pa == null ? -1 : 1;
  }
  for (var i = 0; i < 3; i++) {
    final d = pa[i].compareTo(pb[i]);
    if (d != 0) return d < 0 ? -1 : 1;
  }
  return 0;
}

/// Проверка обновлений по последнему релизу GitHub и загрузка установщика.
class UpdateService {
  UpdateService({
    http.Client? httpClient,
    this.repo = 'zeptanov/HolyChordsParser',
    this.currentVersion = kAppVersion,
    this.timeout = const Duration(seconds: 20),
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final String repo;
  final String currentVersion;
  final Duration timeout;

  static const _ua = 'Strofy-Updater';

  Uri get _latestUrl =>
      Uri.parse('https://api.github.com/repos/$repo/releases/latest');

  /// Возвращает описание обновления, если на GitHub есть более новая версия
  /// с exe-установщиком. Если обновления нет — null.
  Future<AppUpdate?> check() async {
    final res = await _http
        .get(
          _latestUrl,
          headers: const {
            'Accept': 'application/vnd.github+json',
            'User-Agent': _ua,
          },
        )
        .timeout(timeout);
    if (res.statusCode != 200) {
      throw UpdateException('GitHub ответил с кодом ${res.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw UpdateException('Неожиданный ответ GitHub');
    }
    if (decoded['draft'] == true || decoded['prerelease'] == true) return null;

    final tag = (decoded['tag_name'] as String? ?? '').trim();
    final version = normalizeVersion(tag);
    if (version == null) return null;
    if (compareVersions(version, currentVersion) <= 0) return null;

    // Ищем установщик: предпочитаем Strofy-Setup-*.exe, иначе любой .exe.
    final assets = decoded['assets'];
    Map<String, dynamic>? exe;
    if (assets is List) {
      for (final raw in assets) {
        if (raw is! Map) continue;
        final name = (raw['name'] as String? ?? '').trim();
        final lower = name.toLowerCase();
        if (!lower.endsWith('.exe')) continue;
        final url = raw['browser_download_url'] as String? ?? '';
        if (url.isEmpty) continue;
        if (lower.startsWith('strofy-setup-')) {
          exe = Map<String, dynamic>.from(raw);
          break;
        }
        exe ??= Map<String, dynamic>.from(raw);
      }
    }
    if (exe == null) return null;

    return AppUpdate(
      version: version,
      assetName: exe['name'] as String? ?? 'Strofy-Setup-$version.exe',
      downloadUrl: exe['browser_download_url'] as String,
      releaseUrl:
          decoded['html_url'] as String? ??
          'https://github.com/$repo/releases/latest',
      notes: decoded['body'] as String? ?? '',
    );
  }

  /// Скачивает установщик из релиза GitHub и возвращает файл на диске.
  Future<File> download(
    AppUpdate update, {
    String? directory,
    void Function(int received, int total)? onProgress,
  }) async {
    final uri = Uri.parse(update.downloadUrl);
    final host = uri.host.toLowerCase();
    if (uri.scheme != 'https' ||
        !(host == 'github.com' || host.endsWith('.githubusercontent.com'))) {
      throw UpdateException('Ссылка загрузки должна вести на GitHub');
    }

    final dir = directory ?? Directory.systemTemp.path;
    await Directory(dir).create(recursive: true);

    final req = http.Request('GET', uri);
    req.headers['User-Agent'] = _ua;
    req.headers['Accept'] = 'application/octet-stream';
    final res = await _http.send(req).timeout(timeout);
    if (res.statusCode != 200) {
      throw UpdateException(
        'Не удалось скачать обновление (код ${res.statusCode})',
      );
    }

    final total = res.contentLength ?? -1;
    final safeName = update.assetName.replaceAll(
      RegExp(r'[^A-Za-z0-9._-]'),
      '_',
    );
    final file = File('$dir${Platform.pathSeparator}$safeName');
    final sink = file.openWrite();
    var received = 0;
    try {
      await for (final chunk in res.stream.timeout(
        const Duration(seconds: 60),
      )) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      if (e is UpdateException) rethrow;
      throw UpdateException('Загрузка прервалась: $e');
    }

    if (received == 0) {
      try {
        await file.delete();
      } catch (_) {}
      throw UpdateException('GitHub вернул пустой файл');
    }
    if (total > 0 && received != total) {
      try {
        await file.delete();
      } catch (_) {}
      throw UpdateException(
        'Загрузка прервалась на $received из $total байт',
      );
    }
    return file;
  }

  /// Запускает установщик в тихом режиме и не ждёт его завершения.
  /// После этого приложение должно закрыться: установщик заменит файлы
  /// и сам запустит «Строфы» заново.
  Future<void> installAndRestart(File installer) async {
    if (!Platform.isWindows) {
      throw UpdateException('Автообновление доступно только в Windows');
    }
    if (!await installer.exists()) {
      throw UpdateException('Установщик не найден');
    }
    await Process.start(
      installer.path,
      const [
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/CLOSEAPPLICATIONS',
      ],
      mode: ProcessStartMode.detached,
    );
  }

  void close() {
    try {
      _http.close();
    } catch (_) {}
  }
}
