import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/active_workout_controller.dart';
import '../../app/workout_providers.dart';
import '../../domain/active_workout.dart';
import '../../domain/turkish_text.dart';
import '../../domain/units.dart';
import '../../domain/value_input.dart';
import '../../domain/weight_step.dart';
import '../components/dot_grid.dart';
import '../components/mf_button.dart';
import '../theme/mf_theme.dart';
import 'focus_rail.dart';
import 'focus_steppers.dart';
import 'value_entry_sheet.dart';

/// Set düzenleme sayfasının sonucu.
sealed class SetEdit {
  const SetEdit();
}

final class SetEditSave extends SetEdit {
  const SetEditSave(this.set);
  final LoggedSet set;
}

final class SetEditDelete extends SetEdit {
  const SetEditDelete();
}

/// Biten bir seti açar: –/+ ile düzenle, "Kaydet" ya da onaylı "Seti sil".
Future<SetEdit?> showSetEditor(
  BuildContext context, {
  required LoggedSet set,
  required int number,
  required PlannedExercise plan,
  required WeightUnit unit,
  required DateTime Function() clock,
}) => showModalBottomSheet<SetEdit>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: mf(context).surface,
  builder: (_) => _SetEditor(set: set, number: number, plan: plan, unit: unit, clock: clock),
);

class _SetEditor extends StatefulWidget {
  const _SetEditor({
    required this.set,
    required this.number,
    required this.plan,
    required this.unit,
    required this.clock,
  });

  final LoggedSet set;
  final int number;
  final PlannedExercise plan;
  final WeightUnit unit;
  final DateTime Function() clock;

  @override
  State<_SetEditor> createState() => _SetEditorState();
}

class _SetEditorState extends State<_SetEditor> {
  // Ağırlık kullanıcının biriminde tutulur; kg'ye yalnızca kaydederken çevrilir.
  late final double? _shown0 = widget.set.weightKg == null
      ? null
      : shownWeight(widget.set.weightKg!, widget.plan.equipment, widget.unit);
  late double? _shown = _shown0;
  late int? _reps = widget.set.reps;
  late int? _seconds = widget.set.durationSeconds;

  bool get _duration => widget.plan.tracking == 'duration';
  bool get _weight => tracksWeight(widget.plan.tracking, widget.plan.equipment);
  bool get _valid => _duration ? (_seconds ?? 0) >= 1 : _reps != null;

  void _save() {
    final s = widget.set;
    Navigator.of(context).pop(
      SetEditSave(
        LoggedSet(
          id: s.id,
          exerciseId: s.exerciseId,
          exerciseOrder: s.exerciseOrder,
          setIndex: s.setIndex,
          reps: _duration ? null : _reps,
          durationSeconds: _duration ? _seconds : null,
          weightKg: !_weight
              ? null
              : _shown == _shown0
              ? s.weightKg
              : _shown == null
              ? null
              : toKg(_shown!, widget.unit),
          completedAt: s.completedAt,
        ),
      ),
    );
  }

