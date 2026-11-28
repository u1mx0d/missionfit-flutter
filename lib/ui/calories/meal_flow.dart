import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../domain/dates.dart';
import '../../domain/food.dart';
import '../../domain/format.dart';
import '../../domain/greeting.dart';
import '../../domain/nutrition.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';

class _MealGroup {
  const _MealGroup({
    required this.meal,
    required this.firstLoggedAt,
    required this.totalKcal,
    required this.entries,
  });

  final Meal meal;
  final DateTime firstLoggedAt;
  final double totalKcal;
  final List<LoggedFood> entries;
}

/// Akış sonundaki ekleme düğmesi etiketi.
String nextMealAddLabel(Meal meal) => switch (meal) {
  Meal.breakfast => '+ Kahvaltı ekle',
  Meal.lunch => '+ Öğle yemeği ekle',
  Meal.dinner => '+ Akşam yemeği ekle',
  Meal.snack => '+ Ara öğün ekle',
};

/// Saate göre önerilen öğünü, varsa sıradaki boş öğünü seçer.
Meal nextMealToAdd(int minutesOfDay, Set<Meal> existingMeals) {
  final suggested = suggestedMealFor(minutesOfDay);
  if (!existingMeals.contains(suggested)) return suggested;
  final start = Meal.values.indexOf(suggested);
  for (var offset = 1; offset < Meal.values.length; offset++) {
    final candidate = Meal.values[(start + offset) % Meal.values.length];
    if (!existingMeals.contains(candidate)) return candidate;
  }
  return suggested;
}

/// Kaydın miktar etiketi (`80 g`, `2 adet`, `1 porsiyon`).
String formatEntryAmount(LoggedFood entry) {
  final n = formatAmount(entry.amount);
  return switch (entry.unit) {
    AmountUnit.g => '$n g',
    AmountUnit.serving => '$n porsiyon',
    AmountUnit.piece => '$n adet',
  };
}

/// Günlük öğün akışı: solda orantılı dikey sütun (grafik), sağda ilk kayıt saatine göre
/// sıralı öğün blokları, kalemler ve `+ <sıradaki öğün> ekle`.
class MealFlow extends StatelessWidget {
  const MealFlow({
    super.key,
    required this.foods,
    required this.target,
    required this.consumedKcal,
    required this.minutesOfDay,
    required this.timeZone,
    this.onAddMeal,
    this.onEditEntry,
  });

  final List<LoggedFood> foods;
  final int? target;
  final double consumedKcal;
  final int minutesOfDay;
  final String timeZone;
  final ValueChanged<Meal>? onAddMeal;
  final ValueChanged<LoggedFood>? onEditEntry;

  List<_MealGroup> _buildGroups() {
    final byMeal = <Meal, List<LoggedFood>>{};
    for (final f in foods) {
      (byMeal[f.meal] ??= []).add(f);
    }
    final groups = <_MealGroup>[];
    for (final e in byMeal.entries) {
      final sorted = [...e.value]..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
      groups.add(
        _MealGroup(
          meal: e.key,
          firstLoggedAt: sorted.first.loggedAt,
          totalKcal: sorted.fold<double>(0, (s, x) => s + x.kcal),
          entries: sorted,
        ),
      );
    }
    groups.sort((a, b) {
      final byTime = a.firstLoggedAt.compareTo(b.firstLoggedAt);
      return byTime != 0 ? byTime : a.meal.index.compareTo(b.meal.index);
    });
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final groups = _buildGroups();
    final existingMeals = {for (final g in groups) g.meal};
    final nextMeal = nextMealToAdd(minutesOfDay, existingMeals);
    final validTarget = target != null && target! > 0 ? target! : null;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 160),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _FlowColumn(groups: groups, target: validTarget, consumedKcal: consumedKcal),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < groups.length; i++) ...[
                    _MealBlock(
                      group: groups[i],
                      timeZone: timeZone,
                      onAdd: () => onAddMeal?.call(groups[i].meal),
                      onEditEntry: onEditEntry,
                    ),
                    if (i < groups.length - 1) const SizedBox(height: 12),
                  ],
                  if (groups.isNotEmpty) const SizedBox(height: 12),
                  _AddNextMealButton(
                    label: nextMealAddLabel(nextMeal),
                    onTap: () => onAddMeal?.call(nextMeal),
                  ),
                  if (validTarget != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      'hedef ${formatInt(validTarget)}',
                      textAlign: TextAlign.right,
                      style: TextStyle(color: t.textMuted, fontSize: 11),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlowColumn extends StatelessWidget {
  const _FlowColumn({required this.groups, required this.target, required this.consumedKcal});

  final List<_MealGroup> groups;
  final int? target;
  final double consumedKcal;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final palette = mono
        ? [
            t.text,
            Color.lerp(t.text, t.textMuted, 0.45)!,
            t.textMuted,
            Color.lerp(t.textMuted, t.border, 0.45)!,
          ]
        : [t.accent, Color.lerp(t.accent, t.text, 0.35)!, t.macroProtein, t.macroCarb];

    final sliceKcal = [for (final g in groups) g.totalKcal > 0 ? g.totalKcal : 0.0];
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300);

    return TweenAnimationBuilder<double>(
      key: const Key('meal-flow-column'),
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, progress, _) => SizedBox(
        width: 22,
        child: CustomPaint(
          painter: _FlowColumnPainter(
            sliceKcal: sliceKcal,
            consumedKcal: consumedKcal,
            target: target,
            progress: progress,
            trackColor: t.surfaceMuted,
            accentColor: t.accent,
            targetTickColor: t.accent,
            sliceColors: palette,
          ),
        ),
      ),
    );
  }
}

