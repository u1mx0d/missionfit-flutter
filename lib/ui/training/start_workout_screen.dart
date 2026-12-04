import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/active_workout_controller.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../app/workout_providers.dart';
import '../../domain/active_workout.dart';
import '../../domain/date_labels.dart';
import '../../domain/dates.dart';
import '../../domain/muscle_coverage.dart';
import '../../domain/turkish_text.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';
import 'focus_sheets.dart'
    show ExerciseSearchController, exerciseSearchProgressBar, exerciseSectionHeader;
import 'focus_widgets.dart' show FocusCta;
import 'stale_workout.dart';
import 'training_screen.dart' show regionTitle;

/// Antrenmanı başlatır ve odak moduna geçer. Süren bir antrenman varsa ikincisi açılmaz:
/// doğrudan ona devam edilir (koruma `ActiveWorkoutController.start` içinde).
Future<void> startOrResume(
  BuildContext context,
  WidgetRef ref,
  Future<List<PlannedExercise>> Function() planOf, {
  String? templateId,
  String? name,
}) async {
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ctl = ref.read(activeWorkoutControllerProvider.notifier);
  try {
    await ctl.start(await planOf(), templateId: templateId, name: name);
  } on WorkoutAlreadyActive catch (e) {
    // 24 saatten eskiyse devam etmeden önce "Bitir mi, sil mi?" sorulur.
    if (!context.mounted) return;
    if (await resolveStaleWorkout(context, ref, e.workout) != StaleOutcome.fresh) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Süren bir antrenman var, ona devam ediliyor.')),
    );
  } catch (e) {
    debugPrint('Antrenman başlatılamadı: $e');
    messenger.showSnackBar(const SnackBar(content: Text('Antrenman başlatılamadı. Tekrar dene.')));
    return;
  }
  router.go('/antrenman/odak');
}

/// Liste kurarak başlama: varsayılan son yaptıkların → bölge çipleri veya 150 ms
/// gecikmeli arama → altta seçilenler şeridi ve "N hareketle başla".
class StartWorkoutScreen extends ConsumerStatefulWidget {
  const StartWorkoutScreen({super.key});

  @override
  ConsumerState<StartWorkoutScreen> createState() => _StartWorkoutScreenState();
}

class _StartWorkoutScreenState extends ConsumerState<StartWorkoutScreen> {
  BodyRegion? _region;
  int _regionRequestId = 0;
  bool _regionLoading = false;
  bool _regionError = false;
  List<ExerciseOption>? _regionExercises;

  final _searchCtrl = TextEditingController();
  late final ExerciseSearchController _search;

  /// İşaretlenen hareketler, işaretlenme sırasıyla (plan bu sırayla kurulur).
  final _selected = <ExerciseOption>[];
  bool _busy = false;
  String _zone = defaultTimeZone;
  LocalDate _today = '';

  @override
  void initState() {
    super.initState();
    _search = ExerciseSearchController((q) => ref.read(workoutQueriesProvider).searchExercises(q))
      ..addListener(_onSearchUpdated);
  }

  void _onSearchUpdated() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _search.removeListener(_onSearchUpdated);
    _search.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRegion(BodyRegion? r) async {
    final reqId = ++_regionRequestId;
    final userId = ref.read(signedInUserIdProvider);
    if (r == null || userId == null) {
      setState(() {
        _regionLoading = false;
        _regionError = false;
        _regionExercises = null;
      });
      return;
    }
    setState(() {
      _regionLoading = true;
      _regionError = false;
      _regionExercises = null;
    });
    try {
      final list = await ref.read(workoutQueriesProvider).exercisesForRegion(userId, r);
      if (!mounted || reqId != _regionRequestId) return;
      setState(() {
        _regionLoading = false;
        _regionExercises = list;
      });
    } catch (_) {
      if (!mounted || reqId != _regionRequestId) return;
      setState(() {
        _regionLoading = false;
        _regionError = true;
      });
    }
  }

  void _pickRegion(BodyRegion r) {
    final wasSearching = _searchCtrl.text.trim().isNotEmpty;
    if (wasSearching) {
      _searchCtrl.clear();
      _search.clear();
    }
    final next = (!wasSearching && _region == r) ? null : r;
    setState(() => _region = next);
    unawaited(_loadRegion(next));
  }

  void _toggle(ExerciseOption e) => setState(() {
    final i = _selected.indexWhere((x) => x.id == e.id);
    if (i >= 0) {
      _selected.removeAt(i);
    } else {
      _selected.add(e);
    }
  });

