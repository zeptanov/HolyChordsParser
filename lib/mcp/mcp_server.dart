import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';

import 'mcp_backend.dart';
import 'mcp_protocol.dart';

enum McpServerState { stopped, starting, running, error }

/// Локальный MCP-сервер приложения «Строфы».
///
/// Транспорт — Streamable HTTP на `POST /mcp` (спецификация MCP 2025-06-18)
/// и устаревший SSE (`GET /sse` + `POST /messages`) для старых клиентов.
/// Сервер слушает только петлевой адрес 127.0.0.1 и не выходит в сеть.
class McpServer extends ChangeNotifier {
  McpServer({required this.backend, required this.version})
    : _protocol = McpProtocol(backend: backend, serverVersion: version);

  static const String host = '127.0.0.1';
  static const int defaultPort = 3846;

  final McpBackend backend;
  final String version;
  final McpProtocol _protocol;

  McpServerState state = McpServerState.stopped;
  int? activePort;
  String? error;
  int requestCount = 0;
  DateTime? lastRequestAt;
  String? lastTool;

  HttpServer? _server;
  final Map<String, _SseSession> _sessions = {};
  bool _disposed = false;
  int _sessionSeq = 0;

  bool get isRunning => state == McpServerState.running && _server != null;

  String get endpoint => 'http://$host:${activePort ?? defaultPort}/mcp';
  String get legacyEndpoint => 'http://$host:${activePort ?? defaultPort}/sse';

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Запускает сервер на указанном порту. При ошибке возвращает false,
  /// а понятное описание кладёт в [error] (состояние — [McpServerState.error]).
  Future<bool> start({required int port}) async {
    await stop(notify: false);
    if (_disposed) return false;
    error = null;
    activePort = null;
    state = McpServerState.starting;
    _notify();

    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException catch (e) {
      if (_disposed) return false;
      state = McpServerState.error;
      error = _describeBindError(e, port);
      _notify();
      return false;
    } catch (e) {
      if (_disposed) return false;
      state = McpServerState.error;
      error = 'Не удалось запустить MCP-сервер: $e';
      _notify();
      return false;
    }

    if (_disposed) {
      try {
        await server.close(force: true);
      } catch (_) {}
      return false;
    }

    _server = server;
    activePort = server.port;
    state = McpServerState.running;
    server.listen(
      _handleRequest,
      onError: (Object e) {
        // Ошибка отдельного соединения не должна ронять сервер.
      },
      cancelOnError: false,
    );
    _notify();
    return true;
  }

  static String _describeBindError(SocketException e, int port) {
    final code = e.osError?.errorCode;
    final raw = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    if (code == 10048 ||
        code == 98 ||
        code == 48 ||
        raw.contains('shared flag') ||
        raw.contains('already') ||
        raw.contains('in use')) {
      return 'Порт $port уже занят другим приложением. Выберите другой порт.';
    }
    if (code == 13 || code == 10013) {
      return 'Нет доступа к порту $port. Выберите порт больше 1024.';
    }
    final detail = e.osError?.message ?? e.message;
    return 'Не удалось открыть порт $port: $detail';
  }

