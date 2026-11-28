import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../domain/calories.dart';
import '../../domain/format.dart';
import '../../domain/macro_targets.dart';
import '../../domain/onboarding_rules.dart';
import '../components/dot_grid.dart';
import '../components/mf_button.dart';
import '../components/mf_card.dart';
import '../components/mf_empty_state.dart';
import 'profile_widgets.dart';

/// Sunucu `profiles` sütun sınırlarıyla uyumlu makro üst sınırları (gram).
const proteinTargetMax = 500;
const carbTargetMax = 1000;
const fatTargetMax = 400;

int? _effectiveCalorieTarget(Profile profile, int currentYear) {
  if (profile.calorieTargetIsManual) return profile.calorieTarget;
  return calorieTargetForProfile(
        ProfileForTarget(
          sex: profile.sex,
          birthYear: profile.birthYear,
          heightCm: profile.heightCm,
          weightKg: profile.weightKg,
          activityLevel: profile.activityLevel,
          goal: profile.goal,
        ),
        currentYear,
      )?.target ??
      profile.calorieTarget;
}

({int? value, String? error}) _parseMacroField(
  String raw, {
  required String label,
  required int max,
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return (value: null, error: null);
  final parsed = parseIntStrict(trimmed);
  if (parsed == null) return (value: null, error: 'Tam sayı gir.');
  if (parsed < 0 || parsed > max) {
    return (value: null, error: '$label 0-${formatInt(max)} g arasında olmalı.');
  }
  return (value: parsed, error: null);
}

/// Günlük kalori özeti ve alan bazında makro hedefleri (otomatik veya elle).
class NutritionGoalsScreen extends ConsumerWidget {
  const NutritionGoalsScreen({super.key, this.onEditCalories});

  /// Testlerde veya özel akışlarda kalori hedefi düzenleme ekranına yönlendirme.
  final VoidCallback? onEditCalories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(profileProvider);
    final profile = async.value;
    if (profile == null && async.hasError) {
      return SubPage(
        title: 'Beslenme hedeflerim',
        children: [
          const MfEmptyState(
            icon: Icons.error_outline,
            title: 'Profil yüklenemedi',
            message: 'Bağlantını kontrol edip tekrar dene.',
          ),
          MfButton(label: 'Tekrar dene', onPressed: () => ref.invalidate(profileProvider)),
        ],
      );
    }
    if (profile == null) {
      return const SubPage(
        title: 'Beslenme hedeflerim',
        children: [MfEmptyState(icon: Icons.hourglass_empty, title: 'Profil yükleniyor')],
      );
    }
    return _NutritionGoalsForm(profile: profile, onEditCalories: onEditCalories);
  }
}

class _NutritionGoalsForm extends ConsumerStatefulWidget {
  const _NutritionGoalsForm({required this.profile, this.onEditCalories});

  final Profile profile;
  final VoidCallback? onEditCalories;

  @override
  ConsumerState<_NutritionGoalsForm> createState() => _NutritionGoalsFormState();
}

class _NutritionGoalsFormState extends ConsumerState<_NutritionGoalsForm> {
  late final TextEditingController _proteinCtrl = TextEditingController(
    text: widget.profile.proteinTargetG?.toString() ?? '',
  );
  late final TextEditingController _carbCtrl = TextEditingController(
    text: widget.profile.carbTargetG?.toString() ?? '',
  );
  late final TextEditingController _fatCtrl = TextEditingController(
    text: widget.profile.fatTargetG?.toString() ?? '',
  );
  bool _busy = false;

