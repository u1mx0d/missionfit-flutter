import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/auto_task_sync.dart';
import '../../app/profile_controller.dart';
import '../../app/task_providers.dart';
import '../../app/today_provider.dart';
import '../../domain/date_labels.dart';
import '../../domain/dates.dart';
import '../../domain/streak.dart';
import '../../domain/tasks.dart';
import '../../domain/turkish_text.dart';
import '../../domain/week.dart';
import '../components/dot_grid.dart';
import '../components/mf_button.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';
import 'task_edit_sheet.dart';
import 'task_row.dart';

String _autoExplanation(AutoKind kind) => switch (kind) {
  AutoKind.workout => 'Bugün bir antrenman bitirince kendiliğinden tamamlanır.',
  AutoKind.meals => 'Bugün kahvaltı, öğle ve akşam öğünlerini kaydedince kendiliğinden tamamlanır.',
  AutoKind.protein => 'Bugünkü protein hedefine ulaşınca kendiliğinden tamamlanır.',
  AutoKind.weighIn => 'Bu hafta tartı kaydı girince kendiliğinden tamamlanır.',
};

String _categoryKey(String raw) => switch (raw.trim().toLowerCase()) {
  'hareket' => 'hareket',
  'beslenme' => 'beslenme',
  'zihin' || 'uyku' || 'zihin_uyku' || 'zihin-uyku' || 'zihin ve uyku' => 'zihin',
  'saglik' || 'sağlık' => 'saglik',
  _ => raw.trim().toLowerCase(),
};

String _categoryLabel(String key) => switch (key) {
  'hareket' => 'Hareket',
  'beslenme' => 'Beslenme',
  'zihin' => 'Zihin ve uyku',
  'saglik' => 'Sağlık',
  _ => key.isEmpty ? 'Diğer' : turkishUpper(key.substring(0, 1)) + key.substring(1),
};

String _remainingLabel(int minutesDiff) {
  if (minutesDiff <= 0) return 'şimdi';
  final h = minutesDiff ~/ 60;
  final m = minutesDiff % 60;
  if (h > 0 && m > 0) return '$h sa $m dk sonra';
  if (h > 0) return '$h sa sonra';
  return '$m dk sonra';
}

