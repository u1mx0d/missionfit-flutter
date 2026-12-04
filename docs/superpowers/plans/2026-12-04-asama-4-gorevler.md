# Aşama 4 · Görevler: uygulama planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
> **Bu projede yürütme:** kodu Antigravity CLI (`agy`) yazar; Claude her görevde `dart format`, `flutter analyze`, `flutter test`, inceleme ve commit yapar.

**Goal:** "Yakında" olan Görevler sekmesini; günlük liste, esnek seri, otomatik görevler, bildirim ("Yaptım") ve bilinç öğeleriyle (7 gün şeridi, neden, en çok aksayan) çalışır hale getirmek.

**Architecture:** Saf kurallar `lib/domain/` (mevcut `tasks.dart`, `streak.dart` genişler); yazma/okuma `lib/data/tasks/` (outbox kalıbı, `FoodRepository` gibi); otomatik tamamlama ve bildirim planlama `lib/app/` servisleri; ekranlar `lib/ui/tasks/`. Sunucu şeması değişmez.

**Tech Stack:** Flutter 3.50 / Dart 3.14, Riverpod, drift, go_router, flutter_local_notifications (mevcut `NotificationService`), uuid.

**Spec:** `docs/superpowers/specs/2026-12-04-asama-4-gorevler-design.md` · Görsel taslak: https://claude.ai/artifact/B14f9VCWWPrZnpepzCUhQ3

## Global Constraints

