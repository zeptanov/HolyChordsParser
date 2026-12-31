import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/decoder.dart';
import '../core/formatter.dart';
import '../core/song.dart';
import '../core/version.dart';
import '../mcp/mcp_backend.dart';
import '../mcp/mcp_server.dart';
import '../services/history_store.dart';
import '../services/holy_client.dart';
import '../services/settings.dart';
import '../services/song_cache.dart';
import '../services/song_repository.dart';
import '../services/updater.dart';
import 'theme.dart';

/// Настройки приложения, которые видит пользователь.
class Toast {
  Toast(this.message, {this.isError = false, this.isCache = false});
  final String message;
  final bool isError;
  final bool isCache;
}

class AppController extends ChangeNotifier {
  AppController({
    required this.settings,
    HolyClient? client,
    SongCache? cache,
    UpdateService? updater,
  }) : client = client ?? HolyClient(),
       cache = cache ?? SongCache(),
       updater = updater ?? UpdateService() {
    _repository = SongRepository(client: this.client, cache: this.cache);
    mcp = McpServer(
      backend: McpBackend(
        settings: settings,
        repository: _repository,
        cache: this.cache,
        historyStore: _historyStore,
        currentSong: _currentSongSnapshot,
      ),
      version: kAppVersion,
    );
  }

  final AppSettings settings;
  final HolyClient client;
  final SongCache cache;
  final UpdateService updater;
  late final SongRepository _repository;

  /// Встроенный локальный MCP-сервер для ИИ-клиентов.
  late final McpServer mcp;

  CurrentSongSnapshot? _currentSongSnapshot() {
    final s = song;
    final r = result;
    if (s == null || r == null) return null;
    return CurrentSongSnapshot(song: s, result: r, fromCache: fromCache);
  }

  final inputController = TextEditingController();

  StrofyColors get colors =>
      settings.darkMode ? StrofyColors.dark : StrofyColors.light;

  /// Пока false — показываем только поле ввода и кнопку.
  /// Становится true после первого нажатия «Разобрать» (или при загрузке песни).
  bool settingsRevealed = false;

  bool loading = false;
  String? errorMessage;
  String? errorCode;
  Toast? toast;
  Song? song;
  ParseResult? result;
  bool fromCache = false;
  bool rawView = false;
  bool showOnlyOriginal = false;
  double previewScale = 1.0;
  DateTime? cachedAt;
  bool busy = false;
  List<Song> recent = const [];

  /// История запросов (новые сверху), сохраняется между запусками.
  List<HistoryEntry> history = const [];
  final _historyStore = HistoryStore();

  int _requestSeq = 0;

  /// Обновления приложения: последняя найденная версия и прогресс скачивания.
  AppUpdate? updateInfo;
  bool updateDownloading = false;
  int updatePercent = 0;

  bool get updateAvailable => updateInfo != null && !updateDownloading;

  /// Открытие песни из боковой истории не переставляет список:
  /// элемент остаётся на своём месте, чтобы панель не «прыгала».
  bool _keepHistoryOrder = false;

  ParseOptions get options => ParseOptions(
    stripChords: settings.stripChords,
    removeDuplicates: settings.removeDuplicates,
    keepSections: settings.keepSections,
    cleanCommentary: settings.cleanCommentary,
  );

  String get fileTitle =>
      song == null ? '—' : FileNaming.fileName(song!.title, song!.artist);

  /// Тихо проверяет обновления на GitHub (только на Windows). Ошибки сети
  /// не мешают работе приложения — просто не показываем кнопку.
  Future<void> checkForUpdates() async {
    if (!Platform.isWindows) return;
    try {
      final found = await updater.check();
      if (found == null) return;
      updateInfo = found;
      notifyListeners();
    } catch (_) {}
  }

