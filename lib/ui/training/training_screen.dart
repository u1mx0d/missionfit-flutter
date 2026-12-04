import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/active_workout_controller.dart';
import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../app/workout_providers.dart';
import '../../domain/active_workout.dart';
import '../../domain/body_map.dart';
import '../../domain/date_labels.dart';
import '../../domain/dates.dart';
import '../../domain/feedback.dart' show regionLabels;
import '../../domain/format.dart';
import '../../domain/muscle_coverage.dart';
import '../../domain/turkish_text.dart';
import '../../domain/week.dart';
import '../components/body_map/body_map.dart';
import '../components/dot_grid.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';
import 'body_map_legend.dart';
import 'focus_widgets.dart' show FocusCta;
import 'stale_workout.dart';
import 'start_workout_screen.dart' show startOrResume;
import 'template_sheet.dart';

/// Bölgenin ekranda görünen adı: "göğüs" → "Göğüs".
String regionTitle(BodyRegion r) {
  final s = regionLabels[r]!;
  return turkishUpper(s.substring(0, 1)) + s.substring(1);
}

/// Antrenman sekmesi: üstte süren antrenman kartı veya başlat bloğu (başla, son
/// antrenmanı tekrarla, hazır programlar), ardından haftanın maketi ve bölge listesi,
/// sayfa altında son 3 antrenman.
class TrainingScreen extends ConsumerStatefulWidget {
  const TrainingScreen({super.key});

  @override
  ConsumerState<TrainingScreen> createState() => _TrainingScreenState();
}

class _TrainingScreenState extends ConsumerState<TrainingScreen> {
  static const _bodyMapHintSeenKey = 'bodyMapHintSeen';

  /// Açık (ve maket üzerinde seçili) bölge: liste satırı ya da maket dokunuşuyla.
  BodyRegion? _open;

  /// Bölge içinde tek seçili kas (maket dokunuşu ya da açık bölgedeki kas satırı);
  /// null iken bölgenin bütün kasları seçilidir.
  String? _muscle;
  bool _busy = false;
  late bool _hintSeen;

  @override
  void initState() {
    super.initState();
    _hintSeen = ref.read(sharedPreferencesProvider).getBool(_bodyMapHintSeenKey) ?? false;
  }

  // BodyMap henüz döndürme geri çağırması sunmadığından ipucu kas/bölge dokunuşunda gizlenir.
  void _markHintSeen() {
    if (_hintSeen) return;
    setState(() => _hintSeen = true);
    unawaited(ref.read(sharedPreferencesProvider).setBool(_bodyMapHintSeenKey, true));
  }

