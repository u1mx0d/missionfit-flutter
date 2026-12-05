# Aşama 5 · Bugün ekranı ve akıllı içerik: uygulama planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
> **Bu projede yürütme:** kodu Antigravity CLI (`agy`) yazar; Claude her görevde `dart format`, `flutter analyze`, `flutter test`, inceleme ve commit yapar.

**Goal:** Bugün sekmesini kalori halkası, öneri kartı, antrenman/görev özetleri ve kaydırınca "Gidişat" (kilo eğrisi + hedef hareket ilerlemesi) ile yeniden kurmak; tartı geçmişi ve calisthenics hareketlerini eklemek.

**Architecture:** Saf kurallar `lib/domain/` (yeni `calorie_ring.dart`, `weight_trend.dart`, `goal_progress.dart`, `today_tip.dart`; `auto_tasks.dart` genişler). Tartı verisi `lib/data/weight/` (outbox kalıbı, `TaskRepository` gibi) ve yeni drift tablosu (şema v6). Bugün ekranı `lib/ui/today/` altında bölüm başına bir dosya. Sunucuya iki migration: `weight_logs` ve calisthenics hareketleri.

**Tech Stack:** Flutter 3.50 / Dart 3.14, Riverpod, drift, go_router, Supabase, uuid. Grafikler `CustomPainter` (yeni bağımlılık yok).

**Spec:** `docs/superpowers/specs/2026-12-05-asama-5-bugun-akilli-design.md` · Görsel taslak: https://claude.ai/artifact/37FbruoW2EKyFyH42vvr27

## Global Constraints

- Arayüz metni ve yorumlar Türkçe; renkler yalnızca `mf(context)` token'ları; **tek vurgu rengi** (vurgu + nötr griler; aşım yalnız `t.danger`).
- Metin ≥ 12 pt; dokunma alanı ≥ 48 dp; 4 temada metin 4,5:1, grafik öğesi/kenar 3:1.
- Pencereler `useRootNavigator: true`; liste sonunda yüzen alt bar + güvenli alan payı.
- Azaltılmış harekette (`MediaQuery.disableAnimations`) animasyon yok.
- Emoji ikon yok.
- Kalan kcal = hedef − alınan; aşım = alınan − hedef (> 0 ise); yakılan kalana eklenmez (mevcut `calorie_sentence.dart`).
- Tartı kimliği deterministik: `const Uuid().v5(Namespace.url.value, 'missionfit:wl:$userId:$localDate')`; günde tek kayıt.
- Profil `weightKg` her zaman en yeni tartı kaydına eşit; tüm kilo yazmaları `WeightRepository` üzerinden.
- Sunucu değişikliği olan görevlerden sonra: **önce `supabase db push` (kullanıcı onayıyla), sonra APK.**
- Her görev sonunda `flutter analyze` temiz, `flutter test` yeşil (başlangıç: görev 1 öncesi çalıştırılıp deftere yazılır).

## Review Focus

1. **Gece yarısı / saat dilimi:** ekran açıkken gün değişince halka, öğün kutuları, şu anki öğün ve tartı "bugün"ü yeni güne geçer; tartı `logged_on` profil saat dilimine göre. (Task 5 `log date uses profile timezone`; Task 2 `rollover updates ring` — `todayProvider` değişiminde yeniden çizim.)
2. **Birim lb:** Tartıl penceresi, kilo kartı ve 30 gün değişimi lb'de doğru; kayıt her zaman kg. (Task 4 `trend in lb`; Task 6 `sheet saves kg from lb`.)
3. **En yeni tartı silinir / geçmiş gün düzeltilir:** profil kilosu bir önceki kayda döner ya da değişmez; otomatik kalori hedefi buna uyar. (Task 5 `delete newest reverts profile`, `edit older keeps profile`.)
4. **İki cihaz aynı gün tartı girer:** aynı kimlik, sunucuda tek satır (son yazan kazanır). (Task 5 `same day same id`.)
5. **Hedef hareketin hiç kaydı yok / hedef kataloğa eşlenemiyor (eski istemci, katalog henüz yenilenmedi):** kart çökmez, boş durum metni. (Task 9 `missing exercise slug shows empty state`.)