  /// Скачивает установщик с GitHub, запускает его и закрывает приложение:
  /// установщик заменит файлы и сам перезапустит «Строфы» (тихий режим).
  Future<void> installUpdate() async {
    final u = updateInfo;
    if (u == null || updateDownloading) return;
    updateDownloading = true;
    updatePercent = 0;
    toast = null;
    notifyListeners();
    var lastPercent = -1;
    try {
      final temp = await getTemporaryDirectory();
      final installer = await updater.download(
        u,
        directory: temp.path,
        onProgress: (received, total) {
          if (total <= 0) return;
          final pct = ((received * 100) / total).floor().clamp(0, 100);
          if (pct == lastPercent || (pct < 100 && pct - lastPercent < 2)) return;
          lastPercent = pct;
          updatePercent = pct;
          notifyListeners();
        },
      );
      updatePercent = 100;
      notifyListeners();
      await updater.installAndRestart(installer);
      // Даём установщику стартовать, затем выходим: иначе он не сможет
      // заменить запущенный exe. Установщик запустит «Строфы» заново.
      await Future.delayed(const Duration(milliseconds: 400));
      exit(0);
    } catch (e) {
      updateDownloading = false;
      updatePercent = 0;
      final message = e is UpdateException ? e.message : '$e';
      toast = Toast('Не удалось обновить: $message', isError: true);
      notifyListeners();
    }
  }

  Future<void> init() async {
    recent = await cache.recent();
    history = await _historyStore.load();
    if (settings.mcpEnabled) {
      await mcp.start(port: settings.mcpPort);
    }
    notifyListeners();
  }

  Future<void> _remember(Song s, {bool keepOrder = false}) async {
    final existing = history.indexWhere((e) => e.id == s.id);
    final entry = HistoryEntry(
      id: s.id,
      title: s.title,
      artist: s.artist,
      at: keepOrder && existing >= 0 ? history[existing].at : DateTime.now(),
    );
    if (keepOrder && existing >= 0) {
      // Обновляем запись на месте, не меняя порядок списка.
      history = [
        for (final e in history) e.id == s.id ? entry : e,
      ];
    } else {
      history = [entry, ...history.where((e) => e.id != s.id)];
    }
    if (history.length > 60) history = history.sublist(0, 60);
    notifyListeners();
    await _historyStore.save(history);
  }

  Future<void> _rememberFailure(
    int id,
    String message, {
    bool keepOrder = false,
  }) async {
    final existing = history.indexWhere((e) => e.id == id);
    final entry = HistoryEntry(
      id: id,
      error: message,
      at: keepOrder && existing >= 0 ? history[existing].at : DateTime.now(),
    );
    if (keepOrder && existing >= 0) {
      history = [
        for (final e in history) e.id == id ? entry : e,
      ];
    } else {
      history = [entry, ...history.where((e) => e.id != id)];
    }
    if (history.length > 60) history = history.sublist(0, 60);
    notifyListeners();
    await _historyStore.save(history);
  }

  Future<void> clearHistory() async {
    history = const [];
    notifyListeners();
    await _historyStore.save(const []);
  }

  /// Повторный запрос из истории по ID. Запись остаётся на своём месте.
  Future<void> openHistory(HistoryEntry e) async {
    inputController.text = '${e.id}';
    _keepHistoryOrder = true;
    try {
      await fetch(inputController.text);
    } finally {
      _keepHistoryOrder = false;
    }
  }

  void setToast(Toast? t) {
    toast = t;
    notifyListeners();
  }

  void clearToast() {
    if (toast != null) {
      toast = null;
      notifyListeners();
    }
  }

  void toggleTheme() {
    settings.darkMode = !settings.darkMode;
    settings.save();
    notifyListeners();
  }

  // ---------------------------------------------------------------- загрузка

  Future<void> fetchInput() async {
    await fetch(inputController.text);
  }

