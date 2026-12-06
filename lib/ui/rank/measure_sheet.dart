import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/profile_controller.dart';
import '../../app/rank_providers.dart';
import '../../app/today_provider.dart';
import '../../domain/calories.dart';
import '../../domain/onboarding_rules.dart';
import '../../domain/units.dart';
import '../components/dot_grid.dart';
import '../components/mf_button.dart';
import '../theme/mf_theme.dart';

const _cmPerInch = 2.54;
const _waistMinCm = 40.0;
const _waistMaxCm = 200.0;
const _neckMinCm = 20.0;
const _neckMaxCm = 70.0;
const _hipMinCm = 50.0;
const _hipMaxCm = 200.0;

/// Mezura ölçüm alt sayfasını açar (kök navigatör, güvenli alan). Bugünün kaydı varsa
/// alanlar onunla dolu gelir.
Future<void> showMeasureSheet(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final subs = [
    container.listen(profileProvider, (_, _) {}),
    container.listen(bodyMeasurementsProvider, (_, _) {}),
  ];
  try {
    await Future.wait([
      container.read(profileProvider.future),
      container.read(bodyMeasurementsProvider.future),
    ]).timeout(const Duration(seconds: 2));
  } catch (_) {
    // Yüklenemedi ya da gecikti: mevcut değerlerle devam.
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
      builder: (_) => const _MeasureSheet(),
    );
  } finally {
    for (final s in subs) {
      s.close();
    }
  }
}

class _MeasureSheet extends ConsumerStatefulWidget {
  const _MeasureSheet();

  @override
  ConsumerState<_MeasureSheet> createState() => _MeasureSheetState();
}

class _MeasureSheetState extends ConsumerState<_MeasureSheet> {
  late final Profile? _profile;
  late final bool _hasPrerequisites;
  late final bool _isFemale;
  late final bool _isInch;
  late final TextEditingController _waistCtrl;
  late final TextEditingController _neckCtrl;
  late final TextEditingController _hipCtrl;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _profile = ref.read(profileProvider).value;
    _hasPrerequisites = _profile?.heightCm != null && _profile?.sex != null;
    _isFemale = _profile?.sex == Sex.female;
    _isInch = _profile?.units == WeightUnit.lb;

    BodyMeasurementEntry? todayTape;
    if (_hasPrerequisites) {
      final todayDate = ref.read(todayProvider).date;
      final measurements =
          ref.read(bodyMeasurementsProvider).value ?? const <BodyMeasurementEntry>[];
      for (final m in measurements) {
        if (m.date == todayDate && m.source == 'tape') {
          todayTape = m;
          break;
        }
      }
    }