---

### Task 1: Kalori halkası ve üst kat kuralları (saf Dart)

**Files:**
- Create: `lib/domain/calorie_ring.dart`
- Modify: `lib/domain/tasks.dart` (yalnız gerekirse: `nextUp` zaten var)
- Test: `test/domain/calorie_ring_test.dart`

**Interfaces:**
- Produces:
  - `enum RingMode { remaining, over, noTarget }`
  - `class CalorieRing { final RingMode mode; final double fill /*0..1*/; final int centerKcal; }` (== / hashCode)
  - `CalorieRing calorieRing({required double consumed, required int? target})`: hedef null/≤0 → `noTarget`, `fill 0`, `centerKcal = round(consumed)`; alınan ≤ hedef → `remaining`, `fill = consumed/target`, `centerKcal = target − round(consumed)`; aşım → `over`, `fill 1`, `centerKcal = round(consumed) − target`.
  - `String mealButtonLabel(Meal m)`: breakfast → "Kahvaltı ekle", lunch → "Öğle yemeği ekle", dinner → "Akşam yemeği ekle", snack → "Ara öğün ekle".
  - `String lastWorkoutLine({required LocalDate date, required LocalDate today, required String name, required int minutes, required int records})`: "Dün · İtiş · 52 dk · 1 rekor" (bugün → "Bugün", dün → "Dün", diğer → `date_labels` kısa gün adı; `records == 0` ise rekor parçası yok).
- [ ] **Step 1: Failing testler:** `ring remaining` (2200, 1450 → remaining, 0.659…, 750); `ring exact target` (2200, 2200 → remaining, 1.0, 0); `ring over` (2200, 2380 → over, 1.0, 180); `ring no target` (null, 900 → noTarget, 0, 900); `meal button labels`; `last workout line today/yesterday/older, without records`.
- [ ] **Step 2:** `flutter test test/domain/calorie_ring_test.dart` → FAIL.
- [ ] **Step 3:** Uygula.
- [ ] **Step 4:** PASS.
- [ ] **Step 5:** Commit `feat(today): kalori halkası kuralları`.

### Task 2: Bugün üst kat arayüzü (halka, makrolar, öğünler, antrenman, görevler)

**Files:**
- Modify: `lib/ui/today/today_screen.dart` (yalnız iskelet: selam + bölümleri sırayla dizer)
- Create: `lib/ui/today/today_calorie_block.dart`, `lib/ui/today/calorie_ring_painter.dart`, `lib/ui/today/today_workout_row.dart`, `lib/ui/today/today_tasks_row.dart` (mevcut `_TodayTasksRow` buraya taşınır ve genişler)
- Test: `test/ui/today/today_screen_test.dart` (mevcut testler güncellenir)