  Future<void> _start(
    Future<List<PlannedExercise>> Function() plan, {
    String? templateId,
    String? name,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await startOrResume(context, ref, plan, templateId: templateId, name: name);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openTemplates() async {
    final tpl = await showTemplatesSheet(context);
    if (tpl != null && mounted) {
      await _start(
        () => ref.read(workoutQueriesProvider).templatePlan(tpl.id),
        templateId: tpl.id,
        name: tpl.nameTr,
      );
    }
  }

  /// "Devam et": 24 saatten eskiyse önce "Bitir mi, sil mi?" sorulur.
  Future<void> _resume(ActiveWorkout w) async {
    final r = await resolveStaleWorkout(context, ref, w);
    if (r == StaleOutcome.fresh && mounted) context.go('/antrenman/odak');
  }

  void _clearSelection() => setState(() {
    _open = null;
    _muscle = null;
  });

  /// Bölge satırı: açar ve bölgenin bütün kaslarını seçer; açık satıra dokunuş kapatır.
  void _toggle(BodyRegion r) {
    _markHintSeen();
    if (_open == r) return _clearSelection();
    setState(() {
      _open = r;
      _muscle = null;
    });
  }

  /// Maketteki kas: bölgesini açar ve yalnız o kası seçer; seçili kasa dokunuş kapatır.
  void _onMuscleTap(String slug, List<MuscleGroupOption> groups) {
    _markHintSeen();
    if (_muscle == slug) return _clearSelection();
    final g = groups.where((x) => x.slug == slug).firstOrNull;
    if (g == null) return;
    setState(() {
      _open = g.region;
      _muscle = slug;
    });
  }

  /// Açık bölgedeki kas satırı: o kası seçer; seçili kasa dokunuş bölgenin tamamına döner.
  void _onDetailMuscleTap(String slug) {
    _markHintSeen();
    setState(() => _muscle = _muscle == slug ? null : slug);
  }

  /// Maket üzerinde seçili kaslar ve ekran okuyucudaki adı.
  (Set<String>, String?) _selection(List<MuscleGroupOption> groups) {
    final open = _open;
    if (open == null) return (const {}, null);
    final muscle = _muscle;
    if (muscle != null) {
      final name = groups.where((g) => g.slug == muscle).firstOrNull?.nameTr;
      return ({muscle}, name);
    }
    return (
      {
        for (final g in groups)
          if (g.region == open && bodyMapMuscles.contains(g.slug)) g.slug,
      },
      regionTitle(open),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final active = ref.watch(activeWorkoutControllerProvider).value;
    final recents = ref.watch(recentWorkoutsProvider);
    final weekAsync = ref.watch(weeklyBodyMapProvider);
    final groupsAsync = ref.watch(muscleGroupsProvider);
    // Veri gelene kadar düzen aynı kalır, sayıların yerinde "–" durur (boş hafta gösterilmez).
    final ready = weekAsync.hasValue && groupsAsync.hasValue;
    final failed = !ready && (weekAsync.hasError || groupsAsync.hasError);
    final week = weekAsync.value ?? WeeklyBodyMap.empty;
    final groups = groupsAsync.value ?? const <MuscleGroupOption>[];
    final today = ref.watch(todayProvider.select((x) => x.date));
    final zone = ref.watch(profileProvider.select((p) => p.value?.timezone)) ?? defaultTimeZone;
    final weekStartsOn =
        ref.watch(profileProvider.select((p) => p.value?.weekStartsOn)) ?? WeekStartsOn.monday;
    final window = weekWindowForDate(today, weekStartsOn);
    // Hafta yüklenmeden liste satırları açılmaz; seçim de maket üzerinde gösterilmez.
    final (selected, selectedName) = ready ? _selection(groups) : (const <String>{}, null);
    final lastRecent = recents.value?.firstOrNull;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                if (active != null)
                  _ResumeCard(workout: active, onResume: () => _resume(active))
                else
                  _StartBlock(
                    lastWorkout: lastRecent,
                    when: lastRecent == null ? null : _recentDayLabel(lastRecent, zone, today),
                    onStart: () => context.push('/antrenman/basla'),
                    onRepeat: lastRecent == null
                        ? null
                        : () => _start(
                            () => ref.read(planForExercisesProvider)(lastRecent.exerciseIds),
                            name: lastRecent.name,
                          ),
                    onOpenTemplates: _openTemplates,
                  ),
                const SizedBox(height: 20),
                _WeekHeader(
                  week: ready ? week : null,
                  range: formatDayRange(window.start, window.end),
                ),
                if (failed)
                  _RetryLine(
                    text: 'Haftalık veriler yüklenemedi.',
                    onRetry: () {
                      ref.invalidate(weeklyBodyMapProvider);
                      ref.invalidate(muscleGroupsProvider);
                    },
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  // Maket ekranın ~%55'i: figür kas ayrıntısı seçilecek kadar büyük.
                  height: (MediaQuery.sizeOf(context).height * 0.55).clamp(360.0, 520.0),
                  child: Center(
                    child: BodyMap(
                      levels: week.levels,
                      onRegionTap: (slug) => _onMuscleTap(slug, groups),
                      onBackgroundTap: _open == null ? null : _clearSelection,
                      selectedRegions: selected,
                      selectedName: selectedName,
                      semanticLabel: 'Bu hafta çalışılan kaslar, 3 boyutlu maket',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const BodyMapLegend(),
                if (!_hintSeen) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Çevirmek için sürükle · kasa dokun',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: t.textMuted, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                _RegionList(
                  week: ready ? week : null,
                  groups: groups,
                  open: _open,
                  selectedMuscle: _muscle,
                  today: today,
                  onToggle: _toggle,
                  onMuscleTap: _onDetailMuscleTap,
                ),
                const SizedBox(height: 28),
                _Recents(
                  today: today,
                  zone: zone,
                  recents: recents,
                  onRepeat: (r) =>
                      _start(() => ref.read(planForExercisesProvider)(r.exerciseIds), name: r.name),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

bool _isMono(MfTheme t) => t.family == ThemeFamily.mono;

/// Bölüm başlığı (Mono: büyük harf, aralıklı).
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.trailing});
  final String text;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = _isMono(t);
    final style = TextStyle(
      color: t.textMuted,
      fontSize: mono ? 12 : 13,
      fontWeight: FontWeight.w600,
      letterSpacing: mono ? 1.6 : 0.2,
    );
    return Semantics(
      header: true,
      child: Wrap(
        spacing: 8,
        children: [
          Text(mono ? turkishUpper(text) : text, style: style),
          if (trailing != null)
            Text(
              mono ? '· ${turkishUpper(trailing!)}' : '· $trailing',
              style: style.copyWith(fontWeight: FontWeight.w400),
            ),
        ],
      ),
    );
  }
}

/// Süren antrenman yokken en üstteki başlat bloğu: yeni antrenman, son antrenmanı
/// tek dokunuşla tekrarlama (varsa) ve hazır programlar penceresini açma satırı.
class _StartBlock extends StatelessWidget {
  const _StartBlock({
    required this.lastWorkout,
    required this.when,
    required this.onStart,
    required this.onRepeat,
    required this.onOpenTemplates,
  });

  final RecentWorkout? lastWorkout;
  final String? when;
  final VoidCallback onStart;
  final VoidCallback? onRepeat;
  final VoidCallback onOpenTemplates;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final last = lastWorkout;
    return MfCard(
      key: const Key('start-block'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FocusCta(label: 'Antrenmana başla', onPressed: onStart),
          if (last != null && when != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('repeat-last'),
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: t.border)),
              ),
              child: Row(
                children: [
                  Icon(Icons.replay_rounded, size: 18, color: t.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${last.name} · ${last.exerciseIds.length} hareket · $when',
                      style: TextStyle(color: t.text, fontSize: 14, fontWeight: FontWeight.w500),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    enabled: last.exerciseIds.isNotEmpty,
                    label: 'Son antrenmanı tekrarla: ${last.name}',
                    excludeSemantics: true,
                    child: OutlinedButton(
                      onPressed: last.exerciseIds.isEmpty ? null : onRepeat,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        foregroundColor: t.text,
                        side: BorderSide(color: t.border),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Tekrarla'),
                    ),
                  ),
                ],
              ),
            ),
          ] else
            const SizedBox(height: 6),
          Semantics(
            button: true,
            label: 'Hazır programlar, listeyi aç',
            excludeSemantics: true,
            child: InkWell(
              key: const Key('open-templates'),
              onTap: onOpenTemplates,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Icon(Icons.view_list_rounded, size: 18, color: t.textMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Hazır programlar',
                        style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: t.textMuted),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResumeCard extends StatelessWidget {
  const _ResumeCard({required this.workout, required this.onResume});
  final ActiveWorkout workout;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = _isMono(t);
    final n = workout.sets.length;
    final m = workout.plan.length;
    return MfCard(
      key: const Key('resume-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            mono ? turkishUpper('Süren antrenman') : 'Süren antrenman',
            style: TextStyle(
              color: t.text,
              fontFamily: t.displayFont,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: mono ? 0.6 : 0,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$m hareket · $n set tamamlandı',
            style: TextStyle(color: t.textMuted, fontSize: 14),
          ),
          const SizedBox(height: 12),
          FocusCta(label: 'Devam et', onPressed: onResume),
        ],
      ),
    );
  }
}

class _WeekHeader extends StatelessWidget {
  const _WeekHeader({required this.week, required this.range});

  /// null: yükleniyor.
  final WeeklyBodyMap? week;
  final String range;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = _isMono(t);
    // 14 bölgeden (maketteki kaslar) kaçı bu hafta çalışıldı.
    final w = week;
    final worked = w == null ? '–' : '${w.musclesWorked}';
    final sets = w == null ? '–' : '${w.totalSets}';
    final total = bodyMapMuscles.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle('Bu hafta', trailing: range),
        const SizedBox(height: 6),
        Semantics(
          label: w == null
              ? 'Bu haftanın verileri yükleniyor'
              : '$total bölgeden $worked bölge çalışıldı, $sets set',
          excludeSemantics: true,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            children: [
              Text(
                '$worked/$total',
                style: TextStyle(
                  color: t.text,
                  fontFamily: mono ? t.numberFont : t.displayFont,
                  fontSize: 40,
                  height: 1,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'bölge · $sets set',
                  style: TextStyle(color: t.textMuted, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 6 üst bölge, set sayılarıyla. Satıra dokununca altında kasları ve son çalışma açılır.
class _RegionList extends StatelessWidget {
  const _RegionList({
    required this.week,
    required this.groups,
    required this.open,
    required this.selectedMuscle,
    required this.today,
    required this.onToggle,
    required this.onMuscleTap,
  });

  /// null: yükleniyor (satırlar yerinde, sayılar "–", dokunulmaz).
  final WeeklyBodyMap? week;
  final List<MuscleGroupOption> groups;
  final BodyRegion? open;
  final String? selectedMuscle;
  final LocalDate today;
  final ValueChanged<BodyRegion> onToggle;
  final ValueChanged<String> onMuscleTap;

  double? _sets(BodyRegion r) => week == null
      ? null
      : [
          for (final g in groups)
            if (g.region == r) week!.muscleSets[g.slug] ?? 0,
        ].fold<double>(0, (a, b) => a + b);

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final r in BodyRegion.values)
        _RegionRow(
          key: Key('region-${r.name}'),
          title: regionTitle(r),
          sets: _sets(r),
          open: week != null && open == r,
          onTap: week == null ? null : () => onToggle(r),
        ),
    ];
    final detail = open == null || week == null
        ? null
        : _RegionDetail(
            key: Key('region-detail-${open!.name}'),
            muscles: [
              for (final g in groups)
                if (g.region == open) g,
            ],
            week: week!,
            today: today,
            selected: selectedMuscle,
            onTap: onMuscleTap,
          );
    return LayoutBuilder(
      builder: (context, c) {
        // Büyük yazıda ya da dar ekranda tek sütun.
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final twoCols = c.maxWidth >= 300 && scale <= 1.3;
        final children = <Widget>[];
        if (twoCols) {
          for (var i = 0; i < rows.length; i += 2) {
            children.add(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: rows[i]),
                  const SizedBox(width: 14),
                  Expanded(child: rows[i + 1]),
                ],
              ),
            );
          }
        } else {
          children.addAll(rows);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...children,
            AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: detail ?? const SizedBox(width: double.infinity),
            ),
          ],
        );
      },
    );
  }
}

class _RegionRow extends StatelessWidget {
  const _RegionRow({
    required this.title,
    required this.sets,
    required this.open,
    required this.onTap,
    super.key,
  });
  final String title;

