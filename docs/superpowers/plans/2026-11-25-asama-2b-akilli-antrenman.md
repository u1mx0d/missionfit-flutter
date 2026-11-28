# Aşama 2b: Akıllı antrenman — Uygulama planı

> **Ajanlar için:** Görevler sırayla, görev görev uygulanır. Adımlar `- [ ]` ile takip edilir. Bu planda kodu **Antigravity CLI (`agy`)** yazar, Claude her görevden sonra `git diff`, `flutter analyze` ve testlerle inceler.

**Amaç:** Odak modunda bir sonraki seti geçmişe göre öneren, kişisel rekoru set tamamlanınca kutlayan ve dinlenme ekranında tek bir olumlu karşılaştırma gösteren özellikler.

**Mimari:** Kurallar `lib/domain` altında saf Dart fonksiyonlardır (`progression.dart`, `records.dart`, `motivation.dart`). Geçmiş, `WorkoutQueries` içindeki yeni sorgularla telefondaki drift veritabanından okunur. `lib/app/workout_providers.dart` bunları sağlayıcı olarak açar, ekranlar (`focus_screen.dart`, `rest_screen.dart`) yalnızca sağlayıcıları okur. Sunucu şeması değişmez.

**Teknoloji:** Flutter 3.50 / Dart 3.14, Riverpod 3, drift (SQLite), flutter_test.

**Spec:** `docs/superpowers/specs/2026-11-20-asama-2b-akilli-antrenman-design.md`

## Genel kısıtlar (her görev için geçerli)

