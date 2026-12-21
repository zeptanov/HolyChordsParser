import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/services/holy_client.dart';
import 'package:holychords_parser/services/settings.dart';
import 'package:holychords_parser/services/song_cache.dart';
import 'package:holychords_parser/ui/controller.dart';
import 'package:holychords_parser/ui/home_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpMs(WidgetTester tester, [int ms = 150]) async {
  await tester.pump(Duration(milliseconds: ms));
}

void main() {
  testWidgets('телефон 360×800: экран и карточка песни без переполнений', (
    tester,
  ) async {

    SharedPreferences.setMockInitialValues({
      'flutter.strip_chords': true,
      'flutter.remove_duplicates': true,
      'flutter.keep_sections': true,
      'flutter.clean_commentary': true,
      'flutter.use_cache': false,
      'flutter.dark_mode': false,
      'flutter.save_dir': '',
    });

    final body = File('test/fixtures/presentation_104.json').readAsStringSync();
    final mock = MockClient((req) async {
      if (req.url.path == '/p/104/data') {
        return http.Response.bytes(
          utf8.encode(body),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('not found', 404);
    });

    final dir = Directory.systemTemp.createTempSync('strofy_mobile_test_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final controller = AppController(
      settings: AppSettings(
        darkMode: false,
        useCache: false,
        saveDirPath: dir.path,
      ),
      client: HolyClient(httpClient: mock),
      cache: SongCache(dir: dir),
    );
    addTearDown(controller.dispose);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: HomePage(controller: controller)),
    );
    await pumpMs(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Ссылка или ID песни'), findsOneWidget);
    expect(find.text('Строфы'), findsOneWidget);
  });

  testWidgets('телефон 360×800: карточка песни, настройки и переключение вида', (
    tester,
  ) async {

    SharedPreferences.setMockInitialValues({
      'flutter.strip_chords': true,
      'flutter.remove_duplicates': true,
      'flutter.keep_sections': true,
      'flutter.clean_commentary': true,
      'flutter.use_cache': false,
      'flutter.dark_mode': false,
      'flutter.save_dir': '',
    });

    final body = File('test/fixtures/presentation_104.json').readAsStringSync();
    final mock = MockClient((req) async {
      if (req.url.path == '/p/104/data') {
        return http.Response.bytes(
          utf8.encode(body),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('not found', 404);
    });

    final dir = Directory.systemTemp.createTempSync('strofy_mobile_test2_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final controller = AppController(
      settings: AppSettings(
        darkMode: false,
        useCache: false,
        saveDirPath: dir.path,
      ),
      client: HolyClient(httpClient: mock),
      cache: SongCache(dir: dir),
    );
    addTearDown(controller.dispose);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: HomePage(controller: controller)),
    );
    await tester.runAsync(() => controller.fetch('104'));
    await pumpMs(tester, 2000);
    expect(tester.takeException(), isNull);
    expect(find.text('Океаны'), findsOneWidget);
    expect(find.text('Показать'), findsOneWidget);

    // Клавиатура не должна сбрасывать фокус поля ввода после загрузки песни.
    final field = find.byType(TextField);
    await tester.tap(field);
    await pumpMs(tester);
    final focused = FocusManager.instance.primaryFocus;
    expect(focused, isNotNull);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await pumpMs(tester);
    expect(tester.takeException(), isNull);
    expect(FocusManager.instance.primaryFocus, same(focused));
    expect(find.byType(TextField), findsOneWidget);
    tester.view.resetViewInsets();
    await pumpMs(tester);

    await tester.tap(find.text('Показать'));
    await pumpMs(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Скрыть'), findsOneWidget);
    expect(find.text('Чистить комментарии'), findsOneWidget);

    await tester.tap(find.text('Файл'));
    await pumpMs(tester);
    expect(tester.takeException(), isNull);

    // Кнопка «Сохранить файл» в карточке открывает окно сохранения,
    // а не сохраняет файл молча.
    await tester.tap(find.text('Сохранить файл').first);
    await pumpMs(tester, 300);
    expect(tester.takeException(), isNull);
    expect(find.text('ФАЙЛ БУДЕТ СОХРАНЁН'), findsOneWidget);
    expect(find.textContaining('Файл сохранён'), findsNothing);
  });
}

