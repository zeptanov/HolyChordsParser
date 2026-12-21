import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/song.dart';
import '../services/history_store.dart';
import '../services/settings.dart';
import 'controller.dart';
import 'preview_sheet.dart';
import 'theme.dart';
import 'title_bar.dart';
import 'widgets.dart';

/// Минималистичный экран:
/// 1) до первого запроса — только поле ввода и кнопка;
/// 2) после нажатия — настройки и предпросмотр на всю высоту;
/// 3) справа — прокручиваемая история запросов.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AppController get c => widget.controller;

  final _inputFocus = FocusNode();
  String _saveDir = '';

  @override
  void initState() {
    super.initState();
    c.addListener(_onController);
    c.inputController.addListener(_onInput);
    _loadSaveDir();
  }

  Future<void> _loadSaveDir() async {
    final d = await c.settings.resolveSaveDir();
    if (mounted) setState(() => _saveDir = d);
  }

  void _onController() {
    if (mounted) setState(() {});
  }

  void _onInput() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    c.removeListener(_onController);
    c.inputController.removeListener(_onInput);
    _inputFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    _inputFocus.unfocus();
    await c.fetchInput();
  }

  Future<void> _pickSaveDir() async {
    await c.changeSaveDir();
    await _loadSaveDir();
  }

  Future<void> _resetSaveDir() async {
    await c.resetSaveDir();
    await _loadSaveDir();
  }

  Future<void> _showSaveDialog() async {
    final s = c.song;
    final r = c.result;
    if (s == null || r == null) return;
    final nameCtrl = TextEditingController(
      text: FileNaming.fileName(s.title, s.artist),
    );
    var dir = _saveDir;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final colors = c.colors;
          return Dialog(
            backgroundColor: colors.canvas,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(StrofyShapes.radius),
              side: BorderSide(color: colors.line),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Сохранить как',
                      style: StrofyType.sans(
                        size: 18,
                        weight: 600,
                        color: colors.ink,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'ИМЯ ФАЙЛА',
                      style: StrofyType.mono(
                        size: 10,
                        letterSpacing: 1.1,
                        color: colors.inkFaint,
                      ),
                    ),
                    const SizedBox(height: 6),
                    MinimalField(
                      controller: nameCtrl,
                      hint: 'название (автор).txt',
                      colors: colors,
                      onSubmitted: (_) {},
                      textStyle: StrofyType.sans(size: 13.5, color: colors.ink),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'ПАПКА',
                      style: StrofyType.mono(
                        size: 10,
                        letterSpacing: 1.1,
                        color: colors.inkFaint,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                StrofyShapes.radiusSmall,
                              ),
                              border: Border.all(color: colors.line),
                            ),
                            child: Text(
                              dir,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: StrofyType.mono(
                                size: 11.5,
                                color: colors.inkSoft,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        MinimalButton(
                          label: 'Обзор…',
                          colors: colors,
                          primary: false,
                          dense: true,
                          onPressed: () async {
                            final picked = await AppSettings.pickDirectory(
                              initial: dir,
                            );
                            if (picked != null) setLocal(() => dir = picked);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        MinimalLink(
                          label: 'Отмена',
                          colors: colors,
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                        const SizedBox(width: 6),
                        MinimalButton(
                          label: 'Сохранить',
                          colors: colors,
                          dense: true,
                          onPressed: () {
                            var name = nameCtrl.text.trim();
                            if (name.isEmpty) {
                              name = FileNaming.fileName(s.title, s.artist);
                            }
                            if (!name.toLowerCase().endsWith('.txt')) {
                              name = '$name.txt';
                            }
                            name = name.replaceAll(
                              RegExp(r'[<>:"/\\|?*\x00-\x1F]'),
                              '-',
                            );
                            Navigator.of(ctx).pop('$dir|$name');
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (result == null) {
      nameCtrl.dispose();
      return;
    }
    final idx = result.indexOf('|');
    final chosenDir = result.substring(0, idx);
    final name = result.substring(idx + 1);
    nameCtrl.dispose();
    await c.saveAs(name, chosenDir);
  }

  @override
  Widget build(BuildContext context) {
    final colors = c.colors;
    final hasSong = c.song != null && c.result != null;
    final started = c.settingsRevealed || hasSong;

    return PopScope(
      canPop: !started,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && started) {
          c.inputController.clear();
          c.resetToStart();
        }
      },
      child: Scaffold(
        backgroundColor: colors.canvas,
        // Отступы под системные панели телефона (статус-бар и навигация).
        body: SafeArea(
        // Перетаскивание окна за любую пустую область и двойной клик по ней.
        child: WindowDragArea(
          child: Column(
            children: [
              AppTitleBar(
                colors: colors,
                actions: [
                  if (hasSong) ...[
                    MinimalLink(
                      label: 'Новая',
                      colors: colors,
                      icon: Icons.add_rounded,
                      onPressed: () {
                        c.inputController.clear();
                        c.resetToStart();
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                  _ThemeSwitch(c: c),
                  const SizedBox(width: 2),
                ],
              ),
              Expanded(
                child: !started
                    ? _Landing(c: c, inputFocus: _inputFocus, onSubmit: _submit)
                    : _WorkArea(
                        c: c,
                        inputFocus: _inputFocus,
                        onSubmit: _submit,
                        saveDir: _saveDir,
                        onPickDir: _pickSaveDir,
                        onResetDir: _resetSaveDir,
                        onSaveAs: _showSaveDialog,
                      ),
              ),
            ],
          ),
        ),
      ),
        bottomNavigationBar: c.toast == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Center(child: _ToastView(c: c)),
                ),
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Переключатель темы (живёт в собственной панели окна).
// ---------------------------------------------------------------------------

class _ThemeSwitch extends StatelessWidget {
  const _ThemeSwitch({required this.c});
  final AppController c;

  @override
  Widget build(BuildContext context) {
    final colors = c.colors;
    Widget item(IconData icon, bool active, bool darkTarget) {
      return InkWell(
        onTap: () {
          if (c.settings.darkMode != darkTarget) c.toggleTheme();
        },
        borderRadius: BorderRadius.circular(20),
        hoverColor: colors.hover,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
          child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 30,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? colors.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(
            icon,
            size: 14,
            color: active ? colors.onInk : colors.inkFaint,
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(Icons.light_mode_outlined, !c.settings.darkMode, false),
          item(Icons.dark_mode_outlined, c.settings.darkMode, true),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Рабочая область после первого запроса: слева поток, справа история.
// ---------------------------------------------------------------------------

class _WorkArea extends StatelessWidget {
  const _WorkArea({
    required this.c,
    required this.inputFocus,
    required this.onSubmit,
    required this.saveDir,
    required this.onPickDir,
    required this.onResetDir,
    required this.onSaveAs,
  });

  final AppController c;
  final FocusNode inputFocus;
  final VoidCallback onSubmit;
  final String saveDir;
  final VoidCallback onPickDir;
  final VoidCallback onResetDir;
  final VoidCallback onSaveAs;

  @override
  Widget build(BuildContext context) {
    final colors = c.colors;
    return LayoutBuilder(
      builder: (context, outer) {
        final compact = !isDesktopWindow || outer.maxWidth < 640;
        final wide = outer.maxWidth >= 900;
        final hasSong = c.song != null && c.result != null;

        Widget historyLink() => Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: MinimalLink(
              label: 'История',
              icon: Icons.history_rounded,
              colors: colors,
              onPressed: () => _showHistorySheet(context, c),
            ),
          ),
        );

        final preview = _PreviewBlock(
          c: c,
          colors: colors,
          saveDir: saveDir,
          onPickDir: onPickDir,
          onResetDir: onResetDir,
          onSaveAs: onSaveAs,
        );

        final errorBlock = c.errorMessage != null &&
                c.errorCode != 'input' &&
                !hasSong
            ? Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _ErrorLine(
                  message: c.errorMessage!,
                  colors: colors,
                  onRetry: onSubmit,
                ),
              )
            : null;

        // На телефоне вся рабочая область всегда в одном ScrollView:
        // при появлении клавиатуры структура дерева не меняется, поэтому
        // поле ввода не теряет фокус и клавиатура не закрывается.
        if (compact) {
          final previewHeight = math.max(340.0, outer.maxHeight - 224.0);
          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                historyLink(),
                _CompactSearch(
                  c: c,
                  inputFocus: inputFocus,
                  onSubmit: onSubmit,
                ),
                if (errorBlock != null) errorBlock,
                const SizedBox(height: 10),
                _SettingsPanel(c: c),
                if (hasSong) ...[
                  const SizedBox(height: 10),
                  SizedBox(height: previewHeight, child: preview),
                ] else if (c.loading)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: _LoadingLine(colors: colors)),
                  )
                else
                  const SizedBox(height: 24),
              ],
            ),
          );
        }

        final content = Padding(
          padding: EdgeInsets.fromLTRB(28, 2, wide ? 24 : 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!wide) historyLink(),
              _CompactSearch(c: c, inputFocus: inputFocus, onSubmit: onSubmit),
              if (errorBlock != null) errorBlock,
              const SizedBox(height: 10),
              _SettingsPanel(c: c),
              if (hasSong) ...[
                const SizedBox(height: 10),
                Expanded(child: preview),
              ] else if (c.loading)
                Expanded(child: Center(child: _LoadingLine(colors: colors)))
              else
                const Spacer(),
            ],
          ),
        );

        if (!wide) return content;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: content),
            _HistoryPanel(c: c),
          ],
        );
      },
    );
  }
}

void _showHistorySheet(BuildContext context, AppController c) {
  final compact =
        !isDesktopWindow || MediaQuery.sizeOf(context).width < 640;
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.colors.canvas,
    isScrollControlled: true,
    useSafeArea: true,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
      side: BorderSide(color: c.colors.line),
    ),
    builder: (ctx) => AnimatedBuilder(
      animation: c,
      builder: (_, __) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * (compact ? 0.74 : 0.62),
        child: _HistoryPanel(c: c, embedded: true),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Главная: всё по центру. История — лёгкими ссылками под поиском,
// без отдельного блока и без боковой колонки.
// ---------------------------------------------------------------------------

class _Landing extends StatelessWidget {
  const _Landing({
    required this.c,
    required this.inputFocus,
    required this.onSubmit,
  });

  final AppController c;
  final FocusNode inputFocus;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final colors = c.colors;
    final compact =
        !isDesktopWindow || MediaQuery.sizeOf(context).width < 640;
    final canSubmit = c.inputController.text.trim().isNotEmpty && !c.loading;
    final inputError = c.errorCode == 'input' ? c.errorMessage : null;
    final recent = c.history.where((e) => e.ok).take(8).toList();

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, compact ? 32 : 56),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                'holychords → holyrics',
                textAlign: TextAlign.center,
                style: StrofyType.mono(
                  size: 11,
                  letterSpacing: 0.6,
                  color: colors.inkFaint,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Ссылка или ID песни',
                textAlign: TextAlign.center,
                style: StrofyType.sans(
                  size: compact ? 26 : 32,
                  weight: 600,
                  height: 1.18,
                  letterSpacing: -0.5,
                  color: colors.ink,
                ),
              ),
              SizedBox(height: compact ? 20 : 28),
              if (compact) ...[
                MinimalField(
                  controller: c.inputController,
                  focusNode: inputFocus,
                  hint: 'https://holychords.pro/14660',
                  colors: colors,
                  enabled: !c.loading,
                  onSubmitted: (_) => onSubmit(),
                  textStyle: StrofyType.sans(size: 15, color: colors.ink),
                ),
                const SizedBox(height: 10),
                MinimalButton(
                  label: 'Разобрать',
                  colors: colors,
                  busy: c.loading,
                  expand: true,
                  onPressed: canSubmit ? onSubmit : null,
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: MinimalField(
                        controller: c.inputController,
                        focusNode: inputFocus,
                        hint: 'https://holychords.pro/14660',
                        colors: colors,
                        enabled: !c.loading,
                        onSubmitted: (_) => onSubmit(),
                        textStyle: StrofyType.sans(
                          size: 15,
                          color: colors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    MinimalButton(
                      label: 'Разобрать',
                      colors: colors,
                      busy: c.loading,
                      onPressed: canSubmit ? onSubmit : null,
                    ),
                  ],
                ),
              if (inputError != null) ...[
                const SizedBox(height: 12),
                Text(
                  inputError,
                  textAlign: TextAlign.center,
                  style: StrofyType.sans(
                    size: 12.5,
                    height: 1.4,
                    color: colors.inkSoft,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                compact ? 'ID или ссылка' : 'ID или ссылка · Enter',
                textAlign: TextAlign.center,
                style: StrofyType.mono(size: 10.5, color: colors.inkFaint),
              ),
              if (recent.isNotEmpty) ...[
                SizedBox(height: compact ? 32 : 48),
                Text(
                  'НЕДАВНИЕ',
                  textAlign: TextAlign.center,
                  style: StrofyType.mono(
                    size: 9.5,
                    weight: 500,
                    letterSpacing: 1.3,
                    color: colors.inkFaint,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 2,
                  runSpacing: 4,
                  children: [
                    for (final e in recent)
                      _RecentLink(
                        entry: e,
                        colors: colors,
                        onTap: () => c.openHistory(e),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Ссылка на недавнюю песню на главной: только текст, без рамок и плашек.
class _RecentLink extends StatelessWidget {
  const _RecentLink({
    required this.entry,
    required this.colors,
    required this.onTap,
  });

  final HistoryEntry entry;
  final StrofyColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final artist = entry.artist ?? '';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      hoverColor: colors.hover,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              entry.title ?? 'ID ${entry.id}',
              style: StrofyType.sans(
                size: 12.5,
                weight: 500,
                color: colors.inkSoft,
              ),
            ),
            if (artist.isNotEmpty) ...[
              const SizedBox(width: 6),
              Text(
                artist,
                style: StrofyType.sans(size: 11.5, color: colors.inkFaint),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Компактная строка запроса после первого запуска.
// ---------------------------------------------------------------------------

class _CompactSearch extends StatelessWidget {
  const _CompactSearch({
    required this.c,
    required this.inputFocus,
    required this.onSubmit,
  });

  final AppController c;
  final FocusNode inputFocus;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final colors = c.colors;
    final compact =
        !isDesktopWindow || MediaQuery.sizeOf(context).width < 640;
    final canSubmit = c.inputController.text.trim().isNotEmpty && !c.loading;
    final inputError = c.errorCode == 'input' ? c.errorMessage : null;

    final field = MinimalField(
      controller: c.inputController,
      focusNode: inputFocus,
      hint: 'https://holychords.pro/14660',
      colors: colors,
      enabled: !c.loading,
      onSubmitted: (_) => onSubmit(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (compact) ...[
          field,
          const SizedBox(height: 8),
          MinimalButton(
            label: 'Разобрать',
            colors: colors,
            busy: c.loading,
            expand: true,
            onPressed: canSubmit ? onSubmit : null,
          ),
        ] else
          Row(
            children: [
              Expanded(child: field),
              const SizedBox(width: 8),
              MinimalButton(
                label: 'Разобрать',
                colors: colors,
                busy: c.loading,
                onPressed: canSubmit ? onSubmit : null,
              ),
            ],
          ),
        if (inputError != null) ...[
          const SizedBox(height: 8),
          Text(
            inputError,
            style: StrofyType.sans(size: 12.5, color: colors.inkSoft),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Настройки: появляются после нажатия «Разобрать».
// ---------------------------------------------------------------------------

class _SettingsPanel extends StatefulWidget {
  const _SettingsPanel({required this.c});
  final AppController c;

  @override
  State<_SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<_SettingsPanel> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final colors = c.colors;
    final compact =
        !isDesktopWindow || MediaQuery.sizeOf(context).width < 640;

    final checks = Wrap(
      spacing: 8,
      runSpacing: 0,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        MinimalCheck(
          value: c.settings.stripChords,
          onChanged: c.setStripChords,
          label: 'Убрать аккорды',
          colors: colors,
        ),
        MinimalCheck(
          value: c.settings.removeDuplicates,
          onChanged: c.setRemoveDuplicates,
          label: 'Убрать дубликаты',
          colors: colors,
        ),
        MinimalCheck(
          value: c.settings.keepSections,
          onChanged: c.setKeepSections,
          label: 'Теги ##(Блок)',
          colors: colors,
        ),
        MinimalCheck(
          value: c.settings.cleanCommentary,
          onChanged: c.setCleanCommentary,
          label: 'Чистить комментарии',
          colors: colors,
        ),
        MinimalCheck(
          value: c.settings.useCache,
          onChanged: c.setUseCache,
          label: 'Кэшировать',
          colors: colors,
        ),
      ],
    );

    if (!compact) {
      return Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(StrofyShapes.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'НАСТРОЙКИ',
              style: StrofyType.mono(
                size: 9.5,
                weight: 500,
                letterSpacing: 1.2,
                color: colors.inkFaint,
              ),
            ),
            const SizedBox(height: 2),
            checks,
          ],
        ),
      );
    }

    // На телефоне настройки свёрнуты, чтобы не отнимать место у текста.
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 2, 6, 2),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(StrofyShapes.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(6),
            hoverColor: colors.hover,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Text(
                    'НАСТРОЙКИ',
                    style: StrofyType.mono(
                      size: 9.5,
                      weight: 500,
                      letterSpacing: 1.2,
                      color: colors.inkFaint,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _expanded ? 'Скрыть' : 'Показать',
                    style: StrofyType.sans(
                      size: 12,
                      weight: 500,
                      color: colors.inkSoft,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: colors.inkSoft,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: checks,
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// История запросов справа: отдельная прокручиваемая колонка.
// ---------------------------------------------------------------------------

class _HistoryPanel extends StatefulWidget {
  const _HistoryPanel({required this.c, this.embedded = false});

  final AppController c;
  final bool embedded;

  @override
  State<_HistoryPanel> createState() => _HistoryPanelState();
}

class _HistoryPanelState extends State<_HistoryPanel> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final embedded = widget.embedded;
    final colors = c.colors;
    // только успешные запросы: понятные названия и мгновенный доступ
    final items = c.history.where((e) => e.ok).toList();
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 8, embedded ? 8 : 6),
          child: Row(
            children: [
              Text(
                'ИСТОРИЯ',
                style: StrofyType.mono(
                  size: 9.5,
                  weight: 500,
                  letterSpacing: 1.2,
                  color: colors.inkFaint,
                ),
              ),
              const SizedBox(width: 8),
              if (items.isNotEmpty)
                Text(
                  '${items.length}',
                  style: StrofyType.mono(size: 9.5, color: colors.inkFaint),
                ),
              const Spacer(),
              if (items.isNotEmpty)
                MinimalLink(
                  label: 'Очистить',
                  colors: colors,
                  muted: true,
                  onPressed: c.clearHistory,
                ),
            ],
          ),
        ),
        Container(height: 1, color: colors.line),
        Expanded(
          child: items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Text(
                    'Здесь появятся запросы',
                    style: StrofyType.sans(size: 12.5, color: colors.inkFaint),
                  ),
                )
              : Scrollbar(
                  controller: _scroll,
                  child: ListView.separated(
                    // Свой контроллер + ключ: прокрутка остаётся на месте
                    // при открытии песни из истории и перерисовках панели.
                    controller: _scroll,
                    key: const PageStorageKey('history_list'),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      thickness: 1,
                      color: colors.line.withValues(alpha: 0.6),
                      indent: 16,
                      endIndent: 16,
                    ),
                    itemBuilder: (context, index) {
                      final e = items[index];
                      return _HistoryTile(
                        key: ValueKey('history-${e.id}'),
                        c: c,
                        entry: e,
                      );
                    },
                  ),
                ),
        ),
      ],
    );

    if (embedded) return content;
    return Container(
      width: 278,
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border(left: BorderSide(color: colors.line)),
      ),
      child: content,
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({super.key, required this.c, required this.entry});
  final AppController c;
  final HistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = c.colors;
    final active = entry.ok && c.song?.id == entry.id;
    final title = entry.ok ? entry.title! : 'ID ${entry.id} — ошибка';
    final subtitle = entry.ok
        ? (entry.artist ?? '')
        : (entry.error ?? 'Не удалось загрузить');

    return InkWell(
      onTap: () => c.openHistory(entry),
      hoverColor: colors.hover,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: Container(
        padding: EdgeInsets.fromLTRB(active ? 14 : 16, 9, 14, 9),
        decoration: BoxDecoration(
          color: active ? colors.surface : Colors.transparent,
          border: active
              ? Border(left: BorderSide(color: colors.ink, width: 2))
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: StrofyType.sans(
                      size: 13,
                      weight: entry.ok ? 500 : 400,
                      color: entry.ok ? colors.ink : colors.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: StrofyType.sans(size: 11.5, color: colors.inkFaint),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _historyTime(entry.at),
              style: StrofyType.mono(size: 9.5, color: colors.inkFaint),
            ),
          ],
        ),
      ),
    );
  }
}

String _two(int v) => v.toString().padLeft(2, '0');

String _historyTime(DateTime at) {
  final now = DateTime.now();
  final sameDay =
      at.year == now.year && at.month == now.month && at.day == now.day;
  if (sameDay) return '${_two(at.hour)}:${_two(at.minute)}';
  if (at.year == now.year) return '${_two(at.day)}.${_two(at.month)}';
  return '${_two(at.day)}.${_two(at.month)}.${_two(at.year % 100)}';
}

// ---------------------------------------------------------------------------
// Предпросмотр: растягивается до нижнего края.
// ---------------------------------------------------------------------------

class _PreviewBlock extends StatelessWidget {
  const _PreviewBlock({
    required this.c,
    required this.colors,
    required this.saveDir,
    required this.onPickDir,
    required this.onResetDir,
    required this.onSaveAs,
  });

  final AppController c;
  final StrofyColors colors;
  final String saveDir;
  final VoidCallback onPickDir;
  final VoidCallback onResetDir;
  final VoidCallback onSaveAs;

  @override
  Widget build(BuildContext context) {
    final song = c.song!;
    final r = c.result!;
    final raw = c.rawView;
    final compact =
        !isDesktopWindow || MediaQuery.sizeOf(context).width < 640;

    final statsText =
        '${r.stats.sectionsAfter} блоков · '
        '${r.stats.removedBlocks} дублей · '
        '${r.stats.removedChordLines} строк аккордов';

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: StrofyType.sans(size: 14, weight: 600, color: colors.ink),
        ),
        const SizedBox(height: 1),
        Row(
          children: [
            Flexible(
              child: Text(
                [
                  song.artist,
                  if (song.subtitle.isNotEmpty) song.subtitle,
                ].where((e) => e.isNotEmpty).join(' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: StrofyType.sans(size: 11.5, color: colors.inkSoft),
              ),
            ),
            const SizedBox(width: 8),
            if (c.fromCache) ...[
              _tag('кэш', colors),
              const SizedBox(width: 6),
            ],
            // Кнопка «сайт»: открывает страницу песни на holychords.pro
            // в системном браузере.
            InkWell(
              onTap: () => c.openExternal(song.url),
              borderRadius: BorderRadius.circular(4),
              hoverColor: colors.hover,
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              child: Tooltip(
                message: 'Открыть на holychords.pro: ${song.url}',
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: colors.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'сайт',
                        style: StrofyType.mono(
                          size: 9.5,
                          weight: 500,
                          color: colors.inkSoft,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        Icons.open_in_new_rounded,
                        size: 10,
                        color: colors.inkSoft,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );

    // Лист / Файл
    final viewToggle = Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _seg('Лист', !raw, colors, () {
            if (raw) c.toggleRaw();
          }),
          _seg('Файл', raw, colors, () {
            if (!raw) c.toggleRaw();
          }),
        ],
      ),
    );

    final iconButtons = <Widget>[
      MinimalIconButton(
        icon: Icons.copy_rounded,
        tooltip: 'Скопировать',
        colors: colors,
        size: 15,
        onPressed: c.copyOutput,
      ),
      MinimalIconButton(
        icon: Icons.refresh_rounded,
        tooltip: 'Обновить с сайта',
        colors: colors,
        size: 15,
        onPressed: c.loading ? null : c.refresh,
      ),
      MinimalIconButton(
        icon: Icons.edit_outlined,
        tooltip: 'Имя файла и папка',
        colors: colors,
        size: 15,
        onPressed: onSaveAs,
      ),
    ];

    final saveButton = MinimalButton(
      label: 'Сохранить',
      colors: colors,
      dense: true,
      busy: c.busy,
      onPressed: c.saveFile,
    );

    return Container(
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(StrofyShapes.radius),
        border: Border.all(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Шапка карточки
          Container(
            color: colors.surface,
            padding: EdgeInsets.fromLTRB(
              compact ? 12 : 14,
              compact ? 10 : 7,
              compact ? 10 : 8,
              compact ? 10 : 7,
            ),
            child: compact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      titleBlock,
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              viewToggle,
                              const SizedBox(width: 8),
                              ...iconButtons,
                              const SizedBox(width: 4),
                              saveButton,
                            ],
                          ),
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: titleBlock),
                      viewToggle,
                      ...iconButtons,
                      const SizedBox(width: 4),
                      saveButton,
                    ],
                  ),
          ),
          Container(height: 1, color: colors.line),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 150),
                      child: raw
                          ? RawTextView(
                              key: const ValueKey('raw'),
                              text: r.output,
                              colors: colors,
                            )
                          : PreviewSheet(
                              key: ValueKey('sheet-${song.id}'),
                              result: r,
                              colors: colors,
                            ),
                    ),
                  ),
                ),
                if (c.loading)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(
                      minHeight: 1.5,
                      color: colors.ink,
                      backgroundColor: colors.line,
                    ),
                  ),
              ],
            ),
          ),
          Container(height: 1, color: colors.line),
          // Подвал: статистика и путь сохранения
          if (compact)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    statsText,
                    style: StrofyType.mono(
                      size: 10.5,
                      color: colors.inkFaint,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        Icons.folder_outlined,
                        size: 12.5,
                        color: colors.inkFaint,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          saveDir,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: StrofyType.mono(
                            size: 10.5,
                            color: colors.inkFaint,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      MinimalLink(
                        label: 'Изменить',
                        colors: colors,
                        onPressed: onPickDir,
                      ),
                      if (c.settings.saveDirPath.isNotEmpty)
                        MinimalLink(
                          label: 'Сбросить',
                          colors: colors,
                          muted: true,
                          onPressed: onResetDir,
                        ),
                    ],
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 7, 10, 7),
              child: Row(
                children: [
                  Text(
                    statsText,
                    style: StrofyType.mono(
                      size: 10.5,
                      color: colors.inkFaint,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.folder_outlined,
                    size: 12.5,
                    color: colors.inkFaint,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      saveDir,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: StrofyType.mono(
                        size: 10.5,
                        color: colors.inkFaint,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  MinimalLink(
                    label: 'Изменить',
                    colors: colors,
                    onPressed: onPickDir,
                  ),
                  if (c.settings.saveDirPath.isNotEmpty)
                    MinimalLink(
                      label: 'Сбросить',
                      colors: colors,
                      muted: true,
                      onPressed: onResetDir,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _seg(
    String label,
    bool active,
    StrofyColors colors,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? colors.ink : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: StrofyType.sans(
            size: 11,
            weight: 600,
            color: active ? colors.onInk : colors.inkFaint,
          ),
        ),
      ),
    );
  }

  Widget _tag(String text, StrofyColors colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: colors.line),
      ),
      child: Text(
        text,
        style: StrofyType.mono(size: 9.5, color: colors.inkFaint),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Служебные строки.
// ---------------------------------------------------------------------------

class _LoadingLine extends StatelessWidget {
  const _LoadingLine({required this.colors});
  final StrofyColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 1.6, color: colors.ink),
        ),
        const SizedBox(height: 10),
        Text(
          'Загружаем песню…',
          style: StrofyType.mono(size: 11, color: colors.inkFaint),
        ),
      ],
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({
    required this.message,
    required this.colors,
    required this.onRetry,
  });

  final String message;
  final StrofyColors colors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(StrofyShapes.radiusSmall),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 15, color: colors.inkSoft),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: StrofyType.sans(
                size: 12.5,
                height: 1.35,
                color: colors.inkSoft,
              ),
            ),
          ),
          const SizedBox(width: 8),
          MinimalLink(label: 'Повторить', colors: colors, onPressed: onRetry),
        ],
      ),
    );
  }
}

class _ToastView extends StatelessWidget {
  const _ToastView({required this.c});
  final AppController c;

  @override
  Widget build(BuildContext context) {
    final t = c.toast!;
    final colors = c.colors;
    return GestureDetector(
      onTap: c.clearToast,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 620),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: colors.ink,
          borderRadius: BorderRadius.circular(StrofyShapes.radiusSmall),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              t.isError ? Icons.error_outline : Icons.check_rounded,
              size: 15,
              color: colors.onInk,
            ),
            const SizedBox(width: 9),
            Flexible(
              child: Text(
                t.message,
                style: StrofyType.sans(
                  size: 12.5,
                  weight: 500,
                  color: colors.onInk,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
