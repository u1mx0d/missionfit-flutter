# Antrenman UX düzeltmeleri: uygulama planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
> **Bu projede yürütme:** kodu Antigravity CLI (`agy`) yazar; Claude her görevde `dart format`, `flutter analyze`, `flutter test`, inceleme ve commit yapar.

**Goal:** Antrenman sekmesinde başlatma ilk ekranda, hareket seçimi son yaptıklarla açılır ve seçilenler görünür, antrenmanda hareket çıkarılır/sıralanır, arama titremez, metin ≥ 12 pt.

**Architecture:** Alan katmanına (`ActiveWorkout`) iki saf işlem, denetleyiciye iki metot, sorgulara `recentExercises` eklenir. Gerisi UI.

**Tech Stack:** Flutter 3.50 / Dart 3.14, Riverpod, drift, go_router, shared_preferences.

**Spec:** `docs/superpowers/specs/2026-12-04-antrenman-ux-duzeltmeleri-design.md`

## Global Constraints

- Arayüz metni ve kod yorumları Türkçe.
- Sunucu şeması değişmez.
- Renkler yalnızca `mf(context)` token'ları; dokunma alanı ≥ 48 dp; metin ≥ 12 pt.
- Azaltılmış harekette yeni animasyon yok.
- Arama debounce 150 ms (Kalori `add_food_sheet.dart` `_onSearchChanged` / `_startSearch` kalıbı).
- Her görev sonunda `flutter analyze` temiz, `flutter test` yeşil (başlangıç 1044).

## Review Focus

1. **Şu anki hareket çıkarılınca:** sıradaki yapılmamış harekete, o yoksa bir öncekine geçilmeli; plan boşalırsa `currentExerciseId` null ve ekran "Başlamak için aşağıdan hareket ekle." gösterir. (Task 1, test `remove current exercise moves to next undone`, `remove last exercise empties plan`.)
2. **Set yapılmış hareketi çıkarma girişimi:** `StateError`, veri değişmez; UI'da düğme hiç görünmez. (Task 1 `remove exercise with sets throws`; Task 4 `no remove button for exercise with sets`.)
3. **Süren antrenman varken başlat bloğu:** blok görünmez, yalnızca "Süren antrenman" kartı. (Task 2 `resume card replaces start block`.)
4. **Hiç geçmişi olmayan yeni kullanıcı:** seçme ekranı boş liste değil ipucu + bölge çipleri gösterir; son antrenman satırı görünmez. (Task 2 `no recent workout row without history`; Task 3 `no history shows hint`.)
5. **Seçilenler şeridinde aynı hareket bölge değiştirince:** seçim korunur, tekrar dokununca kalkar, sıra numaraları güncellenir. (Task 3 `selection survives region change and renumbers`.)

---

### Task 1: Plan düzenleme alanı + son hareketler sorgusu

**Files:**
- Modify: `lib/domain/active_workout.dart`, `lib/app/active_workout_controller.dart`, `lib/data/workout/workout_queries.dart`, `lib/app/workout_providers.dart`
- Test: `test/domain/active_workout_test.dart`, `test/app/active_workout_controller_test.dart`, `test/data/workout/` altındaki sorgu testi

**Interfaces:**
- Produces:
  - `ActiveWorkout ActiveWorkout.removeExercise(String exerciseId)`: hareketin seti varsa `StateError`; yoksa plandan çıkarır. Çıkarılan `currentExerciseId` ise yeni değer: çıkarılandan sonraki ilk "hedef seti dolmamış" hareket, yoksa çıkarılandan önceki hareket, plan boşsa `null`.
  - `ActiveWorkout ActiveWorkout.moveExercise(String exerciseId, int newIndex)`: `newIndex` `[0, plan.length-1]` aralığına kısılır; `currentExerciseId` değişmez.
  - `Future<void> ActiveWorkoutController.removeExercise(String exerciseId)` ve `moveExercise(String exerciseId, int newIndex)`: `_serial` + `_savePlan` (mevcut `select` kalıbı).
  - `Future<List<ExerciseOption>> WorkoutQueries.recentExercises(String userId, {int limit = 15})`: `_lastDone` ile son yapılma tarihine göre azalan, `exercisesByIds` ile doldurulmuş, `lastDoneAt` dolu.
  - `recentExercisesProvider = FutureProvider.autoDispose<List<ExerciseOption>>`.