  @override
  void dispose() {
    _proteinCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  void _clearField(TextEditingController ctrl) {
    ctrl.clear();
    setState(() {});
  }

  void _resetAll() {
    _proteinCtrl.clear();
    _carbCtrl.clear();
    _fatCtrl.clear();
    setState(() {});
  }

  Future<void> _save() async {
    if (_busy) return;
    final pRes = _parseMacroField(_proteinCtrl.text, label: 'Protein', max: proteinTargetMax);
    final cRes = _parseMacroField(_carbCtrl.text, label: 'Karbonhidrat', max: carbTargetMax);
    final fRes = _parseMacroField(_fatCtrl.text, label: 'Yağ', max: fatTargetMax);
    if (pRes.error != null || cRes.error != null || fRes.error != null) return;

    setState(() => _busy = true);
    final ok = await saveProfile(
      context,
      ref,
      (p) =>
          p.copyWith(proteinTargetG: pRes.value, carbTargetG: cRes.value, fatTargetG: fRes.value),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      showSnack(context, 'Beslenme hedeflerin kaydedildi.');
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        if (router.canPop()) router.pop();
      } else if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final year = ref.watch(clockProvider)().year;
    final calorieTarget = _effectiveCalorieTarget(widget.profile, year);
    final auto = autoMacroTargets(
      weightKg: widget.profile.weightKg,
      calorieTarget: calorieTarget,
      losing: widget.profile.goal == Goal.lose,
    );

    final pRes = _parseMacroField(_proteinCtrl.text, label: 'Protein', max: proteinTargetMax);
    final cRes = _parseMacroField(_carbCtrl.text, label: 'Karbonhidrat', max: carbTargetMax);
    final fRes = _parseMacroField(_fatCtrl.text, label: 'Yağ', max: fatTargetMax);
    final hasErrors = pRes.error != null || cRes.error != null || fRes.error != null;
    final hasAnyManual =
        _proteinCtrl.text.trim().isNotEmpty ||
        _carbCtrl.text.trim().isNotEmpty ||
        _fatCtrl.text.trim().isNotEmpty;

    final effective = effectiveMacroTargets(
      auto,
      protein: pRes.value,
      carb: cRes.value,
      fat: fRes.value,
    );
    final showDeviation =
        !hasErrors && calorieTarget != null && macrosDeviate(effective, calorieTarget);
    final macroKcal = showDeviation
        ? 4 * effective.protein! + 4 * effective.carb! + 9 * effective.fat!
        : null;
    final canSave = !_busy && !hasErrors;

    return SubPage(
      title: 'Beslenme hedeflerim',
      children: [
        MfCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: SettingsRow(
            key: const Key('calorie-target-row'),
            icon: Icons.local_fire_department,
            title: 'Günlük kalori hedefi',
            subtitle: calorieTarget == null
                ? 'Belirlenmedi'
                : (widget.profile.calorieTargetIsManual ? 'elle' : 'otomatik'),
            value: calorieTarget == null ? '–' : '${formatInt(calorieTarget)} kcal',
            onTap: () {
              if (widget.onEditCalories != null) {
                widget.onEditCalories!();
              } else {
                GoRouter.maybeOf(context)?.push('/profil/vucut');
              }
            },
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Günlük makro hedefleri',
          style: TextStyle(color: t.text, fontWeight: FontWeight.w600, fontSize: 16),
        ),
        const SizedBox(height: 4),
        Text(
          'Boş bıraktığın alanlar kilo ve kalori hedefine göre otomatik hesaplanır.',
          style: TextStyle(color: t.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 16),
        _MacroField(
          fieldKey: const Key('protein-field'),
          clearKey: const Key('clear-protein'),
          label: 'Protein',
          controller: _proteinCtrl,
          autoValue: auto.protein,
          errorText: pRes.error,
          textInputAction: TextInputAction.next,
          onChanged: () => setState(() {}),
          onClear: () => _clearField(_proteinCtrl),
        ),
        const SizedBox(height: 14),
        _MacroField(
          fieldKey: const Key('carb-field'),
          clearKey: const Key('clear-carb'),
          label: 'Karbonhidrat',
          controller: _carbCtrl,
          autoValue: auto.carb,
          errorText: cRes.error,
          textInputAction: TextInputAction.next,
          onChanged: () => setState(() {}),
          onClear: () => _clearField(_carbCtrl),
        ),
        const SizedBox(height: 14),
        _MacroField(
          fieldKey: const Key('fat-field'),
          clearKey: const Key('clear-fat'),
          label: 'Yağ',
          controller: _fatCtrl,
          autoValue: auto.fat,
          errorText: fRes.error,
          textInputAction: TextInputAction.done,
          onChanged: () => setState(() {}),
          onClear: () => _clearField(_fatCtrl),
        ),
        if (showDeviation) ...[
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Container(
              key: const Key('macro-deviation-warning'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(t.radius),
                border: Border.all(color: t.warning),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, color: t.warning, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Makroların toplamı ${formatInt(macroKcal!)} kcal, '
                      'hedefin ${formatInt(calorieTarget)} kcal.',
                      style: TextStyle(color: t.warning, fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        MfButton(
          key: const Key('reset-all-auto'),
          label: 'Hepsini otomatiğe döndür',
          secondary: true,
          onPressed: hasAnyManual && !_busy ? _resetAll : null,
        ),
        const SizedBox(height: 12),
        MfButton(
          key: const Key('save-nutrition-goals'),
          label: 'Kaydet',
          loading: _busy,
          onPressed: canSave ? _save : null,
        ),
      ],
    );
  }
}

class _MacroField extends StatelessWidget {
  const _MacroField({
    required this.fieldKey,
    required this.clearKey,
    required this.label,
    required this.controller,
    required this.autoValue,
    required this.errorText,
    required this.textInputAction,
    required this.onChanged,
    required this.onClear,
  });

  final Key fieldKey;
  final Key clearKey;
  final String label;
  final TextEditingController controller;
  final int? autoValue;
  final String? errorText;
  final TextInputAction textInputAction;
  final VoidCallback onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final isManual = controller.text.trim().isNotEmpty;
    final hint = autoValue == null ? 'otomatik' : 'otomatik · ${formatInt(autoValue!)} g';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            key: fieldKey,
            controller: controller,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textInputAction: textInputAction,
            onChanged: (_) => onChanged(),
            decoration: InputDecoration(
              labelText: '$label (g)',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: hint,
              suffixText: isManual ? 'g' : null,
              helperText: isManual ? 'elle' : null,
              helperStyle: TextStyle(color: t.accent, fontWeight: FontWeight.w500),
              errorText: errorText,
              errorMaxLines: 2,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: IconButton(
            key: clearKey,
            tooltip: '$label hedefini otomatiğe döndür',
            style: IconButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: isManual ? t.text : t.textMuted,
            ),
            onPressed: isManual ? onClear : null,
            icon: const Icon(Icons.close),
          ),
        ),
      ],
    );
  }
}
