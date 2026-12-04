import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../domain/dates.dart';
import '../../domain/food.dart';
import '../../domain/format.dart';
import '../../domain/greeting.dart';
import '../../domain/js_math.dart';
import '../../domain/nutrition.dart';
import '../../domain/onboarding_rules.dart';
import '../components/dot_grid.dart';
import '../components/mf_button.dart';
import 'food_amount_screen.dart' show addToMealButtonLabel;

const _maxCustomKcalPer100g = 950.0;
const _maxCustomMacroPer100g = 100.0;

double _round1(double v) => jsRound(v * 10) / 10;

/// Elle yemek girişi ekranı parametreleri.
class ManualFoodArgs {
  const ManualFoodArgs({
    required this.meal,
    required this.date,
    required this.loggedAt,
    this.initialName,
    this.initialGrams,
    this.initialKcal,
  });

  final Meal meal;
  final LocalDate date;
  final DateTime loggedAt;
  final String? initialName;
  final double? initialGrams;
  final double? initialKcal;
}

/// Katalogda olmayan bir yemeği ad, gram ve kaloriyle (makrolar isteğe bağlı) elle ekler.
class ManualFoodScreen extends ConsumerStatefulWidget {
  const ManualFoodScreen({super.key, this.args});

  final ManualFoodArgs? args;

  @override
  ConsumerState<ManualFoodScreen> createState() => _ManualFoodScreenState();
}

