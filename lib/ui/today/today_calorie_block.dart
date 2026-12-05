import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../app/workout_providers.dart';
import '../../domain/calorie_ring.dart';
import '../../domain/format.dart';
import '../../domain/greeting.dart';
import '../../domain/macro_targets.dart';
import '../../domain/nutrition.dart';
import '../../domain/turkish_text.dart';
import '../components/dot_grid.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';
import 'calorie_ring_painter.dart';

const _boxMealLabels = <Meal, String>{
  Meal.breakfast: 'Kahvaltı',
  Meal.lunch: 'Öğle',
  Meal.dinner: 'Akşam',
  Meal.snack: 'Ara',
};

/// Bugün ekranı üst kat kalori kartı: halka, Alınan/Yakılan/Hedef, 3 makro, 4 öğün kutusu
/// ve şu anki öğün için ekleme düğmesi.
class TodayCalorieBlock extends ConsumerWidget {
  const TodayCalorieBlock({
    super.key,
    required this.onOpenCalories,
    required this.onAddMeal,
    required this.onSetTarget,
  });

  final VoidCallback onOpenCalories;
  final ValueChanged<Meal> onAddMeal;
  final VoidCallback onSetTarget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final today = ref.watch(todayProvider);
    final profile = ref.watch(profileProvider).value;
    final year = int.parse(today.date.substring(0, 4));
    final target = effectiveCalorieTarget(profile, year);
    final macroTargets = ref.watch(macroTargetsProvider);
    final foodsAsync = ref.watch(dayFoodsProvider(today.date));
    final foods = foodsAsync.value ?? const <LoggedFood>[];
    final entries = [
      for (final f in foods)
        NutritionEntry(meal: f.meal, kcal: f.kcal, protein: f.protein, carb: f.carb, fat: f.fat),
    ];
    final summary = dailyNutritionSummary(entries, target);
    final burnedKcal = ref.watch(burnedKcalProvider(today.date)).value ?? 0.0;
    final currentMeal = suggestedMealFor(today.minutes);