- Ekrandaki tüm metinler Türkçe. Sayılar `lib/domain/format.dart` ile biçimlenir: ondalık `formatAmount` (`102,5`), binlik `formatInt` (`1.500`), süre `formatSeconds`.
- `lib/domain` altındaki dosyalar Flutter'ı ve `lib/data`'yı içe aktarmaz (saf Dart).
- `lib/ui` altındaki dosyalar `lib/data`'yı içe aktarmaz. Veri modelleri `lib/app/workout_providers.dart` içindeki `export` satırından açılır.
- Ağırlık her zaman kg olarak saklanır. Kullanıcıya `profile.units` biriminde gösterilir (`shownWeight`, `stepWeight`, `lib/domain/weight_step.dart`).
- Ağırlık alanı yalnızca `tracksWeight(tracking, equipment)` doğruysa vardır. `bodyweight`/`cardio` ekipmanlı `weight_reps` hareketi tekrar hareketi gibi davranır.
- Takip tipleri yalnızca `weight_reps`, `reps`, `duration`.
- Sunucu şeması, migration'lar ve senkron kodu değişmez.
- 2a davranışları bozulmaz: odak modunda klavye açılmaz, set tek dokunuşla tamamlanır, kullanıcının –/+ ile değiştirdiği taslak (`FocusDraft`) önerinin üstüne yazılmaz.
- Komutlar proje kökünden çalıştırılır: `flutter test <dosya>`, `flutter analyze`. Her görev sonunda `flutter analyze` hatasız ve `flutter test` tümüyle geçer.
- Commit mesajı biçimi: `feat(training): <Türkçe kısa açıklama>`, sonuna boş satır ve `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. **Push yapılmaz** (Claude inceledikten sonra push'lar).
- Mevcut kod biçimi korunur: satır genişliği 100, `dart format --line-length 100` ile.

## İnceleme odağı (testlerin kolay kaçırdığı durumlar)

1. **lb birimi:** 60 kg barbell'de lb kullanıcısına öneri `135 → 140 lb` olmalı, kg'den yuvarlama kayması olmamalı. Test: Görev 1 `lb adımı`.
2. **Kullanıcı taslağı:** –/+ ile değiştirilmiş değer, öneri sağlayıcısı sonradan yüklense bile korunmalı. Test: Görev 5 `taslak öneriyi ezer`.
3. **Eşitlik rekor değildir ve ilk kez yapılan harekette kutlama olmaz.** Test: Görev 2.
4. **Hafta başı pazar olan kullanıcı:** bu hafta / geçen hafta pencereleri `week_starts_on`'a göre. Test: Görev 4 `pazar başlangıçlı hafta`.
5. **Bölgesi bilinmeyen ya da geçmişi olmayan hareket:** motivasyon satırı boş kalır, hata fırlatmaz. Test: Görev 3 ve Görev 7.

---

### Görev 1: Öneri kuralı (saf Dart)

**Dosyalar:**
- Oluştur: `lib/domain/progression.dart`
- Test: `test/domain/progression_test.dart`

**Arayüzler:**
- Kullanır: `LoggedSet`, `SetValues`, `ActiveWorkout`, `PlannedExercise`, `prefill` (`lib/domain/active_workout.dart`); `tracksWeight`, `stepWeight` (`lib/domain/weight_step.dart`); `WeightUnit` (`lib/domain/units.dart`).
- Üretir:
  ```dart
  /// Hareketin son iki tamamlanmış oturumu. Seti olmayan oturum sayılmaz.
  class ExerciseHistory {
    const ExerciseHistory({this.last = const [], this.previous = const [], this.lastAt});
    final List<LoggedSet> last;      // setIndex sırasıyla
    final List<LoggedSet> previous;  // setIndex sırasıyla
    final DateTime? lastAt;          // son oturumun startedAt (UTC)
    static const empty = ExerciseHistory();
  }
  enum SuggestionKind { none, increase, same, caution }
  class Suggestion {
    const Suggestion({required this.values, required this.kind, this.lastValues});
    final SetValues values;      // kg cinsinden
    final SuggestionKind kind;
    final SetValues? lastValues; // geçen seansın aynı sıradaki seti (neden satırı için)
  }
  const cautionGap = Duration(days: 21);
  bool metTarget(List<LoggedSet> last, List<LoggedSet> previous, {required bool weighted});
  Suggestion suggestSet({
    required PlannedExercise plan,
    required ActiveWorkout workout,
    required ExerciseHistory history,
    required DateTime now,
    required WeightUnit unit,
  });
  ```

Kurallar (spec "Öneri kuralı"):
- `metTarget`: `previous` boşsa `true`. `last.length < previous.length` ise `false`. Aynı sıradaki (liste sırası) her set için değer düşük değilse `true`. `weighted` ise "düşük değil" = ağırlık **ve** tekrar düşük değil. Değilse `reps` için tekrar, `duration` için süre. null değer 0 sayılır.
- `suggestSet`, `i = workout.nextSetIndex(plan.exerciseId)` olan set için:
  1. `history.last` boşsa: `prefill(...)` değerleri, `kind: none`.
  2. `lastAt` `now`'dan `cautionGap`'ten eskiyse: geçen seansın `i`. seti (yoksa son seti), `kind: caution`.
  3. Taban: geçen seansın `setIndex == i` olan seti. Yoksa `prefill(...)` değerleri, `kind: same`.
  4. Bugün bu harekette `i-1` seti varsa ve o set, `i-1` için taban + artış kuralıyla hesaplanan öneriden **saptıysa** (altında ya da üstünde; ağırlıkta 0,06 kg tolerans), bugünkü `i-1` setinin değerleri, `kind: same`. (2026-11-28: yalnızca "altında" idi; kullanıcı 1. seti ağır yaptığında 2. sette geçen seferin hafif ağırlığı öneriliyordu.) Hareket 50 set sınırındaysa `prefill`, hata yok.
  5. `metTarget` doğruysa artış: ağırlıklıda ağırlık `stepWeight(kg, 1, equipment, unit)`, tekrar aynı. `reps` (ve ağırlıksız `weight_reps`) için tekrar +1. `duration` için süre +5 sn. `kind: increase`.
  6. Doğru değilse: ağırlıklıda aynı ağırlık + 1 tekrar (`kind: increase`). Ağırlıksızda aynı değerler (`kind: same`).
  - `lastValues` her zaman 3-6'daki taban set (varsa).

- [ ] **Adım 1: Başarısız testleri yaz.** `test/domain/progression_test.dart`, `group`lar ve beklenen değerler:
  - `metTarget`: önceki yok → true; geçen seansta az set → false; `reps` [8,8] / önceki [8,7] → true; `weighted` 60×8 → 62,5×6 → false; `weighted` 60×8 → 60×8 → true.
  - `suggestSet` reps: geçen [8,8,7], önceki [8,8,7], set 1 → `reps 9`, `kind increase`, `lastValues.reps 8`.
  - reps tutturmadı: geçen [8,7], önceki [8,8] → set 1 `reps 8`, `kind same`.
  - duration: geçen [30 sn], önceki yok → `durationSeconds 35`.
  - weight_reps barbell kg: geçen 60×8, önceki 60×8 → `weightKg 62.5`, `reps 8`.
  - weight_reps tutturmadı: geçen 62,5×6, önceki 60×8 → `weightKg 62.5`, `reps 7`.
  - **lb adımı:** barbell, birim lb, geçen `weightKg: 61.235` (135 lb) ×8, önceki aynı → `shownWeight(sonuç, 'barbell', lb) == 140`.
  - bodyweight `weight_reps`: geçen 10 tekrar → `reps 11`, `weightKg null`.
  - temkin: `lastAt` 22 gün önce → değerler geçen seansla aynı, `kind caution`. 20 gün önce → artış.
  - 2. set, bugün 1. set öneri altında (öneri 9, yapılan 7) → 2. set `reps 7`, `kind same`.
  - 2. set, bugün 1. set öneriye eşit (9) → 2. set geçen seansın 2. setinden artış.
  - geçen seansta 2 set, bugün 3. set → `prefill` değeri (bugünkü 2. set), `kind same`.
  - geçmiş yok → `SetValues()`, `kind none`.
- [ ] **Adım 2: Çalıştır, başarısız olsun.** `flutter test test/domain/progression_test.dart` → derleme hatası (dosya yok).
- [ ] **Adım 3: `lib/domain/progression.dart` dosyasını yaz.** Dosya başına `/// Hareket içi öneri (Aşama 2b). Saf Dart.` ve `library;`.
- [ ] **Adım 4: Çalıştır, geçsin.** `flutter test test/domain/progression_test.dart` → hepsi PASS. `flutter analyze` → sorun yok.
- [ ] **Adım 5: Commit.** `git add lib/domain/progression.dart test/domain/progression_test.dart && git commit -m "feat(training): hareket içi öneri kuralı"`

