import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../domain/dates.dart';
import '../../domain/food.dart';
import '../../domain/format.dart';
import '../../domain/greeting.dart';
import '../../domain/nutrition.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';

/// Dilime dokununca öğün bloğunda tek seferlik parlama süresi.
const Duration _flashDuration = Duration(milliseconds: 600);
const double _minSliceHeight = 14.0;
const double _sliceGap = 2.0;
const double _columnWidth = 48.0;

class _MealGroup {
  const _MealGroup({
    required this.meal,
    required this.firstLoggedAt,
    required this.totalKcal,
    required this.entries,
  });

  final Meal meal;
  final DateTime? firstLoggedAt;
  final double totalKcal;
  final List<LoggedFood> entries;
}

typedef _FlowSlice = ({double top, double height});

/// Sütundaki dört öğün diliminin dikey yerleşimi (boş öğün en az 14 px).
List<_FlowSlice> _computeFlowSlices({
  required List<double> mealKcals,
  required double height,
  required int? target,
  required double consumedKcal,
}) {
  final count = mealKcals.length;
  if (count == 0 || height <= 0) return const [];
  final gapTotal = (count - 1) * _sliceGap;
  final usableH = math.max(count * _minSliceHeight, height - gapTotal);
  final validTarget = target != null && target > 0 ? target : null;
  final hasTarget = validTarget != null;
  final referenceTotal = hasTarget
      ? math.max(validTarget.toDouble(), consumedKcal)
      : (consumedKcal > 0 ? consumedKcal : 1.0);

  final emptyCount = mealKcals.where((k) => k <= 0).length;
  final poolForFilled = math.max(0.0, usableH - emptyCount * _minSliceHeight);
  final filledTotalRatio = consumedKcal <= 0
      ? 0.0
      : (hasTarget ? (consumedKcal / referenceTotal).clamp(0.0, 1.0) : 1.0);
  final targetFilledTotal = poolForFilled * filledTotalRatio;

  final heights = List<double>.filled(count, _minSliceHeight);
  if (consumedKcal > 0 && targetFilledTotal > 0) {
    // Önce orantılı yükseklikler; en az _minSliceHeight kuralı toplamı aşarsa büyüklerden kısılır.
    var clampedMinSum = 0.0;
    var flexibleSum = 0.0;
    final raw = List<double>.filled(count, 0);
    for (var i = 0; i < count; i++) {
      final k = mealKcals[i];
      if (k <= 0) continue;
      raw[i] = targetFilledTotal * (k / consumedKcal);
      if (raw[i] <= _minSliceHeight) {
        heights[i] = _minSliceHeight;
        clampedMinSum += _minSliceHeight;
      } else {
        flexibleSum += raw[i];
      }
    }
    final remainingBudget = math.max(0.0, targetFilledTotal - clampedMinSum);
    final scale = flexibleSum > 0 ? math.min(1.0, remainingBudget / flexibleSum) : 1.0;
    for (var i = 0; i < count; i++) {
      if (mealKcals[i] > 0 && raw[i] > _minSliceHeight) {
        heights[i] = math.max(_minSliceHeight, raw[i] * scale);
      }
    }
  }

  final out = <_FlowSlice>[];
  var y = 0.0;
  for (var i = 0; i < count; i++) {
    out.add((top: y, height: heights[i]));
    y += heights[i] + _sliceGap;
  }
  return out;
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

/// Günlük öğün akışı: solda dört öğün dilimli dikey sütun (grafik), sağda sabit sırayla
/// dört öğün bloğu (kahvaltı, öğle, akşam, atıştırmalık) ve kalemler.
class MealFlow extends StatefulWidget {
  const MealFlow({
    super.key,
    required this.foods,
    required this.target,
    required this.consumedKcal,
    required this.minutesOfDay,
    required this.timeZone,
    this.isToday = true,
    this.onAddMeal,
    this.onEditEntry,
    this.onDeleteEntry,
  });

  final List<LoggedFood> foods;
  final int? target;
  final double consumedKcal;
  final int minutesOfDay;
  final String timeZone;
  final bool isToday;
  final ValueChanged<Meal>? onAddMeal;
  final ValueChanged<LoggedFood>? onEditEntry;
  final ValueChanged<LoggedFood>? onDeleteEntry;

  @override
  State<MealFlow> createState() => _MealFlowState();
}

class _MealFlowState extends State<MealFlow> with SingleTickerProviderStateMixin {
  final Map<Meal, GlobalKey> _blockKeys = {for (final m in Meal.values) m: GlobalKey()};
  final Set<String> _dismissedIds = {};
  late final AnimationController _flashController = AnimationController(
    vsync: this,
    duration: _flashDuration,
  );
  Meal? _flashingMeal;

  @override
  void initState() {
    super.initState();
    _flashController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _flashingMeal = null);
      }
    });
  }

  @override
  void didUpdateWidget(MealFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dismissedIds.isNotEmpty) {
      final currentIds = {for (final f in widget.foods) f.id};
      _dismissedIds.removeWhere((id) => !currentIds.contains(id));
    }
  }

  @override
  void dispose() {
    _flashController.dispose();
    super.dispose();
  }

  void _focusMeal(Meal meal) {
    _scrollToMeal(meal);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) return;
    setState(() => _flashingMeal = meal);
    _flashController.forward(from: 0);
  }

  void _handleDeleteEntry(LoggedFood entry) {
    setState(() => _dismissedIds.add(entry.id));
    widget.onDeleteEntry?.call(entry);
  }

  void _scrollToMeal(Meal meal) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _blockKeys[meal]?.currentContext;
      if (ctx == null || Scrollable.maybeOf(ctx) == null) return;
      final reduceMotion = MediaQuery.maybeDisableAnimationsOf(ctx) ?? false;
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: 0.15,
        ),
      );
    });
  }

  List<_MealGroup> _buildGroups() {
    final byMeal = <Meal, List<LoggedFood>>{};
    for (final f in widget.foods) {
      if (_dismissedIds.contains(f.id)) continue;
      (byMeal[f.meal] ??= []).add(f);
    }
    return [
      for (final meal in Meal.values)
        if (byMeal[meal] case final entries? when entries.isNotEmpty)
          () {
            final sorted = [...entries]..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
            return _MealGroup(
              meal: meal,
              firstLoggedAt: sorted.first.loggedAt,
              totalKcal: sorted.fold<double>(0, (s, x) => s + x.kcal),
              entries: sorted,
            );
          }()
        else
          _MealGroup(meal: meal, firstLoggedAt: null, totalKcal: 0, entries: const []),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final groups = _buildGroups();
    final validTarget = widget.target != null && widget.target! > 0 ? widget.target! : null;
    final currentMeal = widget.isToday ? suggestedMealFor(widget.minutesOfDay) : null;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 160),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _FlowColumn(
              groups: groups,
              target: validTarget,
              consumedKcal: widget.consumedKcal,
              currentMeal: currentMeal,
              onFocusMeal: _focusMeal,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < groups.length; i++) ...[
                    _MealBlock(
                      key: _blockKeys[groups[i].meal],
                      group: groups[i],
                      timeZone: widget.timeZone,
                      isCurrent: currentMeal == groups[i].meal,
                      flash: _flashingMeal == groups[i].meal ? _flashController : null,
                      onAdd: () => widget.onAddMeal?.call(groups[i].meal),
                      onEditEntry: widget.onEditEntry,
                      onDeleteEntry: widget.onDeleteEntry != null ? _handleDeleteEntry : null,
                    ),
                    if (i < groups.length - 1) const SizedBox(height: 10),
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
  const _FlowColumn({
    required this.groups,
    required this.target,
    required this.consumedKcal,
    required this.currentMeal,
    required this.onFocusMeal,
  });

  final List<_MealGroup> groups;
  final int? target;
  final double consumedKcal;
  final Meal? currentMeal;
  final ValueChanged<Meal> onFocusMeal;

  String _semanticsLabel() {
    final parts = <String>[];
    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      final rawName = mealLabels[g.meal] ?? g.meal.name;
      final name = i == 0
          ? rawName
          : rawName.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();
      final value = g.totalKcal > 0 ? formatInt(g.totalKcal) : 'boş';
      parts.add('$name $value');
    }
    final base = '${parts.join(', ')} kilokalori.';
    if (target != null && target! > 0) {
      return '$base Hedef ${formatInt(target!)}.';
    }
    return base;
  }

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
        // Öğün dilimleri vurgu renginin tonları: makro renkleri (mavi = protein…) burada
        // kullanılmaz, karışmasın.
        : [
            t.accent,
            Color.lerp(t.accent, t.text, 0.35)!,
            Color.lerp(t.accent, t.background, 0.35)!,
            Color.lerp(t.accent, t.text, 0.6)!,
          ];

    final mealKcals = [for (final g in groups) g.totalKcal > 0 ? g.totalKcal : 0.0];
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduceMotion ? Duration.zero : const Duration(milliseconds: 300);

    return Semantics(
      // Ayrı düğüm: yoksa yanındaki öğün etiketleriyle tek etikette birleşir.
      container: true,
      label: _semanticsLabel(),
      image: true,
      excludeSemantics: true,
      child: SizedBox(
        width: _columnWidth,
        child: Stack(
          fit: StackFit.expand,
          children: [
            TweenAnimationBuilder<double>(
              key: const Key('meal-flow-column'),
              tween: Tween<double>(begin: 0, end: 1),
              duration: duration,
              curve: Curves.easeOutCubic,
              builder: (context, progress, _) => CustomPaint(
                painter: _FlowColumnPainter(
                  mealKcals: mealKcals,
                  consumedKcal: consumedKcal,
                  target: target,
                  progress: progress,
                  currentMeal: currentMeal,
                  trackColor: t.surfaceMuted,
                  emptySliceColor: t.textMuted.withValues(alpha: 0.28),
                  accentColor: t.accent,
                  dangerColor: t.danger,
                  targetTickColor: t.accent,
                  sliceColors: palette,
                ),
              ),
            ),
            _SliceHitBox(
              mealKcals: mealKcals,
              target: target,
              consumedKcal: consumedKcal,
              children: [
                for (final g in groups)
                  GestureDetector(
                    key: Key('meal-slice-${g.meal.name}'),
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: () => onFocusMeal(g.meal),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SliceHitBox extends MultiChildRenderObjectWidget {
  const _SliceHitBox({
    required this.mealKcals,
    required this.target,
    required this.consumedKcal,
    required super.children,
  });

  final List<double> mealKcals;
  final int? target;
  final double consumedKcal;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliceHitBox(mealKcals: mealKcals, target: target, consumedKcal: consumedKcal);

  @override
  void updateRenderObject(BuildContext context, _RenderSliceHitBox renderObject) {
    renderObject.update(mealKcals: mealKcals, target: target, consumedKcal: consumedKcal);
  }
}

class _SliceParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderSliceHitBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SliceParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SliceParentData> {
  _RenderSliceHitBox({
    required List<double> mealKcals,
    required int? target,
    required double consumedKcal,
  }) : _mealKcals = mealKcals, // ignore: prefer_initializing_formals
       _target = target, // ignore: prefer_initializing_formals
       _consumedKcal = consumedKcal; // ignore: prefer_initializing_formals

  List<double> _mealKcals;
  int? _target;
  double _consumedKcal;

  void update({
    required List<double> mealKcals,
    required int? target,
    required double consumedKcal,
  }) {
    var same =
        _target == target && _consumedKcal == consumedKcal && _mealKcals.length == mealKcals.length;
    if (same) {
      for (var i = 0; i < mealKcals.length; i++) {
        if (_mealKcals[i] != mealKcals[i]) {
          same = false;
          break;
        }
      }
    }
    if (same) return;
    _mealKcals = mealKcals;
    _target = target;
    _consumedKcal = consumedKcal;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SliceParentData) {
      child.parentData = _SliceParentData();
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) => _columnWidth;

  @override
  double computeMaxIntrinsicWidth(double height) => _columnWidth;

  @override
  double computeMinIntrinsicHeight(double width) => 0.0;

  @override
  double computeMaxIntrinsicHeight(double width) => 0.0;

  @override
  void performLayout() {
    size = constraints.biggest;
    final slices = _computeFlowSlices(
      mealKcals: _mealKcals,
      height: size.height,
      target: _target,
      consumedKcal: _consumedKcal,
    );
    var child = firstChild;
    var i = 0;
    while (child != null && i < slices.length) {
      final s = slices[i];
      child.layout(
        BoxConstraints.tightFor(width: size.width, height: s.height),
        parentUsesSize: false,
      );
      (child.parentData! as _SliceParentData).offset = Offset(0, s.top);
      child = childAfter(child);
      i++;
    }
    while (child != null) {
      child.layout(BoxConstraints.tight(Size.zero));
      child = childAfter(child);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

class _FlowColumnPainter extends CustomPainter {
  const _FlowColumnPainter({
    required this.mealKcals,
    required this.consumedKcal,
    required this.target,
    required this.progress,
    required this.currentMeal,
    required this.trackColor,
    required this.emptySliceColor,
    required this.accentColor,
    required this.dangerColor,
    required this.targetTickColor,
    required this.sliceColors,
  });

  final List<double> mealKcals;
  final double consumedKcal;
  final int? target;
  final double progress;
  final Meal? currentMeal;
  final Color trackColor;
  final Color emptySliceColor;
  final Color accentColor;
  final Color dangerColor;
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
    final slices = _computeFlowSlices(
      mealKcals: mealKcals,
      height: size.height,
      target: target,
      consumedKcal: consumedKcal,
    );

    // Hedef çizgisi konumu (aşımda hedefi aşan dilimin içindeki noktayı gösterir).
    double? targetY;
    if (hasTarget) {
      if (isOver) {
        var cum = 0.0;
        double? overY;
        for (var i = 0; i < slices.length; i++) {
          final k = mealKcals[i];
          if (k <= 0) continue;
          if (cum + k >= validTarget) {
            final frac = ((validTarget - cum) / k).clamp(0.0, 1.0);
            overY = slices[i].top + slices[i].height * frac;
            break;
          }
          cum += k;
        }
        targetY = math.min(overY ?? (size.height - 6), size.height - 6);
      } else {
        targetY = size.height - 1;
      }
    }

    canvas.save();
    canvas.clipRRect(barRect);

    var totalFilledH = 0.0;
    for (var i = 0; i < slices.length; i++) {
      if (mealKcals[i] > 0) totalFilledH += slices[i].height;
    }
    var filledBudget = totalFilledH * progress;

    for (var i = 0; i < slices.length; i++) {
      final meal = Meal.values[i];
      final slice = slices[i];
      final kcal = mealKcals[i];
      final isCurrent = currentMeal == meal;
      final hasCurrent = currentMeal != null;
      final baseColor = sliceColors[i % sliceColors.length];

      final Color sliceColor;
      if (kcal <= 0) {
        sliceColor = isCurrent
            ? baseColor
            : emptySliceColor.withValues(alpha: hasCurrent ? 0.55 : 1.0);
      } else {
        sliceColor = hasCurrent && !isCurrent ? baseColor.withValues(alpha: 0.45) : baseColor;
      }

      if (kcal <= 0) {
        canvas.drawRect(
          Rect.fromLTWH(barLeft, slice.top, barWidth, slice.height),
          Paint()..color = sliceColor,
        );
        continue;
      }

      final drawH = math.min(slice.height, filledBudget);
      filledBudget = math.max(0.0, filledBudget - drawH);

      if (drawH > 0) {
        final drawEnd = slice.top + drawH;
        if (isOver && targetY != null && drawEnd > targetY) {
          if (slice.top < targetY) {
            canvas.drawRect(
              Rect.fromLTRB(barLeft, slice.top, barLeft + barWidth, targetY),
              Paint()..color = sliceColor,
            );
          }
          final overStart = math.max(slice.top, targetY);
          canvas.drawRect(
            Rect.fromLTRB(barLeft, overStart, barLeft + barWidth, drawEnd),
            Paint()..color = dangerColor,
          );
        } else {
          canvas.drawRect(
            Rect.fromLTRB(barLeft, slice.top, barLeft + barWidth, drawEnd),
            Paint()..color = sliceColor,
          );
        }
      }
    }
    canvas.restore();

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
        old.currentMeal != currentMeal ||
        old.trackColor != trackColor ||
        old.emptySliceColor != emptySliceColor ||
        old.accentColor != accentColor ||
        old.dangerColor != dangerColor ||
        old.targetTickColor != targetTickColor ||
        old.mealKcals.length != mealKcals.length ||
        old.sliceColors.length != sliceColors.length) {
      return true;
    }
    for (var i = 0; i < mealKcals.length; i++) {
      if (old.mealKcals[i] != mealKcals[i]) return true;
    }
    for (var i = 0; i < sliceColors.length; i++) {
      if (old.sliceColors[i] != sliceColors[i]) return true;
    }
    return false;
  }
}

class _MealBlock extends StatelessWidget {
  const _MealBlock({
    super.key,
    required this.group,
    required this.timeZone,
    required this.isCurrent,
    required this.flash,
    required this.onAdd,
    required this.onEditEntry,
    required this.onDeleteEntry,
  });

  final _MealGroup group;
  final String timeZone;
  final bool isCurrent;
  final Animation<double>? flash;
  final VoidCallback onAdd;
  final ValueChanged<LoggedFood>? onEditEntry;
  final ValueChanged<LoggedFood>? onDeleteEntry;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final meal = group.meal;
    final mealName = mealLabels[meal] ?? meal.name;
    final isEmpty = group.entries.isEmpty;

    Widget content = isEmpty
        ? _EmptyMealRow(meal: meal, mealName: mealName, isCurrent: isCurrent, onAdd: onAdd)
        : _FilledMealContent(
            group: group,
            mealName: mealName,
            timeZone: timeZone,
            isCurrent: isCurrent,
            onAdd: onAdd,
            onEditEntry: onEditEntry,
            onDeleteEntry: onDeleteEntry,
          );

    if (isCurrent) {
      content = Container(
        key: Key('meal-current-${meal.name}'),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: t.accent, width: 3)),
        ),
        padding: const EdgeInsets.only(left: 8),
        child: content,
      );
    }

    if (flash != null) {
      content = AnimatedBuilder(
        animation: flash!,
        builder: (context, child) => DecoratedBox(
          decoration: BoxDecoration(
            color: t.accent.withValues(alpha: 0.12 * (1.0 - flash!.value)),
            borderRadius: BorderRadius.circular(t.radius * 0.65),
          ),
          child: child,
        ),
        child: content,
      );
    }

    return KeyedSubtree(key: Key('meal-block-${meal.name}'), child: content);
  }
}

/// Boş ve dolu öğün başlıklarında kullanılan ortak "+ ekle" düğmesi.
class _MealAddButton extends StatelessWidget {
  const _MealAddButton({
    required this.meal,
    required this.mealName,
    required this.isCurrent,
    required this.onAdd,
  });

  final Meal meal;
  final String mealName;
  final bool isCurrent;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Semantics(
      button: true,
      label: '$mealName öğününe ekle',
      excludeSemantics: true,
      child: TextButton(
        key: Key('meal-add-${meal.name}'),
        onPressed: onAdd,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          backgroundColor: isCurrent ? t.accent : Colors.transparent,
          foregroundColor: isCurrent ? t.onAccent : t.text,
          side: isCurrent ? null : BorderSide(color: t.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.radius * 0.5)),
        ),
        // Çok büyük yazıda düğme öğün başlığını sıkıştırmasın diye ölçek 1,3 ile sınırlı.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: const Text('+ ekle', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }
}

class _EmptyMealRow extends StatelessWidget {
  const _EmptyMealRow({
    required this.meal,
    required this.mealName,
    required this.isCurrent,
    required this.onAdd,
  });

  final Meal meal;
  final String mealName;
  final bool isCurrent;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            label: '$mealName, boş',
            excludeSemantics: true,
            child: ConstrainedBox(
              key: Key('meal-header-${meal.name}'),
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      mealName,
                      style: TextStyle(
                        // Boş öğün soluk ama okunur: ad belirgin, "boş" ikincil.
                        color: isCurrent ? t.accent : t.text.withValues(alpha: 0.6),
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'boş',
                      style: TextStyle(
                        color: t.textMuted.withValues(alpha: isCurrent ? 0.85 : 0.7),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _MealAddButton(meal: meal, mealName: mealName, isCurrent: isCurrent, onAdd: onAdd),
      ],
    );
  }
}

class _FilledMealContent extends StatelessWidget {
  const _FilledMealContent({
    required this.group,
    required this.mealName,
    required this.timeZone,
    required this.isCurrent,
    required this.onAdd,
    required this.onEditEntry,
    required this.onDeleteEntry,
  });

  final _MealGroup group;
  final String mealName;
  final String timeZone;
  final bool isCurrent;
  final VoidCallback onAdd;
  final ValueChanged<LoggedFood>? onEditEntry;
  final ValueChanged<LoggedFood>? onDeleteEntry;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final meal = group.meal;
    final timeLabel = localTimeInZone(group.firstLoggedAt!, timeZone);
    final kcalLabel = formatInt(group.totalKcal);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                label: '$mealName, $kcalLabel kilokalori',
                excludeSemantics: true,
                child: ConstrainedBox(
                  key: Key('meal-header-${meal.name}'),
                  constraints: const BoxConstraints(minHeight: 48),
                  // Büyük yazıda ad üstte, saat ve kcal altta (IntrinsicHeight içinde
                  // LayoutBuilder kullanılamadığı için genişlik yerine yazı ölçeğine bakılır).
                  child: Builder(
                    builder: (context) {
                      final time = MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.5,
                        child: Text(
                          timeLabel,
                          style: TextStyle(
                            color: t.textMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      );
                      final name = Text(
                        mealName,
                        style: TextStyle(
                          color: isCurrent ? t.accent : t.text,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      );
                      final kcal = MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.5,
                        child: Text(
                          kcalLabel,
                          style: TextStyle(
                            color: t.text,
                            fontFamily: mono ? t.numberFont : null,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      );
                      if (MediaQuery.textScalerOf(context).scale(17) / 17 > 1.3) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            name,
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 8,
                              children: [time, kcal],
                            ),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          time,
                          const SizedBox(width: 8),
                          Expanded(child: name),
                          const SizedBox(width: 8),
                          kcal,
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _MealAddButton(meal: meal, mealName: mealName, isCurrent: isCurrent, onAdd: onAdd),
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
                  key: Key('meal-macros-${meal.name}'),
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
          _EntryRow(
            entry: entry,
            onTap: () => onEditEntry?.call(entry),
            onDelete: onDeleteEntry != null ? () => onDeleteEntry!(entry) : null,
          ),
      ],
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.onTap, this.onDelete});
  final LoggedFood entry;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final amountText = formatEntryAmount(entry);
    final label = '${entry.name} $amountText';
    return Dismissible(
      key: ValueKey(entry.id),
      direction: onDelete != null ? DismissDirection.endToStart : DismissDirection.none,
      onDismissed: (_) => onDelete?.call(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        color: t.danger,
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      child: Semantics(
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
                  child: Text.rich(
                    TextSpan(
                      text: entry.name,
                      children: [
                        TextSpan(
                          text: ' $amountText',
                          style: TextStyle(color: t.textMuted, fontSize: 13),
                        ),
                      ],
                    ),
                    style: TextStyle(color: t.text, fontSize: 15),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatInt(entry.kcal),
                  style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