    _waistCtrl = TextEditingController(text: _formatCm(todayTape?.waistCm));
    _neckCtrl = TextEditingController(text: _formatCm(todayTape?.neckCm));
    _hipCtrl = TextEditingController(text: _formatCm(todayTape?.hipCm));
  }

  @override
  void dispose() {
    _waistCtrl.dispose();
    _neckCtrl.dispose();
    _hipCtrl.dispose();
    super.dispose();
  }

  String _formatCm(double? cm) {
    if (cm == null) return '';
    final value = _isInch ? cm / _cmPerInch : cm;
    return value.toStringAsFixed(1).replaceAll('.', ',');
  }

  double? _parseCm(String text) {
    final parsed = parseDecimal(text);
    if (parsed == null) return null;
    return _isInch ? parsed * _cmPerInch : parsed;
  }

  RankSex get _rankSex => _profile!.sex == Sex.female ? RankSex.female : RankSex.male;

  bool _inRange(double waistCm, double neckCm, double? hipCm) {
    if (waistCm < _waistMinCm || waistCm > _waistMaxCm) return false;
    if (neckCm < _neckMinCm || neckCm > _neckMaxCm) return false;
    if (_isFemale && (hipCm == null || hipCm < _hipMinCm || hipCm > _hipMaxCm)) return false;
    return true;
  }

  double? _computeLiveBodyFat() {
    if (!_hasPrerequisites) return null;
    final waistCm = _parseCm(_waistCtrl.text);
    final neckCm = _parseCm(_neckCtrl.text);
    final hipCm = _isFemale ? _parseCm(_hipCtrl.text) : null;
    if (waistCm == null || neckCm == null || (_isFemale && hipCm == null)) return null;
    if (!_inRange(waistCm, neckCm, hipCm)) return null;
    return navyBodyFatPct(
      sex: _rankSex,
      heightCm: _profile!.heightCm!,
      waistCm: waistCm,
      neckCm: neckCm,
      hipCm: hipCm,
    );
  }

  void _onChanged() => setState(() => _error = null);

  Future<void> _save() async {
    if (_busy || !_hasPrerequisites) return;
    if (_isFemale && _hipCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Kalça ölçüsünü gir');
      return;
    }
    final waistCm = _parseCm(_waistCtrl.text);
    final neckCm = _parseCm(_neckCtrl.text);
    final hipCm = _isFemale ? _parseCm(_hipCtrl.text) : null;
    if (waistCm == null ||
        neckCm == null ||
        (_isFemale && hipCm == null) ||
        !_inRange(waistCm, neckCm, hipCm)) {
      setState(() => _error = 'Ölçüleri kontrol et');
      return;
    }
    final fatPct = navyBodyFatPct(
      sex: _rankSex,
      heightCm: _profile!.heightCm!,
      waistCm: waistCm,
      neckCm: neckCm,
      hipCm: hipCm,
    );
    if (fatPct == null) {
      setState(() => _error = 'Ölçüleri kontrol et');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final todayDate = ref.read(todayProvider).date;
      await ref
          .read(measurementRepositoryProvider)
          .logTape(todayDate, waistCm: waistCm, neckCm: neckCm, hipCm: hipCm, bodyFatPct: fatPct);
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
    final unitLabel = _isInch ? 'inç' : 'cm';

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: !_hasPrerequisites ? _MissingProfileBody(t: t) : _buildForm(t, mono, unitLabel),
        ),
      ),
    );
  }

  Widget _buildForm(MfTheme t, bool mono, String unitLabel) {
    final liveFat = _computeLiveBodyFat();
    final fatText = liveFat == null ? '—' : '%${liveFat.toStringAsFixed(1).replaceAll('.', ',')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Mezura ölçümü',
            style: TextStyle(
              color: t.text,
              fontFamily: t.displayFont,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('measure-waist'),
          controller: _waistCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          textInputAction: TextInputAction.next,
          onChanged: (_) => _onChanged(),
          decoration: InputDecoration(
            labelText: 'Bel ($unitLabel)',
            helperText: 'Bel: göbek hizası',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('measure-neck'),
          controller: _neckCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          textInputAction: _isFemale ? TextInputAction.next : TextInputAction.done,
          onChanged: (_) => _onChanged(),
          onSubmitted: _isFemale ? null : (_) => _save(),
          decoration: InputDecoration(
            labelText: 'Boyun ($unitLabel)',
            helperText: 'Boyun: gırtlağın altı',
          ),
        ),
        if (_isFemale) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('measure-hip'),
            controller: _hipCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            textInputAction: TextInputAction.done,
            onChanged: (_) => _onChanged(),
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: 'Kalça ($unitLabel)',
              helperText: 'Kalça: en geniş yer',
            ),
          ),
        ],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: t.surfaceMuted,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: t.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Tahmini yağ oranı',
                  style: TextStyle(color: t.textMuted, fontSize: 14, fontWeight: FontWeight.w500),
                ),
              ),
              Text(
                fatText,
                style: TextStyle(
                  color: t.text,
                  fontFamily: mono ? t.numberFont : t.displayFont,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: t.danger, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        const SizedBox(height: 18),
        MfButton(key: const Key('measure-save'), label: 'Kaydet', loading: _busy, onPressed: _save),
      ],
    );
  }
}

class _MissingProfileBody extends StatelessWidget {
  const _MissingProfileBody({required this.t});

  final MfTheme t;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Mezura ölçümü',
            style: TextStyle(
              color: t.text,
              fontFamily: t.displayFont,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Önce boyunu ve cinsiyetini gir',
          style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 18),
        MfButton(
          label: 'Vücut bilgilerine git',
          onPressed: () {
            final router = GoRouter.maybeOf(context);
            Navigator.of(context).pop();
            router?.push('/profil/vucut');
          },
        ),
      ],
    );
  }
}