  Future<void> _delete() async {
    final t = mf(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set silinsin mi?'),
        content: Text('Set ${widget.number} bu antrenmandan silinir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: t.danger),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) Navigator.of(context).pop(const SetEditDelete());
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Set ${widget.number}',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: t.text),
            ),
            const SizedBox(height: 8),
            if (_weight)
              ValueStepper(
                valueKey: const Key('edit-weight'),
                valueText: _shown == null ? null : formatAmount(_shown!),
                unit: widget.unit.name,
                noun: 'ağırlığı',
                onStep: (d) => setState(
                  () => _shown = nextWeight(_shown, d, widget.plan.equipment, widget.unit),
                ),
                onValueTap: () async {
                  final v = await showValueEntry<double>(
                    context,
                    title: 'Ağırlık',
                    label: 'Ağırlık (${widget.unit.name})',
                    initial: _shown == null ? '' : formatAmount(_shown!),
                    parse: (s) => parseWeightInput(s, widget.unit),
                    decimal: true,
                  );
                  if (v != null && mounted) setState(() => _shown = v);
                },
              ),
            if (_duration)
              DurationField(
                valueKey: const Key('edit-duration'),
                seconds: _seconds,
                clock: widget.clock,
                onChanged: (v) => setState(() => _seconds = v),
              )
            else
              ValueStepper(
                valueKey: const Key('edit-reps'),
                valueText: _reps?.toString(),
                unit: 'tekrar',
                noun: 'tekrarı',
                onStep: (d) => setState(() => _reps = nextReps(_reps, d)),
                onValueTap: () async {
                  final v = await showValueEntry<int>(
                    context,
                    title: 'Tekrar',
                    label: 'Tekrar sayısı',
                    initial: _reps?.toString() ?? '',
                    parse: parseRepsInput,
                  );
                  if (v != null && mounted) setState(() => _reps = v);
                },
              ),
            const SizedBox(height: 16),
            MfButton(label: 'Kaydet', onPressed: _valid ? _save : null),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _delete,
              style: TextButton.styleFrom(
                foregroundColor: t.danger,
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('Seti sil'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 150 ms gecikmeli hareket araması: önceki sonuçları korur, eski isteklerin
/// geç gelen yanıtlarını yok sayar.
class ExerciseSearchController extends ChangeNotifier {
  ExerciseSearchController(this._runSearch);

  final Future<List<ExerciseOption>> Function(String query) _runSearch;

  Timer? _debounce;
  int _requestId = 0;
  String? _activeQuery;
  bool _loading = false;
  bool _hasError = false;
  List<ExerciseOption>? _results;
  bool _disposed = false;

  String? get activeQuery => _activeQuery;
  bool get loading => _loading;
  bool get hasError => _hasError;
  List<ExerciseOption>? get results => _results;

  void onQueryChanged(String raw) {
    final q = raw.trim();
    if (q.isEmpty) {
      clear();
      return;
    }
    if (q == _activeQuery && (_loading || _results != null)) {
      return;
    }
    _debounce?.cancel();
    final requestId = ++_requestId;
    _activeQuery = q;
    _loading = true;
    _hasError = false;
    notifyListeners();
    _debounce = Timer(const Duration(milliseconds: 150), () {
      if (_disposed || requestId != _requestId) return;
      unawaited(_execute(q, requestId));
    });
  }

  void clear() {
    _debounce?.cancel();
    _debounce = null;
    _requestId++;
    if (_activeQuery == null && !_loading && !_hasError && _results == null) {
      return;
    }
    _activeQuery = null;
    _loading = false;
    _hasError = false;
    _results = null;
    notifyListeners();
  }

  Future<void> _execute(String query, int requestId) async {
    try {
      final list = await _runSearch(query);
      if (_disposed || requestId != _requestId) return;
      _results = list;
      _loading = false;
      _hasError = false;
      notifyListeners();
    } catch (_) {
      if (_disposed || requestId != _requestId) return;
      _loading = false;
      _hasError = true;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _debounce = null;
    super.dispose();
  }
}

/// Arama kutusu altındaki sabit 2 dp yükleme göstergesi alanı (titreme yapmaz).
Widget exerciseSearchProgressBar(MfTheme t, bool visible) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: SizedBox(
    height: 2,
    child: visible
        ? LinearProgressIndicator(
            key: const Key('exercise-search-progress'),
            minHeight: 2,
            color: t.accent,
            backgroundColor: t.surfaceMuted,
          )
        : null,
  ),
);

/// Hareket listesi bölüm başlığı (Mono: büyük harf, aralıklı).
Widget exerciseSectionHeader(MfTheme t, String text) {
  final mono = t.family == ThemeFamily.mono;
  return Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        mono ? turkishUpper(text) : text,
        style: TextStyle(
          color: t.textMuted,
          fontSize: mono ? 12 : 13,
          fontWeight: FontWeight.w600,
          letterSpacing: mono ? 1.6 : 0.2,
        ),
      ),
    ),
  );
}

/// Antrenman ortasında hareket arama sayfası; seçilen hareketi döndürür.
class ExerciseSearchPage extends ConsumerStatefulWidget {
  const ExerciseSearchPage({required this.inPlan, super.key});

  /// Zaten listede olan hareketler ("Listede" diye işaretlenir).
  final Set<String> inPlan;

  @override
  ConsumerState<ExerciseSearchPage> createState() => _ExerciseSearchPageState();
}

class _ExerciseSearchPageState extends ConsumerState<ExerciseSearchPage> {
  final _searchCtrl = TextEditingController();
  late final ExerciseSearchController _search;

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

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final recentsAsync = ref.watch(recentExercisesProvider);
    final searching = _search.activeQuery != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hareket ekle'),
        backgroundColor: t.background,
        foregroundColor: t.text,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Hareket ara',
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
            Expanded(child: searching ? _searchBody(t) : _recentsBody(t, recentsAsync)),
          ],
        ),
      ),
    );
  }

  Widget _recentsBody(MfTheme t, AsyncValue<List<ExerciseOption>> recentsAsync) {
    if (recentsAsync.isLoading && !recentsAsync.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    if (recentsAsync.hasError && !recentsAsync.hasValue) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Hareketler yüklenemedi.',
            textAlign: TextAlign.center,
            style: TextStyle(color: t.textMuted, fontSize: 15),
          ),
        ),
      );
    }
    final allRecents = recentsAsync.value ?? const <ExerciseOption>[];
    final recents = [
      for (final e in allRecents)
        if (!widget.inPlan.contains(e.id)) e,
    ];
    if (recents.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Eklemek için hareket ara.',
            textAlign: TextAlign.center,
            style: TextStyle(color: t.textMuted, fontSize: 15),
          ),
        ),
      );
    }
    return ListView(
      children: [exerciseSectionHeader(t, 'Son yaptıkların'), for (final e in recents) _tile(t, e)],
    );
  }

  Widget _searchBody(MfTheme t) {
    if (_search.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Arama yapılamadı.',
            textAlign: TextAlign.center,
            style: TextStyle(color: t.textMuted, fontSize: 15),
          ),
        ),
      );
    }
    final list = _search.results;
    if (list == null) return const SizedBox.shrink();
    if (list.isEmpty) {
      if (_search.loading) return const SizedBox.shrink();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '"${_search.activeQuery}" bulunamadı.',
            textAlign: TextAlign.center,
            style: TextStyle(color: t.textMuted, fontSize: 15),
          ),
        ),
      );
    }
    return ListView.builder(itemCount: list.length, itemBuilder: (_, i) => _tile(t, list[i]));
  }

  Widget _tile(MfTheme t, ExerciseOption e) {
    final has = widget.inPlan.contains(e.id);
    return ListTile(
      minTileHeight: 56,
      title: Text(e.nameTr, style: TextStyle(color: t.text)),
      trailing: has
          ? Text('Listede', style: TextStyle(color: t.textMuted, fontSize: 13))
          : Icon(Icons.add, color: t.text),
      onTap: () => Navigator.of(context).pop(e),
    );
  }
}

