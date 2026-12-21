import 'package:flutter/material.dart';

import 'theme.dart';

/// Минималистичное поле ввода: без заливки, одна тонкая рамка.
class MinimalField extends StatelessWidget {
  const MinimalField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSubmitted,
    required this.colors,
    this.focusNode,
    this.prefixIcon,
    this.enabled = true,
    this.autofocus = false,
    this.textStyle,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onSubmitted;
  final StrofyColors colors;
  final FocusNode? focusNode;
  final IconData? prefixIcon;
  final bool enabled;
  final bool autofocus;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      autofocus: autofocus,
      onSubmitted: onSubmitted,
      cursorColor: colors.ink,
      cursorWidth: 1.5,
      style: textStyle ?? StrofyType.sans(size: 15, color: colors.ink),
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        hintText: hint,
        hintStyle: StrofyType.sans(size: 15, color: colors.inkFaint),
        prefixIcon: prefixIcon == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 14, right: 10),
                child: Icon(prefixIcon, size: 17, color: colors.inkFaint),
              ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 15,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(StrofyShapes.radiusSmall),
          borderSide: BorderSide(color: colors.line),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(StrofyShapes.radiusSmall),
          borderSide: BorderSide(color: colors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(StrofyShapes.radiusSmall),
          borderSide: BorderSide(color: colors.ink, width: 1.2),
        ),
      ),
    );
  }
}

/// Монохромная кнопка: либо инверсия (чёрное на белом / белое на чёрном),
/// либо прозрачная с тонкой рамкой.
class MinimalButton extends StatelessWidget {
  const MinimalButton({
    super.key,
    required this.label,
    required this.colors,
    this.onPressed,
    this.icon,
    this.primary = true,
    this.busy = false,
    this.dense = false,
    this.expand = false,
  });

  final String label;
  final StrofyColors colors;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool busy;
  final bool dense;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final fg = primary ? colors.onInk : colors.ink;
    final bg = primary ? colors.ink : Colors.transparent;
    final border = primary ? colors.ink : colors.line;

    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 1.6, color: fg),
          )
        else if (icon != null)
          Icon(icon, size: 15, color: fg),
        if (busy || icon != null) const SizedBox(width: 7),
        Text(
          label,
          style: StrofyType.sans(
            size: dense ? 12.5 : 14,
            weight: 600,
            color: fg,
            letterSpacing: 0.1,
          ),
        ),
      ],
    );

    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(StrofyShapes.radiusSmall),
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(StrofyShapes.radiusSmall),
          hoverColor: primary
              ? colors.ink.withValues(alpha: 0.85)
              : colors.hover,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: Container(
            height: dense ? 34 : 48,
            padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(StrofyShapes.radiusSmall),
              border: Border.all(color: border),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Компактный чекбокс: квадрат 15×15 и подпись.
class MinimalCheck extends StatelessWidget {
  const MinimalCheck({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    required this.colors,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String label;
  final StrofyColors colors;

  @override
  Widget build(BuildContext context) {
    final on = onChanged != null;
    return Opacity(
      opacity: on ? 1 : 0.4,
      child: InkWell(
        onTap: on ? () => onChanged!(!value) : null,
        borderRadius: BorderRadius.circular(5),
        hoverColor: colors.hover,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                width: 15,
                height: 15,
                decoration: BoxDecoration(
                  color: value ? colors.ink : Colors.transparent,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: value ? colors.ink : colors.inkFaint,
                    width: 1.2,
                  ),
                ),
                child: value
                    ? Icon(Icons.check, size: 11, color: colors.onInk)
                    : null,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: StrofyType.sans(
                  size: 13,
                  weight: 450,
                  color: colors.ink,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Текстовая кнопка-ссылка (без рамки).
class MinimalLink extends StatelessWidget {
  const MinimalLink({
    super.key,
    required this.label,
    required this.colors,
    this.onPressed,
    this.icon,
    this.muted = false,
  });

  final String label;
  final StrofyColors colors;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final color = muted ? colors.inkFaint : colors.inkSoft;
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(5),
      hoverColor: colors.hover,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              strutStyle: const StrutStyle(fontSize: 12.5, height: 1.0),
              style: StrofyType.sans(
                size: 12.5,
                weight: 500,
                color: color,
                height: 1.0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Иконка-кнопка без подложки.
class MinimalIconButton extends StatelessWidget {
  const MinimalIconButton({
    super.key,
    required this.icon,
    required this.colors,
    required this.onPressed,
    this.tooltip,
    this.size = 17,
  });

  final IconData icon;
  final StrofyColors colors;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final button = InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(6),
      hoverColor: colors.hover,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: Icon(icon, size: size, color: colors.inkSoft),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
