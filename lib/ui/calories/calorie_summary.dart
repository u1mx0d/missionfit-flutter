import 'package:material_ui/material_ui.dart';

import '../../domain/calorie_sentence.dart';
import '../../domain/dates.dart';
import '../../domain/format.dart';
import '../../domain/macro_targets.dart';
import '../../domain/nutrition.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';

/// Konuşan cümle, üç sütun (ALINAN · KALAN/AŞIM · HEDEF) ve makro satırı.
class CalorieSummary extends StatelessWidget {
  const CalorieSummary({
    super.key,
    required this.selectedDate,
    required this.today,
    required this.summary,
    required this.macroTargets,
    required this.burnedKcal,
    required this.hasEntries,
    this.onSetTarget,
    this.showMacros = true,
  });

  final LocalDate selectedDate;
  final LocalDate today;
  final DailyNutritionSummary summary;
  final MacroTargets macroTargets;
  final double burnedKcal;
  final bool hasEntries;
  final VoidCallback? onSetTarget;
  final bool showMacros;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final parts = calorieSentence(
      isToday: selectedDate == today,
      consumed: summary.totals.kcal,
      target: summary.target,
      protein: summary.totals.protein,
      proteinTarget: macroTargets.protein,
      burned: burnedKcal,
      hasEntries: hasEntries,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SentenceLine(parts: parts),
        if (summary.target == null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('set-target-link'),
              onPressed: onSetTarget,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                foregroundColor: t.accent,
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Hedefini belirle', style: TextStyle(fontWeight: FontWeight.w600)),
                  SizedBox(width: 4),
                  Icon(Icons.arrow_forward, size: 16),
                ],
              ),
            ),
          )
        else
          const SizedBox(height: 14),
        _ThreeColumns(summary: summary),
        if (showMacros) ...[
          const SizedBox(height: 12),
          _MacroRow(totals: summary.totals, targets: macroTargets),
        ],
      ],
    );
  }
}

class _SentenceLine extends StatelessWidget {
  const _SentenceLine({required this.parts});
  final List<SentencePart> parts;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Text.rich(
      key: const Key('calorie-sentence'),
      TextSpan(
        style: TextStyle(color: t.text, fontSize: 20, fontWeight: FontWeight.w300, height: 1.35),
        children: [
          for (final part in parts)
            TextSpan(
              text: part.text,
              style: part.bold ? const TextStyle(fontWeight: FontWeight.w700) : null,
            ),
        ],
      ),
    );
  }
}

class _ThreeColumns extends StatelessWidget {
  const _ThreeColumns({required this.summary});
  final DailyNutritionSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final numFont = mono ? t.numberFont : t.displayFont;
    final target = summary.target;
    final isOver = summary.over > 0;

    final String middleLabel;
    final String middleValue;
    final Color middleColor;
    if (target == null) {
      middleLabel = 'KALAN';
      middleValue = '–';
      middleColor = t.textMuted;
    } else if (isOver) {
      middleLabel = 'AŞIM';
      middleValue = formatInt(summary.over);
      middleColor = t.accent;
    } else {
      middleLabel = 'KALAN';
      middleValue = formatInt(summary.remaining!);
      middleColor = t.accent;
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: t.border),
          bottom: BorderSide(color: t.border),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _StatCell(
                label: 'ALINAN',
                value: formatInt(summary.totals.kcal),
                color: t.text,
                fontFamily: numFont,
                mono: mono,
                semanticLabel: 'Alınan ${formatInt(summary.totals.kcal)} kilokalori',
              ),
            ),
            Container(width: 1, color: t.border),
            Expanded(
              child: _StatCell(
                label: middleLabel,
                value: middleValue,
                color: middleColor,
                fontFamily: numFont,
                mono: mono,
                semanticLabel: target == null
                    ? 'Kalan hedef belirlenmedi'
                    : '${isOver ? 'Aşım' : 'Kalan'} $middleValue kilokalori',
              ),
            ),
            Container(width: 1, color: t.border),
            Expanded(
              child: _StatCell(
                label: 'HEDEF',
                value: target == null ? '–' : formatInt(target),
                color: t.textMuted,
                fontFamily: numFont,
                mono: mono,
                semanticLabel: target == null
                    ? 'Hedef belirlenmedi'
                    : 'Hedef ${formatInt(target)} kilokalori',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.label,
    required this.value,
    required this.color,
    required this.fontFamily,
    required this.mono,
    required this.semanticLabel,
  });

  final String label;
  final String value;
  final Color color;
  final String fontFamily;
  final bool mono;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: t.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.6,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  color: color,
                  fontFamily: fontFamily,
                  fontSize: 24,
                  height: 1.05,
                  fontWeight: mono ? FontWeight.w900 : FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MacroRow extends StatelessWidget {
  const _MacroRow({required this.totals, required this.targets});
  final Totals totals;
  final MacroTargets targets;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: 14,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        children: [
          _MacroChip(
            label: 'Protein',
            grams: totals.protein,
            target: targets.protein,
            color: t.macroProtein,
            textColor: t.text,
          ),
          _MacroChip(
            label: 'Karb',
            grams: totals.carb,
            target: targets.carb,
            color: t.macroCarb,
            textColor: mono ? t.textMuted : t.text,
          ),
          _MacroChip(
            label: 'Yağ',
            grams: totals.fat,
            target: targets.fat,
            color: t.macroFat,
            textColor: mono ? t.textMuted : t.text,
          ),
        ],
      ),
    );
  }
}

class _MacroChip extends StatelessWidget {
  const _MacroChip({
    required this.label,
    required this.grams,
    required this.target,
    required this.color,
    required this.textColor,
  });

  final String label;
  final double grams;
  final int? target;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final g = formatInt(grams);
    final amount = target == null ? '$g g' : '$g/${formatInt(target!)} g';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 6),
        // Büyük yazıda dar ekranda taşmasın: satır kırılır.
        Flexible(
          child: Text(
            '$label $amount',
            style: TextStyle(color: textColor, fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