/// Tüm hareket listesi (üstteki liste düğmesi); seçilen hareketin kimliğini döndürür.
/// Pencere açıkken sürükleme ya da yukarı/aşağı ile sıralanır; seti olmayanlar çıkarılabilir.
Future<String?> showExerciseList(
  BuildContext context, {
  required List<RailItem> items,
  required Map<String, String> progress,
  required String? currentId,
  required Set<String> removable,
  required Future<void> Function(String id, int newIndex) onMove,
  required Future<void> Function(String id) onRemove,
}) {
  final t = mf(context);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: t.surface,
    builder: (_) => _ExerciseListSheet(
      items: items,
      progress: progress,
      currentId: currentId,
      removable: removable,
      onMove: onMove,
      onRemove: onRemove,
    ),
  );
}

class _ExerciseListSheet extends ConsumerStatefulWidget {
  const _ExerciseListSheet({
    required this.items,
    required this.progress,
    required this.currentId,
    required this.removable,
    required this.onMove,
    required this.onRemove,
  });

  final List<RailItem> items;
  final Map<String, String> progress;
  final String? currentId;
  final Set<String> removable;
  final Future<void> Function(String id, int newIndex) onMove;
  final Future<void> Function(String id) onRemove;

  @override
  ConsumerState<_ExerciseListSheet> createState() => _ExerciseListSheetState();
}

class _ExerciseListSheetState extends ConsumerState<_ExerciseListSheet> {
  bool _popped = false;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    // Son hareket de çıkarılırsa boş pencereyi kapat; odak ekranı boş plan mesajını gösterir.
    ref.listen(activeWorkoutControllerProvider, (prev, next) {
      final prevW = prev?.value;
      final nextW = next.value;
      if (prevW != null && nextW != null && nextW.plan.isEmpty && mounted && !_popped) {
        _popped = true;
        Navigator.of(context).pop();
      }
    });

