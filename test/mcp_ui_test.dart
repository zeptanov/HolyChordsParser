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

void main() {
  testWidgets('MCP: кнопка в шапке открывает настройки и команду подключения', (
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

    final dir = Directory.systemTemp.createTempSync('strofy_mcp_ui_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final controller = AppController(
      settings: AppSettings(darkMode: false, useCache: false, saveDirPath: dir.path),
      client: HolyClient(
        httpClient: MockClient((_) async => http.Response('not found', 404)),
      ),
      cache: SongCache(dir: dir),
    );
    addTearDown(controller.dispose);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: HomePage(controller: controller)),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.takeException(), isNull);
    expect(find.text('MCP'), findsOneWidget);

    await tester.tap(find.text('MCP'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);

    expect(find.text('MCP-СЕРВЕР'), findsOneWidget);
    expect(find.text('Подключение ИИ по MCP'), findsOneWidget);
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.textContaining('claude mcp add --transport http strofy'), findsOneWidget);
    expect(find.text('Выключен'), findsOneWidget);
    expect(find.text('strofy_parse_song'), findsOneWidget);

    // Вкладка Codex меняет команду подключения.
    await tester.tap(find.text('Codex'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.textContaining('codex mcp add strofy --url'), findsOneWidget);

    // Вкладка JSON показывает конфигурацию mcpServers.
    await tester.tap(find.text('Cursor / JSON'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.textContaining('"mcpServers"'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Неверный порт не сохраняется и показывает подсказку.
    final portField = find.byWidgetPredicate(
      (w) => w is TextField && w.controller?.text == '3846',
    );
    expect(portField, findsOneWidget);
    await tester.enterText(portField, '80');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Применить'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Порт — число от 1024 до 65535'), findsOneWidget);
    expect(controller.settings.mcpPort, 3846);
  });
}