class _FlowColumnPainter extends CustomPainter {
  const _FlowColumnPainter({
    required this.sliceKcal,
    required this.consumedKcal,
    required this.target,
    required this.progress,
    required this.trackColor,
    required this.accentColor,
    required this.targetTickColor,
    required this.sliceColors,
  });

  final List<double> sliceKcal;
  final double consumedKcal;
  final int? target;
  final double progress;
  final Color trackColor;
  final Color accentColor;
  final Color targetTickColor;
  final List<Color> sliceColors;

  @override
  void paint(Canvas canvas, Size size) {
    const barWidth = 14.0;
    final barLeft = (size.width - barWidth) / 2;
    final barRect = RRect.fromLTRBR(
      barLeft,
      0,
      barLeft + barWidth,
      size.height,
      const Radius.circular(7),
    );

    canvas.drawRRect(barRect, Paint()..color = trackColor);

    final validTarget = target;
    final hasTarget = validTarget != null && validTarget > 0;
    final isOver = hasTarget && consumedKcal > validTarget;
    final referenceTotal = hasTarget
        ? math.max(validTarget.toDouble(), consumedKcal)
        : (consumedKcal > 0 ? consumedKcal : 1.0);

    // Hedef çizgisi konumu (aşımda hedef seviyesini gösterir; normalde sütunun dibidir).
    double? targetY;
    if (hasTarget) {
      if (isOver) {
        final rawY = size.height * (validTarget / referenceTotal);
        targetY = math.min(rawY, size.height - 6);
      } else {
        targetY = size.height - 1;
      }
    }

    if (consumedKcal > 0 && sliceKcal.isNotEmpty) {
      canvas.save();
      canvas.clipRRect(barRect);

      var y = 0.0;
      final totalBarLimit = targetY != null && isOver
          ? size.height
          : (hasTarget ? size.height * (consumedKcal / validTarget) : size.height);
      final animatedLimit = totalBarLimit * progress;

      for (var i = 0; i < sliceKcal.length; i++) {
        final kcal = sliceKcal[i];
        if (kcal <= 0) continue;
        final rawSliceH = size.height * (kcal / referenceTotal) * progress;
        final sliceEnd = math.min(y + rawSliceH, animatedLimit);
        if (sliceEnd <= y) break;

        final color = sliceColors[i % sliceColors.length];
        if (isOver && targetY != null && sliceEnd > targetY) {
          if (y < targetY) {
            canvas.drawRect(
              Rect.fromLTRB(barLeft, y, barLeft + barWidth, targetY),
              Paint()..color = color,
            );
          }
          final overStart = math.max(y, targetY);
          canvas.drawRect(
            Rect.fromLTRB(barLeft, overStart, barLeft + barWidth, sliceEnd),
            Paint()..color = accentColor,
          );
        } else {
          canvas.drawRect(
            Rect.fromLTRB(barLeft, y, barLeft + barWidth, sliceEnd),
            Paint()..color = color,
          );
        }
        y = sliceEnd;
      }

      if (isOver && targetY != null && y > targetY) {
        // Küçük aşım bile net görünsün diye taşan kısmı vurgula.
        canvas.drawRect(
          Rect.fromLTRB(barLeft, targetY, barLeft + barWidth, y),
          Paint()..color = accentColor,
        );
      }
      canvas.restore();
    }

    if (targetY != null) {
      canvas.drawRect(
        Rect.fromLTRB(0, targetY - 1, size.width, targetY + 1),
        Paint()..color = targetTickColor,
      );
    }
  }