- [ ] **Step 1: Failing testler**
  - `remove exercise without sets removes it`
  - `remove exercise with sets throws` (plan ve setler değişmez)
  - `remove current exercise moves to next undone` (plan A(dolu) B(şu an) C(boş) D(boş): B çıkar → C)
  - `remove current last exercise moves to previous` (A B(şu an, son) → A)
  - `remove last exercise empties plan` (`currentExerciseId == null`)
  - `move exercise reorders and clamps index` (`moveExercise('A', 99)` → A en sonda)
  - Denetleyici: `removeExercise persists plan`, `moveExercise persists plan` (mevcut sahte repo kalıbıyla `savePlan` çağrıldı).
  - Sorgu: `recentExercises orders by last done and limits` (3 hareket, limit 2 → en yeni 2, sıra doğru).
- [ ] **Step 2:** `flutter test test/domain/active_workout_test.dart test/app/active_workout_controller_test.dart test/data/workout` → FAIL.
- [ ] **Step 3:** Uygula.
- [ ] **Step 4:** Aynı komut → PASS; `flutter test` yeşil.
- [ ] **Step 5:** Commit `feat(workout): antrenmanda hareket çıkar/sırala, son hareketler sorgusu`.

### Task 2: Antrenman sekmesi düzeni

**Files:**
- Modify: `lib/ui/training/training_screen.dart`, `lib/ui/training/template_sheet.dart` (gerekirse program listesi bileşenini dışa açmak için)
- Test: `test/ui/training/training_screen_test.dart`