class _ManualFoodScreenState extends ConsumerState<ManualFoodScreen> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: widget.args?.initialName ?? '',
  );
  late final TextEditingController _gramsCtrl = TextEditingController(
    text: widget.args?.initialGrams == null ? '' : formatAmount(widget.args!.initialGrams!),
  );
  late final TextEditingController _kcalCtrl = TextEditingController(
    text: widget.args?.initialKcal == null ? '' : formatAmount(widget.args!.initialKcal!),
  );
  final TextEditingController _proteinCtrl = TextEditingController();
  final TextEditingController _carbCtrl = TextEditingController();
  final TextEditingController _fatCtrl = TextEditingController();

  bool _saveAsCustom = true;
  bool _busy = false;

  late final _resolvedDefaults = _resolveDefaults();

  ({Meal meal, LocalDate date, DateTime loggedAt}) _resolveDefaults() {
    final args = widget.args;
    if (args != null) return (meal: args.meal, date: args.date, loggedAt: args.loggedAt);
    final today = ref.read(todayProvider);
    final date = ref.read(selectedFoodDateProvider);
    final zone = ref.read(profileProvider).value?.timezone ?? defaultTimeZone;
    final meal = suggestedMealFor(today.minutes);
    final minutes = date == today.date ? today.minutes : 12 * 60;
    return (meal: meal, date: date, loggedAt: zonedTimeToUtc(date, minutes, zone));
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _gramsCtrl.dispose();
    _kcalCtrl.dispose();
    _proteinCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  double? _parseOptionalMacro(TextEditingController ctrl) {
    final raw = ctrl.text.trim();
    if (raw.isEmpty) return 0;
    return parseDecimal(raw);
  }

  String? _gramsError(double? grams) {
    if (_gramsCtrl.text.trim().isEmpty) return null;
    if (grams == null || grams <= 0) return '0\'dan büyük bir gramaj gir.';
    if (grams > maxEntryGrams) return 'En fazla ${formatInt(maxEntryGrams)} g olabilir.';
    return null;
  }

  String? _kcalError(double? kcal) {
    if (_kcalCtrl.text.trim().isEmpty) return null;
    if (kcal == null || kcal < 0) return 'Geçerli bir kalori gir.';
    if (kcal > maxManualKcal) return 'En fazla ${formatInt(maxManualKcal)} kcal olabilir.';
    return null;
  }

  String? _macroError(TextEditingController ctrl, double? value) {
    if (ctrl.text.trim().isEmpty) return null;
    if (value == null || value < 0) return 'Geçerli bir değer gir.';
    return null;
  }

  bool _exceedsCustomLimit(double? grams, double? kcal, double? p, double? c, double? f) {
    if (grams == null || grams <= 0) return false;
    final factor = 100 / grams;
    if (kcal != null && _round1(kcal * factor) > _maxCustomKcalPer100g) return true;
    if (p != null && _round1(p * factor) > _maxCustomMacroPer100g) return true;
    if (c != null && _round1(c * factor) > _maxCustomMacroPer100g) return true;
    if (f != null && _round1(f * factor) > _maxCustomMacroPer100g) return true;
    return false;
  }

  Future<void> _save() async {
    if (_busy) return;
    final name = _nameCtrl.text.trim();
    final grams = parseDecimal(_gramsCtrl.text);
    final kcal = parseDecimal(_kcalCtrl.text);
    final protein = _parseOptionalMacro(_proteinCtrl);
    final carb = _parseOptionalMacro(_carbCtrl);
    final fat = _parseOptionalMacro(_fatCtrl);
    if (name.isEmpty ||
        grams == null ||
        grams <= 0 ||
        grams > maxEntryGrams ||
        kcal == null ||
        kcal < 0 ||
        kcal > maxManualKcal ||
        protein == null ||
        carb == null ||
        fat == null) {
      return;
    }

    setState(() => _busy = true);
    final repo = ref.read(foodRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final target = _resolvedDefaults;
    final exceeds = _exceedsCustomLimit(grams, kcal, protein, carb, fat);
    try {
      FoodItem? customItem;
      if (_saveAsCustom && !exceeds) {
        customItem = await repo.saveCustom(
          name: name,
          grams: grams,
          kcal: kcal,
          protein: protein,
          carb: carb,
          fat: fat,
        );
      }
      final saved = await repo.add(
        date: target.date,
        meal: target.meal,
        loggedAt: target.loggedAt,
        item: customItem,
        name: name,
        amount: grams,
        unit: AmountUnit.g,
        grams: grams,
        kcal: kcal,
        protein: protein,
        carb: carb,
        fat: fat,
        manualKcal: customItem != null,
      );
      ref.invalidate(recentFoodsProvider);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(content: Text('Yemek eklenemedi. Tekrar dene.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final hasBg = context.findAncestorWidgetOfExactType<MfBackground>() != null;
    final target = _resolvedDefaults;

    final nameOk = _nameCtrl.text.trim().isNotEmpty;
    final grams = parseDecimal(_gramsCtrl.text);
    final kcal = parseDecimal(_kcalCtrl.text);
    final protein = _parseOptionalMacro(_proteinCtrl);
    final carb = _parseOptionalMacro(_carbCtrl);
    final fat = _parseOptionalMacro(_fatCtrl);

    final validGrams = grams != null && grams > 0 && grams <= maxEntryGrams;
    final validKcal = kcal != null && kcal >= 0 && kcal <= maxManualKcal;
    final validMacros =
        protein != null && protein >= 0 && carb != null && carb >= 0 && fat != null && fat >= 0;
    final canSave = !_busy && nameOk && validGrams && validKcal && validMacros;
    final exceeds = _exceedsCustomLimit(grams, kcal, protein, carb, fat);

    return Scaffold(
      backgroundColor: hasBg ? Colors.transparent : t.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: t.text,
        title: Text(
          'Elle gir',
          style: TextStyle(fontFamily: t.displayFont, fontWeight: FontWeight.w700),
        ),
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
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      TextField(
                        key: const Key('manual-name'),
                        controller: _nameCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'Ad'),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              key: const Key('manual-grams'),
                              controller: _gramsCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                              ],
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Miktar (g)',
                                errorText: _gramsError(grams),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              key: const Key('manual-kcal'),
                              controller: _kcalCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                              ],
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(fontFamily: t.numberFont),
                              decoration: InputDecoration(
                                labelText: 'Kalori (kcal)',
                                errorText: _kcalError(kcal),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              key: const Key('manual-protein'),
                              controller: _proteinCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                              ],
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Protein (g)',
                                errorText: _macroError(_proteinCtrl, protein),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              key: const Key('manual-carb'),
                              controller: _carbCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                              ],
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Karb (g)',
                                errorText: _macroError(_carbCtrl, carb),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              key: const Key('manual-fat'),
                              controller: _fatCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                              ],
                              textInputAction: TextInputAction.done,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Yağ (g)',
                                errorText: _macroError(_fatCtrl, fat),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Ad, gram ve kalori zorunlu; makrolar boş kalabilir.',
                        style: TextStyle(color: t.textMuted, fontSize: 12),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(t.radius),
                          border: Border.all(color: t.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Kayıtlı yemeklerime ekle',
                                    style: TextStyle(
                                      color: exceeds ? t.textMuted : t.text,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Switch(
                                  key: const Key('save-custom-switch'),
                                  value: exceeds ? false : _saveAsCustom,
                                  onChanged: exceeds
                                      ? null
                                      : (v) => setState(() => _saveAsCustom = v),
                                ),
                              ],
                            ),
                            Text(
                              exceeds
                                  ? '100 g için 950 kcal veya 100 g makro sınırını aştığından '
                                        'kayıtlı yemeklere eklenemez; yalnızca bu öğüne kaydedilir.'
                                  : 'Açıksa bir dahakine "Son yediklerin"de ve aramada çıkar.',
                              key: exceeds ? const Key('custom-limit-reason') : null,
                              style: TextStyle(
                                color: exceeds ? t.warning : t.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: MfButton(
                    key: const Key('manual-save-button'),
                    label: addToMealButtonLabel(target.meal, kcal ?? 0),
                    loading: _busy,
                    onPressed: canSave ? _save : null,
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