    final w = ref.watch(activeWorkoutControllerProvider).value;
    final initialNames = {for (final it in widget.items) it.id: it.name};
    final liveItems = w == null
        ? widget.items
        : [
            for (final p in w.plan)
              RailItem(
                id: p.exerciseId,
                name:
                    ref.watch(exerciseInfoProvider(p.exerciseId)).value?.nameTr ??
                    initialNames[p.exerciseId] ??
                    '…',
                complete: w.doneSets(p.exerciseId) >= p.targetSets,
              ),
          ];
    final liveProgress = w == null
        ? widget.progress
        : {for (final p in w.plan) p.exerciseId: '${w.doneSets(p.exerciseId)}/${p.targetSets}'};
    final liveCurrentId = w == null ? widget.currentId : w.currentExerciseId;
    final liveRemovable = w == null
        ? widget.removable
        : {
            for (final p in w.plan)
              if (w.doneSets(p.exerciseId) == 0) p.exerciseId,
          };

    if (liveItems.isEmpty) {
      return const SafeArea(child: SizedBox.shrink());
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: ReorderableListView.builder(
          shrinkWrap: true,
          buildDefaultDragHandles: false,
          itemCount: liveItems.length,
          proxyDecorator: (child, _, _) => Material(elevation: 4, color: t.surface, child: child),
          // onReorderItem, çıkarılan öğe için newIndex'i zaten düzeltilmiş verir.
          onReorderItem: (oldIndex, newIndex) {
            if (newIndex == oldIndex) return;
            unawaited(widget.onMove(liveItems[oldIndex].id, newIndex));
          },
          itemBuilder: (_, i) {
            final it = liveItems[i];
            return _row(
              context,
              t,
              it,
              index: i,
              total: liveItems.length,
              selected: it.id == liveCurrentId,
              canRemove: liveRemovable.contains(it.id),
              progressText: liveProgress[it.id] ?? '',
            );
          },
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    MfTheme t,
    RailItem it, {
    required int index,
    required int total,
    required bool selected,
    required bool canRemove,
    required String progressText,
  }) {
    final isFirst = index == 0;
    final isLast = index == total - 1;
    return Material(
      key: ValueKey('list-item-${it.id}'),
      type: selected ? MaterialType.canvas : MaterialType.transparency,
      color: selected ? t.surfaceMuted : null,
      child: InkWell(
        onTap: () => Navigator.pop(context, it.id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Tooltip(
                    message: '${it.name} sıralamak için sürükle',
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(child: Icon(Icons.drag_handle, color: t.textMuted)),
                    ),
                  ),
                ),
                Icon(
                  it.complete ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                  size: 18,
                  color: it.complete ? t.text : t.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      it.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: t.text,
                        fontSize: 15,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                if (canRemove)
                  IconButton(
                    key: Key('remove-${it.id}'),
                    tooltip: '${it.name} hareketini çıkar',
                    onPressed: () => unawaited(widget.onRemove(it.id)),
                    style: IconButton.styleFrom(
                      foregroundColor: t.textMuted,
                      minimumSize: const Size(48, 48),
                      padding: EdgeInsets.zero,
                    ),
                    icon: const Icon(Icons.close, size: 20),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(progressText, style: TextStyle(color: t.textMuted, fontSize: 13)),
                  ),
                IconButton(
                  key: Key('move-up-${it.id}'),
                  tooltip: '${it.name} hareketini yukarı taşı',
                  onPressed: isFirst ? null : () => unawaited(widget.onMove(it.id, index - 1)),
                  style: IconButton.styleFrom(
                    foregroundColor: t.text,
                    disabledForegroundColor: t.border,
                    minimumSize: const Size(48, 48),
                    padding: EdgeInsets.zero,
                  ),
                  icon: const Icon(Icons.arrow_upward, size: 20),
                ),
                IconButton(
                  key: Key('move-down-${it.id}'),
                  tooltip: '${it.name} hareketini aşağı taşı',
                  onPressed: isLast ? null : () => unawaited(widget.onMove(it.id, index + 1)),
                  style: IconButton.styleFrom(
                    foregroundColor: t.text,
                    disabledForegroundColor: t.border,
                    minimumSize: const Size(48, 48),
                    padding: EdgeInsets.zero,
                  ),
                  icon: const Icon(Icons.arrow_downward, size: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Antrenmanı bitir / devam" sorusu; "Bitir" seçilirse true.
Future<bool> showFinishDialog(BuildContext context, {required int setCount}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Antrenmanı bitir?'),
        content: Text(
          setCount == 0
              ? 'Henüz set yok. Bitirirsen antrenman kaydedilmez.'
              : '$setCount set tamamlandı. Bitirirsen antrenman kaydedilir.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Devam et')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Bitir')),
        ],
      ),
    ) ??
    false;