- Arayüz metni ve yorumlar Türkçe; renkler yalnızca `mf(context)` token'ları; tek vurgu rengi; gecikme ve "en çok aksayan" nötr renkte (`t.danger` kullanılmaz).
- Metin ≥ 12 pt; dokunma alanı ≥ 48 dp; 4 temada metin 4,5:1, ikon/kenar 3:1.
- Pencereler `useRootNavigator: true`; yüzen ekleme düğmesi yok; liste altı yüzen bar + güvenli alan payı.
- Azaltılmış harekette animasyon yok; titreşim: işaretlemede hafif, gün tamamlanınca orta (bir kez).
- Emoji ikon yok (seri: `Icons.local_fire_department_rounded`).
- Tamamlama kimliği deterministik: `const Uuid().v5(Namespace.url.value, 'missionfit:tc:$taskId:$localDate')` (`task_completions` sunucuda insert-only ve (task_id, local_date) tekil; iki cihaz aynı satırı üretir).
- Seri kuralı: gün sayılır ⇔ `scheduled > 0` ve (`scheduled ≥ 5` ise `completed ≥ ceil(scheduled × 0,8)`, değilse `completed ≥ scheduled − 1`); `scheduled == 1` ise `completed == 1`. Planlı görevi olmayan gün atlanır; bugün eksikse seri bozulmaz.
- Otomatik görevler (varsayılan görev slug'ına göre): `workout-3x` = o gün bitmiş ≥ 1 antrenman; `log-meals` = o gün kahvaltı, öğle ve akşamın üçünde de ≥ 1 kayıt; `protein-goal` = günlük protein ≥ profil hedefi. Yalnızca **bugün** değerlendirilir.
- Her görev sonunda `flutter analyze` temiz, `flutter test` yeşil (başlangıç 1078).

## Review Focus

1. **Otomatik görev verisi geri alınırsa** (bugünkü antrenman silinir, öğün silinir): bugünkü tamamlama kalkar; kullanıcının elle "Bugün elle tamamla" dediği otomatik tamamlama kalkmaz. (Task 3 `auto completion removed when data reverts`, `manual completion of auto task survives revert`.)
2. **Gece yarısı / saat dilimi:** sekme açıkken gün değişince liste, seri ve "sıradaki" yeni güne geçer; tamamlama `localDate`'i profil saat dilimine göre. (Task 5 `day rollover refreshes list`.)
3. **Bildirimden "Yaptım" uygulama kapalıyken:** tamamlama yerel diske ve outbox'a yazılır, o günün bildirimi iptal; uygulama açılınca liste işaretli. (Task 4 `background done action writes completion`.)
4. **Görev durdurulur/silinir:** bekleyen bildirimleri iptal edilir; silmede geçmiş tamamlamalar da silinir, durdurmada kalır; seri ve haftalık oran buna göre. (Task 2 `delete removes completions`, `pause keeps completions`; Task 4 `plan cancelled for paused task`.)
5. **Az görevli gün ve esnek seri sınırları:** 1, 2, 4, 5, 6 görevli günlerde kural doğru (Task 1 tablo testi).

---

### Task 1: Alan kuralları (esnek seri, 7 gün, sıradaki, en çok aksayan)

**Files:**
- Modify: `lib/domain/streak.dart`, `lib/domain/tasks.dart`
- Test: `test/domain/tasks_test.dart` (+ `streak` testleri aynı dosyada ya da `test/domain/streak_test.dart`)

**Interfaces:**
- Produces:
  - `bool dayCounts({required int scheduled, required int completed})` (Global Constraints'teki kural).
  - `taskStreak(...)` artık `dayCounts` kullanır (imza aynı); `({int current, bool todayComplete})`'e `int neededToday` eklenir: bugünün sayılması için kalan görev sayısı (≥ 0).
  - `List<bool?> lastDays(TaskDef task, Set<String> done, LocalDate today, {int days = 7})`: en eskiden bugüne; görev o gün planlı değilse `null`, planlıysa yapıldı mı.
  - `TaskOccurrence? nextUp(List<TaskOccurrence> today, int nowMinutes)`: bitmemiş, saati ≥ şimdi olan en erken saatli görev; yoksa `null`.
  - `({String taskId, int done, int scheduled})? mostMissed(List<TaskDef> tasks, List<TaskCompletion> completions, DateRange window, LocalDate today)`: pencerede en az 3 kez planlı görevler arasında oran en düşük olan; eşitlikte daha çok planlı olan; hepsi tam ise `null`.
- [ ] **Step 1: Failing testler**
  - `dayCounts` tablosu: (1,1)=true (1,0)=false (2,1)=true (4,3)=true (4,2)=false (5,4)=true (5,3)=false (6,5)=true (6,4)=false (0,0)=false.
  - `streak counts flexible days and skips empty days`; `streak neededToday` (6 görev, 3 bitti → 2).
  - `lastDays marks unscheduled as null` (Pzt/Çar/Cum görevi).
  - `nextUp skips completed and past`; `nextUp null without timed tasks`.
  - `mostMissed picks lowest rate with min 3 scheduled`; `mostMissed null when all done`.
- [ ] **Step 2:** `flutter test test/domain` → FAIL.
- [ ] **Step 3:** Uygula. Mevcut `taskStreak` çağıranları (`home.dart`) derlenmeye devam etmeli.
- [ ] **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat(tasks): esnek seri, 7 gün geçmişi, sıradaki ve en çok aksayan`.

### Task 2: Veri katmanı (sorgular, depo, sağlayıcılar)

**Files:**
- Create: `lib/data/tasks/task_queries.dart`, `lib/data/tasks/task_repository.dart`, `lib/app/task_providers.dart`
- Test: `test/data/tasks/task_repository_test.dart`, `test/data/tasks/task_queries_test.dart` (kurulum: `test/data/food/` testlerindeki bellek içi drift + outbox kalıbı)

**Interfaces:**
- Produces:
  - `class TaskItem { TaskDef def; String? note; String? defaultSlug; }` (`defaultSlug` = `default_tasks.slug`, `tasks.default_task_id` üzerinden).
  - `TaskQueries`: `Stream<List<TaskItem>> watchTasks(String userId)` (aktif + durdurulmuş; durdurulmuş `def.isActive == false`), `Stream<List<TaskCompletion>> watchCompletions(String userId, DateRange window)`, `Future<List<DefaultTaskOption>> defaultTasks()` (`id, slug, titleTr, category, suggestedTime, repeatRule`; `sortOrder` sırası).
  - `TaskRepository`: `Future<String> create({required String title, String? note, String? time, required RepeatRule repeat, required LocalDate startDate, String? defaultTaskId})`, `Future<void> update(TaskItem item, {...aynı alanlar})`, `Future<void> setActive(String id, {required bool active})`, `Future<void> delete(String id)` (görevin bütün tamamlamaları da silinir, ikisi de outbox), `Future<void> setCompleted(String taskId, LocalDate date, {required bool completed})` (id: Global Constraints'teki uuid v5; tamamlama yoksa ekle / varsa sil; idempotent).
  - Sağlayıcılar: `taskQueriesProvider`, `taskRepositoryProvider`, `tasksProvider` (StreamProvider<List<TaskItem>>), `taskCompletionsProvider` (son 35 gün penceresi), `defaultTasksProvider`.
- [ ] **Step 1: Failing testler:** `create enqueues upsert`, `setCompleted is idempotent and uses v5 id`, `setCompleted false deletes`, `delete removes completions` (outbox'ta tamamlama silmeleri), `pause keeps completions`, `watchTasks joins default slug`, `defaultTasks ordered by sort_order`.
- [ ] **Step 2:** → FAIL. **Step 3:** Uygula (`repeat_rule` JSON: `{"type":"daily"}` / `{"type":"weekly","days":[1,3,5]}` / `{"type":"once"}`). **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat(tasks): görev deposu, sorgular ve sağlayıcılar`.

### Task 3: Otomatik görevler

**Files:**
- Create: `lib/domain/auto_tasks.dart`, `lib/app/auto_task_sync.dart`
- Modify: `lib/app/task_providers.dart`
- Test: `test/domain/auto_tasks_test.dart`, `test/app/auto_task_sync_test.dart`

**Interfaces:**
- Consumes: `TaskRepository.setCompleted` (Task 2); mevcut antrenman (`workout_sessions` bitmiş, yerel gün) ve kalori (`food_entries` öğünleri, protein toplamı, `macroTargetsProvider`) okumaları.
- Produces:
  - `enum AutoKind { workout, meals, protein }`; `AutoKind? autoKindForSlug(String? slug)` (`workout-3x`, `log-meals`, `protein-goal`).
  - `class AutoProgress { bool met; double? value; double? target; String? label; }` (protein: `92 / 140 g`; öğünler: `2 / 3 öğün`; antrenman: değer yok).
  - `autoTaskProgressProvider = Provider.family<AutoProgress?, String /*taskId*/>` (bugün için).
  - `AutoTaskSync`: bugünkü otomatik görevler için `met` değişince `setCompleted` yazar. Elle tamamlama ayrımı: elle tamamlanan otomatik görev, yerel `shared_preferences` anahtarı `autoTaskManual:<taskId>:<date>` ile işaretlenir; işaretliyse veri geri alınınca silinmez.
- [ ] **Step 1: Failing testler:** `autoKindForSlug maps three slugs`, `meals needs breakfast lunch dinner`, `protein met at target`, `auto completion written when met`, `auto completion removed when data reverts`, `manual completion of auto task survives revert`, `only today evaluated`.
- [ ] **Step 2:** → FAIL. **Step 3:** Uygula; `AutoTaskSync` uygulama açıkken çalışır (kabukta bir kez `ref.listen`). **Step 4:** → PASS.
- [ ] **Step 5:** Commit `feat(tasks): antrenman, öğün ve protein görevleri kendiliğinden tamamlanır`.

### Task 4: Görev bildirimleri ve "Yaptım"

**Files:**
- Modify: `lib/data/notifications/notification_service.dart` (görev kanalı `taskChannelId` mevcut), `lib/app/task_providers.dart`
- Create: `lib/app/task_reminders.dart`, `lib/data/notifications/task_actions.dart` (`rest_actions.dart` kalıbı: açıksa ana isolate, kapalıysa arka planda diske yazar)
- Test: `test/app/task_reminders_test.dart`, `test/data/notifications/task_actions_test.dart`

**Interfaces:**
- Consumes: `notificationPlan(...)` (mevcut), `TaskRepository.setCompleted`, `NotificationSettings.taskLeadMinutes`.
- Produces:
  - `NotificationService`: `Future<void> scheduleTask(PlannedNotification n, {required String body, required String payload})`, `Future<void> cancelTasks()` (yalnızca görev bildirimleri; dinlenme bildirimine dokunmaz). Eylem kimliği `taskActionDone = 'task_done'`, etiket `Yaptım`, `showsUserInterface: false`.
  - Bildirim gövdesi: `note` varsa `“<note>.” Serin <n> gün, bugün <done>/<scheduled>.`, yoksa `Serin <n> gün, bugün <done>/<scheduled>.`; başlık `HH:MM · <title>`. Otomatik görevlere bildirim **planlanır** ama "Yaptım" eylemi eklenmez.
  - `TaskReminders.reschedule()`: `cancelTasks` + yeni plan; görevler/tamamlamalar/ayar değişince ve uygulama açılışında çağrılır; bildirimler kapalıysa (`enabled == false`) yalnızca iptal.
  - İzin: ilk **saatli** görev kaydedildiğinde `requestPermission()` (Task 6 çağırır: `Future<void> ensureTaskPermission()`).
- [ ] **Step 1: Failing testler:** `reschedule plans timed active tasks only`, `plan cancelled for paused task`, `completed today not notified`, `body includes note and streak`, `auto task has no done action`, `background done action writes completion` (sahte veritabanıyla), `disabled settings cancels all task notifications`.
- [ ] **Step 2:** → FAIL. **Step 3:** Uygula. **Step 4:** → PASS.
- [ ] **Step 5:** Commit `feat(tasks): görev hatırlatmaları ve bildirimden Yaptım`.

### Task 5: Görevler sekmesi

**Files:**
- Create: `lib/ui/tasks/tasks_screen.dart`, `lib/ui/tasks/task_row.dart`
- Modify: `lib/ui/router.dart` (`/gorevler` → `TasksScreen`)
- Test: `test/ui/tasks/tasks_screen_test.dart`

**Interfaces:**
- Consumes: Task 1-3 sağlayıcı ve fonksiyonları; `todayProvider`.
- Davranış (spec "Tasarım" + görsel taslak 1-3, 5):
  - Başlık `Görevler` + tarih + `+` (`Key('add-task')`, tooltip `Görev ekle`; Task 6 penceresini açar).
  - Özet kartı (`Key('task-summary')`): `done/scheduled`, ilerleme parçaları, seri (ikon + sayı), satır: `neededToday > 0` → `Seri için bugün <n> görev daha.`, değilse `Bugün seriye sayıldı.`
  - Sıradaki kartı (`Key('next-up')`, vurgu zemin): `nextUp` varsa `HH:MM · <ad>` + `<s> sa <d> dk sonra` / `<d> dk sonra`; otomatikse "Otomatik" etiketi.
  - Gruplar: Sabah (<12:00), Öğleden sonra (12-18), Akşam (≥18), Saatsiz; Mono'da başlıklar büyük harf (mevcut tema kalıbı).
  - Satır (`Key('task-<id>')`, en az 64 dp): onay dairesi (otomatikte kesikli), başlık (bitti: soluk + üstü çizili), "Otomatik" etiketi, otomatik ilerleme çubuğu + metin, meta (`09:00 · her gün` / `Pzt Çar Cum` / `bir kez`), 7 gün şeridi (`aria-hidden`; son kare bugün). Dokun → `setCompleted` (otomatikte dokunma açıklama SnackBar'ı: `Bugün bir antrenman bitirince kendiliğinden tamamlanır.` vb.). Uzun bas → menü: Düzenle, Durdur, (otomatikte) Bugün elle tamamla.
  - Semantics: `'<ad>, <meta>, son 7 günde <n>, tamamlandı|tamamlanmadı[, otomatik tamamlanır]'`, `checked`.
  - "Bugün tamam" anı: `neededToday` 0'a ilk düştüğünde ve bütün görevler bittiğinde özet kartı vurgu zemine döner: `Bugün tamam.` + seri + (varsa) `Bu hafta en çok "<ad>" görevini aksattın.`; orta titreşim bir kez.
  - Alt satır: `Bu hafta %<oran> · geçen hafta %<oran>` → dokununca haftalık bakış penceresi (görev başına `<done>/<scheduled>`, en çok aksayan `en çok aksayan` yazısıyla, nötr).
  - Durdurulmuş görevler listenin sonunda katlanmış "Durdurulanlar (<n>)" bölümü.
  - Boş durum (`Key('tasks-empty')`): `Küçük görevler, büyük alışkanlık.` + açıklama + `defaultTasks` çipleri kategoriye göre (Hareket/Beslenme/Zihin ve uyku/Sağlık), otomatik olanlarda `OTO`; çipe dokun → `create` (saat/tekrar önerisiyle) ; `Kendi görevini ekle` düğmesi.
  - Yükleniyor: iskelet; hata: `Görevler yüklenemedi.` + `Tekrar dene`.
- [ ] **Step 1: Failing testler:** `empty state chips add task in one tap`, `tapping row completes and undoes`, `auto row tap explains and does not complete`, `summary shows needed for streak`, `next up shows nearest timed task`, `day done banner once`, `groups by time of day`, `paused section collapsed`, `day rollover refreshes list`, `weekly sheet lists most missed neutrally`, `no task text below 12pt` (`test/ui/training/min_font.dart` yardımcısı), `tap targets meet guideline`.
- [ ] **Step 2:** → FAIL. **Step 3:** Uygula. **Step 4:** → PASS.
- [ ] **Step 5:** Commit `feat(tasks): Görevler sekmesi`.

### Task 6: Görev ekle / düzenle penceresi

**Files:**
- Create: `lib/ui/tasks/task_edit_sheet.dart`
- Test: `test/ui/tasks/task_edit_sheet_test.dart`

**Interfaces:**
- Consumes: `TaskRepository` (Task 2), `ensureTaskPermission()` (Task 4), `defaultTasksProvider`.
- Produces: `Future<void> showTaskEditSheet(BuildContext context, {TaskItem? existing})` (`useRootNavigator: true`, `isScrollControlled`).
- Davranış (görsel taslak 4): öneri çipleri (yalnız yeni görevde) ad/saat/tekrar doldurur; `Görev adı` (zorunlu; boşsa Kaydet pasif), `Neden? · isteğe bağlı` (`note`; yardım `Bildirimde ve düzenlemede hatırlatılır.`), Tekrar (`Her gün` / `Belirli günler` → Pzt…Paz çipleri, en az 1 gün / `Bir kez` → tarih, varsayılan bugün), Saat (isteğe bağlı; `showTimePicker`; yardım `<lead> dk önce hatırlatılır`), `Kaydet`. Düzenlemede ayrıca `Durdur`/`Devam ettir` ve `Sil` (alt kısımda ayrık). Sil → pencere kapanır, SnackBar `Görev silindi.` + `Geri al` (geri al: görev ve tamamlamaları geri yazılır). Kaydedilmemiş değişiklikle kapatmada `Değişiklikler kaydedilmesin mi?` (Vazgeç / Kaydetme). İlk saatli görev kaydında `ensureTaskPermission()`.
- [ ] **Step 1: Failing testler:** `save disabled without title`, `suggestion chip fills fields`, `weekly requires a day`, `save creates task with note and time`, `first timed task asks permission`, `edit pauses task`, `delete then undo restores task and completions`, `dismiss with changes asks confirmation`, `no text below 12pt`.
- [ ] **Step 2:** → FAIL. **Step 3:** Uygula. **Step 4:** → PASS.
- [ ] **Step 5:** Commit `feat(tasks): görev ekle/düzenle penceresi`.

### Task 7: Bugün sekmesi satırı ve kontrast

**Files:**
- Modify: `lib/ui/today/today_screen.dart`
- Test: `test/ui/today/` (mevcut Bugün testi), `test/ui/theme/contrast_test.dart`

- Davranış: Bugün ekranında `Görevler <done>/<scheduled>` satırı (`Key('today-tasks')`, görev yoksa `Görev ekle`), dokununca `/gorevler`. Kontrast testine Görevler'in kullandığı çiftler (vurgu zemin üstü metin, soluk metin, kenar) 4 temada eklenir.
- [ ] Testler: `today shows task progress and opens tab`, `today without tasks offers add`, kontrast vakaları → FAIL → uygula → PASS → commit `feat(today): görev ilerleme satırı`.

### Task 8: Telefonda deneme (kullanıcıyla)

- [ ] APK + `adb install -r`: boş durumdan öneriyle ekleme, kendi görevini neden + saatle ekleme (izin istenir), bildirim 10 dk önce + "Yaptım" (uygulama kapalıyken), antrenman bitirince "Antrenman yap" kendiliğinden, 6 görevde 5'i bitince seri, durdur/sil + geri al, 4 tema, büyük yazı.
