import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/core/formatter.dart';
import 'package:holychords_parser/core/song.dart';
import 'package:holychords_parser/mcp/mcp_backend.dart';
import 'package:holychords_parser/mcp/mcp_server.dart';
import 'package:holychords_parser/services/history_store.dart';
import 'package:holychords_parser/services/holy_client.dart';
import 'package:holychords_parser/services/settings.dart';
import 'package:holychords_parser/services/song_cache.dart';
import 'package:holychords_parser/services/song_repository.dart';
import 'package:holychords_parser/ui/controller.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Harness {
  _Harness({
    required this.dir,
    required this.settings,
    required this.cache,
    required this.repository,
    required this.backend,
    required this.server,
    required this.client,
  });

  final Directory dir;
  final AppSettings settings;
  final SongCache cache;
  final SongRepository repository;
  final McpBackend backend;
  final McpServer server;
  final HolyClient client;

  int get port => server.activePort!;
}

Future<_Harness> _createHarness({
  AppSettings? settings,
  CurrentSongSnapshot? Function()? current,
}) async {
  SharedPreferences.setMockInitialValues({});
  final dir = Directory.systemTemp.createTempSync('strofy_mcp_test_');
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
  final appSettings =
      settings ?? AppSettings(useCache: true, saveDirPath: dir.path);
  final client = HolyClient(httpClient: mock);
  final cache = SongCache(dir: Directory('${dir.path}${Platform.pathSeparator}cache'));
  final repository = SongRepository(client: client, cache: cache);
  final backend = McpBackend(
    settings: appSettings,
    repository: repository,
    cache: cache,
    historyStore: HistoryStore(),
    currentSong: current,
  );
  final server = McpServer(backend: backend, version: '1.5.0');
  final ok = await server.start(port: 0);
  expect(ok, isTrue, reason: server.error);

  addTearDown(() async {
    await server.stop();
    server.dispose();
    client.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  return _Harness(
    dir: dir,
    settings: appSettings,
    cache: cache,
    repository: repository,
    backend: backend,
    server: server,
    client: client,
  );
}

typedef _HttpResult = ({int status, HttpHeaders headers, String body});

Future<_HttpResult> _request(
  int port,
  String method,
  String path, {
  Object? json,
  String? rawBody,
  Map<String, String>? headers,
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:$port$path'),
    );
    headers?.forEach(req.headers.set);
    if (json != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(json));
    } else if (rawBody != null) {
      req.headers.contentType = ContentType.json;
      req.write(rawBody);
    }
    final res = await req.close();
    final text = await utf8.decoder.bind(res).join();
    return (status: res.statusCode, headers: res.headers, body: text);
  } finally {
    client.close(force: true);
  }
}

Future<Map<String, dynamic>> _rpc(
  int port,
  String method,
  Object? params, {
  int id = 1,
}) async {
  final res = await _request(
    port,
    'POST',
    '/mcp',
    json: {
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': ?params,
    },
  );
  expect(res.status, 200, reason: res.body);
  return jsonDecode(res.body) as Map<String, dynamic>;
}

