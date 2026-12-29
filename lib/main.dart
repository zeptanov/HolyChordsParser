import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'services/settings.dart';
import 'services/song_cache.dart';
import 'services/window_state.dart';
import 'ui/controller.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final settings = await AppSettings.load();
  // Проверенные тексты песен-примеров кладём в кэш заранее.
  await SongCache().seedBundled();
  final controller = AppController(settings: settings);
  await controller.init();
  // Проверяем обновления на GitHub в фоне; ошибки не мешают работе.
  unawaited(controller.checkForUpdates());

  // Тема после перезапуска: применим сохранённый выбор сразу.
  // (Переключатель в панели окна меняет и flutter-тему, и фон окна.)

  if (_isDesktop) {
    await windowManager.ensureInitialized();
    final saved = await loadSavedWindowState();
    final prefs = await SharedPreferences.getInstance();
    final options = WindowOptions(
      size: saved.bounds?.size ?? windowDefaultSize,
      minimumSize: windowMinSize,
      center: saved.bounds == null,
      backgroundColor: settings.darkMode
          ? const Color(0xFF0D0D0D)
          : const Color(0xFFFFFFFF),
      titleBarStyle: TitleBarStyle.hidden,
      title: 'Строфы — holychords для Holyrics',
    );
    windowManager.waitUntilReadyToShow(options, () async {
      windowManager.addListener(WindowGeometryKeeper(prefs));
      if (saved.bounds != null) {
        try {
          await windowManager.setBounds(saved.bounds);
        } catch (_) {}
      }
      await windowManager.show();
      await windowManager.focus();
      if (saved.maximized) {
        try {
          await windowManager.maximize();
        } catch (_) {}
      }
      await windowManager.setTitle('Строфы — holychords для Holyrics');
    });
  }

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent),
  );

  runApp(StrofyApp(controller: controller));
}

bool get _isDesktop =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

class StrofyApp extends StatelessWidget {
  const StrofyApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final colors = controller.colors;
        final dark = colors.brightness == Brightness.dark;
        return MaterialApp(
          title: 'Строфы',
          debugShowCheckedModeBanner: false,
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: dark
                  ? Brightness.light
                  : Brightness.dark,
              statusBarBrightness: colors.brightness,
              systemNavigationBarColor: colors.canvas,
              systemNavigationBarIconBrightness: dark
                  ? Brightness.light
                  : Brightness.dark,
            ),
            child: child!,
          ),
          theme: ThemeData(
            useMaterial3: true,
            brightness: colors.brightness,
            scaffoldBackgroundColor: colors.canvas,
            fontFamily: 'GolosText',
            colorScheme: ColorScheme.fromSeed(
              seedColor: colors.ink,
              brightness: colors.brightness,
              surface: colors.canvas,
            ),
            splashFactory: NoSplash.splashFactory,
            // Плавная смена темы без «вспышки» промежуточных цветов.
            pageTransitionsTheme: const PageTransitionsTheme(),
          ),
          themeAnimationDuration: const Duration(milliseconds: 220),
          themeAnimationCurve: Curves.easeOut,
          home: HomePage(controller: controller),
        );
      },
    );
  }
}