  Future<void> fetch(String text) async {
    settingsRevealed = true;
    final ref = SongRef.parse(text);
    if (ref == null) {
      errorMessage =
          'Это не похоже на ссылку или ID песни holychords.pro.\n'
          'Пример: 14660 или https://holychords.pro/14660';
      errorCode = 'input';
      notifyListeners();
      return;
    }
    final seq = ++_requestSeq;
    loading = true;
    errorMessage = null;
    errorCode = null;
    toast = null;
    notifyListeners();

    try {
      // 1. Кэш
      if (settings.useCache) {
        final cached = await cache.read(ref.id);
        if (cached != null && !_repository.isStale(cached)) {
          if (seq != _requestSeq) return;
          applySong(cached, fromCache: true);
          loading = false;
          notifyListeners();
          await _remember(cached, keepOrder: _keepHistoryOrder);
          return;
        }
      }
      // 2. Сайт
      final fresh = await client.fetch(ref);
      if (seq != _requestSeq) return;
      if (settings.useCache) {
        await cache.write(fresh);
      }
      applySong(fresh, fromCache: false);
      recent = await cache.recent();
      loading = false;
      notifyListeners();
      await _remember(fresh, keepOrder: _keepHistoryOrder);
    } on HolyException catch (e) {
      if (seq != _requestSeq) return;
      loading = false;
      errorMessage = e.message;
      errorCode = e.code;
      notifyListeners();
      await _rememberFailure(ref.id, e.message, keepOrder: _keepHistoryOrder);
    } catch (e) {
      if (seq != _requestSeq) return;
      loading = false;
      errorMessage = 'Не удалось загрузить песню: $e';
      errorCode = 'unknown';
      notifyListeners();
      await _rememberFailure(ref.id, e.toString(), keepOrder: _keepHistoryOrder);
    }
  }

  void applySong(Song s, {required bool fromCache}) {
    settingsRevealed = true;
    song = s;
    fromCache = fromCache;
    cachedAt = s.fetchedAt;
    result = LyricsFormatter.format(s, options);
    errorMessage = null;
    errorCode = null;
    busy = false;
  }

  /// Пользователь хочет свежую версию в обход кэша.
  Future<void> refresh() async {
    if (song == null) return;
    final ref = SongRef(song!.id);
    final seq = ++_requestSeq;
    loading = true;
    notifyListeners();
    try {
      final fresh = await client.fetch(ref);
      if (seq != _requestSeq) return;
      if (settings.useCache) await cache.write(fresh);
      applySong(fresh, fromCache: false);
      recent = await cache.recent();
      loading = false;
      notifyListeners();
      // Обновление текущей песни не должно переставлять её в истории.
      await _remember(fresh, keepOrder: true);
    } on HolyException catch (e) {
      if (seq != _requestSeq) return;
      loading = false;
      errorMessage = e.message;
      errorCode = e.code;
      notifyListeners();
    } catch (e) {
      if (seq != _requestSeq) return;
      loading = false;
      errorMessage = 'Не удалось обновить песню: $e';
      notifyListeners();
    }
  }

  Future<void> openRecent(Song s) async {
    inputController.text = 'https://holychords.pro/${s.id}';
    await fetch(inputController.text);
  }

  // ------------------------------------------------------------- настройки

  void setStripChords(bool v) {
    settings.stripChords = v;
    _reformatAndSave();
  }

  void setRemoveDuplicates(bool v) {
    settings.removeDuplicates = v;
    _reformatAndSave();
  }

  void setKeepSections(bool v) {
    settings.keepSections = v;
    _reformatAndSave();
  }

  void setCleanCommentary(bool v) {
    settings.cleanCommentary = v;
    _reformatAndSave();
  }

  void setUseCache(bool v) {
    settings.useCache = v;
    settings.save();
    notifyListeners();
  }

  // ------------------------------------------------------------ MCP-сервер

  /// Включает или выключает локальный MCP-сервер и запоминает выбор.
  Future<void> setMcpEnabled(bool enabled) async {
    if (settings.mcpEnabled != enabled) {
      settings.mcpEnabled = enabled;
      await settings.save();
      notifyListeners();
    }
    if (enabled) {
      if (!mcp.isRunning) {
        await mcp.start(port: settings.mcpPort);
      }
    } else {
      await mcp.stop();
    }
  }

