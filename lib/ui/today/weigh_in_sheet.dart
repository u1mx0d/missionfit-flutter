import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../app/weight_providers.dart';
import '../../domain/dates.dart';
import '../../domain/units.dart';
import '../../domain/value_input.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';
import '../training/focus_steppers.dart';

/// Tartıl alt penceresini açar (kök navigatör, güvenli alan). Başlangıç değeri son tartıdan
/// geldiği için profil ve tartı akışlarının ilk değeri beklenir (en fazla 2 sn); gelmezse
/// pencere yine açılır ve profil kilosu ya da 70 kg ile başlar.
Future<void> showWeighInSheet(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final subs = [
    container.listen(profileProvider, (_, _) {}),
    container.listen(weightEntriesProvider, (_, _) {}),
  ];
  try {
    await Future.wait([
      container.read(profileProvider.future),
      container.read(weightEntriesProvider.future),
    ]).timeout(const Duration(seconds: 2));
  } catch (_) {
    // Yüklenemedi ya da gecikti: varsayılan değerle devam.
  }
  try {
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: mf(context).surface,
      builder: (_) => const _WeighInSheet(),
    );
  } finally {
    for (final s in subs) {
      s.close();
    }
  }
}

class _WeighInSheet extends ConsumerStatefulWidget {
  const _WeighInSheet();

  @override
  ConsumerState<_WeighInSheet> createState() => _WeighInSheetState();
}

class _WeighInSheetState extends ConsumerState<_WeighInSheet> {
  late final WeightUnit _unit;
  late double _valueInUnit;
  late bool _hasValidInput;
  bool _isToday = true;
  bool _editing = false;
  bool _busy = false;
  String? _error;
  TextEditingController? _ctrl;

  double get _minInUnit => _unit == WeightUnit.kg ? WeightRepository.minWeightKg : 66.1;
  double get _maxInUnit => _unit == WeightUnit.kg ? WeightRepository.maxWeightKg : 661.4;
  double get _stepSize => _unit == WeightUnit.kg ? 0.1 : 0.2;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(profileProvider).value;
    final entries = ref.read(weightEntriesProvider).value ?? const <WeightEntry>[];
    _unit = profile?.units ?? WeightUnit.kg;

    double? lastKg;
    if (entries.isNotEmpty) {
      var newest = entries.first;
      for (final e in entries.skip(1)) {
        if (e.date.compareTo(newest.date) >= 0) newest = e;
      }
      lastKg = newest.kg;
    }
    final initialKg = lastKg ?? profile?.weightKg ?? 70.0;
    _valueInUnit = fromKg(initialKg, _unit);
    _error = _rangeErrorIfInvalid(_valueInUnit);
    _hasValidInput = _error == null;
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  String _rangeErrorText() => _unit == WeightUnit.kg
      ? 'Kilo 30–300 kg arasında olmalı.'
      : 'Kilo 66,1–661,4 lb arasında olmalı.';

  String? _rangeErrorIfInvalid(double valueInUnit) {
    final kg = toKg(valueInUnit, _unit);
    if (kg < WeightRepository.minWeightKg || kg > WeightRepository.maxWeightKg) {
      return _rangeErrorText();
    }
    return null;
  }

  void _step(int direction) {
    if (_busy) return;
    final base = _valueInUnit.clamp(_minInUnit, _maxInUnit);
    final next = ((base + direction * _stepSize) * 10).round() / 10;
    final clamped = next.clamp(_minInUnit, _maxInUnit);
    setState(() {
      _editing = false;
      _valueInUnit = clamped;
      _error = null;
      _hasValidInput = true;
    });
  }

  void _startEditing() {
    if (_busy) return;
    final text = formatAmount(_valueInUnit);
    _ctrl?.dispose();
    _ctrl = TextEditingController(text: text)
      ..selection = TextSelection(baseOffset: 0, extentOffset: text.length);
    setState(() => _editing = true);
  }

