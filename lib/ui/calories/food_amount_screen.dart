import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../domain/dates.dart';
import '../../domain/food.dart';
import '../../domain/format.dart';
import '../../domain/js_math.dart';
import '../../domain/nutrition.dart';
import '../../domain/onboarding_rules.dart';
import '../../domain/value_input.dart';
import '../components/dot_grid.dart';
import '../components/mf_button.dart';
import '../theme/mf_theme.dart';
import '../training/focus_steppers.dart' show ValueStepper;
import '../training/value_entry_sheet.dart';

double _round1(double v) => jsRound(v * 10) / 10;

typedef _AmountPreset = ({double value, String label});

const _servingPresets = <_AmountPreset>[
  (value: 0.5, label: '½'),
  (value: 1, label: '1'),
  (value: 1.5, label: '1½'),
  (value: 2, label: '2'),
];

const _gramPresets = <_AmountPreset>[
  (value: 50, label: '50'),
  (value: 100, label: '100'),
  (value: 150, label: '150'),
  (value: 200, label: '200'),
];

String _presetKeyValue(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

String? _favoriteKey(FoodItem? item) {
  if (item == null) return null;
  if (item.foodId != null) return item.foodId;
  if (item.customFoodId != null) return 'c:${item.customFoodId}';
  return null;
}

/// Miktar ekranı parametreleri: yeni ekleme ([FoodAmountArgs.add]) veya düzenleme
/// ([FoodAmountArgs.edit]).
class FoodAmountArgs {
  const FoodAmountArgs.add({
    required FoodItem this.item,
    required this.meal,
    required this.date,
    required this.loggedAt,
    this.initialAmount = 100,
    this.initialUnit = AmountUnit.g,
  }) : entry = null;

  FoodAmountArgs.edit({required LoggedFood this.entry, this.item})
    : meal = entry.meal,
      date = entry.date,
      loggedAt = entry.loggedAt,
      initialAmount = entry.amount,
      initialUnit = entry.unit;

  final FoodItem? item;
  final LoggedFood? entry;
  final Meal meal;
  final LocalDate date;
  final DateTime loggedAt;
  final double initialAmount;
  final AmountUnit initialUnit;
}

/// Miktar ekranı dönüş sonucu.
sealed class FoodAmountResult {
  const FoodAmountResult();
}

final class FoodAmountSaved extends FoodAmountResult {
  const FoodAmountSaved([this.entry]);

  final LoggedFood? entry;
}

final class FoodAmountDeleted extends FoodAmountResult {
  const FoodAmountDeleted(this.entry);
  final LoggedFood entry;
}

/// `<Öğün>'e ekle · <kcal> kcal` (ör. "Öğleye ekle · 330 kcal").
/// kullanılır.
String addToMealButtonLabel(Meal meal, double kcal) =>
    '${mealDative[meal]} ekle · ${formatInt(kcal)} kcal';

Parsed<double> _parsePositiveDecimal(
  String text, {
  required double min,
  required double max,
  required String example,
  bool allowZero = false,
}) {
  final raw = text.trim();
  if (RegExp(r'^\d+[.,]\d{3}$').hasMatch(raw)) {
    return (value: null, error: 'Ondalık için virgül kullan, ör. 102,5');
  }
  final v = parseDecimal(raw);
  if (v == null) return (value: null, error: 'Bir sayı gir (ör. $example).');
  final r = _round1(v);
  if ((!allowZero && r <= 0) || r < min) {
    return (value: null, error: allowZero ? 'Negatif olamaz.' : '0\'dan büyük olmalı.');
  }
  if (r > max) return (value: null, error: 'En fazla ${formatAmount(max)}.');
  return (value: r, error: null);
}

/// Yemek miktarı, birimi, öğün, saat ve isteğe bağlı elle kcal düzenleme ekranı.
/// Hem yeni ekleme hem de mevcut kaydı düzenleme/silme için kullanılır.
class FoodAmountScreen extends ConsumerStatefulWidget {
  const FoodAmountScreen({super.key, required this.args});

  final FoodAmountArgs args;

  @override
  ConsumerState<FoodAmountScreen> createState() => _FoodAmountScreenState();
}

class _FoodAmountScreenState extends ConsumerState<FoodAmountScreen> {
  late FoodItem? _item = widget.args.item;
  late Meal _meal = widget.args.meal;
  late double _amount = widget.args.initialAmount > 0 ? widget.args.initialAmount : 100;
  late AmountUnit _unit = widget.args.initialUnit == AmountUnit.piece
      ? AmountUnit.serving
      : widget.args.initialUnit;
  late double? _manualKcal = widget.args.entry?.manualKcal == true ? widget.args.entry!.kcal : null;
  late final String _timeZone = ref.read(profileProvider).value?.timezone ?? defaultTimeZone;
  late int _minutes = parseLocalTime(localTimeInZone(widget.args.loggedAt, _timeZone)) ?? 12 * 60;
  bool _busy = false;
  bool _togglingFavorite = false;

  bool get _isEdit => widget.args.entry != null;

  @override
  void initState() {
    super.initState();
    final entry = widget.args.entry;
    if (entry != null && _item == null && (entry.foodId != null || entry.customFoodId != null)) {
      unawaited(_loadFoodItem(entry));
    }
  }

  Future<void> _loadFoodItem(LoggedFood entry) async {
    final userId = ref.read(signedInUserIdProvider);
    if (userId == null) return;
    try {
      final results = await ref.read(foodQueriesProvider).search(userId, entry.name);
      if (!mounted) return;
      for (final f in results) {
        final matchFood = entry.foodId != null && f.foodId == entry.foodId;
        final matchCustom = entry.customFoodId != null && f.customFoodId == entry.customFoodId;
        if (matchFood || matchCustom) {
          setState(() => _item = f);
          return;
        }
      }
    } catch (_) {
      // Katalog kaydı bulunamazsa mevcut kaydın 100 g oranından hesaplama sürer.
    }
  }

  double get _servingGrams {
    final item = _item;
    if (item != null) {
      return item.servingGrams > 0 ? item.servingGrams : item.per100.defaultServingGrams;
    }
    final entry = widget.args.entry;
    if (entry != null && entry.unit != AmountUnit.g && entry.amount > 0) {
      return entry.grams / entry.amount;
    }
    return 0;
  }

  String get _servingLabel {
    final item = _item;
    if (item != null && item.servingLabel.isNotEmpty) return item.servingLabel;
    final sg = _servingGrams;
    if (sg > 0) return '1 porsiyon (${formatAmount(sg)} g)';
    return '';
  }

  FoodNutrients? get _nutrients {
    final item = _item;
    if (item != null) return item.per100;
    final entry = widget.args.entry;
    if (entry != null && (entry.foodId != null || entry.customFoodId != null) && entry.grams > 0) {
      final factor = 100 / entry.grams;
      return FoodNutrients(
        kcalPer100g: entry.kcal * factor,
        proteinPer100g: entry.protein * factor,
        carbPer100g: entry.carb * factor,
        fatPer100g: entry.fat * factor,
        defaultServingGrams: _servingGrams > 0 ? _servingGrams : 100,
      );
    }
    return null;
  }

  FoodEntryValues _computeValues() {
    final nutrients = _nutrients;
    if (nutrients != null) {
      final res = foodEntryCalc(nutrients, _amount, _unit, manualKcal: _manualKcal);
      if (res is FoodCalcOk) return res.values;
    }
    final entry = widget.args.entry;
    final sg = _servingGrams > 0 ? _servingGrams : 100.0;
    final rawGrams = _unit == AmountUnit.g ? _amount : _amount * sg;
    final grams = _round1(rawGrams).clamp(0.1, maxEntryGrams.toDouble());
    if (entry != null && entry.grams > 0) {
      final ratio = grams / entry.grams;
      final computedKcal = _round1(entry.kcal * ratio);
      final kcal = _manualKcal == null ? computedKcal : _round1(_manualKcal!);
      return (
        grams: grams,
        kcal: kcal,
        protein: _round1(entry.protein * ratio),
        carb: _round1(entry.carb * ratio),
        fat: _round1(entry.fat * ratio),
        isManualOverride: _manualKcal != null && kcal != computedKcal,
      );
    }
    return (
      grams: grams,
      kcal: _manualKcal ?? 0,
      protein: 0,
      carb: 0,
      fat: 0,
      isManualOverride: _manualKcal != null,
    );
  }

  void _step(int direction) {
    if (_unit == AmountUnit.g) {
      final next = (_amount + direction * 10).clamp(1.0, maxEntryGrams.toDouble());
      setState(() {
        _amount = _round1(next);
        _manualKcal = null;
      });
      return;
    }
    final sg = _servingGrams > 0 ? _servingGrams : 100.0;
    final maxServings = maxEntryGrams / sg;
    final upper = maxServings < 0.5 ? 0.5 : maxServings;
    final next = _round1(_amount + direction * 0.5).clamp(0.5, upper);
    setState(() {
      _amount = next;
      _manualKcal = null;
    });
  }

  void _selectPreset(double value) {
    setState(() {
      _amount = value;
      // Hazır miktar seçilince elle girilmiş kcal geçersiz kalır.
      _manualKcal = null;
    });
  }

  void _switchUnit(AmountUnit target) {
    if (target == _unit) return;
    final sg = _servingGrams;
    if (target == AmountUnit.serving && sg <= 0) return;
    final currentGrams = _unit == AmountUnit.g ? _amount : _amount * sg;
    final double nextAmount;
    if (target == AmountUnit.serving) {
      final maxServings = maxEntryGrams / sg;
      final upper = maxServings < 0.5 ? 0.5 : maxServings;
      nextAmount = _round1(currentGrams / sg).clamp(0.5, upper);
    } else {
      nextAmount = currentGrams.roundToDouble().clamp(1.0, maxEntryGrams.toDouble());
    }
    setState(() {
      _unit = target;
      _amount = nextAmount;
      _manualKcal = null;
    });
  }

  Future<void> _typeAmount() async {
    final sg = _servingGrams > 0 ? _servingGrams : 100.0;
    final maxForUnit = _unit == AmountUnit.g
        ? maxEntryGrams.toDouble()
        : _round1(maxEntryGrams / sg);
    final v = await showValueEntry<double>(
      context,
      title: 'Miktar',
      label: _unit == AmountUnit.g ? 'Miktar (g)' : 'Miktar (porsiyon)',
      initial: formatAmount(_amount),
      decimal: true,
      parse: (s) => _parsePositiveDecimal(
        s,
        min: _unit == AmountUnit.g ? 1 : 0.1,
        max: maxForUnit < 0.1 ? 0.1 : maxForUnit,
        example: _unit == AmountUnit.g ? '150' : '1,5',
      ),
    );
    if (v == null || !mounted) return;
    setState(() {
      _amount = v;
      _manualKcal = null;
    });
  }

  Future<void> _typeManualKcal(double currentKcal) async {
    final v = await showValueEntry<double>(
      context,
      title: 'Kalori',
      label: 'Kalori (kcal)',
      initial: formatAmount(currentKcal),
      decimal: true,
      parse: (s) => _parsePositiveDecimal(
        s,
        min: 0,
        max: maxManualKcal.toDouble(),
        example: '330',
        allowZero: true,
      ),
    );
    if (v == null || !mounted) return;
    setState(() => _manualKcal = v);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _minutes ~/ 60, minute: _minutes % 60),
      builder: (ctx, child) =>
          MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (picked == null || !mounted) return;
    // Saat düzenlemesi yalnızca aynı takvim günü içinde 00:00–23:59 arasında kalır.
    setState(() => _minutes = picked.hour * 60 + picked.minute);
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final values = _computeValues();
    final loggedAt = zonedTimeToUtc(widget.args.date, _minutes, _timeZone);
    final repo = ref.read(foodRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final entry = widget.args.entry;
      final LoggedFood? savedEntry;
      if (entry == null) {
        final item = _item!;
        savedEntry = await repo.add(
          date: widget.args.date,
          meal: _meal,
          loggedAt: loggedAt,
          item: item,
          name: item.name,
          amount: _amount,
          unit: _unit,
          grams: values.grams,
          kcal: values.kcal,
          protein: values.protein,
          carb: values.carb,
          fat: values.fat,
          manualKcal: values.isManualOverride,
        );
      } else {
        await repo.update(
          entry.copyWith(
            meal: _meal,
            amount: _amount,
            unit: _unit,
            grams: values.grams,
            kcal: values.kcal,
            protein: values.protein,
            carb: values.carb,
            fat: values.fat,
            manualKcal: values.isManualOverride,
            loggedAt: loggedAt,
          ),
        );
        savedEntry = null;
      }
      ref.invalidate(recentFoodsProvider);
      if (mounted) Navigator.of(context).pop(FoodAmountSaved(savedEntry));
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(content: Text('Yemek kaydedilemedi. Tekrar dene.')));
      }
    }
  }

  Future<void> _delete() async {
    final entry = widget.args.entry;
    if (entry == null || _busy) return;
    setState(() => _busy = true);
    final repo = ref.read(foodRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.delete(entry.id);
      ref.invalidate(recentFoodsProvider);
      if (mounted) Navigator.of(context).pop(FoodAmountDeleted(entry));
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(content: Text('Kayıt silinemedi. Tekrar dene.')));
      }
    }
  }

  Future<void> _toggleFavorite() async {
    final item = _item;
    final favKey = _favoriteKey(item);
    if (item == null || favKey == null || _togglingFavorite) return;
    final current =
        ref.read(isFavoriteProvider(favKey)).value ??
        (ref.read(favoriteFoodsProvider).value?.any((r) => _favoriteKey(r.item) == favKey) ??
            false);
    setState(() => _togglingFavorite = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(foodRepositoryProvider).setFavorite(item, favorite: !current);
      if (mounted) ref.invalidate(favoriteFoodsProvider);
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Favori güncellenemedi. Tekrar dene.')),
        );
      }
    } finally {
      if (mounted) setState(() => _togglingFavorite = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final hasBg = context.findAncestorWidgetOfExactType<MfBackground>() != null;
    final values = _computeValues();
    final title = _item?.name ?? widget.args.entry?.name ?? '';
    final supportsServing = _servingGrams > 0;
    final favKey = _favoriteKey(_item);
    final isFav =
        favKey != null &&
        (ref.watch(isFavoriteProvider(favKey)).value ??
            (ref.watch(favoriteFoodsProvider).value?.any((r) => _favoriteKey(r.item) == favKey) ??
                false));

    return Scaffold(
      backgroundColor: hasBg ? Colors.transparent : t.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: t.text,
        title: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: t.displayFont,
            fontSize: 18,
            height: 1.15,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (favKey != null)
            MergeSemantics(
              child: Semantics(
                toggled: isFav,
                child: IconButton(
                  key: const Key('favorite-toggle'),
                  onPressed: _togglingFavorite ? null : _toggleFavorite,
                  tooltip: isFav ? 'Favorilerden çıkar' : 'Favorilere ekle',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Icon(
                    isFav ? Icons.star : Icons.star_border,
                    color: isFav ? t.accent : t.text,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(t.radius),
                          border: Border.all(color: t.border),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'MİKTAR',
                              style: TextStyle(
                                color: t.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.6,
                              ),
                            ),
                            ValueStepper(
                              valueKey: const Key('food-amount-value'),
                              valueText: formatAmount(_amount),
                              unit: _unit == AmountUnit.g ? 'g' : 'porsiyon',
                              noun: 'miktarı',
                              onStep: _step,
                              onValueTap: _typeAmount,
                              hint: _unit == AmountUnit.serving && _servingLabel.isNotEmpty
                                  ? _servingLabel
                                  : null,
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                for (final p
                                    in _unit == AmountUnit.g ? _gramPresets : _servingPresets)
                                  _PillChip(
                                    key: Key('preset-${_presetKeyValue(p.value)}'),
                                    label: p.label,
                                    selected: (_amount - p.value).abs() < 1e-6,
                                    onTap: () => _selectPreset(p.value),
                                  ),
                              ],
                            ),
                            if (supportsServing) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  _PillChip(
                                    key: const Key('unit-chip-g'),
                                    label: 'g',
                                    selected: _unit == AmountUnit.g,
                                    onTap: () => _switchUnit(AmountUnit.g),
                                  ),
                                  _PillChip(
                                    key: const Key('unit-chip-serving'),
                                    label: 'porsiyon',
                                    selected: _unit == AmountUnit.serving,
                                    onTap: () => _switchUnit(AmountUnit.serving),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _KcalAndMacros(values: values),
                      const SizedBox(height: 16),
                      Text(
                        'ÖĞÜN',
                        style: TextStyle(
                          color: t.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.6,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final m in meals)
                            _PillChip(
                              key: Key('meal-chip-${m.name}'),
                              label: mealLabels[m]!,
                              selected: _meal == m,
                              onTap: () => setState(() => _meal = m),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _ActionRow(
                        key: const Key('time-row'),
                        label: 'Saat',
                        value: formatMinutesAsTime(_minutes),
                        onTap: _pickTime,
                      ),
                      _ActionRow(
                        key: const Key('manual-kcal-row'),
                        label: 'kcal\'i elle düzelt',
                        value: '${formatInt(values.kcal)} kcal',
                        icon: Icons.edit_outlined,
                        trailingReset: values.isManualOverride
                            ? () => setState(() => _manualKcal = null)
                            : null,
                        onTap: () => _typeManualKcal(values.kcal),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MfButton(
                        key: const Key('save-food-button'),
                        label: _isEdit ? 'Kaydet' : addToMealButtonLabel(_meal, values.kcal),
                        loading: _busy,
                        onPressed: _save,
                      ),
                      if (_isEdit) ...[
                        const SizedBox(height: 8),
                        TextButton(
                          key: const Key('delete-food-button'),
                          onPressed: _busy ? null : _delete,
                          style: TextButton.styleFrom(
                            foregroundColor: t.danger,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: const Text('Sil', style: TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ],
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

/// Büyük kalori sayısı ve altında tek satır makro özeti (`P · K · Y g`).
class _KcalAndMacros extends StatelessWidget {
  const _KcalAndMacros({required this.values});

  final FoodEntryValues values;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final kcalStr = formatInt(values.kcal);
    final pStr = formatInt(values.protein);
    final cStr = formatInt(values.carb);
    final fStr = formatInt(values.fat);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: t.border),
          bottom: BorderSide(color: t.border),
        ),
      ),
      // Büyük sayılar telefon yazı ölçeğinde 1,3'e kadar büyür; FittedBox taşmayı önler.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: '$kcalStr kilokalori',
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      kcalStr,
                      key: const Key('amount-kcal'),
                      style: TextStyle(
                        color: t.text,
                        fontFamily: mono ? t.numberFont : t.displayFont,
                        fontSize: 36,
                        height: 1.05,
                        fontWeight: mono ? FontWeight.w900 : FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'kcal',
                      style: TextStyle(
                        color: t.textMuted,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Semantics(
              label: 'Protein $pStr, karbonhidrat $cStr, yağ $fStr gram',
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  key: const Key('amount-macros'),
                  maxLines: 1,
                  style: TextStyle(color: t.text, fontSize: 16),
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'P ',
                        style: TextStyle(color: t.macroProtein, fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text: pStr,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text: ' · ',
                        style: TextStyle(color: t.textMuted),
                      ),
                      TextSpan(
                        text: 'K ',
                        style: TextStyle(color: t.macroCarb, fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text: cStr,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text: ' · ',
                        style: TextStyle(color: t.textMuted),
                      ),
                      TextSpan(
                        text: 'Y ',
                        style: TextStyle(color: t.macroFat, fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text: fStr,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text: ' g',
                        style: TextStyle(color: t.textMuted),
                      ),
                    ],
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

class _PillChip extends StatelessWidget {
  const _PillChip({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? t.text : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: selected ? t.text : t.border),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? t.background : t.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.icon,
    this.trailingReset,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final IconData? icon;
  final VoidCallback? trailingReset;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(label, style: TextStyle(color: t.textMuted, fontSize: 14)),
                      ),
                      Text(
                        value,
                        style: TextStyle(
                          color: t.text,
                          fontFamily: t.family == ThemeFamily.mono ? t.numberFont : null,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (icon != null) ...[
                        const SizedBox(width: 6),
                        Icon(icon, size: 16, color: t.textMuted),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (trailingReset != null)
            IconButton(
              onPressed: trailingReset,
              tooltip: 'Otomatik hesaplamaya dön',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(Icons.close, size: 18, color: t.textMuted),
            ),
        ],
      ),
    );
  }
}
