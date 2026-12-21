import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:screen_retriever/screen_retriever.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

/// Минимальный и стандартный размеры окна приложения.
const windowMinSize = Size(820, 580);
const windowDefaultSize = Size(1120, 760);

const _kBounds = 'window_bounds';
const _kMaximized = 'window_maximized';

/// Сохранённое состояние окна между запусками.
class SavedWindowState {
  const SavedWindowState({this.bounds, this.maximized = false});

  final Rect? bounds;
  final bool maximized;
}

/// Читает сохранённые размер, позицию и признак разворачивания.
/// Если окно больше не помещается на подключённые экраны (или монитор
/// отключили), координаты аккуратно подправляются.
Future<SavedWindowState> loadSavedWindowState() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final maximized = prefs.getBool(_kMaximized) ?? false;
    final raw = prefs.getString(_kBounds);
    if (raw == null) return SavedWindowState(maximized: maximized);
    final decoded = jsonDecode(raw);
    if (decoded is! List || decoded.length != 4) {
      return SavedWindowState(maximized: maximized);
    }
    final vals = decoded.map((e) => (e as num).toDouble()).toList();
    if (vals.any((v) => !v.isFinite)) {
      return SavedWindowState(maximized: maximized);
    }
    final rect = Rect.fromLTWH(vals[0], vals[1], vals[2], vals[3]);
    return SavedWindowState(
      bounds: await _fitToDisplays(rect),
      maximized: maximized,
    );
  } catch (_) {
    return const SavedWindowState();
  }
}

Future<Rect> _fitToDisplays(Rect r) async {
  final areas = <Rect>[];
  try {
    final displays = await screenRetriever.getAllDisplays();
    for (final d in displays) {
      final pos = d.visiblePosition ?? Offset.zero;
      final size = d.visibleSize ?? d.size;
      if (size.width > 0 && size.height > 0) {
        areas.add(Rect.fromLTWH(pos.dx, pos.dy, size.width, size.height));
      }
    }
  } catch (_) {
    // список экранов недоступен — оставляем размеры как есть
  }
  return fitWindowRect(r, areas);
}

/// Подгоняет сохранённую рамку окна под доступные экраны [areas].
/// Рамка не меньше минимального размера, не больше экрана и не уезжает
/// целиком за его пределы (заголовок остаётся видимым).
Rect fitWindowRect(Rect r, List<Rect> areas) {
  if (areas.isEmpty) {
    final w = math.min(math.max(r.width, windowMinSize.width), 20000.0);
    final h = math.min(math.max(r.height, windowMinSize.height), 20000.0);
    return Rect.fromLTWH(r.left, r.top, w, h);
  }

  // Экран с наибольшим пересечением сохранённой рамки.
  var best = areas.first;
  var bestOverlap = 0.0;
  for (final area in areas) {
    final inter = area.intersect(r);
    if (inter.width <= 0 || inter.height <= 0) continue;
    final overlap = inter.width * inter.height;
    if (overlap > bestOverlap) {
      bestOverlap = overlap;
      best = area;
    }
  }

  final w = math.min(
    math.max(r.width, windowMinSize.width),
    math.max(best.width, windowMinSize.width),
  );
  final h = math.min(
    math.max(r.height, windowMinSize.height),
    math.max(best.height, windowMinSize.height),
  );

  // Окно целиком помещается на выбранный экран; если сохранённая позиция
  // теперь вне его — прижимаем к краю.
  final fitsW = w <= best.width;
  final fitsH = h <= best.height;
  final keepX = fitsW ? w : 160.0;
  final keepY = fitsH ? h : 50.0;
  final minX = best.left - w + math.min(keepX, w);
  final maxX = best.right - math.min(keepX, best.width);
  final minY = best.top - h + math.min(keepY, h);
  final maxY = best.bottom - math.min(keepY, best.height);
  var x = r.left;
  var y = r.top;
  if (minX <= maxX) x = x.clamp(minX, maxX).toDouble();
  if (minY <= maxY) y = y.clamp(minY, maxY).toDouble();
  return Rect.fromLTWH(x, y, w, h);
}

/// Следит за размерами и положением окна и записывает их в настройки
/// (с небольшой задержкой, чтобы не дёргать диск при перетаскивании).
class WindowGeometryKeeper extends WindowListener {
  WindowGeometryKeeper(this._prefs);

  final SharedPreferences _prefs;
  Timer? _timer;

  @override
  void onWindowResize() => _schedule();

  @override
  void onWindowMove() => _schedule();

  @override
  void onWindowResized() => _schedule(Duration.zero);

  @override
  void onWindowMoved() => _schedule(Duration.zero);

  @override
  void onWindowMaximize() => _saveMaximized(true);

  @override
  void onWindowUnmaximize() {
    _saveMaximized(false);
    _schedule();
  }

  @override
  void onWindowRestore() => _schedule();

  @override
  void onWindowClose() => _save(includeMaximized: true);

  void _schedule([Duration delay = const Duration(milliseconds: 180)]) {
    _timer?.cancel();
    _timer = Timer(delay, _save);
  }

  Future<void> _saveMaximized(bool value) async {
    try {
      await _prefs.setBool(_kMaximized, value);
    } catch (_) {}
  }

  Future<void> _save({bool includeMaximized = false}) async {
    try {
      final maximized = await windowManager.isMaximized();
      if (includeMaximized) await _saveMaximized(maximized);
      if (maximized) return; // сохраняем «нормальную» рамку, не экран целиком
      if (await windowManager.isMinimized()) return;
      final b = await windowManager.getBounds();
      if (!b.width.isFinite ||
          !b.height.isFinite ||
          b.width < 400 ||
          b.height < 300) {
        return;
      }
      await _prefs.setString(
        _kBounds,
        jsonEncode([b.left, b.top, b.width, b.height]),
      );
    } catch (_) {}
  }
}
