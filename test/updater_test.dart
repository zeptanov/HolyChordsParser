import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/services/updater.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('Версии', () {
    test('сравнение версий', () {
      expect(compareVersions('1.4.0', '1.3.1'), 1);
      expect(compareVersions('1.3.1', '1.4.0'), -1);
      expect(compareVersions('1.4.0', '1.4.0'), 0);
      expect(compareVersions('v1.4', '1.4.0'), 0);
      expect(compareVersions('1.10.0', '1.9.9'), 1);
      expect(compareVersions('2.0.0', '1.99.99'), 1);
    });

    test('разбор и нормализация версии', () {
      expect(normalizeVersion('v1.4'), '1.4.0');
      expect(normalizeVersion('1.4.0+6'), '1.4.0');
      expect(normalizeVersion('1.4.0-beta'), '1.4.0');
      expect(normalizeVersion('latest'), isNull);
    });
  });

  group('Проверка обновлений GitHub', () {
    String releaseJson({
      String tag = 'v1.4.0',
      List<Map<String, Object>>? assets,
    }) {
      return jsonEncode({
        'tag_name': tag,
        'html_url': 'https://github.com/zeptanov/HolyChordsParser/releases/tag/1.4.0',
        'body': 'Заметки',
        'draft': false,
        'prerelease': false,
        'assets': assets ??
            [
              {
                'name': 'Strofy-1.4.0.apk',
                'browser_download_url':
                    'https://github.com/zeptanov/HolyChordsParser/releases/download/1.4.0/Strofy-1.4.0.apk',
              },
              {
                'name': 'Strofy-Setup-1.4.0.exe',
                'browser_download_url':
                    'https://github.com/zeptanov/HolyChordsParser/releases/download/1.4.0/Strofy-Setup-1.4.0.exe',
              },
            ],
      });
    }

    http.Response jsonResponse(String body) => http.Response.bytes(
          utf8.encode(body),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

    test('находит новую версию и выбирает exe-установщик', () async {
      late Uri requested;
      final mock = MockClient((req) async {
        requested = req.url;
        return jsonResponse(releaseJson());
      });
      final service = UpdateService(
        httpClient: mock,
        currentVersion: '1.3.1',
      );
      final update = await service.check();
      expect(requested.path, '/repos/zeptanov/HolyChordsParser/releases/latest');
      expect(update, isNotNull);
      expect(update!.version, '1.4.0');
      expect(update.assetName, 'Strofy-Setup-1.4.0.exe');
      expect(update.downloadUrl, endsWith('/Strofy-Setup-1.4.0.exe'));
      expect(update.notes, 'Заметки');
      service.close();
    });

    test('та же или старая версия — обновления нет', () async {
      final mock = MockClient((_) async =>
          jsonResponse(releaseJson(tag: '1.3.1')));
      final service = UpdateService(
        httpClient: mock,
        currentVersion: '1.3.1',
      );
      expect(await service.check(), isNull);
      service.close();
    });

    test('релиз без exe-файла не предлагается', () async {
      final mock = MockClient((_) async => jsonResponse(
            releaseJson(
              assets: [
                {
                  'name': 'Strofy-1.4.0.apk',
                  'browser_download_url': 'https://github.com/x/y.apk',
                },
              ],
            ),
          ));
      final service = UpdateService(
        httpClient: mock,
        currentVersion: '1.3.1',
      );
      expect(await service.check(), isNull);
      service.close();
    });

    test('ошибка GitHub — UpdateException', () async {
      final mock = MockClient((_) async => http.Response('nope', 403));
      final service = UpdateService(
        httpClient: mock,
        currentVersion: '1.3.1',
      );
      expect(service.check(), throwsA(isA<UpdateException>()));
      service.close();
    });
  });

  group('Загрузка установщика', () {
    test('скачивает файл и сообщает прогресс', () async {
      final bytes = List<int>.generate(1024, (i) => i % 251);
      final mock = MockClient.streaming((req, bodyStream) async {
        return http.StreamedResponse(
          Stream.value(bytes),
          200,
          contentLength: bytes.length,
        );
      });
      final dir = Directory.systemTemp.createTempSync('strofy_update_test_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final service = UpdateService(httpClient: mock, currentVersion: '1.3.1');
      var progress = 0;
      final file = await service.download(
        const AppUpdate(
          version: '1.4.0',
          assetName: 'Strofy-Setup-1.4.0.exe',
          downloadUrl:
              'https://github.com/zeptanov/HolyChordsParser/releases/download/1.4.0/Strofy-Setup-1.4.0.exe',
          releaseUrl: 'https://github.com/zeptanov/HolyChordsParser/releases/tag/1.4.0',
        ),
        directory: dir.path,
        onProgress: (received, total) {
          expect(total, bytes.length);
          progress = received;
        },
      );
      expect(file.path, endsWith('Strofy-Setup-1.4.0.exe'));
      expect(file.readAsBytesSync(), bytes);
      expect(progress, bytes.length);
      service.close();
    });

    test('ссылка не на GitHub отклоняется', () async {
      final mock = MockClient.streaming((req, bodyStream) async =>
          http.StreamedResponse(Stream.value([1, 2, 3]), 200));
      final service = UpdateService(httpClient: mock, currentVersion: '1.3.1');
      expect(
        service.download(
          const AppUpdate(
            version: '1.4.0',
            assetName: 'evil.exe',
            downloadUrl: 'https://evil.example/evil.exe',
            releaseUrl: '',
          ),
          directory: Directory.systemTemp.path,
        ),
        throwsA(isA<UpdateException>()),
      );
      service.close();
    });
  });
}