  Future<void> stop({bool notify = true}) async {
    final server = _server;
    _server = null;
    final hadState =
        state != McpServerState.stopped || activePort != null || error != null;
    state = McpServerState.stopped;
    activePort = null;
    error = null;
    for (final session in _sessions.values.toList()) {
      session.close();
    }
    _sessions.clear();
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {}
    }
    if (notify && hadState) _notify();
  }

  /// Останавливает сервер и освобождает порт.
  Future<void> restart({required int port}) => start(port: port);

  @override
  void dispose() {
    _disposed = true;
    unawaited(stop(notify: false));
    super.dispose();
  }

  // ------------------------------------------------------------- HTTP-слой

  bool _isLocalHost(HttpRequest req) {
    final host = req.headers.host?.toLowerCase();
    if (host == null || host.isEmpty) return true;
    return host == '127.0.0.1' ||
        host == 'localhost' ||
        host == '::1' ||
        host == '[::1]';
  }

  /// Защита от DNS rebinding: браузерные страницы с чужих доменов не должны
  /// иметь доступ к локальному серверу.
  bool _isAllowedOrigin(HttpRequest req) {
    final origin = req.headers.value('origin');
    if (origin == null || origin.isEmpty) return true;
    final uri = Uri.tryParse(origin);
    if (uri == null) return false;
    final h = uri.host.toLowerCase();
    return h == '127.0.0.1' || h == 'localhost' || h == '::1';
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      if (!_isLocalHost(req) || !_isAllowedOrigin(req)) {
        await _sendJson(req.response, 403, {
          'error': 'Forbidden: сервер принимает только локальные подключения',
        });
        return;
      }
      if (req.method == 'OPTIONS') {
        req.response.statusCode = 204;
        req.response.headers.set(
          HttpHeaders.allowHeader,
          'GET, POST, DELETE, OPTIONS',
        );
        await req.response.close();
        return;
      }

      final path = req.uri.path;
      if (path == '/mcp') {
        switch (req.method) {
          case 'POST':
            await _handleStreamablePost(req);
          case 'GET':
            req.response.headers.set(HttpHeaders.allowHeader, 'POST, DELETE');
            await _sendJson(req.response, 405, {
              'jsonrpc': '2.0',
              'id': null,
              'error': {
                'code': -32000,
                'message':
                    'GET /mcp не поддерживается: используйте POST /mcp '
                    '(Streamable HTTP).',
              },
            });
          case 'DELETE':
            // Сервер без сессий: завершать нечего, отвечаем успехом.
            req.response.statusCode = 200;
            await req.response.close();
          default:
            req.response.headers.set(HttpHeaders.allowHeader, 'POST, DELETE');
            await _sendJson(req.response, 405, {
              'error': 'Method Not Allowed',
            });
        }
        return;
      }

      if (path == '/sse') {
        if (req.method != 'GET') {
          req.response.headers.set(HttpHeaders.allowHeader, 'GET');
          await _sendJson(req.response, 405, {'error': 'Method Not Allowed'});
          return;
        }
        await _handleLegacySse(req);
        return;
      }

      if (path == '/messages') {
        if (req.method != 'POST') {
          req.response.headers.set(HttpHeaders.allowHeader, 'POST');
          await _sendJson(req.response, 405, {'error': 'Method Not Allowed'});
          return;
        }
        await _handleLegacyMessage(req);
        return;
      }

      if (path == '/health') {
        await _sendJson(req.response, 200, {
          'status': isRunning ? 'ok' : 'stopped',
          'name': 'strofy',
          'version': version,
          'protocol': latestMcpProtocolVersion,
          'endpoint': activePort == null
              ? null
              : 'http://$host:$activePort/mcp',
        });
        return;
      }

      await _sendJson(req.response, 404, {'error': 'Not Found'});
    } catch (e) {
      // Соединение могло закрыться раньше, чем мы успели ответить.
      try {
        await _sendJson(req.response, 500, {'error': 'Internal Server Error'});
      } catch (_) {}
    }
  }

  Future<String?> _readBody(
    HttpRequest req, {
    int limit = 1024 * 1024,
  }) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in req) {
      builder.add(chunk);
      if (builder.length > limit) return null;
    }
    return utf8.decode(builder.takeBytes(), allowMalformed: true);
  }

  Future<void> _sendJson(
    HttpResponse response,
    int status,
    Object? body,
  ) async {
    try {
      response.statusCode = status;
      response.headers.contentType = ContentType(
        'application',
        'json',
        charset: 'utf-8',
      );
      response.write(jsonEncode(body));
      await response.close();
    } catch (_) {}
  }

  Future<void> _sendAccepted(HttpResponse response) async {
    try {
      response.statusCode = 202;
      response.headers.contentLength = 0;
      await response.close();
    } catch (_) {}
  }

  Map<String, Object?> _rpcError(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };

  void _record(Object? msg) {
    requestCount++;
    lastRequestAt = DateTime.now();
    if (msg is Map && msg['method'] == 'tools/call') {
      final params = msg['params'];
      if (params is Map && params['name'] is String) {
        lastTool = params['name'] as String;
      }
    }
    _notify();
  }

  Future<Map<String, Object?>?> _processMessage(Object? msg) async {
    _record(msg);
    return _protocol.handle(msg);
  }

  Future<List<Object?>> _processBatch(List<Object?> batch) async {
    final responses = <Object?>[];
    for (final item in batch) {
      final response = await _processMessage(item);
      if (response != null) responses.add(response);
    }
    return responses;
  }

  Future<void> _handleStreamablePost(HttpRequest req) async {
    final body = await _readBody(req);
    if (body == null) {
      await _sendJson(
        req.response,
        413,
        _rpcError(null, -32600, 'Request too large'),
      );
      return;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      await _sendJson(
        req.response,
        400,
        _rpcError(null, -32700, 'Parse error'),
      );
      return;
    }

    if (decoded is List) {
      if (decoded.isEmpty) {
        await _sendJson(
          req.response,
          400,
          _rpcError(null, -32600, 'Invalid Request'),
        );
        return;
      }
      final responses = await _processBatch(decoded);
      if (responses.isEmpty) {
        await _sendAccepted(req.response);
      } else {
        await _sendJson(req.response, 200, responses);
      }
      return;
    }

    if (decoded is! Map) {
      await _sendJson(
        req.response,
        400,
        _rpcError(null, -32600, 'Invalid Request'),
      );
      return;
    }

    final response = await _processMessage(decoded);
    if (response == null) {
      await _sendAccepted(req.response);
    } else {
      await _sendJson(req.response, 200, response);
    }
  }

  // --------------------------------------------------- устаревший транспорт SSE

  String _nextSessionId() {
    _sessionSeq++;
    return 'strofy-${DateTime.now().microsecondsSinceEpoch}-$_sessionSeq';
  }

  Future<void> _handleLegacySse(HttpRequest req) async {
    final response = req.response;
    response.statusCode = 200;
    response.headers.set(
      HttpHeaders.contentTypeHeader,
      'text/event-stream; charset=utf-8',
    );
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    response.headers.set(HttpHeaders.connectionHeader, 'keep-alive');
    response.headers.set('X-Accel-Buffering', 'no');
    response.bufferOutput = false;

    final id = _nextSessionId();
    final session = _SseSession(id, response);
    _sessions[id] = session;
    session.timer = Timer.periodic(const Duration(seconds: 25), (_) {
      session.comment('ping');
    });

    session.send('endpoint', '/messages?sessionId=$id');
    try {
      await response.done;
    } catch (_) {}
    session.dispose();
    _sessions.remove(id);
  }

  Future<void> _handleLegacyMessage(HttpRequest req) async {
    final sid = req.uri.queryParameters['sessionId'];
    final session = sid == null ? null : _sessions[sid];
    if (session == null) {
      await _sendJson(req.response, 404, {'error': 'Unknown session'});
      return;
    }
    final body = await _readBody(req);
    if (body == null) {
      await _sendJson(req.response, 413, {'error': 'Request too large'});
      return;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      await _sendJson(
        req.response,
        400,
        _rpcError(null, -32700, 'Parse error'),
      );
      return;
    }
    await _sendAccepted(req.response);
    unawaited(_deliverLegacy(decoded, session));
  }

  Future<void> _deliverLegacy(Object? decoded, _SseSession session) async {
    try {
      if (decoded is List) {
        for (final item in decoded) {
          final response = await _processMessage(item);
          if (response != null) {
            session.send('message', jsonEncode(response));
          }
        }
        return;
      }
      final response = await _processMessage(decoded);
      if (response != null) {
        session.send('message', jsonEncode(response));
      }
    } catch (_) {
      // Сессия уже закрыта — отвечать некому.
    }
  }
}

class _SseSession {
  _SseSession(this.id, this.response);

  final String id;
  final HttpResponse response;
  Timer? timer;
  bool _closed = false;

  void send(String event, String data) {
    if (_closed) return;
    try {
      response.write('event: $event\n');
      for (final line in data.split('\n')) {
        response.write('data: $line\n');
      }
      response.write('\n');
      response.flush().catchError((Object _) {
        close();
      });
    } catch (_) {
      close();
    }
  }

  void comment(String text) {
    if (_closed) return;
    try {
      response.write(': $text\n\n');
      response.flush().catchError((Object _) {
        close();
      });
    } catch (_) {
      close();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    timer?.cancel();
    timer = null;
    try {
      response.close().catchError((Object _) {});
    } catch (_) {}
  }

  void dispose() {
    timer?.cancel();
    timer = null;
    _closed = true;
  }
}
