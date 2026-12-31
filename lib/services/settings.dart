import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Пользовательские настройки: чекбоксы разбора, путь сохранения, тема.
class AppSettings {
  AppSettings({
    this.stripChords = true,
    this.removeDuplicates = true,
    this.keepSections = true,
    this.cleanCommentary = true,
    this.saveDirPath = '',
    this.darkMode = false,
    this.useCache = true,
    this.mcpEnabled = false,
    this.mcpPort = defaultMcpPort,
  });

  bool stripChords;
  bool removeDuplicates;
  bool keepSections;
  bool cleanCommentary;
  String saveDirPath;
  bool darkMode;
  bool useCache;

  /// Локальный MCP-сервер для ИИ-клиентов: включён ли и на каком порту.
  bool mcpEnabled;
  int mcpPort;

  static const int defaultMcpPort = 3846;

  static bool isValidMcpPort(int port) => port >= 1024 && port <= 65535;

  static const _kStrip = 'strip_chords';
  static const _kDedup = 'remove_duplicates';
  static const _kSections = 'keep_sections';
  static const _kComment = 'clean_commentary';
  static const _kDir = 'save_dir';
  static const _kDark = 'dark_mode';
  static const _kCache = 'use_cache';
  static const _kMcpEnabled = 'mcp_enabled';
  static const _kMcpPort = 'mcp_port';

  static Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    final savedPort = p.getInt(_kMcpPort) ?? defaultMcpPort;
    return AppSettings(
      stripChords: p.getBool(_kStrip) ?? true,
      removeDuplicates: p.getBool(_kDedup) ?? true,
      keepSections: p.getBool(_kSections) ?? true,
      cleanCommentary: p.getBool(_kComment) ?? true,
      saveDirPath: p.getString(_kDir) ?? '',
      darkMode: p.getBool(_kDark) ?? false,
      useCache: p.getBool(_kCache) ?? true,
      mcpEnabled: p.getBool(_kMcpEnabled) ?? false,
      mcpPort: isValidMcpPort(savedPort) ? savedPort : defaultMcpPort,
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kStrip, stripChords);
    await p.setBool(_kDedup, removeDuplicates);
    await p.setBool(_kSections, keepSections);
    await p.setBool(_kComment, cleanCommentary);
    await p.setString(_kDir, saveDirPath);
    await p.setBool(_kDark, darkMode);
    await p.setBool(_kCache, useCache);
    await p.setBool(_kMcpEnabled, mcpEnabled);
    await p.setInt(_kMcpPort, mcpPort);
  }

  /// Папка по умолчанию — рабочий стол (или Documents, если его нет).
  static Future<String> defaultSaveDir() async {
    if (Platform.isAndroid) {
      // На телефоне сохраняем в доступную пользователю папку загрузок
      // приложения (или в документы приложения, если она недоступна).
      try {
        final downloads = await getDownloadsDirectory();
        if (downloads != null) return downloads.path;
      } catch (_) {}
      try {
        final docs = await getApplicationDocumentsDirectory();
        return docs.path;
      } catch (_) {}
    }
    if (Platform.isWindows) {
      // 1. Настоящий путь рабочего стола из реестра (учитывает OneDrive и
      //    перенос папок). Переменные окружения у служб бывают неполными.
      final fromRegistry = await _windowsKnownFolder('Desktop');
      if (fromRegistry != null) return fromRegistry;
      final documents = await _windowsKnownFolder('Personal');
      if (documents != null) return documents;

      final home = Platform.environment['USERPROFILE'];
      final oneDrive = Platform.environment['OneDrive'];
      final candidates = <String>[
        if (oneDrive != null) '$oneDrive\\Desktop',
        if (home != null) '$home\\Desktop',
        if (oneDrive != null) '$oneDrive\\Документы',
        if (home != null) '$home\\Documents',
      ];
      for (final c in candidates) {
        if (await Directory(c).exists()) return c;
      }
    }
    final dirs = await _fallbackDirs();
    for (final d in dirs) {
      if (await Directory(d).exists()) return d;
    }
    return Platform.isWindows
        ? Directory.current.path
        : Directory.systemTemp.path;
  }

  /// Читает путь известной папки Windows из HKCU (Desktop, Personal, …).
  static Future<String?> _windowsKnownFolder(String valueName) async {
    try {
      final res = await Process.run('reg', [
        'query',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders',
        '/v',
        valueName,
      ]);
      if (res.exitCode != 0) return null;
      final out = res.stdout.toString();
      final m = RegExp('$valueName\\s+REG_(?:EXPAND_)?SZ\\s+(.+)')
          .firstMatch(out);
      if (m == null) return null;
      var path = m.group(1)!.trim();
      path = path.replaceAllMapped(
        RegExp(r'%([^%]+)%'),
        (mm) => Platform.environment[mm.group(1)!] ?? mm.group(0)!,
      );
      if (await Directory(path).exists()) return path;
    } catch (_) {}
    return null;
  }

  static Future<List<String>> _fallbackDirs() async {
    final out = <String>[];
    try {
      final home =
          Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      if (home != null) {
        out.add('$home/Desktop');
        out.add('$home/Рабочий стол');
        out.add('$home/Documents');
      }
    } catch (_) {}
    return out;
  }

  /// Эффективный путь сохранения: пользовательский или рабочий стол.
  Future<String> resolveSaveDir() async {
    final custom = saveDirPath.trim();
    if (custom.isNotEmpty) {
      final d = Directory(custom);
      if (await d.exists()) return custom;
      try {
        await d.create(recursive: true);
        return custom;
      } catch (_) {}
    }
    return defaultSaveDir();
  }

  /// Диалог выбора папки для сохранения.
  static Future<String?> pickDirectory({String? initial}) async {
    if (kIsWeb) return null;
    try {
      final dir = await getDirectoryPath(initialDirectory: initial);
      return dir;
    } catch (_) {
      return null;
    }
  }
}
