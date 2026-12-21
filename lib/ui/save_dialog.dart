import 'package:flutter/material.dart';

import '../core/song.dart';
import '../services/settings.dart';
import 'theme.dart';
import 'title_bar.dart';
import 'widgets.dart';

/// Результат диалога сохранения: папка и итоговое имя файла.
class SaveDialogResult {
  const SaveDialogResult({required this.directory, required this.fileName});

  final String directory;
  final String fileName;
}

/// Очищает имя файла: убирает .txt, заменяет запрещённые символы, режет хвосты.
String cleanSaveBaseName(String raw, {int maxLength = 140}) {
  var name = raw.trim();
  if (name.toLowerCase().endsWith('.txt')) {
    name = name.substring(0, name.length - 4);
  }
  name = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '-');
  name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
  name = name.replaceAll(RegExp(r'[. ]+$'), '');
  if (name.length > maxLength) name = name.substring(0, maxLength).trimRight();
  return name;
}

/// Показывает современный диалог сохранения:
/// на телефоне — нижняя шторка, на десктопе — центрированное окно.
Future<SaveDialogResult?> showSaveDialog(
  BuildContext context, {
  required Song song,
  required String initialDir,
  required StrofyColors colors,
}) {
  final compact =
      !isDesktopWindow || MediaQuery.sizeOf(context).width < 640;
  if (compact) {
    return showModalBottomSheet<SaveDialogResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        // Шторка занимает ровно столько, сколько нужно контенту.
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SaveDialogBody(
              song: song,
              initialDir: initialDir,
              colors: colors,
              compact: true,
            ),
          ],
        ),
      ),
    );
  }
  return showDialog<SaveDialogResult>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: _SaveDialogBody(
          song: song,
          initialDir: initialDir,
          colors: colors,
          compact: false,
        ),
      ),
    ),
  );
}

class _SaveDialogBody extends StatefulWidget {
  const _SaveDialogBody({
    required this.song,
    required this.initialDir,
    required this.colors,
    required this.compact,
  });

  final Song song;
  final String initialDir;
  final StrofyColors colors;
  final bool compact;

  @override
  State<_SaveDialogBody> createState() => _SaveDialogBodyState();
}

class _SaveDialogBodyState extends State<_SaveDialogBody> {
  late final TextEditingController _nameController;
  late final FocusNode _nameFocus;
  late String _dir;
  bool _picking = false;

  static final _illegal = RegExp(r'[<>:"/\\|?*\x00-\x1F]');

  @override
  void initState() {
    super.initState();
    _dir = widget.initialDir;
    final initial = cleanSaveBaseName(
      FileNaming.baseName(widget.song.title, widget.song.artist),
    );
    _nameController = TextEditingController(text: initial);
    _nameFocus = FocusNode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _nameFocus.requestFocus();
      _nameController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _nameController.text.length,
      );
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  String get _baseName => cleanSaveBaseName(_nameController.text);

  String get _fileName => _baseName.isEmpty ? '' : '$_baseName.txt';

  bool get _hasIllegalChars => _illegal.hasMatch(_nameController.text);

  Future<void> _pickDirectory() async {
    if (_picking) return;
    setState(() => _picking = true);
    final picked = await AppSettings.pickDirectory(initial: _dir);
    if (!mounted) return;
    setState(() {
      _picking = false;
      if (picked != null) _dir = picked;
    });
  }

