import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/core/song.dart';
import 'package:holychords_parser/services/settings.dart';
import 'package:holychords_parser/services/song_cache.dart';
import 'package:holychords_parser/ui/controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('сохранение файла «название (автор).txt» и настройки', () async {
    SharedPreferences.setMockInitialValues({});
    final tmp = await Directory.systemTemp.createTemp('strofy_save_test');
    final saveDir = Directory('${tmp.path}/out');
    final cacheDir = Directory('${tmp.path}/cache');
    final settings = AppSettings(saveDirPath: saveDir.path);
    final c = AppController(
      settings: settings,
      cache: SongCache(dir: cacheDir),
    );
    final song = Song.decode(
      File('assets/seed/song_104.json').readAsStringSync(),
    );
    c.applySong(song, fromCache: true);

    expect(c.result, isNotNull);
    expect(c.result!.output.contains('##(1 Куплет)'), isTrue);
    expect(c.result!.output.contains('Hm ///'), isFalse);
    expect(c.fileTitle, 'Океаны (Hillsong Ukraine).txt');

    final path = await c.saveFile();
    expect(path, isNotNull);
    expect(File(path!).existsSync(), isTrue);
    expect(path.endsWith('Океаны (Hillsong Ukraine).txt'), isTrue);
    final saved = File(path).readAsStringSync();
    expect(saved.startsWith('##(1 Куплет)\n'), isTrue);
    expect(saved.endsWith('\n'), isTrue);

    // смена чекбокса «убирать дубликаты» пересобирает вывод
    final before = c.result!.stats.sectionsAfter;
    c.setRemoveDuplicates(false);
    expect(c.result!.stats.sectionsAfter, greaterThanOrEqualTo(before));

    c.setStripChords(false);
    expect(c.result!.output.contains('##('), isTrue);

    c.dispose();
    await tmp.delete(recursive: true);
  });
}