---

### Görev 2: Rekor kuralı (saf Dart)

**Dosyalar:**
- Oluştur: `lib/domain/records.dart`
- Test: `test/domain/records_test.dart`

**Arayüzler:**
- Kullanır: `LoggedSet` (`active_workout.dart`), `tracksWeight` (`weight_step.dart`).
- Üretir:
  ```dart
  enum RecordMetric { reps, duration, weight }
  RecordMetric recordMetricFor(String tracking, String equipment);
  /// Setin ölçü değeri; ölçülemiyorsa null (weight için reps < 1 ya da ağırlık yok).
  double? recordValue(LoggedSet s, RecordMetric m);
  class RecordBreak {
    const RecordBreak({required this.exerciseId, required this.setId,
        required this.metric, required this.value, required this.previous});
    final String exerciseId;
    final String setId;
    final RecordMetric metric;
    final double value;     // weight için kg
    final double previous;  // önceki en iyi
  }
  /// [set], [prior] içindeki en iyi değeri kesin geçiyorsa RecordBreak; prior'da ölçülebilir
  /// set yoksa (ilk kez) ya da eşit/küçükse null.
  RecordBreak? brokenRecord(LoggedSet set, List<LoggedSet> prior, RecordMetric metric);
  /// Oturumda kırılan rekorlar: [sessionSets] sırayla (exerciseOrder, setIndex) gezilir; her set
  /// [history] + oturumdaki önceki setlere göre değerlendirilir. Hareket başına yalnızca son
  /// (en büyük) kırılış döner, `previous` = oturum öncesi en iyi.
  List<RecordBreak> sessionRecords({
    required List<LoggedSet> sessionSets,
    required Map<String, List<LoggedSet>> historyByExercise,
    required Map<String, RecordMetric> metricByExercise,
  });
  ```
- `recordMetricFor`: `tracksWeight` → `weight`; `duration` → `duration`; diğer → `reps`.

- [ ] **Adım 1: Başarısız testleri yaz.** Testler:
  - `recordMetricFor('weight_reps','barbell') == weight`, `('weight_reps','bodyweight') == reps`, `('duration','bodyweight') == duration`.
  - reps: prior [10, 11], set 12 → `RecordBreak(value 12, previous 11)`.
  - **eşitlik:** prior [12], set 12 → null.
  - **ilk kez:** prior [] → null.
  - weight: prior 60×5, set 62,5×1 → kırılır. set 70×0 → null.
  - duration: prior 45 sn, set 50 sn → kırılır.
  - aynı oturumda art arda: `sessionRecords` geçmiş en iyi 10, oturum setleri 11, 12 → tek kayıt `value 12, previous 10`.
  - `sessionRecords` geçmişi olmayan hareket → boş.
- [ ] **Adım 2: Çalıştır, başarısız olsun.** `flutter test test/domain/records_test.dart`
- [ ] **Adım 3: `lib/domain/records.dart` dosyasını yaz.**
- [ ] **Adım 4: Çalıştır, geçsin.** Aynı komut + `flutter analyze`.
- [ ] **Adım 5: Commit.** `feat(training): kişisel rekor kuralı`