  Future<void> _start({required bool empty}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ids = empty ? const <String>[] : [for (final e in _selected) e.id];
    try {
      await startOrResume(
        context,
        ref,
        () async => ids.isEmpty ? const [] : ref.read(planForExercisesProvider)(ids),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final n = _selected.length;
    final recentsAsync = ref.watch(recentExercisesProvider);
    // "Son: 2 gün önce" yerel tarihle hesaplanır.
    _zone = ref.watch(profileProvider.select((p) => p.value?.timezone)) ?? defaultTimeZone;
    _today = ref.watch(todayProvider.select((x) => x.date));
    return Scaffold(
      appBar: AppBar(
        title: Text(mono ? turkishUpper('Hareket seç') : 'Hareket seç'),
        backgroundColor: t.background,
        foregroundColor: t.text,
      ),
      body: MfBackground(
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Çipler ve arama listeyle birlikte kayar (yatayda ve büyük yazıda yer açılır).
                  Expanded(child: _list(t, recentsAsync)),
                  if (_selected.isNotEmpty) _selectedStrip(t),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FocusCta(
                          key: const Key('start-selected'),
                          label: n == 0 ? 'Hareket seç' : '$n hareketle başla',
                          onPressed: n == 0 || _busy ? null : () => _start(empty: false),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _busy ? null : () => _start(empty: true),
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            foregroundColor: t.text,
                          ),
                          child: const Text('Boş başla'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _top(MfTheme t, bool searching) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Wrap(
        spacing: 8,
        children: [
          for (final r in BodyRegion.values)
            ChoiceChip(
              label: Text(regionTitle(r)),
              selected: _region == r && !searching,
              onSelected: (_) => _pickRegion(r),
            ),
        ],
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: TextField(
        controller: _searchCtrl,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          labelText: 'Katalogda ara',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _searchCtrl.text.trim().isEmpty
              ? null
              : IconButton(
                  tooltip: 'Aramayı temizle',
                  onPressed: () {
                    _searchCtrl.clear();
                    _search.clear();
                  },
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: const Icon(Icons.close),
                ),
        ),
        onChanged: _search.onQueryChanged,
      ),
    ),
    exerciseSearchProgressBar(t, searching && _search.loading),
    const SizedBox(height: 4),
  ];

  Widget _selectedStrip(MfTheme t) {
    final lineHeight = MediaQuery.textScalerOf(context).scale(13 * 1.4);
    final height = math.max(48.0, lineHeight + 24);
    return SizedBox(
      key: const Key('selected-strip'),
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _selected.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final e = _selected[i];
          return Center(
            child: Semantics(
              button: true,
              label: '${e.nameTr}, seçimden çıkar',
              onTap: () => _toggle(e),
              excludeSemantics: true,
              child: InkWell(
                key: Key('selected-${e.id}'),
                excludeFromSemantics: true,
                onTap: () => _toggle(e),
                borderRadius: BorderRadius.circular(t.radius),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: t.surface,
                        border: Border.all(color: t.border),
                        borderRadius: BorderRadius.circular(t.radius),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${i + 1} ${e.nameTr}',
                            style: TextStyle(
                              color: t.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(Icons.close, size: 16, color: t.textMuted),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _message(MfTheme t, String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: t.textMuted, fontSize: 15),
      ),
    ),
  );

  Widget _list(MfTheme t, AsyncValue<List<ExerciseOption>> recentsAsync) {
    final searching = _search.activeQuery != null;
    // Hep aynı ListView: arama alanı yeniden kurulmaz, odağı ve metni kaybolmaz.
    return ListView(
      children: [
        ..._top(t, searching),
        if (searching)
          ..._searchItems(t)
        else if (_region != null)
          ..._regionItems(t)
        else
          ..._recentItems(t, recentsAsync),
      ],
    );
  }

  List<Widget> _searchItems(MfTheme t) {
    if (_search.hasError) return [_message(t, 'Arama yapılamadı.')];
    final list = _search.results;
    if (list == null) return const [];
    if (list.isEmpty) {
      if (_search.loading) return const [];
      return [
        _message(
          t,
          '"${_search.activeQuery}" bulunamadı. Farklı bir ad dene ya da bölgeye göz at.',
        ),
      ];
    }
    return [for (final e in list) _tile(t, e)];
  }

  List<Widget> _regionItems(MfTheme t) {
    if (_regionError) return [_message(t, 'Hareketler yüklenemedi.')];
    final list = _regionExercises;
    if (_regionLoading || list == null) {
      return const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (list.isEmpty) return [_message(t, 'Bu bölgede hareket yok.')];
    final done = [
      for (final e in list)
        if (e.lastDoneAt != null) e,
    ];
    final rest = [
      for (final e in list)
        if (e.lastDoneAt == null) e,
    ];
    return [
      if (done.isNotEmpty) ...[
        exerciseSectionHeader(t, 'Yaptıkların'),
        for (final e in done) _tile(t, e),
      ],
      if (rest.isNotEmpty) ...[
        exerciseSectionHeader(t, 'Katalog'),
        for (final e in rest) _tile(t, e),
      ],
    ];
  }

  List<Widget> _recentItems(MfTheme t, AsyncValue<List<ExerciseOption>> recentsAsync) {
    if (recentsAsync.isLoading && !recentsAsync.hasValue) {
      return const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (recentsAsync.hasError && !recentsAsync.hasValue) {
      return [_message(t, 'Hareketler yüklenemedi.')];
    }
    final recents = recentsAsync.value ?? const <ExerciseOption>[];
    if (recents.isEmpty) {
      return [_message(t, 'Bir bölge seç ya da hareket ara.')];
    }
    return [exerciseSectionHeader(t, 'Son yaptıkların'), for (final e in recents) _tile(t, e)];
  }

  Widget _tile(MfTheme t, ExerciseOption e) {
    final selected = _selected.any((x) => x.id == e.id);
    final last = e.lastDoneAt;
    String? subtitle;
    if (last != null) {
      subtitle = 'Son: ${daysAgoLabel(localDateInZone(last, _zone), _today)}';
    }
    return CheckboxListTile(
      value: selected,
      onChanged: (_) => _toggle(e),
      minTileHeight: 56,
      controlAffinity: ListTileControlAffinity.trailing,
      activeColor: t.accent,
      checkColor: t.onAccent,
      title: Text(e.nameTr, style: TextStyle(color: t.text)),
      subtitle: subtitle == null ? null : Text(subtitle, style: TextStyle(color: t.textMuted)),
    );
  }
}
