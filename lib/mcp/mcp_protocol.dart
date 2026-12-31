import '../services/holy_client.dart';
import 'mcp_backend.dart';

/// Версия протокола MCP, которую сервер предлагает по умолчанию.
const String latestMcpProtocolVersion = '2025-06-18';

/// Версии, которые сервер понимает при рукопожатии.
const List<String> supportedMcpProtocolVersions = <String>[
  '2024-11-05',
  '2025-03-26',
  '2025-06-18',
];

/// Ошибка протокола JSON-RPC (отправляется как error-ответ).
class McpRpcException implements Exception {
  McpRpcException(this.code, this.message, {this.data});

  final int code;
  final String message;
  final Object? data;

  @override
  String toString() => 'McpRpcException($code): $message';
}

class McpProtocol {
  McpProtocol({required this.backend, required this.serverVersion});

  final McpBackend backend;
  final String serverVersion;

  static const String serverName = 'strofy';

  static const String instructions =
      '«Строфы» превращают песни с holychords.pro в чистый текст для Holyrics: '
      'без аккордов (по умолчанию), с тегами блоков ##(Припев x2). '
      'Используйте strofy_parse_song, чтобы получить готовый текст песни по ID '
      'или ссылке, strofy_save_song — чтобы сохранить его в .txt, '
      'strofy_recent_songs — чтобы увидеть недавние песни, '
      'strofy_current_song — чтобы получить песню, открытую в приложении.';

  /// Обрабатывает одно JSON-RPC-сообщение. Для уведомлений возвращает null.
  Future<Map<String, Object?>?> handle(Object? raw) async {
    if (raw is! Map) {
      return _error(null, -32600, 'Invalid Request');
    }
    final msg = Map<String, Object?>.from(raw);
    final method = msg['method'];
    final hasId = msg.containsKey('id');
    final id = msg['id'];

    // Ответ клиента на запрос сервера (мы их не шлём) — просто игнорируем.
    if (method == null) {
      if (msg.containsKey('result') || msg.containsKey('error')) return null;
      return hasId ? _error(id, -32600, 'Invalid Request') : null;
    }
    if (method is! String) {
      return hasId ? _error(id, -32600, 'Invalid Request') : null;
    }
    // Уведомления (notifications/initialized, notifications/cancelled, …)
    // не требуют ответа.
    if (!hasId) return null;
    if (id is! String && id is! num && id != null) {
      return _error(null, -32600, 'Invalid Request');
    }

    try {
      final result = await _dispatch(method, msg['params']);
      return {'jsonrpc': '2.0', 'id': id, 'result': result};
    } on McpRpcException catch (e) {
      return _error(id, e.code, e.message, data: e.data);
    } catch (e) {
      return _error(id, -32603, 'Internal error', data: '$e');
    }
  }