---

### Görev 3: Motivasyon satırı kuralı (saf Dart)

**Dosyalar:**
- Oluştur: `lib/domain/motivation.dart`
- Test: `test/domain/motivation_test.dart`

**Arayüzler:**
- Kullanır: `LoggedSet`, `BodyRegion` (`muscle_coverage.dart`), `goalMoveLabels` (`training_style.dart`), `tracksWeight`, `WeightUnit`, `fromKg` (`units.dart`), `formatInt`, `formatSeconds`, `formatAmount` (`format.dart`), `LocalDate`, `addDays` (`dates.dart`).
- Üretir:
  ```dart
  /// Hareketin haftalık toplamı: reps → tekrar; duration → saniye; ağırlıklı weight_reps →
  /// hacim (kullanıcının biriminde ağırlık × tekrar); ağırlıksız weight_reps → tekrar.
  double weeklyTotal(List<LoggedSet> sets, String tracking, String equipment, WeightUnit unit);
  /// Bölge → ilgili hedef hareket anahtarları.
  const Map<BodyRegion, List<String>> goalMovesByRegion = {
    BodyRegion.shoulders: ['handstand', 'planche', 'shoulders', 'ohp_up'],
    BodyRegion.chest: ['bench_up', 'planche'],
    BodyRegion.back: ['first_pullup', 'muscle_up', 'front_lever', 'wider_back', 'rope_climb', 'deadlift_up'],
    BodyRegion.arms: ['bigger_arms', 'muscle_up'],
    BodyRegion.core: ['l_sit', 'front_lever', 'get_up'],
    BodyRegion.legs: ['pistol_squat', 'squat_up', 'box_jump', 'run_5k', 'run_10k'],
  };
  /// Bu haftadan geriye, antrenman yapılmış art arda hafta sayısı (bu hafta dahil; bu hafta
  /// yoksa 0). [trainedWeekKeys] haftaların ilk günleri.
  int consecutiveWeeks(Set<LocalDate> trainedWeekKeys, LocalDate thisWeekKey);
  class MotivationFacts {
    const MotivationFacts({
      required this.exerciseName, required this.tracking, required this.equipment,
      required this.exerciseThisWeek, required this.exerciseLastWeek,
      this.region, this.regionSetsThisWeek = 0, this.regionSetsLastWeek = 0,
      this.goalMoves = const [], this.consecutiveWeeks = 0,
    });
    final String exerciseName;
    final String tracking;
    final String equipment;
    final List<LoggedSet> exerciseThisWeek;
    final List<LoggedSet> exerciseLastWeek;
    final BodyRegion? region;
    final double regionSetsThisWeek;
    final double regionSetsLastWeek;
    final List<String> goalMoves;   // profildeki hedef anahtarları
    final int consecutiveWeeks;
  }
  /// İlk uygun satır; hiçbiri uygun değilse null. Asla olumsuz karşılaştırma döndürmez.
  String? motivationLine(MotivationFacts f, WeightUnit unit);
  ```
- Bölge Türkçe adları: `regionLabels` (`lib/domain/feedback.dart`, küçük harfli: `omuz`, `göğüs`…) kullanılır, yeni harita tanımlanmaz.