  void _onInputChanged(String text) {
    final parsed = parseWeightInput(text, _unit);
    if (parsed.value == null) {
      setState(() {
        _error = parsed.error;
        _hasValidInput = false;
      });
      return;
    }
    final rangeErr = _rangeErrorIfInvalid(parsed.value!);
    if (rangeErr != null) {
      setState(() {
        _error = rangeErr;
        _hasValidInput = false;
      });
      return;
    }
    setState(() {
      _valueInUnit = parsed.value!;
      _error = null;
      _hasValidInput = true;
    });
  }

  void _finishEditing() {
    if (!_hasValidInput) return;
    setState(() => _editing = false);
  }

  Future<void> _save() async {
    if (_busy || !_hasValidInput || _error != null) return;
    final todayDate = ref.read(todayProvider).date;
    final date = _isToday ? todayDate : addDays(todayDate, -1);
    // Yuvarlamayı depo yapar (2 ondalık); 1 ondalığa yuvarlamak lb değerini kaydırır (160,0 → 160,1).
    final kg = _unit == WeightUnit.kg ? _valueInUnit : lbToKg(_valueInUnit);
    setState(() => _busy = true);
    try {
      await ref.read(weightRepositoryProvider).log(date, kg);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Kaydedilemedi. Tekrar dene.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final canSave = !_busy && _hasValidInput && _error == null;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Tartıl',
                  style: TextStyle(
                    color: t.text,
                    fontFamily: t.displayFont,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  RepeatButton(
                    key: const Key('weigh-in-minus'),
                    semanticLabel: 'Kiloyu azalt',
                    glyph: '–',
                    onStep: _busy ? null : () => _step(-1),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _editing
                        ? TextField(
                            key: const Key('weigh-in-input'),
                            controller: _ctrl,
                            autofocus: true,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                            ],
                            textInputAction: TextInputAction.done,
                            onChanged: _onInputChanged,
                            onSubmitted: (_) => _finishEditing(),
                            style: TextStyle(
                              color: _error != null ? t.danger : t.text,
                              fontFamily: mono ? t.numberFont : t.displayFont,
                              fontSize: 40,
                              height: 1.05,
                              fontWeight: mono ? FontWeight.w900 : FontWeight.w800,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              suffixText: _unit.name,
                              suffixStyle: TextStyle(color: t.textMuted, fontSize: 15),
                            ),
                          )
                        : Semantics(
                            button: true,
                            label: '${formatAmount(_valueInUnit)} ${_unit.name}',
                            hint: 'Değer girmek için dokun',
                            excludeSemantics: true,
                            child: Material(
                              type: MaterialType.transparency,
                              borderRadius: BorderRadius.circular(12),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                key: const Key('weigh-in-value-tap'),
                                onTap: _startEditing,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(minHeight: 48),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            formatAmount(_valueInUnit),
                                            key: const Key('weigh-in-value'),
                                            style: TextStyle(
                                              color: _error != null ? t.danger : t.text,
                                              fontFamily: mono ? t.numberFont : t.displayFont,
                                              fontSize: 48,
                                              height: 1.0,
                                              fontWeight: mono ? FontWeight.w900 : FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _unit.name,
                                          style: TextStyle(
                                            color: t.textMuted,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  RepeatButton(
                    key: const Key('weigh-in-plus'),
                    semanticLabel: 'Kiloyu artır',
                    glyph: '+',
                    onStep: _busy ? null : () => _step(1),
                  ),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: t.danger, fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _DateChip(
                    key: const Key('weigh-in-date-today'),
                    label: 'Bugün',
                    selected: _isToday,
                    onTap: () => setState(() => _isToday = true),
                  ),
                  const SizedBox(width: 10),
                  _DateChip(
                    key: const Key('weigh-in-date-yesterday'),
                    label: 'Dün',
                    selected: !_isToday,
                    onTap: () => setState(() => _isToday = false),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('weigh-in-save'),
                onPressed: canSave ? _save : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  shape: const StadiumBorder(),
                  backgroundColor: t.accent,
                  foregroundColor: t.onAccent,
                  disabledBackgroundColor: t.surfaceMuted,
                  disabledForegroundColor: t.textMuted,
                  textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Kaydet'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateChip extends StatelessWidget {
  const _DateChip({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? t.accent : t.surfaceMuted,
        shape: StadiumBorder(side: BorderSide(color: selected ? t.accent : t.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 88, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? t.onAccent : t.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