  void _submit() {
    final name = _fileName;
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      SaveDialogResult(directory: _dir, fileName: name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final compact = widget.compact;
    final artist = widget.song.artist.trim();

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact)
          Center(
            child: Container(
              width: 38,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              decoration: BoxDecoration(
                color: colors.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        // Заголовок
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 18 : 22,
            compact ? 12 : 20,
            compact ? 10 : 12,
            14,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.line),
                ),
                child: Icon(
                  Icons.note_add_outlined,
                  size: 21,
                  color: colors.ink,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Сохранение файла',
                      style: StrofyType.sans(
                        size: 19,
                        weight: 600,
                        height: 1.2,
                        color: colors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      artist.isEmpty
                          ? widget.song.title
                          : '${widget.song.title} — $artist',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: StrofyType.sans(
                        size: 12.5,
                        color: colors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              MinimalIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Закрыть',
                colors: colors,
                size: 18,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Container(height: 1, color: colors.line),
        // Содержимое
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              compact ? 18 : 22,
              18,
              compact ? 18 : 22,
              4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _label('ИМЯ ФАЙЛА', colors),
                const SizedBox(height: 7),
                TextField(
                  controller: _nameController,
                  focusNode: _nameFocus,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _submit(),
                  cursorColor: colors.ink,
                  cursorWidth: 1.5,
                  style: StrofyType.sans(size: 14.5, color: colors.ink),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'название песни (автор)',
                    hintStyle: StrofyType.sans(
                      size: 14.5,
                      color: colors.inkFaint,
                    ),
                    suffixText: '.txt',
                    suffixStyle: StrofyType.mono(
                      size: 12.5,
                      color: colors.inkFaint,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        StrofyShapes.radiusSmall,
                      ),
                      borderSide: BorderSide(color: colors.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        StrofyShapes.radiusSmall,
                      ),
                      borderSide: BorderSide(color: colors.ink, width: 1.3),
                    ),
                  ),
                ),
                const SizedBox(height: 7),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      _baseName.isEmpty
                          ? Icons.error_outline_rounded
                          : _hasIllegalChars
                          ? Icons.info_outline_rounded
                          : Icons.text_snippet_outlined,
                      size: 13,
                      color: colors.inkFaint,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _baseName.isEmpty
                            ? 'Введите имя файла, чтобы сохранить песню'
                            : _hasIllegalChars
                            ? 'Недопустимые символы заменены на «-»'
                            : 'Обычный текст .txt для Holyrics · UTF-8',
                        style: StrofyType.sans(
                          size: 12,
                          height: 1.3,
                          color: colors.inkFaint,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _label('ПАПКА СОХРАНЕНИЯ', colors),
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(
                      StrofyShapes.radiusSmall,
                    ),
                    border: Border.all(color: colors.line),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.folder_outlined,
                        size: 18,
                        color: colors.inkSoft,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Tooltip(
                          message: _dir,
                          child: Text(
                            _dir,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: StrofyType.mono(
                              size: 11.5,
                              color: colors.inkSoft,
                            ),
                          ),
                        ),
                      ),
                      if (isDesktopWindow) ...[
                        const SizedBox(width: 8),
                        MinimalButton(
                          label: _picking ? 'Выбор…' : 'Выбрать папку',
                          icon: Icons.folder_open_outlined,
                          colors: colors,
                          primary: false,
                          dense: true,
                          busy: _picking,
                          onPressed: _picking ? null : _pickDirectory,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _label('ФАЙЛ БУДЕТ СОХРАНЁН', colors),
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      StrofyShapes.radiusSmall,
                    ),
                    border: Border.all(color: colors.line),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.description_outlined,
                        size: 16,
                        color: colors.inkFaint,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _fileName.isEmpty ? 'файл.txt' : _fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: StrofyType.mono(
                                size: 11.5,
                                weight: 500,
                                color: _baseName.isEmpty
                                    ? colors.inkFaint
                                    : colors.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _dir,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: StrofyType.mono(
                                size: 10,
                                color: colors.inkFaint,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(height: 1, color: colors.line),
        // Кнопки
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 18 : 22,
            12,
            compact ? 18 : 16,
            compact ? 12 : 14,
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MinimalButton(
                      label: 'Сохранить файл',
                      icon: Icons.check_rounded,
                      colors: colors,
                      expand: true,
                      onPressed: _baseName.isEmpty ? null : _submit,
                    ),
                    const SizedBox(height: 4),
                    Center(
                      child: MinimalLink(
                        label: 'Отмена',
                        colors: colors,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Text(
                      'TXT · UTF-8',
                      style: StrofyType.mono(
                        size: 9.5,
                        letterSpacing: 0.8,
                        color: colors.inkFaint,
                      ),
                    ),
                    const Spacer(),
                    MinimalLink(
                      label: 'Отмена',
                      colors: colors,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 8),
                    MinimalButton(
                      label: 'Сохранить файл',
                      icon: Icons.check_rounded,
                      colors: colors,
                      dense: true,
                      onPressed: _baseName.isEmpty ? null : _submit,
                    ),
                  ],
                ),
        ),
      ],
    );

    final radius = BorderRadius.only(
      topLeft: Radius.circular(compact ? 22 : 16),
      topRight: Radius.circular(compact ? 22 : 16),
      bottomLeft: Radius.circular(compact ? 0 : 16),
      bottomRight: Radius.circular(compact ? 0 : 16),
    );

    return ClipRRect(
      borderRadius: radius,
      child: Material(
        color: colors.canvas,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: compact ? null : Border.all(color: colors.line),
          ),
          child: body,
        ),
      ),
    );
  }

  Widget _label(String text, StrofyColors colors) {
    return Text(
      text,
      style: StrofyType.sans(
        size: 11.5,
        weight: 600,
        letterSpacing: 0.5,
        color: colors.inkSoft,
      ),
    );
  }
}