Future<Map<String, dynamic>> _callTool(
  int port,
  String name, [
  Map<String, Object?> args = const {},
]) async {
  final body = await _rpc(port, 'tools/call', {
    'name': name,
    'arguments': args,
  });
  expect(body.containsKey('error'), isFalse, reason: '$body');
  return body['result'] as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Тесты поднимают настоящий локальный HTTP-сервер и ходят в него;
  // отключаем подмену HttpClient, которую ставит тестовый биндинг Flutter.
  HttpOverrides.global = null;

  group('Настройки MCP', () {
    test('по умолчанию выключен, порт 3846; выбор сохраняется', () async {
      SharedPreferences.setMockInitialValues({});
      final defaults = await AppSettings.load();
      expect(defaults.mcpEnabled, isFalse);
      expect(defaults.mcpPort, 3846);

      final s = AppSettings(mcpEnabled: true, mcpPort: 4567);
      await s.save();
      final loaded = await AppSettings.load();
      expect(loaded.mcpEnabled, isTrue);
      expect(loaded.mcpPort, 4567);

      expect(AppSettings.isValidMcpPort(80), isFalse);
      expect(AppSettings.isValidMcpPort(1024), isTrue);
      expect(AppSettings.isValidMcpPort(65535), isTrue);
      expect(AppSettings.isValidMcpPort(70000), isFalse);
    });

    test('битый сохранённый порт заменяется на 3846', () async {
      SharedPreferences.setMockInitialValues({
        'flutter.mcp_port': 80,
        'flutter.mcp_enabled': true,
      });
      final s = await AppSettings.load();
      expect(s.mcpEnabled, isTrue);
      expect(s.mcpPort, 3846);
    });
  });

  group('MCP-протокол', () {
    test('initialize, ping, capabilities и инструкции', () async {
      final h = await _createHarness();
      final res = await _rpc(h.port, 'initialize', {
        'protocolVersion': '2025-06-18',
        'capabilities': <String, Object?>{},
        'clientInfo': {'name': 'test', 'version': '1.0'},
      });
      final result = res['result'] as Map<String, dynamic>;
      expect(result['protocolVersion'], '2025-06-18');
      expect(result['serverInfo']['name'], 'strofy');
      expect(result['serverInfo']['title'], 'Строфы');
      expect(result['serverInfo']['version'], '1.5.0');
      expect(result['capabilities']['tools'], isA<Map>());
      expect(result['instructions'], contains('strofy_parse_song'));

      // Клиент со старой версией получает ту, которую запросил.
      final old = await _rpc(h.port, 'initialize', {
        'protocolVersion': '2024-11-05',
        'capabilities': <String, Object?>{},
        'clientInfo': {'name': 'old', 'version': '0.1'},
      });
      expect((old['result'] as Map)['protocolVersion'], '2024-11-05');

      final ping = await _rpc(h.port, 'ping', null);
      expect(ping['result'], isA<Map>());
    });

    test('уведомление initialized получает 202 без тела', () async {
      final h = await _createHarness();
      final res = await _request(
        h.port,
        'POST',
        '/mcp',
        json: {
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        },
      );
      expect(res.status, 202);
      expect(res.body, isEmpty);
    });

    test('tools/list: четыре инструмента со схемами', () async {
      final h = await _createHarness();
      final res = await _rpc(h.port, 'tools/list', null);
      final tools = (res['result'] as Map)['tools'] as List;
      final names = tools.map((t) => (t as Map)['name']).toList();
      expect(names, [
        'strofy_parse_song',
        'strofy_save_song',
        'strofy_recent_songs',
        'strofy_current_song',
      ]);
      for (final t in tools) {
        final m = t as Map;
        expect(m['description'], isA<String>());
        expect((m['inputSchema'] as Map)['type'], 'object');
        expect(m['annotations'], isA<Map>());
      }
      final parse = tools.first as Map;
      expect((parse['inputSchema'] as Map)['required'], ['query']);
    });

    test('parse_song: текст Holyrics, кэш и обход кэша', () async {
      final h = await _createHarness();
      final first = await _callTool(h.port, 'strofy_parse_song', {
        'query': 'https://holychords.pro/104?ref=test',
      });
      expect(first['isError'], isFalse);
      final s1 = first['structuredContent'] as Map<String, dynamic>;
      expect(s1['id'], 104);
      expect(s1['title'], 'Океаны');
      expect(s1['artist'], 'Hillsong Ukraine');
      expect(s1['url'], 'https://holychords.pro/104');
      expect(s1['from_cache'], isFalse);
      expect(s1['output'], contains('##('));
      expect(s1['stats']['sections_after'], greaterThan(0));
      expect(s1['options']['strip_chords'], isTrue);
      expect(s1['options']['keep_sections'], isTrue);
      final content = first['content'] as List;
      expect((content.first as Map)['text'], s1['output']);

      // Второй запрос берётся из кэша и совпадает по тексту.
      final second = await _callTool(h.port, 'strofy_parse_song', {
        'query': '104',
      });
      final s2 = second['structuredContent'] as Map<String, dynamic>;
      expect(s2['from_cache'], isTrue);
      expect(s2['output'], s1['output']);

      // fresh=true — снова с сайта.
      final third = await _callTool(h.port, 'strofy_parse_song', {
        'query': '104',
        'fresh': true,
      });
      final s3 = third['structuredContent'] as Map<String, dynamic>;
      expect(s3['from_cache'], isFalse);

      // Переопределение настроек разбора.
      final noTags = await _callTool(h.port, 'strofy_parse_song', {
        'query': '104',
        'keep_sections': false,
      });
      final s4 = noTags['structuredContent'] as Map<String, dynamic>;
      expect(s4['options']['keep_sections'], isFalse);
      expect(s4['output'], isNot(contains('##(')));
      expect(s4['output'], isNot(contains('Припев: x')));
    });

    test('ошибки: неизвестный инструмент, плохие аргументы, сеть', () async {
      final h = await _createHarness();

      final unknown = await _rpc(h.port, 'tools/call', {
        'name': 'nope',
        'arguments': <String, Object?>{},
      });
      expect(unknown['error']['code'], -32602);

      final noQuery = await _rpc(h.port, 'tools/call', {
        'name': 'strofy_parse_song',
        'arguments': <String, Object?>{},
      });
      expect(noQuery['error']['code'], -32602);

      final badType = await _rpc(h.port, 'tools/call', {
        'name': 'strofy_parse_song',
        'arguments': {'query': '104', 'strip_chords': 'да'},
      });
      expect(badType['error']['code'], -32602);

      final badQuery = await _callTool(h.port, 'strofy_parse_song', {
        'query': 'просто текст',
      });
      expect(badQuery['isError'], isTrue);
      expect((badQuery['content'] as List).first['text'], contains('не похоже'));

      final notFound = await _callTool(h.port, 'strofy_parse_song', {
        'query': '99999',
      });
      expect(notFound['isError'], isTrue);
      expect((notFound['content'] as List).first['text'], contains('не найдена'));

      final unknownMethod = await _rpc(h.port, 'nope/method', null);
      expect(unknownMethod['error']['code'], -32601);
    });

    test('save_song: сохраняет .txt с именем из песни и безопасным именем', () async {
      final h = await _createHarness();

      final byDefault = await _callTool(h.port, 'strofy_save_song', {
        'query': '104',
      });
      expect(byDefault['isError'], isFalse);
      final a = byDefault['structuredContent'] as Map<String, dynamic>;
      expect(a['file_name'], 'Океаны (Hillsong Ukraine).txt');
      expect(a['directory'], h.dir.path);
      final fileA = File(a['path'] as String);
      expect(fileA.existsSync(), isTrue);
      expect(fileA.readAsStringSync().trimRight(), a['output']);
      expect(a['bytes'], utf8.encode('${a['output']}\n').length);

      final customDir = Directory(
        '${h.dir.path}${Platform.pathSeparator}saved',
      );
      final custom = await _callTool(h.port, 'strofy_save_song', {
        'query': '104',
        'directory': customDir.path,
        'file_name': 'мой/файл:1',
      });
      final b = custom['structuredContent'] as Map<String, dynamic>;
      expect(b['file_name'], 'мой-файл-1.txt');
      expect(b['directory'], customDir.path);
      expect(File(b['path'] as String).existsSync(), isTrue);
      expect(
        (custom['content'] as List).first['text'],
        contains('Файл сохранён'),
      );
    });

    test('recent_songs: кэш, затем история приложения', () async {
      final h = await _createHarness();

      final empty = await _callTool(h.port, 'strofy_recent_songs');
      final s0 = empty['structuredContent'] as Map<String, dynamic>;
      expect(s0['count'], 0);

      // После разбора песня попадает в кэш.
      await _callTool(h.port, 'strofy_parse_song', {'query': '104'});
      final fromCache = await _callTool(h.port, 'strofy_recent_songs', {
        'limit': 5,
      });
      final s1 = fromCache['structuredContent'] as Map<String, dynamic>;
      expect(s1['count'], 1);
      expect(s1['songs'][0]['id'], 104);
      expect(s1['songs'][0]['source'], 'cache');

      // История приоритетнее кэша.
      await HistoryStore().save([
        HistoryEntry(
          id: 150,
          title: 'Излей дождь',
          artist: 'Виталий Ефремочкин',
          at: DateTime.utc(2026, 12, 20, 10),
        ),
        HistoryEntry(id: 777, error: 'ошибка', at: DateTime.utc(2026, 12, 20)),
      ]);
      final fromHistory = await _callTool(h.port, 'strofy_recent_songs', {
        'limit': 5,
      });
      final s2 = fromHistory['structuredContent'] as Map<String, dynamic>;
      expect(s2['count'], 1);
      expect(s2['songs'][0]['id'], 150);
      expect(s2['songs'][0]['url'], 'https://holychords.pro/150');
      expect(s2['songs'][0]['source'], 'history');

      final badLimit = await _rpc(h.port, 'tools/call', {
        'name': 'strofy_recent_songs',
        'arguments': {'limit': 500},
      });
      expect(badLimit['error']['code'], -32602);
    });

    test('current_song: открытая песня и пустое состояние', () async {
      CurrentSongSnapshot? current;
      final h = await _createHarness(current: () => current);

      final none = await _callTool(h.port, 'strofy_current_song');
      expect(none['isError'], isTrue);

      final loaded = await h.repository.load(
        const SongRef(104),
        useCache: true,
      );
      final result = LyricsFormatter.format(loaded.song, const ParseOptions());
      current = CurrentSongSnapshot(
        song: loaded.song,
        result: result,
        fromCache: true,
      );
      final some = await _callTool(h.port, 'strofy_current_song');
      expect(some['isError'], isFalse);
      final s = some['structuredContent'] as Map<String, dynamic>;
      expect(s['id'], 104);
      expect(s['from_cache'], isTrue);
      expect((some['content'] as List).first['text'], result.output);
    });
  });

  group('MCP-транспорт', () {
    test('health, 405 на GET /mcp, 404 и валидация Host/Origin', () async {
      final h = await _createHarness();

      final health = await _request(h.port, 'GET', '/health');
      expect(health.status, 200);
      final healthJson = jsonDecode(health.body) as Map<String, dynamic>;
      expect(healthJson['status'], 'ok');
      expect(healthJson['name'], 'strofy');
      expect(healthJson['endpoint'], 'http://127.0.0.1:${h.port}/mcp');

      final getMcp = await _request(h.port, 'GET', '/mcp');
      expect(getMcp.status, 405);
      expect(getMcp.headers.value('allow'), contains('POST'));

      final notFound = await _request(h.port, 'GET', '/nope');
      expect(notFound.status, 404);

      final parseError = await _request(
        h.port,
        'POST',
        '/mcp',
        rawBody: '{не json',
      );
      expect(parseError.status, 400);
      expect(jsonDecode(parseError.body)['error']['code'], -32700);

      final evilHost = await _request(
        h.port,
        'POST',
        '/mcp',
        json: {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        headers: {'host': 'evil.example'},
      );
      expect(evilHost.status, 403);

      final evilOrigin = await _request(
        h.port,
        'POST',
        '/mcp',
        json: {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        headers: {'origin': 'https://evil.example'},
      );
      expect(evilOrigin.status, 403);

      final localOrigin = await _request(
        h.port,
        'POST',
        '/mcp',
        json: {'jsonrpc': '2.0', 'id': 2, 'method': 'ping'},
        headers: {'origin': 'http://localhost:3000'},
      );
      expect(localOrigin.status, 200);
      expect(jsonDecode(localOrigin.body)['id'], 2);

      final del = await _request(h.port, 'DELETE', '/mcp');
      expect(del.status, 200);
    });

    test('batch-запрос возвращает массив ответов', () async {
      final h = await _createHarness();
      final res = await _request(
        h.port,
        'POST',
        '/mcp',
        json: [
          {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
          {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
          {'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'},
        ],
      );
      expect(res.status, 200);
      final list = jsonDecode(res.body) as List;
      expect(list.length, 2);
      expect(list[0]['id'], 1);
      expect((list[1]['result'] as Map)['tools'], isA<List>());
    });

    test('устаревший SSE: endpoint, сообщение и ответ', () async {
      final h = await _createHarness();
      final client = HttpClient();
      try {
        final req = await client.getUrl(
          Uri.parse('http://127.0.0.1:${h.port}/sse'),
        );
        final res = await req.close();
        expect(res.statusCode, 200);
        expect(res.headers.contentType?.mimeType, 'text/event-stream');

        final endpoint = Completer<String>();
        final message = Completer<Map<String, dynamic>>();
        var event = '';
        final sub = res
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen((line) {
              if (line.startsWith('event: ')) event = line.substring(7);
              if (line.startsWith('data: ')) {
                final data = line.substring(6);
                if (event == 'endpoint' && !endpoint.isCompleted) {
                  endpoint.complete(data);
                } else if (event == 'message' && !message.isCompleted) {
                  message.complete(
                    jsonDecode(data) as Map<String, dynamic>,
                  );
                }
              }
            });

        final path = await endpoint.future.timeout(const Duration(seconds: 5));
        expect(path, startsWith('/messages?sessionId='));

        final post = await _request(
          h.port,
          'POST',
          path,
          json: {'jsonrpc': '2.0', 'id': 7, 'method': 'ping'},
        );
        expect(post.status, 202);

        final reply = await message.future.timeout(const Duration(seconds: 5));
        expect(reply['id'], 7);
        expect(reply['result'], isA<Map>());

        final unknown = await _request(
          h.port,
          'POST',
          '/messages?sessionId=missing',
          json: {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        );
        expect(unknown.status, 404);
        await sub.cancel();
      } finally {
        client.close(force: true);
      }
    });

    test('занятый порт: понятная ошибка и состояние error', () async {
      final h = await _createHarness();
      final second = McpServer(backend: h.backend, version: '1.5.0');
      addTearDown(second.dispose);
      final ok = await second.start(port: h.port);
      expect(ok, isFalse);
      expect(second.state, McpServerState.error);
      expect(second.error, contains('занят'));
      expect(second.isRunning, isFalse);
    });
  });

  group('MCP в контроллере приложения', () {
    test('включается, перезапускается на новом порту и выключается', () async {
      SharedPreferences.setMockInitialValues({});
      final body = File(
        'test/fixtures/presentation_104.json',
      ).readAsStringSync();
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
      final dir = Directory.systemTemp.createTempSync('strofy_mcp_ctrl_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      // Свободный порт для теста.
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port1 = probe.port;
      await probe.close();
      final probe2 = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port2 = probe2.port;
      await probe2.close();

      final controller = AppController(
        settings: AppSettings(
          useCache: true,
          saveDirPath: dir.path,
          mcpPort: port1,
        ),
        client: HolyClient(httpClient: mock),
        cache: SongCache(
          dir: Directory('${dir.path}${Platform.pathSeparator}cache'),
        ),
      );
      addTearDown(controller.dispose);

      // По умолчанию выключен.
      await controller.init();
      expect(controller.mcp.isRunning, isFalse);

      await controller.setMcpEnabled(true);
      expect(controller.settings.mcpEnabled, isTrue);
      expect(controller.mcp.isRunning, isTrue);
      expect(controller.mcp.activePort, port1);

      final health = await _request(port1, 'GET', '/health');
      expect(health.status, 200);

      // Смена порта перезапускает работающий сервер.
      await controller.setMcpPort(port2);
      expect(controller.mcp.activePort, port2);
      expect(controller.mcp.isRunning, isTrue);
      final health2 = await _request(port2, 'GET', '/health');
      expect(health2.status, 200);
      await expectLater(
        _request(port1, 'GET', '/health'),
        throwsA(isA<SocketException>()),
      );

      // Выключение освобождает порт и сохраняется в настройках.
      await controller.setMcpEnabled(false);
      expect(controller.mcp.isRunning, isFalse);
      final saved = await AppSettings.load();
      expect(saved.mcpEnabled, isFalse);
      expect(saved.mcpPort, port2);
    });

    test('после init поднимает сервер, если он был включён', () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      SharedPreferences.setMockInitialValues({
        'flutter.mcp_enabled': true,
        'flutter.mcp_port': port,
        'flutter.use_cache': true,
      });
      final dir = Directory.systemTemp.createTempSync('strofy_mcp_init_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final controller = AppController(
        settings: await AppSettings.load(),
        client: HolyClient(
          httpClient: MockClient((_) async => http.Response('not found', 404)),
        ),
        cache: SongCache(
          dir: Directory('${dir.path}${Platform.pathSeparator}cache'),
        ),
      );
      addTearDown(controller.dispose);
      await controller.init();
      expect(controller.mcp.isRunning, isTrue);
      expect(controller.mcp.activePort, port);
      await controller.mcp.stop();
    });
  });
}