  /// null: yükleniyor.
  final double? sets;
  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = _isMono(t);
    final value = sets;
    final zero = value == null || value <= 0;
    final color = zero ? t.textMuted : t.text;
    final shown = value == null ? '–' : formatAmount(value);
    return Semantics(
      button: true,
      expanded: open,
      label: value == null ? '$title, yükleniyor' : '$title, $shown set',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: open ? t.accent : t.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontSize: 15,
                    fontWeight: open ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              Text(
                shown,
                style: TextStyle(
                  color: color,
                  fontFamily: mono ? t.numberFont : null,
                  fontSize: mono ? 16 : 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: t.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _RegionDetail extends StatelessWidget {
  const _RegionDetail({
    required this.muscles,
    required this.week,
    required this.today,
    required this.selected,
    required this.onTap,
    super.key,
  });
  final List<MuscleGroupOption> muscles;
  final WeeklyBodyMap week;
  final LocalDate today;

  /// Maket üzerinde tek başına seçili kas (null: bölgenin tamamı).
  final String? selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = _isMono(t);
    LocalDate? last;
    for (final m in muscles) {
      final d = week.lastWorked[m.slug];
      if (d != null && (last == null || d.compareTo(last) > 0)) last = d;
    }
    final lastText = last == null
        ? 'Bu hafta çalışılmadı'
        : 'Son çalışma: ${daysAgoLabel(last, today)}';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: MfCard(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(lastText, style: TextStyle(color: t.text, fontSize: 14)),
            ),
            const SizedBox(height: 2),
            for (final m in muscles) _muscleRow(t, mono, m),
          ],
        ),
      ),
    );
  }