    final header = Row(
      children: [
        Expanded(
          child: Text(
            mono ? turkishUpper('Kalori') : 'Kalori',
            style: TextStyle(
              color: t.textMuted,
              fontSize: mono ? 12 : 13,
              fontWeight: FontWeight.w600,
              letterSpacing: mono ? 1.6 : 0.2,
            ),
          ),
        ),
        if (summary.target != null && !(foodsAsync.isLoading && !foodsAsync.hasValue)) ...[
          Text(
            'Hedef ${formatInt(summary.target!)}',
            style: TextStyle(color: t.textMuted, fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(width: 2),
        ],
        Icon(Icons.chevron_right_rounded, size: 20, color: t.textMuted),
      ],
    );

    final Widget content;
    // Hata önce: Riverpod yeniden denerken durum hem yükleniyor hem hatalı olabilir.
    if (foodsAsync.hasError && !foodsAsync.hasValue) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  'Günlük kalori verileri yüklenemedi.',
                  style: TextStyle(color: t.textMuted, fontSize: 14),
                ),
              ),
              TextButton(
                onPressed: () => ref.invalidate(dayFoodsProvider(today.date)),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: t.text,
                ),
                child: const Text('Tekrar dene'),
              ),
            ],
          ),
        ],
      );
    } else if (foodsAsync.isLoading && !foodsAsync.hasValue) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, const SizedBox(height: 14), const _CalorieSkeleton()],
      );
    } else {
      final ring = calorieRing(consumed: summary.totals.kcal, target: summary.target);
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 14),
          _RingAndStatsRow(ring: ring, summary: summary, burnedKcal: burnedKcal),
          if (ring.mode == RingMode.noTarget)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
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
              ),
            ),
          const SizedBox(height: 16),
          _MacroColumnsRow(totals: summary.totals, targets: macroTargets),
          const SizedBox(height: 16),
          _MealBoxesGrid(byMeal: summary.byMeal, currentMeal: currentMeal, onTapMeal: onAddMeal),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('today-add-meal-button'),
            onPressed: () => onAddMeal(currentMeal),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: const StadiumBorder(),
              backgroundColor: t.accent,
              foregroundColor: t.onAccent,
              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            icon: const Icon(Icons.add_rounded, size: 20),
            label: Text(mealButtonLabel(currentMeal)),
          ),
        ],
      );
    }

    return MfCard(
      key: const Key('today-calorie-card'),
      padding: EdgeInsets.zero,
      child: Semantics(
        button: true,
        label: 'Kalori sekmesini aç',
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(t.radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('today-calorie-card-tap'),
            onTap: onOpenCalories,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(padding: const EdgeInsets.all(16), child: content),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingAndStatsRow extends StatelessWidget {
  const _RingAndStatsRow({required this.ring, required this.summary, required this.burnedKcal});

  final CalorieRing ring;
  final DailyNutritionSummary summary;
  final double burnedKcal;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduceMotion ? Duration.zero : const Duration(milliseconds: 600);

    final isOver = ring.mode == RingMode.over;
    final subLabel = switch (ring.mode) {
      RingMode.remaining => 'kcal kaldı',
      RingMode.over => 'kcal fazla',
      RingMode.noTarget => 'kcal alındı',
    };
    final semanticSub = switch (ring.mode) {
      RingMode.remaining => 'kilokalori kaldı',
      RingMode.over => 'kilokalori fazla',
      RingMode.noTarget => 'kilokalori alındı',
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final ringSize = constraints.maxWidth < 270
            ? math.max(108.0, constraints.maxWidth * 0.46)
            : 148.0;
        final stroke = ringSize < 130 ? 10.0 : 12.0;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Semantics(
              container: true,
              label: '${formatInt(ring.centerKcal)} $semanticSub',
              excludeSemantics: true,
              child: SizedBox(
                width: ringSize,
                height: ringSize,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: ring.fill),
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  builder: (context, animFill, child) => Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: CalorieRingPainter(
                            fill: animFill,
                            trackColor: t.border,
                            fillColor: isOver ? t.danger : t.accent,
                            strokeWidth: stroke,
                          ),
                        ),
                      ),
                      child!,
                    ],
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: stroke + 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              formatInt(ring.centerKcal),
                              key: const Key('calorie-ring-number'),
                              style: TextStyle(
                                color: isOver ? t.danger : t.text,
                                fontFamily: mono ? t.numberFont : t.displayFont,
                                fontSize: 42,
                                height: 1.0,
                                fontWeight: mono ? FontWeight.w900 : FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              subLabel,
                              key: const Key('calorie-ring-label'),
                              style: TextStyle(
                                color: isOver ? t.danger : t.textMuted,
                                fontSize: 13,
                                fontWeight: isOver ? FontWeight.w600 : FontWeight.w400,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _StatRow(
                    label: 'Alınan',
                    value: formatInt(summary.totals.kcal),
                    valueColor: t.text,
                    semanticLabel: 'Alınan ${formatInt(summary.totals.kcal)} kilokalori',
                  ),
                  const SizedBox(height: 10),
                  _StatRow(
                    label: 'Yakılan',
                    value: formatInt(burnedKcal),
                    valueColor: t.text,
                    semanticLabel: 'Yakılan ${formatInt(burnedKcal)} kilokalori',
                  ),
                  const SizedBox(height: 10),
                  _StatRow(
                    label: 'Hedef',
                    value: summary.target == null ? '–' : formatInt(summary.target!),
                    valueColor: summary.target == null ? t.textMuted : t.text,
                    semanticLabel: summary.target == null
                        ? 'Hedef belirlenmedi'
                        : 'Hedef ${formatInt(summary.target!)} kilokalori',
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.semanticLabel,
  });

  final String label;
  final String value;
  final Color valueColor;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(label, style: TextStyle(color: t.textMuted, fontSize: 13)),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                style: TextStyle(color: valueColor, fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MacroColumnsRow extends StatelessWidget {
  const _MacroColumnsRow({required this.totals, required this.targets});

  final Totals totals;
  final MacroTargets targets;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Row(
      children: [
        Expanded(
          child: _MacroBarCell(
            label: 'Protein',
            grams: totals.protein,
            target: targets.protein,
            color: t.macroProtein,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MacroBarCell(
            label: 'Karb',
            grams: totals.carb,
            target: targets.carb,
            color: t.macroCarb,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MacroBarCell(
            label: 'Yağ',
            grams: totals.fat,
            target: targets.fat,
            color: t.macroFat,
          ),
        ),
      ],
    );
  }
}

class _MacroBarCell extends StatelessWidget {
  const _MacroBarCell({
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
    final g = formatInt(grams);
    final tg = target;
    final valueText = tg == null ? '$g g' : '$g/${formatInt(tg)} g';
    final ratio = tg == null || tg <= 0 ? 0.0 : (grams / tg).clamp(0.0, 1.0);
    final semanticLabel = tg == null ? '$label $g gram' : '$label $g / ${formatInt(tg)} gram';

    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: t.textMuted, fontSize: 12, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valueText,
              style: TextStyle(color: t.text, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(2.5),
            child: SizedBox(
              height: 5,
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: t.border)),
                  Positioned.fill(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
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
    );
  }
}

class _MealBoxesGrid extends StatelessWidget {
  const _MealBoxesGrid({required this.byMeal, required this.currentMeal, required this.onTapMeal});

  final Map<Meal, MealTotals> byMeal;
  final Meal currentMeal;
  final ValueChanged<Meal> onTapMeal;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final wrapToTwoRows = constraints.maxWidth < 310 && scale > 1.15;

        Widget box(Meal m) => _MealBox(
          meal: m,
          totals: byMeal[m]!,
          isCurrent: m == currentMeal,
          onTap: () => onTapMeal(m),
        );

        if (wrapToTwoRows) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: box(Meal.breakfast)),
                  const SizedBox(width: 8),
                  Expanded(child: box(Meal.lunch)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: box(Meal.dinner)),
                  const SizedBox(width: 8),
                  Expanded(child: box(Meal.snack)),
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            for (var i = 0; i < meals.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: box(meals[i])),
            ],
          ],
        );
      },
    );
  }
}

