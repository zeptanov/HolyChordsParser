import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'theme.dart';

bool get isDesktopWindow =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Перетаскивание окна за любую пустую область и двойной клик для
/// разворачивания/восстановления.
class WindowDragArea extends StatelessWidget {
  const WindowDragArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopWindow) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => _startDragging(),
      onDoubleTap: _toggleMaximize,
      child: child,
    );
  }
}

Future<void> _startDragging() async {
  if (!isDesktopWindow) return;
  try {
    await windowManager.startDragging();
  } catch (_) {}
}

Future<void> _toggleMaximize() async {
  if (!isDesktopWindow) return;
  try {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  } catch (_) {}
}

/// Собственная панель окна: действия слева, заголовок по центру,
/// «светофор» управления окном справа. Всё выровнено по одной линии.
class AppTitleBar extends StatelessWidget {
  const AppTitleBar({
    super.key,
    required this.colors,
    this.actions = const [],
    this.title = 'Строфы',
  });

  final StrofyColors colors;
  final List<Widget> actions;
  final String title;

  @override
  Widget build(BuildContext context) {
    // На телефоне нет оконных кнопок: обычная компактная шапка —
    // название слева, действия (тема, «Новая») справа.
    if (!isDesktopWindow) {
      return SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: StrofyType.sans(
                    size: 19,
                    weight: 600,
                    height: 1.1,
                    letterSpacing: -0.2,
                    color: colors.ink,
                  ),
                ),
              ),
              ...actions,
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 50,
      child: Stack(
        children: [
          // Фон панели — зона перетаскивания окна.
          Positioned.fill(
            child: DragToMoveArea(child: Container(color: Colors.transparent)),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ...actions,
                  const Spacer(),
                  _TrafficLights(colors: colors),
                ],
              ),
            ),
          ),
          // Заголовок не перехватывает мышь — клики уходят в зону перетаскивания.
          IgnorePointer(
            child: Center(
              child: Text(
                title,
                strutStyle: const StrutStyle(fontSize: 12.5, height: 1.0),
                style: StrofyType.sans(
                  size: 12.5,
                  weight: 500,
                  height: 1.0,
                  letterSpacing: 0.1,
                  color: colors.inkSoft,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrafficLights extends StatelessWidget {
  const _TrafficLights({required this.colors});
  final StrofyColors colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Светофор в правом углу (зеркально macOS): у самого края —
        // красная «Закрыть», левее — жёлтая «Свернуть», затем зелёная
        // «Развернуть». Это единственные цветные элементы интерфейса.
        _TrafficButton(
          colors: colors,
          tone: const Color(0xFF28C840),
          edgeTone: const Color(0xFF1AAB29),
          glyphTone: const Color(0xCC0B4A12),
          icon: Icons.open_in_full_rounded,
          tooltip: 'Развернуть',
          onTap: _toggleMaximize,
        ),
        const SizedBox(width: 2),
        _TrafficButton(
          colors: colors,
          tone: const Color(0xFFFEBC2E),
          edgeTone: const Color(0xFFDEA123),
          glyphTone: const Color(0xCC5A3E00),
          icon: Icons.remove_rounded,
          tooltip: 'Свернуть',
          onTap: () async {
            try {
              await windowManager.minimize();
            } catch (_) {}
          },
        ),
        const SizedBox(width: 2),
        _TrafficButton(
          colors: colors,
          tone: const Color(0xFFFF5F57),
          edgeTone: const Color(0xFFE0443E),
          glyphTone: const Color(0xCC4A0F0C),
          icon: Icons.close_rounded,
          tooltip: 'Закрыть',
          onTap: () async {
            try {
              await windowManager.close();
            } catch (_) {}
          },
        ),
      ],
    );
  }
}

/// Круглая кнопка «светофора»: 16 px круг внутри зоны нажатия 30×30,
/// чтобы по ней было легко попасть. Значок проявляется при наведении.
class _TrafficButton extends StatefulWidget {
  const _TrafficButton({
    required this.colors,
    required this.tone,
    required this.edgeTone,
    required this.glyphTone,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final StrofyColors colors;
  final Color tone;
  final Color edgeTone;
  final Color glyphTone;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_TrafficButton> createState() => _TrafficButtonState();
}

class _TrafficButtonState extends State<_TrafficButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scale = _pressed ? 0.9 : 1.0;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() {
          _hover = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Center(
              child: AnimatedScale(
                scale: scale,
                duration: const Duration(milliseconds: 90),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: widget.tone,
                    shape: BoxShape.circle,
                    border: Border.all(color: widget.edgeTone, width: 0.8),
                    boxShadow: [
                      BoxShadow(
                        color: widget.tone.withValues(
                          alpha: _hover ? 0.55 : 0.25,
                        ),
                        blurRadius: _hover ? 8 : 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 100),
                    opacity: _hover ? 1 : 0,
                    child: Icon(widget.icon, size: 10, color: widget.glyphTone),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
