/// "Bugün için" öneri kuralları (Aşama 5). Saf Dart, internetsiz.
///
/// Kurallar sırayla; ilk uyan kazanır. Yapay zekâ koçu ileride [TodayTipSource]'u uygular.
library;

import 'goal_progress.dart';
import 'js_math.dart';
import 'motivation.dart';
import 'muscle_coverage.dart';
import 'nutrition.dart';
import 'training_style.dart';

sealed class TipAction {
  const TipAction();
}

final class TipNone extends TipAction {
  const TipNone();
  @override
  bool operator ==(Object other) => other is TipNone;
  @override
  int get hashCode => 0;
}

final class TipStartWorkout extends TipAction {
  const TipStartWorkout(this.slugs);
  final List<String> slugs;
  @override
  bool operator ==(Object other) => other is TipStartWorkout && other.slugs.join() == slugs.join();
  @override
  int get hashCode => slugs.join().hashCode;
}

final class TipAddFood extends TipAction {
  const TipAddFood(this.meal);
  final Meal meal;
  @override
  bool operator ==(Object other) => other is TipAddFood && other.meal == meal;
  @override
  int get hashCode => meal.hashCode;
}

final class TipOpenTraining extends TipAction {
  const TipOpenTraining();
  @override
  bool operator ==(Object other) => other is TipOpenTraining;
  @override
  int get hashCode => 1;
}

class TodayTip {
  const TodayTip({required this.title, required this.body, this.actionLabel, required this.action});

  final String title;
  final String body;
  final String? actionLabel;
  final TipAction action;
}

class TipInputs {
  const TipInputs({
    required this.nowMinutes,
    required this.activeWorkout,
    required this.trainedToday,
    required this.consecutiveTrainingDays,
    required this.daysSinceRegion,
    required this.setsLast7,
    required this.goalKeys,
    required this.proteinG,
    required this.proteinTargetG,
    required this.currentMeal,
    required this.hasAnyWorkout,
    required this.catalogNames,
  });

  final int nowMinutes;
  final bool activeWorkout;
  final bool trainedToday;

  /// Bugün hariç, dünden geriye art arda antrenman yapılan gün sayısı.
  final int consecutiveTrainingDays;

  /// Bölgenin son çalışıldığı günden bu yana gün; null = son 14 günde hiç.
  final Map<BodyRegion, int?> daysSinceRegion;
  final Map<BodyRegion, double> setsLast7;
  final List<String> goalKeys;
  final double proteinG;
  final int? proteinTargetG;
  final Meal currentMeal;
  final bool hasAnyWorkout;

  /// Katalogdaki hareketler: slug → Türkçe ad. Katalogda olmayan hareket önerilmez.
  final Map<String, String> catalogNames;
}

abstract interface class TodayTipSource {
  TodayTip? tipFor(TipInputs i);
}

const regionThresholdDays = 3;
const restAfterDays = 3;
const noWorkoutAfterMinutes = 21 * 60;
const _maxMoves = 4;

const regionNames = {
  BodyRegion.chest: 'Göğüs',
  BodyRegion.back: 'Sırt',
  BodyRegion.shoulders: 'Omuz',
  BodyRegion.arms: 'Kol',
  BodyRegion.core: 'Karın',
  BodyRegion.legs: 'Bacak',
};

/// Hedef başına tamamlayıcı hareketler (öncelik sırasıyla). Hedefin kendi hareketleri
/// (`goalSpecs`) bunların ardından eklenir.
const Map<String, List<String>> goalSupportSlugs = {
  'first_pullup': ['negative-pull-up', 'australian-row', 'lat-pulldown'],
  'muscle_up': ['pull-up', 'dips', 'australian-row'],
  'handstand': ['pike-push-up', 'dips', 'hollow-hold'],
  'front_lever': ['australian-row', 'hanging-leg-raise', 'hollow-hold'],
  'pistol_squat': ['bulgarian-split-squat', 'goblet-squat'],
  'l_sit': ['hanging-leg-raise', 'hollow-hold', 'dips'],
  'planche': ['pike-push-up', 'push-up', 'dips'],
  'bench_up': ['dips', 'close-grip-bench-press'],
  'squat_up': ['front-squat', 'romanian-deadlift'],
  'deadlift_up': ['romanian-deadlift', 'back-extension'],
  'ohp_up': ['lateral-raise', 'pike-push-up'],
  'bigger_arms': ['barbell-curl', 'dips', 'hammer-curl'],
  'wider_back': ['pull-up', 'lat-pulldown', 'barbell-row'],
  'shoulders': ['overhead-press', 'lateral-raise', 'face-pull'],
  'rope_climb': ['pull-up', 'hammer-curl'],
  'box_jump': ['bodyweight-squat', 'lunge'],
  'kb_swing': ['romanian-deadlift', 'hip-thrust'],
  'get_up': ['overhead-press', 'plank'],
  'run_5k': ['lunge', 'calf-raise'],
  'run_10k': ['lunge', 'calf-raise'],
  'hiit_endurance': ['burpee', 'mountain-climber', 'jump-rope'],
  'consistency': [],
  'flexibility': [],
  'posture': [],
};

/// Hedefsiz bölge önerisi için bölge başına hareketler.
const Map<BodyRegion, List<String>> regionSupportSlugs = {
  BodyRegion.chest: ['push-up', 'bench-press', 'dips'],
  BodyRegion.back: ['pull-up', 'barbell-row', 'lat-pulldown'],
  BodyRegion.shoulders: ['overhead-press', 'lateral-raise', 'pike-push-up'],
  BodyRegion.arms: ['barbell-curl', 'dips', 'hammer-curl'],
  BodyRegion.core: ['plank', 'hanging-leg-raise', 'hollow-hold'],
  BodyRegion.legs: ['back-squat', 'lunge', 'romanian-deadlift'],
};

