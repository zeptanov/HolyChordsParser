import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/core/song.dart';
import 'package:holychords_parser/ui/save_dialog.dart';
import 'package:holychords_parser/ui/theme.dart';

void main() {
  test('очистка имени файла', () {
    expect(cleanSaveBaseName('Излей дождь (Виталий Ефремочкин)'), 'Излей дождь (Виталий Ефремочкин)');
    expect(cleanSaveBaseName('  Песня: тест? .txt '), 'Песня- тест-');
    expect(cleanSaveBaseName('файл.TXT'), 'файл');
    expect(cleanSaveBaseName('   '), '');
  });

  testWidgets('шторка сохранения на телефоне: имя меняется и сохраняется', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('strofy_save_dialog_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    SaveDialogResult? result;
    final song = Song(
      id: 150,
      title: 'Излей дождь',
      artist: 'Виталий Ефремочкин',
      url: 'https://holychords.pro/150',
      rawText: '',
      lyricsOnly: '',
      fetchedAt: DateTime(2026),
    );

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await showSaveDialog(
                    context,
                    song: song,
                    initialDir: dir.path,
                    colors: StrofyColors.light,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Сохранение файла'), findsOneWidget);
    expect(find.text('Сохранение файла'), findsOneWidget);

    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text, 'Излей дождь (Виталий Ефремочкин)');

    await tester.enterText(field, 'Новое имя: песня');
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Недопустимые символы заменены на «-»'), findsOneWidget);

    await tester.tap(find.text('Сохранить файл'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(result, isNotNull);
    expect(result!.fileName, 'Новое имя- песня.txt');
    expect(result!.directory, dir.path);
  });

  testWidgets('окно сохранения на десктопе: понятные поля и кнопка выбора папки', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final dir = Directory.systemTemp.createTempSync('strofy_save_dialog_pc_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      SaveDialogResult? result;
      final song = Song(
        id: 150,
        title: 'Излей дождь',
        artist: 'Виталий Ефремочкин',
        url: 'https://holychords.pro/150',
        rawText: '',
        lyricsOnly: '',
        fetchedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    result = await showSaveDialog(
                      context,
                      song: song,
                      initialDir: dir.path,
                      colors: StrofyColors.light,
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Сохранение файла'), findsOneWidget);
      expect(find.text('Выбрать папку'), findsOneWidget);
      expect(find.text('.txt'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Сохранить файл'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(result?.fileName, 'Излей дождь (Виталий Ефремочкин).txt');
      expect(result?.directory, dir.path);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}