**Interfaces:**
- Consumes: mevcut `recentWorkoutsProvider` (ya da `_Recents`'in kullandığı sağlayıcı), `startOrResume`, `planForExercisesProvider`, şablon sağlayıcıları.
- Davranış (spec §1):
  - Süren antrenman yoksa en üstte başlat bloğu (`Key('start-block')`): `FocusCta('Antrenmana başla')` → `/antrenman/basla`; altında son antrenman satırı (`Key('repeat-last')`, metin `'<ad> · <n> hareket · <gün etiketi>'`, sağda `Tekrarla` düğmesi) yalnızca geçmiş varsa; altında `Hazır programlar` satırı (`Key('open-templates')`, `Icons.chevron_right`) → alttan pencere, içinde bugünkü gruplu program listesi ve dokununca mevcut ayrıntı penceresi.
  - Süren antrenman varsa başlat bloğu yok; "Süren antrenman" kartı aynı yerde.
  - Ardından "Bu hafta" + maket + lejant + ipucu + bölge listesi (değişmez), sonra "Son antrenmanlar" (değişmez). Sayfa dibindeki "Hazır programlar" bölümü ve aradaki eski `FocusCta` kalkar.
  - Maket ipucu: `SharedPreferences` anahtarı `bodyMapHintSeen`; maket döndürülünce ya da bir kasa/bölgeye dokununca `true` yazılır; `true` iken ipucu yok. (Maket döndürme geri çağırması yoksa yalnızca kas dokunuşu yeterli; not düş.)
- [ ] **Step 1: Failing testler**
  - `start block visible without scrolling on phone size` → `tester.view.physicalSize = Size(412, 915)`, dpr 1, alt bar payı için `start-block` alt kenarı ≤ 915 − 100.
  - `repeat last starts workout in one tap` → `repeat-last` içindeki Tekrarla → `startOrResume` sonrası `/antrenman/odak` (mevcut test kalıbı).
  - `no recent workout row without history`.
  - `templates row opens template sheet` → pencerede ilk program adı görünür.
  - `resume card replaces start block`.
  - `body map hint hides after muscle tap` (SharedPreferences.setMockInitialValues).
- [ ] **Step 2:** `flutter test test/ui/training/training_screen_test.dart` → FAIL.
- [ ] **Step 3:** Uygula; eski konum beklentili testleri güncelle.
- [ ] **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat(training): başlat bloğu üstte, programlar pencerede`.

### Task 3: Hareket seçimi ve arama

**Files:**
- Modify: `lib/ui/training/start_workout_screen.dart`, `lib/ui/training/focus_sheets.dart` (`ExerciseSearchPage`)
- Create: `test/ui/training/start_workout_screen_test.dart` (yoksa)

**Interfaces:**
- Consumes: `recentExercisesProvider` (Task 1).
- Davranış (spec §2):
  - Varsayılan görünüm: başlık `'Son yaptıkların'` + `recentExercises` listesi (`CheckboxListTile`, alt yazı `'Son: <gün etiketi>'`). Liste boşsa `'Bir bölge seç ya da hareket ara.'`.
  - Bölge çipi seçiliyken bugünkü bölge listesi; aynı çip tekrar → varsayılan.
  - Seçilenler şeridi (`Key('selected-strip')`), CTA'nın üstünde, seçim varsa: yatay `ListView` çipleri `'<sıra> <ad>'` + kapat ikonu, `Key('selected-<id>')`, dokununca seçimden çıkar. Sıra = seçim sırası (başlatılan plan da bu sırada).
  - Arama: 150 ms debounce, önceki sonuçlar kalır, `LinearProgressIndicator` (`Key('exercise-search-progress')`), yalnızca son sorgu. Sonuç yoksa `'"<sorgu>" bulunamadı. Farklı bir ad dene ya da bölgeye göz at.'`; bölge çipleri görünür kalır.
  - `ExerciseSearchPage` (antrenman içi ekleme): aynı varsayılan liste (plandakiler hariç) ve aynı arama davranışı.
- [ ] **Step 1: Failing testler**
  - `default view lists recent exercises`
  - `no history shows hint`
  - `selected strip shows order and removes on tap` (A, B, C seç → `1 A`, `2 B`, `3 C`; B'ye dokun → `2 C`)
  - `selection survives region change and renumbers`
  - `start uses selection order` (başlatılan plan kimlikleri seçim sırasında)
  - `exercise search keeps previous results while loading`
  - `exercise search no result shows hint and region chips`
  - `in-workout add page lists recent exercises not in plan`
- [ ] **Step 2:** → FAIL.
- [ ] **Step 3:** Uygula.
- [ ] **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat(training): son hareketlerle açılan seçim, seçilenler şeridi, akıcı arama`.

### Task 4: Antrenmanda hareket listesi düzenleme

**Files:**
- Modify: `lib/ui/training/focus_sheets.dart` (`showExerciseList`), `lib/ui/training/focus_screen.dart` (`_showList`)
- Test: `test/ui/training/focus_screen_test.dart`

**Interfaces:**
- Consumes: `ActiveWorkoutController.removeExercise`, `moveExercise` (Task 1).
- Davranış (spec §3):
  - Pencere `ReorderableListView` (tutamak `Icons.drag_handle`); her satırda ayrıca `Icons.arrow_upward` / `Icons.arrow_downward` düğmeleri (ilk/son satırda pasif), `Key('move-up-<id>')`, `Key('move-down-<id>')`.
  - Seti olmayan satırda `Icons.close` "Çıkar" (`Key('remove-<id>')`, tooltip `'<ad> hareketini çıkar'`); seti olanda yok, yerine ilerleme `'2/3'`.
  - Satıra dokunma bugünkü gibi o harekete geçer ve pencereyi kapatır.
  - `showExerciseList` imzası genişler: `onMove: Future<void> Function(String id, int newIndex)`, `onRemove: Future<void> Function(String id)`, `removable: Set<String>`; pencere açıkken liste denetleyici durumundan yenilenir (Consumer ile `activeWorkoutControllerProvider` izlenir).
- [ ] **Step 1: Failing testler**
  - `list sheet removes exercise without sets`
  - `no remove button for exercise with sets`
  - `move down reorders plan`
  - `tapping row selects exercise and closes sheet` (mevcut davranış korunur)
- [ ] **Step 2:** → FAIL.
- [ ] **Step 3:** Uygula.
- [ ] **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat(training): antrenmanda hareket çıkar ve sırala`.

### Task 5: Antrenman ekranlarında 12 pt

**Files:**
- Modify: `lib/ui/training/focus_screen.dart:495`, `lib/ui/training/rest_screen.dart:290`, `lib/ui/training/workout_summary_screen.dart:137,314`, `lib/ui/training/training_style_picker.dart:177` (11 → 12; `mono ? 11 : …` olanlar `12`)
- Test: `test/ui/training/` altında `no training text below 12pt` (antrenman sekmesi, odak ekranı, dinlenme, özet pompalanır; Kalori `no calorie text below 12pt` testindeki RichText taraması kalıbı)
- [ ] **Step 1:** Failing test yaz → FAIL.
- [ ] **Step 2:** Uygula.
- [ ] **Step 3:** `flutter test` → PASS.
- [ ] **Step 4:** Commit `feat(training): en az 12 pt`.

### Task 6: Telefonda deneme (kullanıcıyla, Kalori Görev 8 ile birlikte)

- [ ] APK + `adb install -r`. Antrenman: sekme açılınca başlat bloğu görünür, Tekrarla, programlar penceresi, son yaptıklarla seçim + şerit, antrenmanda çıkar/sırala, maket ipucu bir kez.