**Interfaces:**
- Consumes: Task 1; `showAddFoodSheet(context, meal:)`; `suggestedMealFor(minutes)`; `dailyNutritionSummary`; `macroTargetsProvider`; `burnedKcalProvider`; `recentWorkoutsProvider`; `weeklyBodyMapProvider`/haftalık oturumlar; `nextUp(...)` (`tasks.dart`); profil `displayName`.
- Produces: `TodayCalorieBlock`, `TodayWorkoutRow`, `TodayTasksRow` widget'ları (sonraki görevler `TodayScreen` listesine kart ekler).
- Davranış (spec §2, §4, §5): selamda görünen ad ("Günaydın, Alperen"; ad yoksa yalnız selam). Halka ≈148 dp, ortada `centerKcal` + alt yazı ("kcal kaldı" / "kcal fazla" / "kcal alındı"), `over` halka `t.danger`; `noTarget` altında "Hedefini belirle" (mevcut `/profil/vucut`). Halka 600 ms dolar, azaltılmış harekette anında. Yanında Alınan/Yakılan/Hedef. Makro 3 sütun (protein `t.accent`, karb `t.macroCarb`, yağ `t.macroFat`). 4 öğün kutusu: kcal ya da "—", şu anki öğün vurgu çerçeveli, dokununca `showAddFoodSheet(meal:)`. Ana düğme `mealButtonLabel(suggestedMealFor(now))`. Bloğun geri kalanına dokunmak mevcut gibi Kalori sekmesini bugünle açar. Antrenman satırı: "Bu hafta {n}", 7 gün yuvarlakları (yapılan vurgu dolgu, bugün çerçeve, 12 pt gün kısaltması), `lastWorkoutLine`; aktif antrenman varsa "Antrenman sürüyor · {dk} dk · {hareket}" ve dokununca antrenmana döner; hiç yoksa "Henüz antrenman yok. İlkini başlat.". Görevler satırı: "x / y", ince çubuk, "Sıradaki: 18:00 · Esneme 10 dk" ya da "Bugünkü görevler tamam"; görev yoksa mevcut "Görev ekle".
- [ ] **Step 1: Failing widget testleri:** `ring shows remaining 750`; `ring over shows danger text 180 kcal fazla`; `meal box tap opens add sheet for that meal`; `main button label follows current meal`; `workout row shows active workout`; `workout row empty state`; `tasks row shows next up`; `calorie error shows retry` (mevcut metin); `no overflow at textScale 1.3 on 360 dp`; `rollover updates ring` (`todayProvider` yeni güne geçince halka ve öğün kutuları yeni günün verisini gösterir).
- [ ] **Step 2:** `flutter test test/ui/today` → FAIL.
- [ ] **Step 3:** Uygula. Mevcut `today-calorie-card` / `today-tasks` anahtarları korunur ya da testler aynı commit'te güncellenir.
- [ ] **Step 4:** `flutter test` → PASS; 4 temada ekran görüntüsü (Claude, emülatör ya da telefon).
- [ ] **Step 5:** Commit `feat(today): kalori halkası, öğün kutuları, antrenman ve görev satırları`.

### Task 3: Telefonda deneme 1 (kullanıcıyla)

- [ ] APK: `flutter build apk --debug --dart-define-from-file=env.json`; `adb install -r build/app/outputs/flutter-apk/app-debug.apk`.
- [ ] Kullanıcı: senaryo 1-3 ve 8 (spec), 4 tema. Geri bildirim deftere yeni görev olarak yazılır.

### Task 4: Tartı eğilimi ve haftalık tartıl kuralları (saf Dart)

**Files:**
- Create: `lib/domain/weight_trend.dart`
- Modify: `lib/domain/auto_tasks.dart`
- Test: `test/domain/weight_trend_test.dart`, `test/domain/auto_tasks_test.dart`

**Interfaces:**
- Produces:
  - `class WeightEntry { final LocalDate date; final double kg; }`
  - `List<({LocalDate weekStart, double avgKg})> weeklyAverages(List<WeightEntry> entries, LocalDate today, WeekStartsOn start, {int weeks = 12})`: yalnız verisi olan haftalar, eskiden yeniye.
  - `double? changeOverDays(List<WeightEntry> entries, LocalDate today, {int days = 30})`: en yeni kayıt − (pencere başındaki ya da öncesindeki en yakın kayıt); karşılaştırılacak kayıt yoksa null.
  - `enum TrendDirection { right, flat, wrong }` ve `TrendDirection? trendDirection(double? changeKg, Goal? goal)`: lose/gain: |değişim| < 0,3 kg → flat, istenen yönde → right, ters → wrong; maintain: |değişim| < 0,5 kg → right, değilse wrong; değişim ya da goal null → null.
  - `String trendText(TrendDirection d)`: right → "doğru yönde", flat → "sabit", wrong → "ters yönde".
  - `auto_tasks.dart`: `AutoKind.weighIn`; `autoKindForSlug('weigh-in') == AutoKind.weighIn`; `AutoTaskSignals.weighedThisWeek` (bool, varsayılan false); `autoProgressFor(weighIn) → met: weighedThisWeek`.