Satır metinleri (birebir):
1. Hareket: `"<Ad>: bu hafta <X> <birim>, geçen hafta <Y>."` (ör. `"Dips: bu hafta 27 tekrar, geçen hafta 24."`; iki nokta biçimi kullanıcı onaylı, `'te` eki kullanılmaz). Birim: reps → `tekrar`; duration → X/Y `formatSeconds`, birim kelimesi yok; hacim → `kg`/`lb` (`formatInt` ile yuvarlanmış). Koşul: geçen hafta > 0 ve bu hafta > geçen hafta.
2. Bölge: `"Bu hafta <bölge>: <X> set, geçen hafta <Y>."` Setler `formatAmount` (0,5'ler görünür). Kullanıcının hedeflerinden `goalMovesByRegion[region]` içinde olan ilk varsa sona `" · <etiket> hedefin için"`. Koşul: region null değil, geçen hafta > 0, bu hafta > geçen hafta.
3. Süreklilik: `"<N> haftadır her hafta antrenmandasın."` Koşul: N ≥ 2.

- [ ] **Adım 1: Başarısız testleri yaz.** Testler:
  - `weeklyTotal`: reps [8, 9] → 17; duration [30, 45] → 75; barbell kg 60×8 + 60×8 → 960; barbell lb 61.235 kg ×1 → 135 (±0,1); bodyweight weight_reps [10] → 10.
  - `consecutiveWeeks`: bu hafta + önceki 2 hafta → 3; bu hafta yok → 0; arada boşluk → bu haftadan boşluğa kadar.
  - satır 1: Dips reps bu hafta [9,9,9] geçen [8,8,8] → `'Dips: bu hafta 27 tekrar, geçen hafta 24.'`
  - satır 1 atlanır (geçen hafta daha fazla) → satır 2: omuz 11 / 6, goalMoves ['handstand'] → `'Bu hafta omuz: 11 set, geçen hafta 6 · Handstand hedefin için.'` (Not: nokta sona gelir. Biçim: `"Bu hafta omuz: 11 set, geçen hafta 6"` + ek + `"."`.)
  - satır 2 yarım set: 5,5 / 4 → `'Bu hafta omuz: 5,5 set, geçen hafta 4.'`
  - satır 3: hiçbiri uygun değil, consecutiveWeeks 3 → `'3 haftadır her hafta antrenmandasın.'`
  - **hiçbiri uygun değil** (region null, geçen hafta 0, consecutiveWeeks 1) → null.
  - olumsuz yok: bu hafta < geçen hafta her iki karşılaştırmada, consecutiveWeeks 0 → null.
- [ ] **Adım 2: Çalıştır, başarısız olsun.** `flutter test test/domain/motivation_test.dart`
- [ ] **Adım 3: `lib/domain/motivation.dart` dosyasını yaz.**
- [ ] **Adım 4: Çalıştır, geçsin.** + `flutter analyze`.
- [ ] **Adım 5: Commit.** `feat(training): dinlenme motivasyon satırı kuralı`

---

### Görev 4: Geçmiş sorguları ve sağlayıcılar

**Dosyalar:**
- Değiştir: `lib/data/workout/workout_queries.dart` (sınıfın sonuna yeni metotlar)
- Değiştir: `lib/app/workout_providers.dart` (yeni sağlayıcılar)
- Değiştir: `lib/app/active_workout_controller.dart` (`finish()` içindeki `invalidate` listesi)
- Test: `test/data/workout/workout_queries_test.dart` (mevcut `setUp` kalıbıyla yeni `group`)

**Arayüzler:**
- Kullanır: Görev 1 `ExerciseHistory`, Görev 3 `MotivationFacts`, `consecutiveWeeks`; mevcut `_build`/`muscleCoverage` mantığı; `WeekWindow`, `previousWeeks`.
- Üretir (`WorkoutQueries` metotları):
  ```dart
  /// Hareketin son iki tamamlanmış oturumu (startedAt azalan). [excludingSessionId] hariç.
  Future<ExerciseHistory> exerciseHistory(String userId, String exerciseId, {String? excludingSessionId});
  /// Hareketin tamamlanmış oturumlardaki tüm setleri (rekor için). [excludingSessionId] hariç.
  Future<List<LoggedSet>> exerciseSets(String userId, String exerciseId, {String? excludingSessionId});
  /// Dinlenme satırı için ham bilgiler. Sayılan oturumlar `_counted` (tamamlanan + süren).
  Future<MotivationFacts?> motivationFacts({
    required String userId, required String exerciseId,
    required WeekWindow thisWeek, required WeekWindow lastWeek, required List<String> goalMoves,
  });
  ```
  - `motivationFacts`: hareket katalogda yoksa null. `region` = birincil kasın `bodyRegion`'u (`exercisesByIds` mantığı). Bölge setleri = o pencerede `muscleCoverage(...).regions[region].sets` (maketle aynı kural). `consecutiveWeeks` = kullanıcının `_counted` oturumlarının `weekKey` kümesinden.
  - `LoggedSet` satır dönüşümü `lastSessionSets` içindekiyle aynı; tekrar etmemek için özel `_logged(SessionSet r)` yardımcısına çıkar.
- Üretir (`workout_providers.dart`):
  ```dart
  final exerciseHistoryProvider = FutureProvider.family<ExerciseHistory, String>(...); // signedInUserIdProvider yoksa ExerciseHistory.empty
  final exerciseSetsProvider = FutureProvider.family<List<LoggedSet>, String>(...);
  final motivationLineProvider = FutureProvider.autoDispose.family<String?, String>(...); // exerciseId
  ```
  - `motivationLineProvider`: profilden `weekStartsOn`, `timezone`, `units`, `goalMoves`; `todayProvider` tarihi; `thisWeek = weekWindowForDate(today, weekStartsOn)`, `lastWeek = previousWeeks(thisWeek, 1, weekStartsOn).first`; `motivationLine(facts, unit)`.
  - `exerciseHistory` ve `exerciseSets` yalnızca `status == 'completed'` oturumları okur, süren antrenman zaten dışarıda kalır. Bugünkü setler ekranda `ActiveWorkout`'tan eklenir. `excludingSessionId` yalnızca özet ekranı (Görev 8) için: bitmiş oturumun kendisini geçmişten çıkarır. `motivationFacts` ise `_counted` (tamamlanan + süren) okur, çünkü bu haftanın toplamına bugünkü setler de girer.
- `finish()`: mevcut `ref.invalidate(lastSessionSetsProvider)` yanına `exerciseHistoryProvider` ve `exerciseSetsProvider` eklenir.

- [ ] **Adım 1: Başarısız testleri yaz.** `workout_queries_test.dart` içinde yeni `group('2b geçmiş', ...)`. Test verisi mevcut yardımcılarla eklenir. Testler:
  - `exerciseHistory`: 3 tamamlanmış oturum → `last` en yeni, `previous` ondan önceki, `lastAt` en yeninin `startedAt`'i; `active`/`abandoned` oturumlar sayılmaz.
  - `exerciseHistory` geçmiş yok → `last` ve `previous` boş, `lastAt` null.
  - `exerciseSets`: iki oturumun setleri birlikte döner, `excludingSessionId` verilen hariç.
  - `motivationFacts` bu hafta 3 set / geçen hafta 2 set, birincil omuz kası → `region shoulders`, `regionSetsThisWeek` maketle aynı değer, `exerciseThisWeek.length == 3`.
  - **pazar başlangıçlı hafta:** `WeekStartsOn.sunday` penceresiyle pazar günü yapılan set "bu hafta"ya girer, pazartesi penceresinde geçen haftaya.
  - `consecutiveWeeks`: bu hafta + geçen hafta oturum → 2.
- [ ] **Adım 2: Çalıştır, başarısız olsun.** `flutter test test/data/workout/workout_queries_test.dart`
- [ ] **Adım 3: Sorguları ve sağlayıcıları yaz.** `workout_providers.dart` `export` satırına gerekenler eklenir.
- [ ] **Adım 4: Çalıştır, geçsin.** `flutter test test/data/workout/` + `flutter analyze`.
- [ ] **Adım 5: Commit.** `feat(training): öneri, rekor ve motivasyon için geçmiş sorguları`

---

### Görev 5: Odak modunda öneri ve neden satırı

**Dosyalar:**
- Değiştir: `lib/ui/training/focus_screen.dart` (`_valuesFor`, `_exercise` içindeki `LastTimeNote`)
- Değiştir: `lib/app/rest_timer.dart` (`_NextCard` verisi: `prefill` yerine öneri)
- Test: `test/ui/training/focus_screen_test.dart`, `test/ui/training/rest_screen_test.dart`

**Arayüzler:**
- Kullanır: Görev 1 `suggestSet`, `Suggestion`, `SuggestionKind`; Görev 4 `exerciseHistoryProvider`; `clockProvider` (şimdiki zaman, mevcut).
- Davranış:
  - `_valuesFor`: taslak varsa taslak (değişmez). Yoksa `suggestSet(plan, workout, history, now, unit).values` → mevcut `shownWeight` dönüşümü. `history` = `ref.read(exerciseHistoryProvider(id)).value ?? ExerciseHistory.empty`.
  - `_exercise` içinde `ref.watch(exerciseHistoryProvider(id))` (yüklenince yeniden çizim). `lastSessionSetsProvider` izlemesi `history.last` ile değiştirilir.
  - Neden satırı (`LastTimeNote.text`), `kind`'a göre:
    - `increase`: `'Geçen sefer ${fmt(lastValues)} · bugün ${fmt(values)} dene'` (fmt mevcut biçimlendirici, `SetValues` alacak şekilde uyarlanır).
    - `caution`: `'Bir süredir yapmadın · geçen seferki gibi'`.
    - `same`: mevcut `'Geçen sefer: ${tüm setler}'`.
    - `none` ve geçmiş yok: mevcut `'İlk kez: değerleri –/+ ile gir.'`.
    - Taslak varsa (kullanıcı değiştirdi) satır yine `kind`'a göre yazılır. Satır değeri öneriyi gösterir, kutu taslağı gösterir.
  - Dinlenme ekranındaki "Sıradaki" kartı (`rest_timer.dart` içinde `prefill(...)` çağrılan yer) aynı `suggestSet` değerini kullanır. Böylece kartta görülen değer odak modunda kutuya gelenle aynı olur.

- [ ] **Adım 1: Başarısız widget testlerini yaz.** Mevcut `focus_screen_test.dart` override kalıbıyla `exerciseHistoryProvider` sahte değerle verilir:
  - `öneri kutuya dolu gelir`: reps hareketi, geçen [8,8], önceki [8,8] → `find.byKey(Key('value-reps'))` altında `'9'`, ekranda `'Geçen sefer 8 · bugün 9 dene'`.
  - `temkin satırı`: `lastAt` 30 gün önce → `'8'` ve `'Bir süredir yapmadın · geçen seferki gibi'`.
  - **`taslak öneriyi ezer`:** `+` basılınca `'10'`; sağlayıcı yeniden yayınlansa da `'10'` kalır.
  - dinlenme kartı: `rest_screen_test.dart` içinde sıradaki set değeri öneriyle aynı (`'9'` içerir).
  - Mevcut "Geçen sefer: …" ve "İlk kez" testleri geçmeye devam eder (gerekirse sağlayıcı override'ı güncellenir, beklenen metin değiştirilmez).
- [ ] **Adım 2: Çalıştır, başarısız olsun.** `flutter test test/ui/training/focus_screen_test.dart test/ui/training/rest_screen_test.dart`
- [ ] **Adım 3: Uygula.**
- [ ] **Adım 4: Çalıştır, geçsin.** `flutter test` (tümü) + `flutter analyze`.
- [ ] **Adım 5: Commit.** `feat(training): odak modunda akıllı öneri`

---

### Görev 6: Rekor kutlaması

**Dosyalar:**
- Değiştir: `lib/app/active_workout_controller.dart` (yeni `RecordBanner` sağlayıcısı)
- Değiştir: `lib/ui/training/focus_screen.dart` (`_complete`)
- Değiştir: `lib/ui/training/rest_screen.dart` (rozet)
- Test: `test/ui/training/rest_screen_test.dart`, `test/app/active_workout_controller_test.dart`

**Arayüzler:**
- Kullanır: Görev 2 `recordMetricFor`, `brokenRecord`, `RecordBreak`; Görev 4 `exerciseSetsProvider`.
- Üretir:
  ```dart
  /// Son "Seti tamamla"da kırılan rekor; dinlenme ekranı gösterir.
  class RecordBanner extends Notifier<RecordBreak?> {
    void show(RecordBreak r);
    void clear();
  }
  final recordBannerProvider = NotifierProvider<RecordBanner, RecordBreak?>(RecordBanner.new);
  ```
- Davranış:
  - `_complete` içinde set yazıldıktan sonra: `prior = exerciseSets(geçmiş) + bugünkü bu hareketin önceki setleri`. `brokenRecord(s, prior, metric)` doluysa `show`, değilse `clear`. Geçmiş sağlayıcısı hata verirse sessizce `clear` (antrenman akışı bozulmaz).
  - Rekor varsa ek titreşim: `HapticFeedback.heavyImpact()`, 120 ms sonra bir `heavyImpact()` daha (mevcut `lightImpact` yerine). `disableAnimations` titreşimi kapatmaz.
  - "Geri al" (`undo`) ya da `discard`/`finish` banner'ı temizler. Geçmiş seti düzenlemek (`editSet`) banner'a dokunmaz.
  - Dinlenme ekranında, `banner?.exerciseId == rest.exerciseId` ise saatin üstünde tek satır: `'YENİ REKOR · <hareket adı> <değer>'`. Değer: reps → `'12 tekrar'`; duration → `formatSeconds`; weight → `'<formatAmount(shownWeight)> <birim>'`. `Key('rest-record')`.
  - Görünüm: Mono temada `t.displayFont` (nokta-matris) ve bir kez yanıp sönme (opaklık 0→1→0,3→1, 600 ms). Canlı temada vurgu renginde (`t.accent`) kısa parlama (aynı süre, `BoxShadow` ya da arka plan opaklığı). `MediaQuery.disableAnimationsOf(context)` doğruysa animasyon yok, satır sabit görünür. Konfeti, pencere, ek dokunuş yok.
  - Mevcut tema alan adlarını `lib/ui/theme/` içinden kontrol et (`mf(context)` dönen nesne).

- [ ] **Adım 1: Başarısız testleri yaz.**
  - `rest_screen_test.dart`: `recordBannerProvider` dolu ve aynı hareket → `find.byKey(Key('rest-record'))` ve `'YENİ REKOR · Dips 12 tekrar'`. Farklı hareket → bulunmaz. `disableAnimations: true` ile de görünür.
  - `active_workout_controller_test.dart`: `undo` sonrası `recordBannerProvider` null.
  - `focus_screen_test.dart`: geçmiş en iyi 11, kutuda 12 → "Seti tamamla" sonrası `recordBannerProvider.value == 12`. Kutuda 11 (eşit) → null.
- [ ] **Adım 2: Çalıştır, başarısız olsun.**
- [ ] **Adım 3: Uygula.**
- [ ] **Adım 4: Çalıştır, geçsin.** `flutter test` + `flutter analyze`.
- [ ] **Adım 5: Commit.** `feat(training): kişisel rekor kutlaması`

---

### Görev 7: Dinlenmede motivasyon satırı

**Dosyalar:**
- Değiştir: `lib/ui/training/rest_screen.dart` (`Key('rest-motivation')` olan boş `SizedBox`)
- Test: `test/ui/training/rest_screen_test.dart`

**Arayüzler:**
- Kullanır: Görev 4 `motivationLineProvider(exerciseId)`.
- Davranış:
  - Boş `SizedBox` yerine `_MotivationLine(exerciseId: rest.exerciseId)` (yükseklik 56 aynı, `Key('rest-motivation')` korunur).
  - `ConsumerStatefulWidget`. Metni `initState`'te **bir kez** okur (`ref.read(motivationLineProvider(id).future)`) ve saklar. Aynı dinlenme boyunca değişmez. `exerciseId` değişirse (`didUpdateWidget`) yeniden okur.
  - null, yükleniyor ya da hata → boş alan (yükseklik korunur, metin yok).
  - Stil: `t.textMuted`, 14 pt, en çok 2 satır, ortalı.

- [ ] **Adım 1: Başarısız testleri yaz.**
  - sağlayıcı `'Dips: bu hafta 27 tekrar, geçen hafta 24.'` → metin görünür.
  - **sağlayıcı null** → `rest-motivation` var, metin yok, hata yok.
  - sağlayıcı hata fırlatır → hata yok, metin yok.
- [ ] **Adım 2: Çalıştır, başarısız olsun.**
- [ ] **Adım 3: Uygula.**
- [ ] **Adım 4: Çalıştır, geçsin.** `flutter test` + `flutter analyze`.
- [ ] **Adım 5: Commit.** `feat(training): dinlenmede motivasyon satırı`

---

### Görev 8: Özet ekranında "Rekorlar" bölümü (ERTELENDİ)

**Ön koşul:** Özet ekranına geçişteki donmanın (ANR) nedeni bulunmuş olmalı. Bulunmadıysa bu görev atlanır ve DEVAM.md'ye not düşülür (spec "Açık not").

**Dosyalar:**
- Değiştir: `lib/app/workout_providers.dart` (`workoutSummaryProvider` görünümüne `records`)
- Değiştir: `lib/ui/training/workout_summary_screen.dart`
- Test: `test/ui/training/workout_summary_test.dart`

**Arayüzler:**
- Kullanır: Görev 2 `sessionRecords`, Görev 4 `exerciseSets(..., excludingSessionId: sessionId)`.
- Davranış: `WorkoutSummaryView`'e `List<RecordBreak> records` eklenir (kaydedilmiş verilerden hesaplanır). Bölüm istatistik kartı ile maket arasında, başlık `'Rekorlar'`. Satır: `'<hareket> · <yeni> (önce <eski>)'`. Rekor yoksa bölüm hiç çizilmez.

- [ ] **Adım 1: Test:** iki rekorlu oturum → `'Rekorlar'` ve iki satır. Rekorsuz → `'Rekorlar'` yok.
- [ ] **Adım 2-4:** çalıştır (başarısız), uygula, çalıştır (geçer) + `flutter analyze`.
- [ ] **Adım 5: Commit.** `feat(training): özette rekorlar`

---

### Görev 9: Telefonda deneme (kullanıcıyla)

- [ ] APK: `flutter build apk --debug --dart-define-from-file=env.json`, telefona kur.
- [ ] Kullanıcı bir hareketi ikinci kez yapar ve öneriyi, neden satırını, rekor rozetini ve motivasyon satırını görür. Geri bildirim yeni görev olarak eklenir.