/// Görevler sekmesi: özet/seri kartı, sıradaki görev, saate göre gruplanmış
/// günlük liste, haftalık bakış ve boş durumda hızlı başla önerileri.
class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  bool _pausedExpanded = false;
  bool _creatingDefault = false;
  LocalDate? _trackedDate;
  bool _wasAllDone = false;
  LocalDate? _celebratedDate;

  void _showFloatingSnackBar(BuildContext context, String message) {
    final bottomGap = MediaQuery.paddingOf(context).bottom + 12;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 4),
          persist: false,
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, bottomGap),
        ),
      );
  }

  Future<void> _createFromDefault(DefaultTaskOption option, LocalDate todayDate) async {
    if (_creatingDefault) return;
    setState(() => _creatingDefault = true);
    try {
      await ref
          .read(taskRepositoryProvider)
          .create(
            title: option.titleTr,
            time: option.suggestedTime,
            repeat: option.repeatRule,
            startDate: todayDate,
            defaultTaskId: option.id,
          );
    } catch (_) {
      if (mounted) _showFloatingSnackBar(context, 'Görev eklenemedi. Tekrar dene.');
    } finally {
      if (mounted) setState(() => _creatingDefault = false);
    }
  }

  Future<void> _onRowTap(
    TaskItem item,
    TaskOccurrence occ,
    LocalDate todayDate, {
    required int scheduledToday,
    required int doneToday,
  }) async {
    final autoKind = autoKindForSlug(item.defaultSlug);
    if (autoKind != null) {
      _showFloatingSnackBar(context, _autoExplanation(autoKind));
      return;
    }

    final nextCompleted = !occ.completed;
    final nextDoneCount = nextCompleted ? doneToday + 1 : doneToday - 1;
    final completesDay =
        nextCompleted &&
        scheduledToday > 0 &&
        nextDoneCount == scheduledToday &&
        dayCounts(scheduled: scheduledToday, completed: nextDoneCount);

    if (completesDay && _celebratedDate != todayDate) {
      _celebratedDate = todayDate;
      unawaited(HapticFeedback.mediumImpact());
    } else {
      unawaited(HapticFeedback.lightImpact());
    }

    try {
      await ref
          .read(taskRepositoryProvider)
          .setCompleted(item.def.id, todayDate, completed: nextCompleted);
    } catch (_) {
      if (mounted) _showFloatingSnackBar(context, 'İşlem yapılamadı. Tekrar dene.');
    }
  }

  Future<void> _showRowMenu(
    BuildContext context,
    TaskItem item,
    TaskOccurrence? occ,
    LocalDate todayDate,
  ) async {
    final isAuto = autoKindForSlug(item.defaultSlug) != null;
    final completed = occ?.completed ?? false;
    final prefs = ref.read(sharedPreferencesProvider);
    final isManualAuto =
        isAuto && (prefs.getBool(autoTaskManualKey(item.def.id, todayDate)) ?? false);

    final action = await showModalBottomSheet<_TaskMenuAction>(
      context: context,
      // Kök navigatörde: kabuğun yüzen alt barı pencereyi örtmesin.
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: mf(context).surface,
      builder: (ctx) {
        final t = mf(ctx);
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  child: Text(
                    item.def.title,
                    style: TextStyle(
                      color: t.text,
                      fontFamily: t.displayFont,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _MenuTile(
                  icon: Icons.edit_outlined,
                  label: 'Düzenle',
                  onTap: () => Navigator.of(ctx).pop(_TaskMenuAction.edit),
                ),
                _MenuTile(
                  icon: item.def.isActive
                      ? Icons.pause_circle_outline_rounded
                      : Icons.play_circle_outline_rounded,
                  label: item.def.isActive ? 'Durdur' : 'Devam ettir',
                  onTap: () => Navigator.of(ctx).pop(_TaskMenuAction.toggleActive),
                ),
                if (isAuto && item.def.isActive && !completed)
                  _MenuTile(
                    icon: Icons.check_circle_outline_rounded,
                    label: 'Bugün elle tamamla',
                    onTap: () => Navigator.of(ctx).pop(_TaskMenuAction.markManual),
                  )
                else if (isAuto && item.def.isActive && completed && isManualAuto)
                  _MenuTile(
                    icon: Icons.undo_rounded,
                    label: 'Bugünkü işareti kaldır',
                    onTap: () => Navigator.of(ctx).pop(_TaskMenuAction.unmarkManual),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || action == null) return;
    final repo = ref.read(taskRepositoryProvider);

    try {
      switch (action) {
        case _TaskMenuAction.edit:
          if (context.mounted) await showTaskEditSheet(context, existing: item);
        case _TaskMenuAction.toggleActive:
          await repo.setActive(item.def.id, active: !item.def.isActive);
        case _TaskMenuAction.markManual:
          await AutoTaskSync.markManual(prefs, repo, item.def.id, todayDate);
        case _TaskMenuAction.unmarkManual:
          // Elle tamamlanan otomatik görevin işareti kaldırılınca yerel işaret de silinir.
          await prefs.remove(autoTaskManualKey(item.def.id, todayDate));
          await repo.setCompleted(item.def.id, todayDate, completed: false);
      }
    } catch (_) {
      if (context.mounted) _showFloatingSnackBar(context, 'İşlem yapılamadı. Tekrar dene.');
    }
  }

  Future<void> _setActive(String id, {required bool active}) async {
    try {
      await ref.read(taskRepositoryProvider).setActive(id, active: active);
    } catch (_) {
      if (mounted) _showFloatingSnackBar(context, 'İşlem yapılamadı. Tekrar dene.');
    }
  }

  void _syncDayDoneTransition({required LocalDate todayDate, required bool allDone}) {
    if (_trackedDate != todayDate) {
      _trackedDate = todayDate;
      _wasAllDone = allDone;
      return;
    }
    if (!_wasAllDone && allDone && _celebratedDate != todayDate) {
      _celebratedDate = todayDate;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(HapticFeedback.mediumImpact());
      });
    }
    _wasAllDone = allDone;
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final today = ref.watch(todayProvider);
    final profile = ref.watch(profileProvider).value;
    final weekStartsOn = profile?.weekStartsOn ?? WeekStartsOn.monday;

    final tasksAsync = ref.watch(tasksProvider);
    final completionsAsync = ref.watch(taskCompletionsProvider);

    final loading =
        (tasksAsync.isLoading && !tasksAsync.hasValue) ||
        (completionsAsync.isLoading && !completionsAsync.hasValue);
    final failed =
        !loading &&
        ((tasksAsync.hasError && !tasksAsync.hasValue) ||
            (completionsAsync.hasError && !completionsAsync.hasValue));

    final tasks = tasksAsync.value ?? const <TaskItem>[];
    final completions = completionsAsync.value ?? const <TaskCompletion>[];

    final header = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                mono ? turkishUpper('Görevler') : 'Görevler',
                style: TextStyle(
                  color: t.text,
                  fontFamily: t.displayFont,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: mono ? 2.0 : 0,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                mono ? turkishUpper(formatTurkishDate(today.date)) : formatTurkishDate(today.date),
                style: TextStyle(color: t.textMuted, fontSize: 12, letterSpacing: mono ? 1.5 : 0.2),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        IconButton(
          key: const Key('add-task'),
          tooltip: 'Görev ekle',
          onPressed: () => unawaited(showTaskEditSheet(context)),
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: t.surface,
            foregroundColor: t.text,
            side: BorderSide(color: t.border),
            shape: const CircleBorder(),
          ),
          icon: const Icon(Icons.add),
        ),
      ],
    );

    final List<Widget> bodyItems;
    if (loading) {
      bodyItems = const [SizedBox(height: 16), _TasksSkeleton(key: Key('tasks-skeleton'))];
    } else if (failed) {
      bodyItems = [
        const SizedBox(height: 20),
        _RetryLine(
          text: 'Görevler yüklenemedi.',
          onRetry: () {
            ref.invalidate(tasksProvider);
            ref.invalidate(taskCompletionsProvider);
          },
        ),
      ];
    } else if (tasks.isEmpty) {
      final defaultsAsync = ref.watch(defaultTasksProvider);
      bodyItems = [
        const SizedBox(height: 18),
        _EmptyState(
          key: const Key('tasks-empty'),
          defaultsAsync: defaultsAsync,
          onTapChip: (opt) => unawaited(_createFromDefault(opt, today.date)),
          onAddOwn: () => unawaited(showTaskEditSheet(context)),
        ),
      ];
    } else {
      final defs = [for (final item in tasks) item.def];
      final itemsById = {for (final item in tasks) item.def.id: item};
      final doneSet = completionSet(completions);
      final todayOccurrences = tasksForDate(defs, completions, today.date, (
        today: today.date,
        minutes: today.minutes,
      ));
      final scheduled = todayOccurrences.length;
      final doneCount = todayOccurrences.where((o) => o.completed).length;
      final streak = taskStreak(defs, completions, today.date);
      final allDone = scheduled > 0 && doneCount == scheduled && streak.neededToday == 0;
      _syncDayDoneTransition(todayDate: today.date, allDone: allDone);

      final thisWeek = weekWindowForDate(today.date, weekStartsOn);
      final lastWeek = weekWindowForDate(addDays(thisWeek.start, -7), weekStartsOn);
      final thisRate = weeklyCompletionRate(defs, completions, thisWeek, today.date);
      final prevRate = weeklyCompletionRate(defs, completions, lastWeek, today.date);
      final missed = mostMissed(defs, completions, thisWeek, today.date);
      final mostMissedTitle = missed == null ? null : itemsById[missed.taskId]?.def.title;

      final next = nextUp(todayOccurrences, today.minutes);
      final nextItem = next == null ? null : itemsById[next.taskId];

      final groups = _groupOccurrences(todayOccurrences);
      final pausedTasks = [
        for (final item in tasks)
          if (!item.def.isActive) item,
      ];

      bodyItems = [
        const SizedBox(height: 16),
        _SummaryCard(
          key: const Key('task-summary'),
          doneCount: doneCount,
          scheduled: scheduled,
          streak: streak,
          allDone: allDone,
          mostMissedTitle: mostMissedTitle,
        ),
        if (next != null && nextItem != null) ...[
          const SizedBox(height: 16),
          _NextUpCard(
            key: const Key('next-up'),
            occurrence: next,
            nowMinutes: today.minutes,
            isAuto: autoKindForSlug(nextItem.defaultSlug) != null,
          ),
        ],
        if (groups.isEmpty) ...[
          const SizedBox(height: 20),
          Text('Bugün için planlı görev yok.', style: TextStyle(color: t.textMuted, fontSize: 14)),
        ] else
          for (final g in groups) ...[
            const SizedBox(height: 18),
            _GroupTitle(g.label),
            const SizedBox(height: 8),
            for (var i = 0; i < g.items.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              Builder(
                builder: (_) {
                  final occ = g.items[i];
                  final item = itemsById[occ.taskId]!;
                  final isAuto = autoKindForSlug(item.defaultSlug) != null;
                  final progress = isAuto ? ref.watch(autoTaskProgressProvider(item.def.id)) : null;
                  return TaskRow(
                    key: Key('task-${item.def.id}'),
                    item: item,
                    occurrence: occ,
                    last7Days: lastDays(item.def, doneSet, today.date),
                    autoProgress: progress,
                    onTap: () => unawaited(
                      _onRowTap(
                        item,
                        occ,
                        today.date,
                        scheduledToday: scheduled,
                        doneToday: doneCount,
                      ),
                    ),
                    onLongPress: () => unawaited(_showRowMenu(context, item, occ, today.date)),
                  );
                },
              ),
            ],
          ],
        const SizedBox(height: 18),
        _WeeklySummaryRow(
          key: const Key('weekly-summary-row'),
          thisRate: thisRate.rate,
          prevRate: prevRate.rate,
          onTap: () => unawaited(
            _showWeeklySheet(
              context,
              defs: defs,
              completions: completions,
              week: thisWeek,
              todayDate: today.date,
              missed: missed,
            ),
          ),
        ),
        if (pausedTasks.isNotEmpty) ...[
          const SizedBox(height: 8),
          _PausedSection(
            tasks: pausedTasks,
            expanded: _pausedExpanded,
            onToggle: () => setState(() => _pausedExpanded = !_pausedExpanded),
            onEdit: (item) => unawaited(showTaskEditSheet(context, existing: item)),
            onResume: (item) => unawaited(_setActive(item.def.id, active: true)),
          ),
        ],
      ];
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [header, ...bodyItems],
            ),
          ),
        ),
      ),
    );
  }

  List<_OccurrenceGroup> _groupOccurrences(List<TaskOccurrence> list) {
    final morning = <TaskOccurrence>[];
    final afternoon = <TaskOccurrence>[];
    final evening = <TaskOccurrence>[];
    final untimed = <TaskOccurrence>[];

    for (final occ in list) {
      final m = occ.minutes;
      if (m == null) {
        untimed.add(occ);
      } else if (m < 12 * 60) {
        morning.add(occ);
      } else if (m < 18 * 60) {
        afternoon.add(occ);
      } else {
        evening.add(occ);
      }
    }

    return [
      if (morning.isNotEmpty) _OccurrenceGroup('Sabah', morning),
      if (afternoon.isNotEmpty) _OccurrenceGroup('Öğleden sonra', afternoon),
      if (evening.isNotEmpty) _OccurrenceGroup('Akşam', evening),
      if (untimed.isNotEmpty) _OccurrenceGroup('Saatsiz', untimed),
    ];
  }

  Future<void> _showWeeklySheet(
    BuildContext context, {
    required List<TaskDef> defs,
    required List<TaskCompletion> completions,
    required WeekWindow week,
    required LocalDate todayDate,
    required ({String taskId, int done, int scheduled})? missed,
  }) {
    final last = todayDate.compareTo(week.end) < 0 ? todayDate : week.end;
    final dates = last.compareTo(week.start) < 0
        ? const <LocalDate>[]
        : daysBetween(week.start, last);
    final doneSet = completionSet(completions);
    final rows = <_WeeklyTaskStat>[];

    for (final def in defs) {
      var scheduled = 0;
      var done = 0;
      for (final d in dates) {
        if (!occursOn(def, d)) continue;
        scheduled++;
        if (doneSet.contains('${def.id}|$d')) done++;
      }
      if (scheduled > 0) {
        rows.add(
          _WeeklyTaskStat(
            title: def.title,
            done: done,
            scheduled: scheduled,
            isMostMissed: missed != null && missed.taskId == def.id,
          ),
        );
      }
    }

    return showModalBottomSheet<void>(
      context: context,
      // Kök navigatörde: kabuğun yüzen alt barı pencereyi örtmesin.
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: mf(context).surface,
      builder: (ctx) {
        final t = mf(ctx);
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Haftalık bakış',
                    style: TextStyle(
                      color: t.text,
                      fontFamily: t.displayFont,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatDayRange(week.start, week.end),
                    style: TextStyle(color: t.textMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  if (rows.isEmpty)
                    Text(
                      'Bu hafta için planlı görev yok.',
                      style: TextStyle(color: t.textMuted, fontSize: 14),
                    )
                  else
                    for (var i = 0; i < rows.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: t.border),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                rows[i].title,
                                style: TextStyle(color: t.text, fontSize: 14),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              rows[i].isMostMissed
                                  ? '${rows[i].done}/${rows[i].scheduled} · en çok aksayan'
                                  : '${rows[i].done}/${rows[i].scheduled}',
                              style: TextStyle(color: t.textMuted, fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                    ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

enum _TaskMenuAction { edit, toggleActive, markManual, unmarkManual }

class _OccurrenceGroup {
  const _OccurrenceGroup(this.label, this.items);
  final String label;
  final List<TaskOccurrence> items;
}

class _WeeklyTaskStat {
  const _WeeklyTaskStat({
    required this.title,
    required this.done,
    required this.scheduled,
    required this.isMostMissed,
  });

  final String title;
  final int done;
  final int scheduled;
  final bool isMostMissed;
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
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
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    super.key,
    required this.doneCount,
    required this.scheduled,
    required this.streak,
    required this.allDone,
    required this.mostMissedTitle,
  });

  final int doneCount;
  final int scheduled;
  final ({int current, bool todayComplete, int neededToday}) streak;
  final bool allDone;
  final String? mostMissedTitle;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final flat = t.cardStyle == CardStyle.flat;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final numFont = mono ? t.numberFont : t.displayFont;
    final fg = allDone ? t.onAccent : t.text;
    final muted = allDone ? t.onAccent : t.textMuted;

    final String streakLine;
    if (allDone) {
      final base = '${streak.current} gündür seri.';
      streakLine = mostMissedTitle == null
          ? base
          : '$base Bu hafta en çok "$mostMissedTitle" görevini aksattın.';
    } else if (scheduled == 0) {
      streakLine = 'Bugün planlı görev yok.';
    } else if (streak.neededToday > 0) {
      streakLine = 'Seri için bugün ${streak.neededToday} görev daha.';
    } else {
      streakLine = 'Bugün seriye sayıldı.';
    }

    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: allDone
            ? t.accent
            : flat
            ? t.surface
            : null,
        gradient: allDone || flat
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [t.surface, t.surfaceMuted],
              ),
        borderRadius: BorderRadius.circular(t.radius),
        border: allDone
            ? Border.all(color: t.accent)
            : flat
            ? Border.all(color: t.border)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!allDone) ...[
                      Text(
                        mono ? turkishUpper('Bugün') : 'Bugün',
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          letterSpacing: mono ? 1.5 : 0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '$doneCount/$scheduled',
                          style: TextStyle(
                            color: fg,
                            fontFamily: numFont,
                            fontSize: 52,
                            height: 1,
                            fontWeight: mono ? FontWeight.w900 : FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.local_fire_department_rounded,
                        size: 20,
                        color: allDone ? t.onAccent : t.accent,
                      ),
                      const SizedBox(width: 6),
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: Text(
                          '${streak.current}',
                          style: TextStyle(
                            color: fg,
                            fontFamily: numFont,
                            fontSize: 32,
                            height: 1,
                            fontWeight: mono ? FontWeight.w900 : FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    mono ? turkishUpper('gün seri') : 'gün seri',
                    style: TextStyle(color: muted, fontSize: 12, letterSpacing: mono ? 1.5 : 0.2),
                  ),
                ],
              ),
            ],
          ),
          if (!allDone && scheduled > 0) ...[
            const SizedBox(height: 14),
            ExcludeSemantics(
              child: Row(
                children: [
                  for (var i = 0; i < scheduled; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: i < doneCount ? t.accent : t.border,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (allDone) ...[
            const SizedBox(height: 12),
            Text(
              'Bugün tamam.',
              style: TextStyle(
                color: t.onAccent,
                fontFamily: t.displayFont,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
          ] else
            const SizedBox(height: 14),
          Text(
            streakLine,
            style: TextStyle(
              color: allDone ? t.onAccent : t.text,
              fontSize: allDone ? 14 : 13,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _NextUpCard extends StatelessWidget {
  const _NextUpCard({
    super.key,
    required this.occurrence,
    required this.nowMinutes,
    required this.isAuto,
  });

  final TaskOccurrence occurrence;
  final int nowMinutes;
  final bool isAuto;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final rel = _remainingLabel(occurrence.minutes! - nowMinutes);
    final headerText = mono ? turkishUpper('Sıradaki · $rel') : 'Sıradaki · $rel';
    final titleText = '${formatMinutesAsTime(occurrence.minutes!)} · ${occurrence.title}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          Icon(Icons.schedule_rounded, size: 22, color: t.onAccent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headerText,
                  style: TextStyle(
                    color: t.onAccent,
                    fontSize: 12,
                    letterSpacing: mono ? 1.5 : 0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  titleText,
                  style: TextStyle(color: t.onAccent, fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          if (isAuto) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                border: Border.all(color: t.onAccent.withValues(alpha: 0.65)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                mono ? 'OTOMATİK' : 'Otomatik',
                style: TextStyle(color: t.onAccent, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeeklySummaryRow extends StatelessWidget {
  const _WeeklySummaryRow({
    super.key,
    required this.thisRate,
    required this.prevRate,
    required this.onTap,
  });

  final double? thisRate;
  final double? prevRate;
  final VoidCallback onTap;

  String _pct(double? r) => r == null ? '–' : '%${(r * 100).round()}';

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final text = 'Bu hafta ${_pct(thisRate)} · geçen hafta ${_pct(prevRate)}';
    return Semantics(
      button: true,
      label: '$text, haftalık bakışı aç',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(text, style: TextStyle(color: t.textMuted, fontSize: 13)),
              ),
              const SizedBox(width: 8),
              Text('Haftalık ›', style: TextStyle(color: t.textMuted, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PausedSection extends StatelessWidget {
  const _PausedSection({
    required this.tasks,
    required this.expanded,
    required this.onToggle,
    required this.onEdit,
    required this.onResume,
  });

  final List<TaskItem> tasks;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<TaskItem> onEdit;
  final ValueChanged<TaskItem> onResume;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: expanded,
          label: 'Durdurulanlar (${tasks.length})',
          onTap: onToggle,
          excludeSemantics: true,
          child: InkWell(
            key: const Key('paused-toggle'),
            onTap: onToggle,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Durdurulanlar (${tasks.length})',
                        style: TextStyle(
                          color: t.textMuted,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: t.textMuted,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: 6),
          for (var i = 0; i < tasks.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _PausedTaskRow(
              item: tasks[i],
              onTap: () => onEdit(tasks[i]),
              onResume: () => onResume(tasks[i]),
            ),
          ],
        ],
      ],
    );
  }
}

class _PausedTaskRow extends StatelessWidget {
  const _PausedTaskRow({required this.item, required this.onTap, required this.onResume});

  final TaskItem item;
  final VoidCallback onTap;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final meta = formatTaskMeta(item.def, overdue: false);
    return Material(
      color: t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.def.title,
                        style: TextStyle(
                          color: t.textMuted,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(meta, style: TextStyle(color: t.textMuted, fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onResume,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: t.text,
                  ),
                  child: const Text('Devam ettir'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    super.key,
    required this.defaultsAsync,
    required this.onTapChip,
    required this.onAddOwn,
  });

  final AsyncValue<List<DefaultTaskOption>> defaultsAsync;
  final ValueChanged<DefaultTaskOption> onTapChip;
  final VoidCallback onAddOwn;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final options = defaultsAsync.value ?? const <DefaultTaskOption>[];

    final grouped = <String, List<DefaultTaskOption>>{};
    for (final opt in options) {
      (grouped[_categoryKey(opt.category)] ??= []).add(opt);
    }
    const order = ['hareket', 'beslenme', 'zihin', 'saglik'];
    final orderedKeys = [
      for (final k in order)
        if (grouped.containsKey(k)) k,
      for (final k in grouped.keys)
        if (!order.contains(k)) k,
    ];
    final hasAnyAuto = options.any((o) => autoKindForSlug(o.slug) != null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MfCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Text(
                  '0/0',
                  style: TextStyle(
                    color: t.accent,
                    fontFamily: mono ? t.numberFont : t.displayFont,
                    fontSize: 44,
                    height: 1,
                    fontWeight: mono ? FontWeight.w900 : FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Küçük görevler, büyük alışkanlık.',
                style: TextStyle(
                  color: t.text,
                  fontFamily: t.displayFont,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Her gün yapmak istediğin şeyleri ekle. MissionFit zamanında hatırlatır; antrenman ve beslenme görevlerini senin yerine işaretler.',
                style: TextStyle(color: t.textMuted, fontSize: 14, height: 1.45),
              ),
            ],
          ),
        ),
        if (orderedKeys.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            mono ? turkishUpper('Hızlı başla · dokun, eklensin') : 'Hızlı başla · dokun, eklensin',
            style: TextStyle(color: t.textMuted, fontSize: 12, letterSpacing: mono ? 1.6 : 0.2),
          ),
          for (final key in orderedKeys) ...[
            const SizedBox(height: 12),
            Text(_categoryLabel(key), style: TextStyle(color: t.textMuted, fontSize: 12)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final opt in grouped[key]!)
                  _DefaultTaskChip(option: opt, onTap: () => onTapChip(opt)),
              ],
            ),
          ],
          if (hasAnyAuto) ...[
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(
                style: TextStyle(color: t.textMuted, fontSize: 12, height: 1.4),
                children: [
                  TextSpan(
                    text: 'OTO',
                    style: TextStyle(color: t.accent, fontWeight: FontWeight.w700),
                  ),
                  const TextSpan(text: ' = uygulama veriden kendisi tamamlar.'),
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 20),
        MfButton(label: 'Kendi görevini ekle', onPressed: onAddOwn),
      ],
    );
  }
}

class _DefaultTaskChip extends StatelessWidget {
  const _DefaultTaskChip({required this.option, required this.onTap});

  final DefaultTaskOption option;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final isAuto = autoKindForSlug(option.slug) != null;
    final semanticLabel = isAuto
        ? '${option.titleTr}, otomatik görev, ekle'
        : '${option.titleTr}, ekle';

    return Semantics(
      button: true,
      label: semanticLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: t.surface,
        shape: StadiumBorder(side: BorderSide(color: isAuto ? t.accent : t.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('default-task-${option.slug}'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      '+ ${option.titleTr}',
                      style: TextStyle(color: t.text, fontSize: 14),
                    ),
                  ),
                  if (isAuto) ...[
                    const SizedBox(width: 6),
                    Text(
                      'OTO',
                      style: TextStyle(color: t.accent, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 22, color: t.textMuted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TasksSkeleton extends StatelessWidget {
  const _TasksSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    Widget box(double width, double height, {double radius = 6}) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: t.surfaceMuted, borderRadius: BorderRadius.circular(radius)),
    );

    return Semantics(
      label: 'Yükleniyor',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          box(double.infinity, 140, radius: t.radius),
          const SizedBox(height: 18),
          box(80, 14, radius: 4),
          const SizedBox(height: 10),
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            box(double.infinity, 68, radius: 16),
          ],
        ],
      ),
    );
  }
}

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