- [ ] **Step 1: Failing testler:** `weekly averages group by week start`; `weekly averages skip empty weeks and cap 12`; `change over 30 days`; `change null with single entry`; `direction lose/gain flat threshold 0.3, maintain threshold 0.5`; `weigh-in slug maps to weighIn`; `weighIn met when weighed this week`.
- [ ] **Step 2:** FAIL. **Step 3:** Uygula. **Step 4:** PASS.
- [ ] **Step 5:** Commit `feat(weight): tartı eğilimi ve haftalık tartıl kuralı`.

### Task 5: Tartı veri katmanı (sunucu + yerel + senkron + profil)

**Files:**
- Create: `../saglik-app/supabase/migrations/20261205120000_weight_logs.sql`
- Modify: `lib/data/db/tables.dart` (+ `WeightLogs`), `lib/data/db/database.dart` (şema 6, `from < 6` → tablo oluştur), `lib/data/sync/remote_gateway.dart` (`syncTables`'a `'weight_logs'`, `tasks`'tan sonra)
- Create: `lib/data/weight/weight_repository.dart`, `lib/app/weight_providers.dart`
- Modify: `lib/ui/profile/body_goal_screen.dart`, `lib/app/onboarding_controller.dart` (kilo yazımı `WeightRepository.log` üzerinden), `lib/app/auto_task_sync.dart` (`weighedThisWeek` sinyali + haftanın `weigh-in` oluşumunu kapatma)
- Test: `test/data/weight/weight_repository_test.dart`, `test/app/auto_task_sync_test.dart`, `test/data/db/` (migration testi varsa)