  Widget _muscleRow(MfTheme t, bool mono, MuscleGroupOption m) {
    final sets = week.muscleSets[m.slug] ?? 0;
    final on = selected == m.slug;
    final color = sets > 0 || on ? t.text : t.textMuted;
    final weight = on ? FontWeight.w700 : FontWeight.w400;
    return Semantics(
      button: true,
      selected: on,
      label: '${m.nameTr}, ${formatAmount(sets)} set. Maket üzerinde göster',
      excludeSemantics: true,
      child: InkWell(
        key: Key('muscle-${m.slug}'),
        onTap: () => onTap(m.slug),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              // Seçim yalnız renkle değil: işaret ve kalın yazı.
              Icon(
                on ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 16,
                color: on ? t.accent : t.textMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  m.nameTr,
                  style: TextStyle(color: color, fontSize: 14, fontWeight: weight),
                ),
              ),
              Text(
                formatAmount(sets),
                style: TextStyle(
                  color: color,
                  fontFamily: mono ? t.numberFont : null,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _recentDayLabel(RecentWorkout workout, String zone, LocalDate today) =>
    daysAgoLabel(localDateInZone(workout.startedAt, zone), today);

class _Recents extends ConsumerWidget {
  const _Recents({
    required this.today,
    required this.zone,
    required this.recents,
    required this.onRepeat,
  });

  final LocalDate today;
  final String zone;
  final AsyncValue<List<RecentWorkout>> recents;
  final ValueChanged<RecentWorkout> onRepeat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final list = recents.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('Son antrenmanlar'),
        const SizedBox(height: 8),
        if (list == null && recents.isLoading)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (list == null && recents.hasError)
          _RetryLine(
            text: 'Son antrenmanlar yüklenemedi.',
            onRetry: () => ref.invalidate(recentWorkoutsProvider),
          )
        else if (list == null || list.isEmpty)
          Text(
            'Henüz tamamlanan antrenman yok.',
            style: TextStyle(color: t.textMuted, fontSize: 14),
          )
        else
          for (final r in list)
            _RecentRow(
              workout: r,
              when: _capitalize(_recentDayLabel(r, zone, today)),
              onRepeat: () => onRepeat(r),
            ),
      ],
    );
  }
}

String _capitalize(String s) => s.isEmpty ? s : turkishUpper(s.substring(0, 1)) + s.substring(1);

class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.workout, required this.when, required this.onRepeat});
  final RecentWorkout workout;
  final String when;
  final VoidCallback onRepeat;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final meta = '$when · ${workout.exerciseIds.length} hareket · ${workout.setCount} set';
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  workout.name,
                  style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(meta, style: TextStyle(color: t.textMuted, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: '${workout.name} antrenmanını tekrarla',
            excludeSemantics: true,
            child: OutlinedButton(
              onPressed: workout.exerciseIds.isEmpty ? null : onRepeat,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: t.text,
                side: BorderSide(color: t.border),
                shape: const StadiumBorder(),
              ),
              child: const Text('Tekrarla'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Hata metni ve "Tekrar dene".
class _RetryLine extends StatelessWidget {
  const _RetryLine({required this.text, required this.onRetry});
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(text, style: TextStyle(color: t.textMuted, fontSize: 14)),
        ),
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: t.text),
          child: const Text('Tekrar dene'),
        ),
      ],
    );
  }
}
