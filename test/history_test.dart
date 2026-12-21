import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/services/history_store.dart';
import 'package:holychords_parser/services/holy_client.dart';
import 'package:holychords_parser/services/settings.dart';
import 'package:holychords_parser/services/song_cache.dart';
import 'package:holychords_parser/ui/controller.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('открытие песни из истории не переставляет список', () async {
    final entries = [
      HistoryEntry(
        id: 150,
        title: 'Излей дождь',
        artist: 'Виталий Ефремочкин',
        at: DateTime(2026, 12, 20, 10),
      ),
      HistoryEntry(
        id: 104,
        title: 'Океаны',
        artist: 'Hillsong Ukraine',
        at: DateTime(2026, 12, 20, 9),
      ),
      HistoryEntry(
        id: 33175,
        title: 'Будь мне отрадой!',
        artist: 'Александр Красов',
        at: DateTime(2026, 12, 20, 8),
      ),
    ];
    SharedPreferences.setMockInitialValues({
      'flutter.request_history': jsonEncode(
        entries.map((e) => e.toJson()).toList(),
      ),
      'flutter.strip_chords': true,
      'flutter.remove_duplicates': true,
      'flutter.keep_sections': true,
      'flutter.clean_commentary': true,
      'flutter.use_cache': true,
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

    final dir = Directory.systemTemp.createTempSync('strofy_history_test_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final controller = AppController(
      settings: AppSettings(darkMode: false, useCache: true),
      client: HolyClient(httpClient: mock),
      cache: SongCache(dir: dir),
    );
    await controller.init();
    expect(controller.history.map((e) => e.id), [150, 104, 33175]);

    await controller.openHistory(controller.history[1]);

    expect(controller.song?.id, 104);
    expect(controller.history.map((e) => e.id), [150, 104, 33175]);
    expect(controller.history[1].at, entries[1].at);
    controller.dispose();
  });
}