**Interfaces:**
- Sunucu: `weight_logs(id uuid pk, user_id uuid not null references auth.users on delete cascade, logged_on date not null, weight_kg numeric(5,2) not null check (weight_kg between 30 and 300), created_at timestamptz default now(), updated_at timestamptz default now())`, `unique(user_id, logged_on)`, RLS: sahibi seç/ekle/güncelle/sil; `updated_at` tetikleyicisi diğer kullanıcı tablolarındaki gibi. Silme mevcut desen gibi **gerçek silme** (spec'teki `deleted_at` yerine; outbox `delete`).
- Yerel `WeightLogs`: `id, userId, loggedOn (text YYYY-MM-DD), weightKg (real), createdAt, updatedAt`.
- Produces:
  - `class WeightRepository { WeightRepository(AppDatabase db, OutboxRepository outbox, ProfileRepository profiles, {String? userId, DateTime Function()? clock}); }`
  - `static String logId(String userId, LocalDate date)` (Global Constraints'teki v5).
  - `Future<void> log(LocalDate date, double kg)`: upsert + outbox; o tarih en yeniyse (ya da eşitse) `profiles.update(userId, (p) => p.copyWith(weightKg: kg))`.
  - `Future<WeightEntry?> delete(LocalDate date)`: siler + outbox `delete`; silinen en yeniyse profil bir önceki kayda döner (kayıt kalmadıysa profil değişmez); geri alma için silinen kaydı döner.
  - `Stream<List<WeightEntry>> watchAll()` (tarih artan).
  - `weightRepositoryProvider`, `weightEntriesProvider` (StreamProvider) `lib/app/weight_providers.dart`'ta.
  - Auto sync: bu hafta (profil `weekStartsOn`) ≥ 1 tartı → `weigh-in` görevinin bu haftaki planlı oluşum tarih(ler)i için tamamlama yazılır (geçmiş gün de olabilir); kayıt silinip hafta boşalırsa otomatik tamamlama kalkar (elle işaretlenen kalır, mevcut kural).
- [ ] **Step 1: Failing testler:** `same day same id` (iki `log` aynı güne → tek satır, son değer); `log newest updates profile`; `edit older keeps profile`; `delete newest reverts profile`; `delete only entry keeps profile`; `outbox ops for upsert and delete`; `log date uses profile timezone` (sağlayıcı katmanında `todayProvider` tarihiyle); auto sync `weigh-in closes monday occurrence when weighed tuesday`, `weigh-in reopens when week emptied`; body goal ekranı `saving weight writes today log`.
- [ ] **Step 2:** FAIL. **Step 3:** Uygula (migration dosyası dahil). **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat(weight): tartı geçmişi tablosu, depo ve senkron`.
- [ ] **Step 6 (kullanıcı onayıyla):** `cd ../saglik-app && supabase db push`; Claude canlıda tabloyu ve RLS'yi doğrular.

### Task 6: Tartıl penceresi ve Kilo kartı

**Files:**
- Create: `lib/ui/today/weigh_in_sheet.dart`, `lib/ui/today/today_weight_card.dart`, `lib/ui/today/weight_chart_painter.dart`, `lib/ui/today/gidisat_header.dart`
- Modify: `lib/ui/today/today_screen.dart` (Gidişat başlığı + Kilo kartı)
- Test: `test/ui/today/weigh_in_sheet_test.dart`, `test/ui/today/today_weight_card_test.dart`

**Interfaces:**
- Consumes: Task 4, Task 5; `value_input.dart` / `weight_step.dart` (–/+ ve dokunarak yazma deseni, Antrenman'daki gibi); `units.dart`.
- Produces: `Future<void> showWeighInSheet(BuildContext context)`; `TodayWeightCard`.
- Davranış (spec §6a, Tartı geçmişi): pencere son kayıt (yoksa profil kilosu, o da yoksa 70 kg) ile dolu; –/+ 0,1 kg (lb'de 0,2); tarih çipi "Bugün" / "Dün"; 30–300 kg dışı Kaydet pasif + hata metni; Kaydet → `log`. Kart: büyük son kilo + birim, "30 günde −1,2 kg" ve `trendText`; ≥ 4 hafta veri → 12 hafta çizgi (vurgu çizgi, %14 dolgu, son noktada daire, ay adları); 1-3 hafta → sayı + "Grafik için en az 4 hafta tartı gerekiyor."; hiç kayıt → "Haftada bir tartıl, gidişatını burada gör." + Tartıl. Son kilo sayısına uzun basınca "Bugünkü/{tarih} kaydını sil" → sil + SnackBar "Geri al" (`log` ile geri yazar). Grafiğe `Semantics(label: '12 haftada 79,6 kg'dan 78,4 kg'a')`.
- [ ] **Step 1: Failing testler:** `sheet prefills last weight`; `sheet saves kg from lb`; `sheet blocks out of range`; `card shows chart with 4+ weeks`; `card shows hint with 2 weeks`; `card empty state opens sheet`; `trend in lb`; `long press delete and undo`.
- [ ] **Step 2:** FAIL. **Step 3:** Uygula. **Step 4:** PASS.
- [ ] **Step 5:** Commit `feat(today): tartıl penceresi ve kilo kartı`.
- [ ] **Step 6:** APK (db push sonrası) → kullanıcı senaryo 4'ü dener (Telefonda deneme 2).

### Task 7: Calisthenics hareketleri kataloğa

**Files:**
- Create: `../saglik-app/supabase/migrations/20261205130000_calisthenics_exercises.sql`
- Modify: `lib/data/sync/sync_engine.dart` (`catalogVersion = '3'`)
- Test: `test/data/sync/` mevcut katalog testleri (sürüm değişince yeniden indirme)

**Interfaces:**
- Produces: spec'teki 20 slug (handstand-hold, wall-handstand, pike-push-up, handstand-push-up, l-sit, tuck-l-sit, muscle-up, negative-pull-up, australian-row, front-lever, tuck-front-lever, planche-lean, tuck-planche, pistol-squat, assisted-pistol-squat, hollow-hold, rope-climb, box-jump, turkish-get-up, mobility-flow), ad ve `tracking` spec tablosundaki gibi. `equipment`/`type`/MET ve `exercise_muscles` satırları mevcut seed değer kümesinden (`seeds/02_exercises.sql`); `on conflict (slug) do nothing`. Kas eşlemesi `muscle_coverage` bölgelerine doğru düşmeli (handstand → omuz + kol + karın; front lever → sırt + karın; pistol → bacak).
- [ ] **Step 1:** Migration'ı yaz; `supabase db lint` / yerel doğrulama (varsa `supabase db reset` yerel), yoksa SQL'i Claude okuyarak inceler.
- [ ] **Step 2:** `catalogVersion` `'3'`; ilgili test (`catalog refreshes when version changes`) PASS.
- [ ] **Step 3:** Commit `feat(catalog): calisthenics ve fonksiyonel hareketler`.
- [ ] **Step 4 (kullanıcı onayıyla):** `supabase db push`; canlıda 20 hareket ve kas satırları sayılır.

### Task 8: Hedef ölçüleri (saf Dart)

**Files:**
- Create: `lib/domain/goal_progress.dart`
- Test: `test/domain/goal_progress_test.dart`

**Interfaces:**
- Consumes: `LoggedSet`, `recordValue`/`RecordMetric` (`records.dart`), `BodyRegion`.
- Produces:
  - `enum GoalMetric { maxReps, maxHoldSeconds, est1rmKg, weeklySets, maxWeightKg, longestMinutes, weeklyMinutes, weeklySessions }`
  - `class GoalSpec { final String goalKey; final List<String> slugs /*öncelik sırasıyla; boşsa bölge/tür*/; final BodyRegion? region; final GoalMetric metric; final List<GoalStep> steps; }`
  - `class GoalStep { final String slug; final double value; final String label; }` (ör. `GoalStep('handstand-hold', 45, '45 sn duvarsız')`)
  - `const Map<String, GoalSpec> goalSpecs` — spec'teki "Hedef ölçüleri" tablosu 24 anahtarın tamamı, basamaklar tablodaki sırayla.
  - `class GoalSession { final LocalDate date; final List<({String slug, String type, List<BodyRegion> regions, LoggedSet set})> sets; final int minutes; }`
  - `class GoalProgress { final String trackedSlug /*gösterilen hareket*/; final GoalMetric metric; final List<double?> weekly /*8 hafta, eskiden yeniye, veri yoksa null*/; final double? best; final double? change8w; final GoalStep? nextStep; }`
  - `GoalProgress? goalProgress(String goalKey, List<GoalSession> sessions, LocalDate today, WeekStartsOn start)`: bilinmeyen anahtar → null. "Yoksa" kuralı: `slugs` sırasıyla ilk kaydı olan hareket izlenir; hiçbiri yoksa ilk slug ve tüm haftalar null. `est1rmKg` = Epley `w × (1 + r/30)` (set başına, haftalık en iyi). `nextStep` = haftalık en iyinin (ilgili slug için) henüz geçmediği ilk basamak.
  - `String goalValueText(GoalMetric m, double v, WeightUnit unit)` ("31 sn", "8 tekrar", "62,5 kg", "3 antrenman", "45 dk", "14 set").
- [ ] **Step 1: Failing testler:** `handstand uses wall when no free hold`; `handstand next step 45 sn duvarsız after 31`; `pullup max reps weekly best`; `bench est 1rm epley`; `bigger arms weekly sets by region`; `consistency weekly sessions`; `8 weeks with gaps as null`; `all 24 goal keys have specs` (`goalMovesByStyle` değerlerinin hepsi `goalSpecs`'te); `unknown key null`.
- [ ] **Step 2:** FAIL. **Step 3:** Uygula. **Step 4:** PASS.
- [ ] **Step 5:** Commit `feat(goals): hedef hareket ölçüleri ve basamaklar`.

### Task 9: Hedef hareket kartı

**Files:**
- Create: `lib/ui/today/today_goal_card.dart`, `lib/ui/today/goal_bars_painter.dart`, `lib/app/goal_providers.dart`
- Modify: `lib/data/workout/workout_queries.dart` (`Future<List<GoalSession>> goalSessions(String userId, {required DateRange window})`: tamamlanmış oturumlar, set + hareket slug/type + bölgeler), `lib/ui/today/today_screen.dart`
- Test: `test/ui/today/today_goal_card_test.dart`, `test/data/workout/` (sorgu testi)

**Interfaces:**
- Consumes: Task 8; profil `goalMoves`; `goalMoveLabels`.
- Produces: `goalProgressProvider` (family: goalKey → `GoalProgress?`), seçili hedef `selectedGoalProvider` (SharedPreferences'ta son seçim; listede yoksa ilk hedef).
- Davranış (spec §6b): çipler (36 dp görünür, 48 dp dokunma), seçili dolgulu; başlık altında "{Hareket adı} · {ölçü adı}"; büyük `best` + birim, sağda "8 haftada +19 sn"; 8 sütun (bu hafta vurgu, diğer nötr, null hafta ince iz); basamak cümlesi "Bir sonraki basamak: {label}."; hedef yok → "Hedef hareket seçersen ilerlemeni burada görürsün." + "Hedef seç" (Profil > Antrenman tarzım); kayıt yok → "Henüz {hareket} kaydın yok." + ilk basamak adı.
- [ ] **Step 1: Failing testler:** `chips switch goal`; `selection remembered`; `no goals empty state`; `no records empty state`; `missing exercise slug shows empty state` (katalogda slug yok); `bars semantics summary`.
- [ ] **Step 2:** FAIL. **Step 3:** Uygula. **Step 4:** PASS.
- [ ] **Step 5:** Commit `feat(today): hedef hareket kartı`.

### Task 10: Öneri kuralları (saf Dart)

**Files:**
- Create: `lib/domain/today_tip.dart`
- Test: `test/domain/today_tip_test.dart`

**Interfaces:**
- Consumes: `BodyRegion`, `goalMovesByRegion` (`motivation.dart`), `goalSpecs` (Task 8), `Meal`.
- Produces:
  - `sealed class TipAction` → `TipNone`, `TipStartWorkout(List<String> slugs)`, `TipAddFood(Meal meal)`, `TipOpenTraining`.
  - `class TodayTip { final String title; final String body; final String? actionLabel; final TipAction action; }`
  - `class TipInputs { final int nowMinutes; final bool activeWorkout; final bool trainedToday; final int consecutiveTrainingDays /*bugün hariç, dünden geriye*/; final Map<BodyRegion, int?> daysSinceRegion /*null = 14 günde hiç*/; final Map<BodyRegion, double> setsLast7; final List<String> goalKeys; final double proteinG; final int? proteinTargetG; final Meal currentMeal; final bool hasAnyWorkout; final Set<String> catalogSlugs; }`
  - `abstract interface class TodayTipSource { TodayTip? tipFor(TipInputs i); }` ve `class RuleTipSource implements TodayTipSource`.
  - Kurallar spec "Öneri kuralları" 1-7 sırasıyla, ilk uyan. Sabitler: bölge eşiği 3 gün, dinlenme eşiği 3 ardışık gün, saat sınırı 21:00 (1260 dk). Bölge adları: chest "Göğüs", back "Sırt", shoulders "Omuz", arms "Kol", core "Karın", legs "Bacak"; başlık "{Ad} günü". Hareket listesi: hedefin basamak slug'ları + `const Map<String, List<String>> goalSupportSlugs` (hedef başına tamamlayıcılar; ör. handstand → pike-push-up, dips, hollow-hold) — `catalogSlugs`'ta olmayanlar atılır, en çok 4. Gövde metni: "{n} gündür {ad küçük harf} çalışmadın. {Hedef etiketi} hedefin için {hareket1} ve {hareket2} seni en hızlı ilerletir." (n null → "Son iki haftada {ad} çalışmadın."). Dinlenme: başlık "Dinlenme günü", gövde "3 gündür üst üste çalıştın. Bugün esneme yap, kaslar dinlenirken büyür.", eylem `TipStartWorkout(['mobility-flow'])` "Esneme yap". Protein: başlık "Protein: {kalan} g kaldı", eylem `TipAddFood(currentMeal)` "Yemek ekle". Bitti: "Bugünkü iş tamam" / "Toparlanma da antrenmanın parçası." / `TipNone`. İlk: "İlk antrenmanını başlat" / `TipOpenTraining`.
- [ ] **Step 1: Failing testler:** her kural için bir test (1 aktif → null; 2 protein eksik → protein; 2 protein tamam → bitti; 3 üç gün üst üste → dinlenme; 4 21:30 protein tamam → null; 5 handstand hedefi, omuz 4 gün → "Omuz günü" + slug listesi katalogla süzülü; 5 front_lever sırt 2 karın 5 → karın; 6 hedef bölgeleri taze → en az set yapılan bölge; 7 geçmiş yok → ilk). Ayrıca `kural sırası: aktif antrenman diğerlerini ezer`.
- [ ] **Step 2:** FAIL. **Step 3:** Uygula. **Step 4:** PASS.
- [ ] **Step 5:** Commit `feat(tips): kural tabanlı Bugün önerisi`.

### Task 11: Bugün için kartı ve eylemler

**Files:**
- Create: `lib/ui/today/today_tip_card.dart`, `lib/app/tip_providers.dart`
- Modify: `lib/ui/today/today_screen.dart` (kalori bloğundan sonra), `lib/data/workout/workout_queries.dart` (`Future<Map<String, String>> exerciseIdsBySlugs(Iterable<String> slugs)` ve `TipInputs` için bölge son günleri — mevcut `_lastDone`/coverage sorguları yeniden kullanılır)
- Test: `test/ui/today/today_tip_card_test.dart`

**Interfaces:**
- Consumes: Task 10; `planForExercisesProvider`; `ActiveWorkoutController.start(plan, name:)`; `showAddFoodSheet`.
- Produces: `todayTipProvider` (`TodayTip?`), `TodayTipCard`.
- Davranış: kart "BUGÜN İÇİN" başlığı, `title` (display font 22), `body` (15), eylem varsa kenarlıklı düğme (`actionLabel`). `TipStartWorkout` → slug'lar → id → plan → `start(plan, name: title)` → antrenman ekranı; `TipAddFood` → `showAddFoodSheet(meal:)`; `TipOpenTraining` → `/antrenman`. Öneri null → kart yok (boşluk yok).
- [ ] **Step 1: Failing testler:** `tip card hidden when null`; `start workout builds plan from slugs`; `add food opens sheet for meal`; `card shows title and body`.
- [ ] **Step 2:** FAIL. **Step 3:** Uygula. **Step 4:** PASS.
- [ ] **Step 5:** Commit `feat(today): Bugün için öneri kartı`.

### Task 12: Son inceleme ve telefonda deneme 3 (kullanıcıyla)

- [ ] Claude: spec kontrol listesi 4 temada (kontrast hesapları deftere), 1,3× yazı, azaltılmış hareket, alt bar payı.
- [ ] Bağımsız son inceleme (tüm dal).
- [ ] APK → kullanıcı senaryo 1-8. Geri bildirim yeni görev olarak deftere.
- [ ] `DEVAM.md` güncellenir.