class _MealBox extends StatelessWidget {
  const _MealBox({
    required this.meal,
    required this.totals,
    required this.isCurrent,
    required this.onTap,
  });

  final Meal meal;
  final MealTotals totals;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final hasFood = totals.count > 0;
    final kcalText = hasFood ? formatInt(totals.kcal) : '—';
    final boxRadius = mono ? 12.0 : 10.0;
    final fullLabel = mealLabels[meal]!;
    final shortLabel = _boxMealLabels[meal]!;

    return Semantics(
      button: true,
      label: '$fullLabel, ${hasFood ? '$kcalText kilokalori' : 'boş'}, ekle',
      onTap: onTap,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isCurrent
              ? t.accent.withValues(alpha: 0.14)
              : (mono ? Colors.transparent : t.surfaceMuted),
          border: Border.all(color: isCurrent ? t.accent : t.border, width: isCurrent ? 1.5 : 1.0),
          borderRadius: BorderRadius.circular(boxRadius),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(boxRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('today-meal-${meal.name}'),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        shortLabel,
                        style: TextStyle(
                          color: isCurrent ? t.accent : t.textMuted,
                          fontSize: 12,
                          fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        kcalText,
                        style: TextStyle(
                          color: hasFood ? t.text : t.textMuted,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CalorieSkeleton extends StatelessWidget {
  const _CalorieSkeleton();

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final block = t.surfaceMuted;

    Widget bar(double width, double height, {double radius = 6}) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(radius)),
    );

    return Semantics(
      label: 'Yükleniyor',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 148,
                height: 148,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: block, width: 12),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bar(double.infinity, 16),
                    const SizedBox(height: 12),
                    bar(double.infinity, 16),
                    const SizedBox(height: 12),
                    bar(double.infinity, 16),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: bar(double.infinity, 28)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
