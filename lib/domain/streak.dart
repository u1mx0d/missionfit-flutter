/// Görev serisi, esnek gün kuralı, haftalık oran ve en çok aksayan (algoritma 9).
///
/// Esnek seri kuralı: gün sayılır ⇔ scheduled > 0 ve (scheduled >= 5 ise
/// completed >= ceil(scheduled * 0.8), değilse completed >= scheduled - 1;
/// scheduled == 1 ise completed == 1). Planlı görevi olmayan gün atlanır;
/// bugün henüz eksikse seri bozulmaz (dünden sayılır).
library;

import 'dates.dart';
import 'tasks.dart';
import 'week.dart';

int _requiredForDay(int scheduled) {
  if (scheduled <= 0) return 0;
  if (scheduled == 1) return 1;
  if (scheduled < 5) return scheduled - 1;
  // Tam sayı aritmetiğiyle ceil(scheduled * 0.8) — kayan nokta yuvarlama hatası olmaz.
  return (scheduled * 4 + 4) ~/ 5;
}

/// Esnek seri kuralına göre bir günün seriye sayılıp sayılmadığını döndürür.
bool dayCounts({required int scheduled, required int completed}) {
  if (scheduled <= 0) return false;
  return completed >= _requiredForDay(scheduled);
}

({int scheduled, int completed}) dayStatus(List<TaskDef> tasks, Set<String> done, LocalDate date) {
  var scheduled = 0, completed = 0;
  for (final t in tasks) {
    if (!occursOn(t, date)) continue;
    scheduled += 1;
    if (done.contains('${t.id}|$date')) completed += 1;
  }
  return (scheduled: scheduled, completed: completed);
}

({int current, bool todayComplete, int neededToday}) taskStreak(
  List<TaskDef> tasks,
  List<TaskCompletion> completions,
  LocalDate today, [
  int maxLookbackDays = 365,
]) {
  final done = completionSet(completions);
  final t = dayStatus(tasks, done, today);
  final todayComplete = dayCounts(scheduled: t.scheduled, completed: t.completed);
  final remaining = _requiredForDay(t.scheduled) - t.completed;
  final neededToday = remaining > 0 ? remaining : 0;

  var current = todayComplete ? 1 : 0;
  for (var i = 1; i <= maxLookbackDays; i++) {
    final s = dayStatus(tasks, done, addDays(today, -i));
    if (s.scheduled == 0) continue;
    if (dayCounts(scheduled: s.scheduled, completed: s.completed)) {
      current += 1;
    } else {
      break;
    }
  }
  return (current: current, todayComplete: todayComplete, neededToday: neededToday);
}

({int scheduled, int completed, double? rate}) weeklyCompletionRate(
  List<TaskDef> tasks,
  List<TaskCompletion> completions,
  DateRange window,
  LocalDate today,
) {
  final done = completionSet(completions);
  final last = today.compareTo(window.end) < 0 ? today : window.end;
  var scheduled = 0, completed = 0;
  if (last.compareTo(window.start) >= 0) {
    for (final date in daysBetween(window.start, last)) {
      final s = dayStatus(tasks, done, date);
      scheduled += s.scheduled;
      completed += s.completed;
    }
  }
  return (
    scheduled: scheduled,
    completed: completed,
    rate: scheduled == 0 ? null : completed / scheduled,
  );
}

/// Pencerede ([today] dahil) en az 3 kez planlı görevler arasında tamamlama oranı en
/// düşük olanı döndürür; eşitlikte daha çok planlı olan seçilir. Hepsi tam ise `null`.
({String taskId, int done, int scheduled})? mostMissed(
  List<TaskDef> tasks,
  List<TaskCompletion> completions,
  DateRange window,
  LocalDate today,
) {
  final last = today.compareTo(window.end) < 0 ? today : window.end;
  if (last.compareTo(window.start) < 0) return null;

  final doneSet = completionSet(completions);
  final dates = daysBetween(window.start, last);

  ({String taskId, int done, int scheduled})? best;
  for (final task in tasks) {
    var scheduled = 0;
    var done = 0;
    for (final date in dates) {
      if (!occursOn(task, date)) continue;
      scheduled += 1;
      if (doneSet.contains('${task.id}|$date')) done += 1;
    }
    if (scheduled < 3 || done >= scheduled) continue;
    if (best == null) {
      best = (taskId: task.id, done: done, scheduled: scheduled);
      continue;
    }
    final lhs = done * best.scheduled;
    final rhs = best.done * scheduled;
    if (lhs < rhs || (lhs == rhs && scheduled > best.scheduled)) {
      best = (taskId: task.id, done: done, scheduled: scheduled);
    }
  }
  return best;
}