String _lower(String s) => s.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();

/// "Dips (Paralel Bar)" → "Dips".
String _short(String name) => name.split(' (').first;

class RuleTipSource implements TodayTipSource {
  @override
  TodayTip? tipFor(TipInputs i) {
    // 1. Aktif antrenman: Antrenman satırı zaten "sürüyor" der.
    if (i.activeWorkout) return null;

    final proteinShort = _proteinTip(i);

    // 2. Bugün antrenman bitti.
    if (i.trainedToday) {
      return proteinShort ??
          const TodayTip(
            title: 'Bugünkü iş tamam',
            body: 'Toparlanma da antrenmanın parçası.',
            action: TipNone(),
          );
    }

    // 3. Üst üste çalışılan günler.
    if (i.consecutiveTrainingDays >= restAfterDays) {
      return TodayTip(
        title: 'Dinlenme günü',
        body:
            '${i.consecutiveTrainingDays} gündür üst üste çalıştın. '
            'Bugün esneme yap, kaslar dinlenirken büyür.',
        actionLabel: 'Esneme yap',
        action: const TipStartWorkout(['mobility-flow']),
      );
    }

    // 4. Geç saat: antrenman önerilmez.
    if (i.nowMinutes >= noWorkoutAfterMinutes) return proteinShort;

    // 7. Hiç antrenman yok (bölge kuralları anlamsız).
    if (!i.hasAnyWorkout) {
      return const TodayTip(
        title: 'İlk antrenmanını başlat',
        body: 'Hazır bir programla ya da kendi seçtiğin hareketlerle başlayabilirsin.',
        actionLabel: 'Antrenmana git',
        action: TipOpenTraining(),
      );
    }

    // 5. Hedefe bağlı, en uzun süredir çalışılmayan bölge.
    return _goalTip(i) ?? _regionTip(i);
  }

  TodayTip? _proteinTip(TipInputs i) {
    final target = i.proteinTargetG;
    if (target == null || target <= 0) return null;
    final left = target - jsRound(i.proteinG);
    if (left <= 0) return null;
    return TodayTip(
      title: 'Protein: $left g kaldı',
      body: 'Bugünkü hedefin $target g. Protein ağırlıklı bir öğün açığı kapatır.',
      actionLabel: 'Yemek ekle',
      action: TipAddFood(i.currentMeal),
    );
  }

  int _age(int? days) => days ?? 99;

  List<String> _available(Iterable<String> slugs, TipInputs i) {
    final out = <String>[];
    for (final s in slugs) {
      if (i.catalogNames.containsKey(s) && !out.contains(s)) out.add(s);
      if (out.length == _maxMoves) break;
    }
    return out;
  }

  String _sinceText(BodyRegion r, int? days) {
    final name = _lower(regionNames[r]!);
    return days == null ? 'Son iki haftada $name çalışmadın.' : '$days gündür $name çalışmadın.';
  }

  String _movesText(List<String> slugs, TipInputs i) {
    final names = [for (final s in slugs.take(2)) _short(i.catalogNames[s]!)];
    return names.join(' ve ');
  }

  TodayTip _workoutTip(BodyRegion r, String body, List<String> slugs) => TodayTip(
    title: '${regionNames[r]} günü',
    body: body,
    actionLabel: slugs.isEmpty ? 'Antrenmana git' : 'Antrenmana başla',
    action: slugs.isEmpty ? const TipOpenTraining() : TipStartWorkout(slugs),
  );

  TodayTip? _goalTip(TipInputs i) {
    String? bestGoal;
    BodyRegion? bestRegion;
    var bestAge = -1;
    for (final g in i.goalKeys) {
      for (final r in BodyRegion.values) {
        if (!(goalMovesByRegion[r]?.contains(g) ?? false)) continue;
        final age = _age(i.daysSinceRegion[r]);
        if (age >= regionThresholdDays && age > bestAge) {
          bestAge = age;
          bestGoal = g;
          bestRegion = r;
        }
      }
    }
    if (bestGoal == null || bestRegion == null) return null;
    final slugs = _available([...?goalSupportSlugs[bestGoal], ...?goalSpecs[bestGoal]?.slugs], i);
    final label = goalMoveLabels[bestGoal] ?? bestGoal;
    final moves = slugs.isEmpty
        ? ''
        : ' $label hedefin için ${_movesText(slugs, i)} seni en hızlı ilerletir.';
    return _workoutTip(
      bestRegion,
      '${_sinceText(bestRegion, i.daysSinceRegion[bestRegion])}$moves',
      slugs,
    );
  }

  TodayTip _regionTip(TipInputs i) {
    var region = BodyRegion.values.first;
    var least = double.infinity;
    for (final r in BodyRegion.values) {
      final s = i.setsLast7[r] ?? 0;
      if (s < least) {
        least = s;
        region = r;
      }
    }
    final days = i.daysSinceRegion[region];
    final since = days == null || days >= regionThresholdDays
        ? _sinceText(region, days)
        : 'Bu hafta ${_lower(regionNames[region]!)} en az çalıştığın bölge.';
    final slugs = _available(regionSupportSlugs[region]!, i);
    final moves = slugs.isEmpty ? '' : ' ${_movesText(slugs, i)} iyi bir başlangıç.';
    return _workoutTip(region, '$since$moves', slugs);
  }
}