  static Map<String, Object?> _error(
    Object? id,
    int code,
    String message, {
    Object? data,
  }) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {
      'code': code,
      'message': message,
      'data': ?data,
    },
  };

  Map<String, Object?> _paramsMap(Object? raw) {
    if (raw == null) return <String, Object?>{};
    if (raw is! Map) {
      throw McpRpcException(-32602, 'params должен быть объектом');
    }
    return Map<String, Object?>.from(raw);
  }

  Future<Object?> _dispatch(String method, Object? rawParams) async {
    switch (method) {
      case 'initialize':
        final params = _paramsMap(rawParams);
        final requested = params['protocolVersion'];
        final version =
            requested is String &&
                supportedMcpProtocolVersions.contains(requested)
            ? requested
            : latestMcpProtocolVersion;
        return {
          'protocolVersion': version,
          'capabilities': {
            'tools': {'listChanged': false},
          },
          'serverInfo': {
            'name': serverName,
            'title': 'Строфы',
            'version': serverVersion,
          },
          'instructions': instructions,
        };
      case 'ping':
        return <String, Object?>{};
      case 'tools/list':
        return {'tools': _toolDefinitions};
      case 'tools/call':
        final params = _paramsMap(rawParams);
        final name = params['name'];
        if (name is! String || name.trim().isEmpty) {
          throw McpRpcException(-32602, 'Не указано имя инструмента (name)');
        }
        final arguments = params['arguments'];
        if (arguments != null && arguments is! Map) {
          throw McpRpcException(-32602, 'arguments должен быть объектом');
        }
        final args = arguments is Map
            ? Map<String, Object?>.from(arguments)
            : <String, Object?>{};
        return _callTool(name, args);
      case 'resources/list':
        return {'resources': <Object?>[]};
      case 'resources/templates/list':
        return {'resourceTemplates': <Object?>[]};
      case 'prompts/list':
        return {'prompts': <Object?>[]};
      case 'logging/setLevel':
        return <String, Object?>{};
      default:
        throw McpRpcException(-32601, 'Method not found: $method');
    }
  }

  // ------------------------------------------------------------------ tools

  static const List<Map<String, Object?>> _toolDefinitions = [
    {
      'name': 'strofy_parse_song',
      'title': 'Разобрать песню',
      'description':
          'Загружает песню с holychords.pro по ID или ссылке и возвращает '
          'готовый текст для Holyrics: без аккордов, без дублей, с тегами '
          'блоков ##(Припев x2). По умолчанию использует настройки приложения; '
          'любой флаг можно переопределить.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'query': {
            'type': 'string',
            'description':
                'ID песни (например, 14660) или ссылка https://holychords.pro/14660',
          },
          'strip_chords': {
            'type': 'boolean',
            'description':
                'Убрать строки аккордов, табы и ритмические пометки (по умолчанию — настройка приложения)',
          },
          'remove_duplicates': {
            'type': 'boolean',
            'description':
                'Убрать повторяющиеся блоки и инструментальные проигрыши (по умолчанию — настройка приложения)',
          },
          'keep_sections': {
            'type': 'boolean',
            'description':
                'Оставлять теги блоков ##(Припев x2) (по умолчанию — настройка приложения)',
          },
          'clean_commentary': {
            'type': 'boolean',
            'description':
                'Удалять служебные комментарии <! … > (по умолчанию — настройка приложения)',
          },
          'fresh': {
            'type': 'boolean',
            'description':
                'Загрузить песню заново с holychords.pro в обход кэша',
            'default': false,
          },
        },
        'required': ['query'],
        'additionalProperties': false,
      },
      'annotations': {
        'title': 'Разобрать песню',
        'readOnlyHint': true,
        'openWorldHint': true,
      },
    },
    {
      'name': 'strofy_save_song',
      'title': 'Сохранить песню в .txt',
      'description':
          'Разбирает песню и сохраняет готовый текст в файл .txt. '
          'По умолчанию — в папку сохранения приложения с именем '
          '«Название (исполнитель).txt». Можно задать своё имя файла и папку.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'query': {
            'type': 'string',
            'description':
                'ID песни (например, 14660) или ссылка https://holychords.pro/14660',
          },
          'file_name': {
            'type': 'string',
            'description':
                'Имя файла (расширение .txt добавится само). По умолчанию — из названия и исполнителя.',
          },
          'directory': {
            'type': 'string',
            'description':
                'Папка для сохранения. По умолчанию — папка сохранения из настроек приложения.',
          },
          'strip_chords': {'type': 'boolean'},
          'remove_duplicates': {'type': 'boolean'},
          'keep_sections': {'type': 'boolean'},
          'clean_commentary': {'type': 'boolean'},
          'fresh': {'type': 'boolean', 'default': false},
        },
        'required': ['query'],
        'additionalProperties': false,
      },
      'annotations': {
        'title': 'Сохранить песню в .txt',
        'readOnlyHint': false,
        'destructiveHint': false,
        'idempotentHint': true,
        'openWorldHint': true,
      },
    },
    {
      'name': 'strofy_recent_songs',
      'title': 'Недавние песни',
      'description':
          'Возвращает недавние песни из истории приложения (а если история '
          'пуста — из кэша): ID, название, исполнителя и ссылку.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'limit': {
            'type': 'integer',
            'minimum': 1,
            'maximum': 50,
            'default': 10,
            'description': 'Сколько песен вернуть (1–50)',
          },
        },
        'additionalProperties': false,
      },
      'annotations': {
        'title': 'Недавние песни',
        'readOnlyHint': true,
        'openWorldHint': false,
      },
    },
    {
      'name': 'strofy_current_song',
      'title': 'Текущая песня',
      'description':
          'Возвращает текст песни, которая сейчас открыта в окне «Строфы». '
          'Если песня не открыта — сообщает об этом.',
      'inputSchema': {
        'type': 'object',
        'properties': <String, Object?>{},
        'additionalProperties': false,
      },
      'annotations': {
        'title': 'Текущая песня',
        'readOnlyHint': true,
        'openWorldHint': false,
      },
    },
  ];

  static Map<String, Object?> _ok(
    String text,
    Map<String, Object?> structured,
  ) => {
    'content': [
      {'type': 'text', 'text': text},
    ],
    'structuredContent': structured,
    'isError': false,
  };

  static Map<String, Object?> _toolError(String message) => {
    'content': [
      {'type': 'text', 'text': message},
    ],
    'isError': true,
  };

  String? _optionalString(Map<String, Object?> args, String key) {
    if (!args.containsKey(key) || args[key] == null) return null;
    final v = args[key];
    if (v is! String) {
      throw McpRpcException(-32602, 'Поле «$key» должно быть строкой');
    }
    return v;
  }

  bool? _optionalBool(Map<String, Object?> args, String key) {
    if (!args.containsKey(key) || args[key] == null) return null;
    final v = args[key];
    if (v is! bool) {
      throw McpRpcException(-32602, 'Поле «$key» должно быть true или false');
    }
    return v;
  }

  int _intArg(
    Map<String, Object?> args,
    String key, {
    required int defaultValue,
    required int min,
    required int max,
  }) {
    if (!args.containsKey(key) || args[key] == null) return defaultValue;
    final v = args[key];
    if (v is! int) {
      throw McpRpcException(-32602, 'Поле «$key» должно быть целым числом');
    }
    final n = v;
    if (n < min || n > max) {
      throw McpRpcException(-32602, 'Поле «$key» должно быть от $min до $max');
    }
    return n;
  }

  String _requiredQuery(Map<String, Object?> args) {
    if (!args.containsKey('query') || args['query'] == null) {
      throw McpRpcException(
        -32602,
        'Не указан обязательный параметр «query» — ID или ссылка на песню',
      );
    }
    final v = args['query'];
    if (v is! String) {
      throw McpRpcException(-32602, 'Поле «query» должно быть строкой');
    }
    return v;
  }

  Future<Map<String, Object?>> _callTool(
    String name,
    Map<String, Object?> args,
  ) async {
    try {
      switch (name) {
        case 'strofy_parse_song':
          final query = _requiredQuery(args);
          final payload = await backend.parseSong(
            query: query,
            stripChords: _optionalBool(args, 'strip_chords'),
            removeDuplicates: _optionalBool(args, 'remove_duplicates'),
            keepSections: _optionalBool(args, 'keep_sections'),
            cleanCommentary: _optionalBool(args, 'clean_commentary'),
            fresh: _optionalBool(args, 'fresh') ?? false,
          );
          return _ok(payload.result.output, payload.toStructured());

        case 'strofy_save_song':
          final query = _requiredQuery(args);
          final saved = await backend.saveSong(
            query: query,
            fileName: _optionalString(args, 'file_name'),
            directory: _optionalString(args, 'directory'),
            stripChords: _optionalBool(args, 'strip_chords'),
            removeDuplicates: _optionalBool(args, 'remove_duplicates'),
            keepSections: _optionalBool(args, 'keep_sections'),
            cleanCommentary: _optionalBool(args, 'clean_commentary'),
            fresh: _optionalBool(args, 'fresh') ?? false,
          );
          final p = saved.parsed;
          final who = p.song.artist.isEmpty
              ? p.song.title
              : '${p.song.title} — ${p.song.artist}';
          return _ok(
            'Файл сохранён: ${saved.path}\nПесня: $who',
            {
              ...p.toStructured(),
              'path': saved.path,
              'file_name': saved.fileName,
              'directory': saved.directory,
              'bytes': saved.bytes,
            },
          );

        case 'strofy_recent_songs':
          final limit = _intArg(
            args,
            'limit',
            defaultValue: 10,
            min: 1,
            max: 50,
          );
          final songs = await backend.recentSongs(limit: limit);
          final text = songs.isEmpty
              ? 'История и кэш пока пусты — разберите первую песню.'
              : songs
                    .map((s) {
                      final artist = (s['artist'] as String? ?? '').trim();
                      final title = (s['title'] as String? ?? '').trim();
                      final who = artist.isEmpty ? title : '$title — $artist';
                      return '${s['id']} · $who · ${s['url']}';
                    })
                    .join('\n');
          return _ok(text, {'songs': songs, 'count': songs.length});

        case 'strofy_current_song':
          final current = backend.getCurrentSong();
          if (current == null) {
            return _toolError('Сейчас в приложении не открыта ни одна песня.');
          }
          final payload = ParsedSongPayload(
            song: current.song,
            result: current.result,
            fromCache: current.fromCache,
            options: backend.currentOptions(),
          );
          return _ok(payload.result.output, payload.toStructured());

        default:
          throw McpRpcException(-32602, 'Unknown tool: $name');
      }
    } on McpRpcException {
      rethrow;
    } on McpBackendException catch (e) {
      return _toolError(e.message);
    } on HolyException catch (e) {
      return _toolError('Не удалось загрузить песню: ${e.message}');
    } on Object catch (e) {
      return _toolError('Не удалось выполнить запрос: $e');
    }
  }
}
