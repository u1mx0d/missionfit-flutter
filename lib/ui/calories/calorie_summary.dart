import 'package:material_ui/material_ui.dart';

import '../../domain/calorie_sentence.dart';
import '../../domain/dates.dart';
import '../../domain/format.dart';
import '../../domain/js_math.dart';
import '../../domain/macro_targets.dart';
import '../../domain/nutrition.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';

/// Konuşan cümle (isteğe bağlı), üç sütun (ALINAN · KALAN/AŞIM · HEDEF) ve makro sütunları.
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
    this.showSentence = true,
    this.showBurned = false,
  });

  final LocalDate selectedDate;
  final LocalDate today;
  final DailyNutritionSummary summary;
  final MacroTargets macroTargets;
  final double burnedKcal;
  final bool hasEntries;
  final VoidCallback? onSetTarget;
  final bool showMacros;

  /// Kalori sekmesinde kapalı (kullanıcı: "burada fazla"); Bugün kartında açık.
  final bool showSentence;

  /// Kalori sekmesinde açık, Bugün kartında kapalı (orada cümlenin içinde zaten var).
  final bool showBurned;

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
        if (showSentence) _SentenceLine(parts: parts),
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
        else if (showSentence)
          const SizedBox(height: 14),
        _ThreeColumns(summary: summary),
        _KcalBar(summary: summary),
        if (showBurned && burnedKcal > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Antrenman · ${formatInt(burnedKcal)} kcal yakıldı',
              key: const Key('burned-line'),
              style: TextStyle(color: t.textMuted, fontSize: 12),
            ),
          ),
        if (showMacros) ...[
          const SizedBox(height: 12),
          _MacroColumns(totals: summary.totals, targets: macroTargets),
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
      middleColor = t.danger;
    } else {
      middleLabel = 'KALAN';
      middleValue = formatInt(summary.remaining!);
      middleColor = t.accent;
    }

    return Container(
      decoration: BoxDecoration(
        // Alt çizgi yok: altındaki kalori çubuğu ayırıcı görevi görür.
        border: Border(top: BorderSide(color: t.border)),
      ),
      padding: const EdgeInsets.only(top: 12),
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

/// Alınan / hedef doluluk çubuğu (kalori sütunlarının altında, tüm genişlik).
/// Makro çubuklarından kalın: kalori birincil bilgi. Aşımda tamamı uyarı rengi.
class _KcalBar extends StatelessWidget {
  const _KcalBar({required this.summary});
  final DailyNutritionSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final target = summary.target;
    if (target == null || target <= 0) return const SizedBox.shrink();
    final isOver = summary.over > 0;
    final ratio = (summary.totals.kcal / target).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Semantics(
        label: 'Hedefin yüzde ${(summary.totals.kcal / target * 100).round()} kadarı alındı',
        excludeSemantics: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 6,
            child: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: t.border)),
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      key: const Key('kcal-fill'),
                      widthFactor: ratio,
                      heightFactor: 1,
                      child: ColoredBox(color: isOver ? t.danger : t.accent),
                    ),
                  ),
                ),
              ],
            ),
          ),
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
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.6,
              ),
            ),
            const SizedBox(height: 4),
            // Büyük sayılar telefon yazı ölçeğinde 1,3'e kadar büyür; FittedBox taşma emniyeti.
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: TextStyle(
                    color: color,
                    fontFamily: fontFamily,
                    fontSize: 32,
                    height: 1.05,
                    fontWeight: mono ? FontWeight.w900 : FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Makrolar kalori sütunlarıyla aynı dilde: ad, büyük gram, hedef ve ince doluluk çubuğu.
/// İlk bakışta okunsun diye (kullanıcı geri bildirimi) satır değil üç sütun.
class _MacroColumns extends StatelessWidget {
  const _MacroColumns({required this.totals, required this.targets});
  final Totals totals;
  final MacroTargets targets;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    // Kalori sütunlarıyla aynı düzen: ortalı, ince dikey ayraçlar, altta ayırıcı çizgi.
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      padding: const EdgeInsets.only(bottom: 12),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _MacroCell(
                label: 'PROTEİN',
                grams: totals.protein,
                target: targets.protein,
                color: t.macroProtein,
              ),
            ),
            Container(width: 1, color: t.border),
            Expanded(
              child: _MacroCell(
                label: 'KARB',
                grams: totals.carb,
                target: targets.carb,
                color: t.macroCarb,
              ),
            ),
            Container(width: 1, color: t.border),
            Expanded(
              child: _MacroCell(
                label: 'YAĞ',
                grams: totals.fat,
                target: targets.fat,
                color: t.macroFat,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MacroCell extends StatelessWidget {
  const _MacroCell({
    required this.label,
    required this.grams,
    required this.target,
    required this.color,
  });

  final String label;
  final double grams;
  final int? target;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final g = formatInt(grams);
    final tg = target;
    final ratio = tg == null || tg <= 0 ? 0.0 : (grams / tg).clamp(0.0, 1.0);
    final over = tg != null && tg > 0 ? jsRound(grams) - tg : 0;
    final semanticLabel = tg == null
        ? '$label $g gram'
        : over > 0
        ? '$label $g / ${formatInt(tg)} gram, ${formatInt(over)} fazla'
        : '$label $g / ${formatInt(tg)} gram';
    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(
                color: t.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.6,
              ),
            ),
            const SizedBox(height: 4),
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: g,
                            style: TextStyle(
                              color: t.text,
                              fontFamily: mono ? t.numberFont : t.displayFont,
                              fontSize: 16,
                              height: 1.05,
                              fontWeight: mono ? FontWeight.w900 : FontWeight.w700,
                            ),
                          ),
                          TextSpan(
                            text: tg == null ? ' g' : ' / ${formatInt(tg)} g',
                            style: TextStyle(color: t.textMuted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (over > 0) ...[
                      const SizedBox(width: 4),
                      Text(
                        '+${formatInt(over)}',
                        key: Key('macro-over-$label'),
                        style: TextStyle(color: t.textMuted, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: SizedBox(
                height: 3,
                child: Stack(
                  children: [
                    Positioned.fill(child: ColoredBox(color: t.border)),
                    // Yükseklik açıkça 1: Stack gevşek kısıt verir, yoksa dolgu 0 yükseklikte kalır.
                    Positioned.fill(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          key: Key('macro-fill-$label'),
                          widthFactor: ratio,
                          heightFactor: 1,
                          child: ColoredBox(color: color),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