  @override
  bool shouldRepaint(_FlowColumnPainter old) {
    if (old.consumedKcal != consumedKcal ||
        old.target != target ||
        old.progress != progress ||
        old.trackColor != trackColor ||
        old.accentColor != accentColor ||
        old.targetTickColor != targetTickColor ||
        old.sliceKcal.length != sliceKcal.length) {
      return true;
    }
    for (var i = 0; i < sliceKcal.length; i++) {
      if (old.sliceKcal[i] != sliceKcal[i]) return true;
    }
    return false;
  }
}

class _MealBlock extends StatelessWidget {
  const _MealBlock({
    required this.group,
    required this.timeZone,
    required this.onAdd,
    required this.onEditEntry,
  });

  final _MealGroup group;
  final String timeZone;
  final VoidCallback onAdd;
  final ValueChanged<LoggedFood>? onEditEntry;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final mealName = mealLabels[group.meal] ?? group.meal.name;
    final timeLabel = localTimeInZone(group.firstLoggedAt, timeZone);
    final kcalLabel = formatInt(group.totalKcal);

    return Column(
      key: Key('meal-block-${group.meal.name}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              timeLabel,
              style: TextStyle(color: t.textMuted, fontSize: 13, fontWeight: FontWeight.w500),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                mealName,
                style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              kcalLabel,
              style: TextStyle(
                color: t.text,
                fontFamily: mono ? t.numberFont : null,
                fontSize: mono ? 16 : 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            Semantics(
              button: true,
              label: '$mealName öğününe ekle',
              excludeSemantics: true,
              child: IconButton(
                key: Key('meal-add-${group.meal.name}'),
                onPressed: onAdd,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: EdgeInsets.zero,
                icon: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    border: Border.all(color: t.border),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.add, size: 16, color: t.textMuted),
                ),
              ),
            ),
          ],
        ),
        // Öğünün makroları, sade: "P 62 · K 0 · Y 7 g".
        Builder(
          builder: (context) {
            double sum(double Function(LoggedFood) f) =>
                group.entries.fold(0.0, (a, e) => a + f(e));
            final p = formatInt(sum((e) => e.protein));
            final c = formatInt(sum((e) => e.carb));
            final f = formatInt(sum((e) => e.fat));
            return Semantics(
              label: '$mealName: protein $p, karbonhidrat $c, yağ $f gram',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 2),
                // Harfler üstteki makro sütunlarının renginde: hangisinin hangisi olduğu
                // yeni başlayan için de hemen anlaşılsın.
                child: Text.rich(
                  key: Key('meal-macros-${group.meal.name}'),
                  TextSpan(
                    style: TextStyle(color: t.textMuted, fontSize: 12, letterSpacing: 0.3),
                    children: [
                      TextSpan(
                        text: 'P ',
                        style: TextStyle(color: t.macroProtein, fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: '$p · '),
                      TextSpan(
                        text: 'K ',
                        style: TextStyle(color: t.macroCarb, fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: '$c · '),
                      TextSpan(
                        text: 'Y ',
                        style: TextStyle(color: t.macroFat, fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: '$f g'),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        for (final entry in group.entries)
          _EntryRow(entry: entry, onTap: () => onEditEntry?.call(entry)),
      ],
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.onTap});
  final LoggedFood entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final amountText = formatEntryAmount(entry);
    final label = '${entry.name} $amountText';
    return Semantics(
      button: true,
      label: '$label, ${formatInt(entry.kcal)} kilokalori. Düzenle',
      excludeSemantics: true,
      child: InkWell(
        key: Key('food-entry-${entry.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.border.withValues(alpha: 0.5))),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(label, style: TextStyle(color: t.textMuted, fontSize: 13)),
              ),
              const SizedBox(width: 8),
              Text(
                formatInt(entry.kcal),
                style: TextStyle(color: t.textMuted, fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddNextMealButton extends StatelessWidget {
  const _AddNextMealButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return OutlinedButton(
      key: const Key('add-next-meal'),
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: t.textMuted,
        side: BorderSide(color: t.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.radius * 0.65)),
      ),
      child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
    );
  }
}