  /// Меняет порт MCP-сервера; если сервер включён — перезапускает его.
  Future<void> setMcpPort(int port) async {
    if (!AppSettings.isValidMcpPort(port)) return;
    final changed = settings.mcpPort != port;
    settings.mcpPort = port;
    await settings.save();
    if (settings.mcpEnabled && (changed || !mcp.isRunning)) {
      await mcp.start(port: port);
    }
    notifyListeners();
  }

  void _reformatAndSave() {
    settings.save();
    if (song != null) {
      result = LyricsFormatter.format(song!, options);
    }
    notifyListeners();
  }

  void toggleRaw() {
    rawView = !rawView;
    notifyListeners();
  }

  void setPreviewScale(double v) {
    previewScale = v.clamp(0.85, 1.35);
    notifyListeners();
  }

  /// Сбросить экран к стартовому состоянию (только поле ввода).
  void resetToStart() {
    song = null;
    result = null;
    errorMessage = null;
    errorCode = null;
    toast = null;
    settingsRevealed = false;
    notifyListeners();
  }

  // ------------------------------------------------------------ сохранение

  /// Сохраняет текущий результат в «название (автор).txt».
  /// Возвращает путь или null, если не было песни.
  Future<String?> saveFile({String? directory}) async {
    final s = song;
    final r = result;
    if (s == null || r == null) return null;
    busy = true;
    notifyListeners();
    try {
      final dir = directory ?? await settings.resolveSaveDir();
      final d = Directory(dir);
      if (!await d.exists()) {
        await d.create(recursive: true);
      }
      final path =
          '$dir${Platform.pathSeparator}${FileNaming.fileName(s.title, s.artist)}';
      await File(path).writeAsString('${r.output}\n', flush: true);
      toast = Toast('Файл сохранён: ${FileNaming.fileName(s.title, s.artist)}');
      busy = false;
      notifyListeners();
      return path;
    } catch (e) {
      toast = Toast('Не удалось сохранить файл: $e', isError: true);
      busy = false;
      notifyListeners();
      return null;
    }
  }

  /// Сохранить под другим именем/в другую папку (кнопка «Как…»).
  Future<String?> saveAs(String fileName, String directory) async {
    final r = result;
    if (r == null) return null;
    busy = true;
    notifyListeners();
    try {
      final d = Directory(directory);
      if (!await d.exists()) await d.create(recursive: true);
      final path = '$directory${Platform.pathSeparator}$fileName';
      await File(path).writeAsString('${r.output}\n', flush: true);
      toast = Toast('Файл сохранён: $fileName');
      busy = false;
      notifyListeners();
      return path;
    } catch (e) {
      toast = Toast('Не удалось сохранить файл: $e', isError: true);
      busy = false;
      notifyListeners();
      return null;
    }
  }

  Future<void> changeSaveDir() async {
    final current = await settings.resolveSaveDir();
    final picked = await AppSettings.pickDirectory(initial: current);
    if (picked != null) {
      settings.saveDirPath = picked;
      await settings.save();
      notifyListeners();
    }
  }

  Future<void> resetSaveDir() async {
    settings.saveDirPath = '';
    await settings.save();
    notifyListeners();
  }

  Future<void> openExternal(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      toast = Toast('Не удалось открыть ссылку', isError: true);
      notifyListeners();
    }
  }

  Future<void> copyOutput() async {
    final r = result;
    if (r == null) return;
    await Clipboard.setData(ClipboardData(text: r.output));
    toast = Toast('Текст скопирован в буфер обмена');
    notifyListeners();
  }

  @override
  void dispose() {
    inputController.dispose();
    mcp.dispose();
    client.close();
    updater.close();
    super.dispose();
  }
}

/// Утилита, чтобы не тащить в каждый виджет флаг доступности.
bool isDesktopPlatform() => !Platform.isAndroid && !Platform.isIOS;

/// Декоративный орнамент из инициалов песни (тонкие «нотные» линии).
int ornamentSeed(String s) => StableRandom.seedOf(s);
