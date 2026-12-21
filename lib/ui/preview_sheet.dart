import 'package:flutter/material.dart';

import '../core/formatter.dart';
import 'theme.dart';

/// Компактный предпросмотр: плоская карточка с тонкой рамкой.
/// Теги `##(Припев x2)` показываются моноширинным мелким серым,
/// текст — обычным гротеском.
class PreviewSheet extends StatelessWidget {
  const PreviewSheet({super.key, required this.result, required this.colors});

  final ParseResult result;
  final StrofyColors colors;

  @override
  Widget build(BuildContext context) {
    final sections = result.sections;
    if (sections.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          'Нечего показать',
          style: StrofyType.sans(size: 13, color: colors.inkFaint),
        ),
      );
    }

    final compact = MediaQuery.sizeOf(context).width < 640;
    return ListView(
      padding: compact
          ? const EdgeInsets.fromLTRB(16, 14, 16, 20)
          : const EdgeInsets.fromLTRB(22, 18, 22, 24),
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) SizedBox(height: compact ? 14 : 16),
          _SectionView(section: sections[i], colors: colors),
        ],
      ],
    );
  }
}

class _SectionView extends StatelessWidget {
  const _SectionView({required this.section, required this.colors});

  final Section section;
  final StrofyColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (section.label.isNotEmpty) ...[
          Text(
            '##(${section.label})',
            style: StrofyType.mono(
              size: 11.5,
              weight: 500,
              color: colors.inkFaint,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 5),
        ],
        for (final line in section.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              line,
              style: StrofyType.sans(
                size: 13.5,
                weight: 400,
                height: 1.5,
                color: colors.ink,
              ),
            ),
          ),
      ],
    );
  }
}

/// Моноширинный вид «как в файле» — точный текст для Holyrics.
class RawTextView extends StatelessWidget {
  const RawTextView({super.key, required this.text, required this.colors});

  final String text;
  final StrofyColors colors;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 640;
    return SingleChildScrollView(
      padding: compact
          ? const EdgeInsets.fromLTRB(14, 14, 14, 20)
          : const EdgeInsets.fromLTRB(22, 18, 22, 24),
      child: SelectableText(
        text,
        style: StrofyType.mono(
          size: compact ? 11.5 : 12,
          height: 1.6,
          color: colors.ink,
        ),
      ),
    );
  }
}
