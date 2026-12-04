# Kalori UX düzeltmeleri: uygulama planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
> **Bu projede yürütme:** kodu Antigravity CLI (`agy`) yazar; Claude her görevde `dart format`, `flutter analyze`, `flutter test`, inceleme ve commit yapar (hafıza: agy-code-delegation).

**Goal:** Kalori ekranlarında tek pencerede çoklu ekleme, favoriler, kaydırarak silme, tutarlı satır/varsayılan miktar, net hiyerarşi ve 4 temada okunabilirlik.

**Architecture:** Veri katmanına yalnızca favori okuma/yazma eklenir (tablo, RLS ve senkron zaten var). Geri kalan her şey UI: ekleme penceresi "oturum" durumu tutar ve miktar/elle giriş ekranlarını kendi üstünde açar; Kalori sekmesinde seçim kavramı kalkar.

**Tech Stack:** Flutter 3.50 / Dart 3.14, Riverpod, drift, go_router, uuid 4.

**Spec:** `docs/superpowers/specs/2026-12-04-kalori-ux-duzeltmeleri-design.md`

## Global Constraints

- Tüm arayüz metni Türkçe; kod yorumları Türkçe (projedeki gibi).
- Sunucu şeması değişmez; yeni migration yok.
- Renk: yalnızca tema token'ları (`mf(context)`); vurgu + nötr; aşım anlamında yalnızca `t.danger`.
- Dokunma alanı en az 48×48 dp.
- Metin en az 12 pt; normal metin 4 temada (monoDark, monoLight, canliDark, canliLight) ≥ 4,5:1.
- Azaltılmış harekette (`MediaQuery.disableAnimationsOf`) tüm yeni animasyonlar süresiz.
- Süreler: hızlı ekle "✓" 1200 ms, sütundan öğüne gidişte parlama 600 ms, arama debounce 150 ms.
- Her görev sonunda `flutter analyze` temiz, `flutter test` yeşil (başlangıç: 991 test).
- APK gerekirse: `flutter build apk --debug --dart-define-from-file=env.json`.

## Review Focus

1. **Aynı yemeği iki cihazda çevrimdışı favorilemek:** sunucuda `unique (user_id, food_id)` var; farklı `id` ile iki insert senkronu sonsuza dek hata verir. Beklenen: favori `id`'si kullanıcı + yemekten türetilmiş deterministik uuid v5; ikinci insert yok sayılır. (Görev 2, test `favorite id is deterministic`.)
2. **Pencere oturumunda kayıt varken sistem geri tuşu / aşağı kaydırma ile kapatma:** beklenen "Bitti" ile aynı: SnackBar + toplu geri al. (Görev 3, test `closing by barrier still shows summary snackbar`.)
3. **Oturumda eklenen kayıt miktar ekranından sonra düzenlenmiş/silinmişse toplu geri al:** silinmiş kaydı tekrar silmeye çalışmak hata vermemeli. (Görev 3, test `undo all ignores already deleted entries`.)
4. **Hızlı yazarken eski sorgunun cevabı yeni sorgudan sonra gelmesi:** ekranda yalnızca son sorgunun sonucu kalmalı. (Görev 4, test `stale search result does not replace newer one`.)
5. **Geçmiş bir günde ekleme:** oturum özeti ve geri al seçili günün kayıtlarına dokunur; "bugün" ile karışmaz. (Görev 3, test `session on past day logs to selected date`.)

---

### Task 1 (Görev 1): Ortak varsayılan miktar + ortak yemek satırı

**Files:**
- Create: `lib/ui/calories/food_row.dart`
- Modify: `lib/ui/calories/add_food_sheet.dart` (üç satır türü `FoodRow`'a geçer; `_formatCategorySubtitle`, `_formatRecentAmount` kalkar)
- Test: `test/ui/calories/food_row_test.dart`

**Interfaces:**
- Produces:
  - `typedef Portion = ({double amount, AmountUnit unit});`
  - `Portion defaultPortion(FoodItem item)`: `item.per100.defaultServingGrams > 0` ise `(1, serving)`, yoksa `(100, g)`.
  - `String portionLabel(FoodItem? item, double amount, AmountUnit unit)`: porsiyon ve `amount == 1` ve `servingLabel` doluysa `servingLabel`; diğer durumlarda `formatAmount(amount)` + ` g` / ` porsiyon` / ` adet`.
  - `class FoodRow extends StatelessWidget` parametreleri: `Key? rowKey, Key? addKey, required String title, required String subtitle, required String quickAddLabel, required bool busy, required bool justAdded, required VoidCallback onTap, required VoidCallback onQuickAdd, VoidCallback? onLongPress`.
  - Görünüm: başlık 15 pt `t.text` w500; alt yazı 13 pt `t.textMuted`; sağda 48×48 hızlı ekle. `justAdded` true iken ikon `Icons.check`, daire dolgusu `t.accent`, ikon `t.onAccent`; semantik etiket "Eklendi".

- [ ] **Step 1: Failing testler**
  - `defaultPortion uses 1 serving when serving grams exist` → tavuk (150 g porsiyon) için `(1.0, AmountUnit.serving)`.
  - `defaultPortion uses 100 g without serving` → `defaultServingGrams: 0` için `(100.0, AmountUnit.g)`.
  - `portionLabel prefers serving label for one serving` → `'1 porsiyon (150 g)'`; 2 porsiyonda `'2 porsiyon'`; 80 g'da `'80 g'`.
  - `FoodRow shows check when justAdded` → `find.byIcon(Icons.check)` bir tane; `justAdded: false` iken `Icons.add`.
  - `FoodRow long press calls onLongPress`.
- [ ] **Step 2:** `flutter test test/ui/calories/food_row_test.dart` → FAIL (dosya yok).
- [ ] **Step 3:** `food_row.dart`'ı yaz; `add_food_sheet.dart`'taki son yediklerin, kategori ve arama satırlarını `FoodRow`'a geçir. Alt yazı: son yediklerde `portionLabel(r.item, r.amount, r.unit) · <kcal> kcal`; kategori ve aramada `defaultPortion` miktarının kcal'i (`foodEntryCalc`). Arama satırı artık hızlı ekle içerir. Satıra dokununca miktar ekranı `defaultPortion` ile açılır (bugün 100 g sabit: `_openFoodItemAmount` düzelir). `_quickAddFoodItem` da `defaultPortion` kullanır.
- [ ] **Step 4:** `flutter test test/ui/calories` → PASS (eski `add_flow_test` beklentileri 100 g varsayıyorsa porsiyona güncellenir; değişen beklentiyi commit mesajında yaz).
- [ ] **Step 5:** Commit `feat(calories): ortak yemek satırı ve varsayılan miktar`.

### Task 2 (Görev 2): Favoriler veri katmanı

**Files:**
- Modify: `lib/data/food/food_repository.dart`, `lib/data/food/food_queries.dart`, `lib/app/food_providers.dart`
- Test: `test/data/food/food_repository_test.dart`, `test/data/food/food_queries_test.dart`

**Interfaces:**
- Produces:
  - `FoodRepository.setFavorite(FoodItem item, {required bool favorite}) → Future<void>`: ekleme `favorite_foods` satırı (`id`, `user_id`, `food_id` | `custom_food_id`, `created_at`, `updated_at`) + outbox `favorite_foods.upsert`; çıkarma satırı siler + outbox `favorite_foods.delete`. Zaten olan durumu tekrar istemek hiçbir şey yapmaz.
  - Favori `id`: `const Uuid().v5(Namespace.url.value, 'missionfit:fav:$userId:${foodId ?? 'c:$customFoodId'}')`.
  - `FoodQueries.favorites(String userId) → Future<List<RecentFood>>`: favori yemekler, ad sırasıyla (Türkçe karşılaştırma için mevcut yardımcı varsa onu kullan). `amount/unit/kcal` = o yemeğin **son kaydı** varsa onun miktarı, yoksa `defaultPortion` (Görev 1) ile hesaplanmış değer; `lastAt` son kayıt ya da `created_at`.
  - `FoodQueries.isFavorite(String userId, FoodItem item) → Future<bool>`.
  - `favoriteFoodsProvider = FutureProvider<List<RecentFood>>`; `isFavoriteProvider = FutureProvider.autoDispose.family<bool, String>`; anahtar `foodId ?? 'c:$customFoodId'`.
  - `setFavorite` sonrası çağıran `ref.invalidate(favoriteFoodsProvider)` yapar.

- [ ] **Step 1: Failing testler**
  - `setFavorite true inserts row and enqueues upsert`
  - `setFavorite false deletes row and enqueues delete`
  - `setFavorite true twice keeps one row` (satır sayısı 1, outbox'ta tek upsert anahtarı)
  - `favorite id is deterministic` → aynı kullanıcı + yemek için iki ayrı repo örneğinde aynı `id`.
  - `favorites returns last logged amount` → 80 g kaydı olan favoride `amount == 80, unit == g`; kaydı olmayan porsiyonlu favoride `(1, serving)`.
  - `favorites works for custom foods`.
- [ ] **Step 2:** `flutter test test/data/food` → FAIL.
- [ ] **Step 3:** Uygula (yukarıdaki imzalar).
- [ ] **Step 4:** `flutter test test/data/food` → PASS; senkron testleri (`test/data/sync`) de yeşil.
- [ ] **Step 5:** Commit `feat(food): favori yemekler veri katmanı`.

### Task 3 (Görev 3): Ekleme penceresi oturumu (çoklu ekleme)

**Files:**
- Modify: `lib/ui/calories/add_food_sheet.dart`, `lib/ui/calories/calories_screen.dart`, `lib/ui/calories/food_amount_screen.dart`, `lib/ui/calories/manual_food_screen.dart`
- Test: `test/ui/calories/add_flow_test.dart`

**Interfaces:**
- Consumes: `FoodRow` (Görev 1), `FoodRepository.add` (→ `LoggedFood`), `copyMeal`.
- Produces:
  - `FoodAmountSaved` → `const FoodAmountSaved([this.entry])`, `final LoggedFood? entry` (yeni eklemede dolu).
  - `ManualFoodScreen` eklediği kaydı `LoggedFood` olarak döndürür (bugün `true`).
  - `FoodRepository.copyMeal` kopyalanan kayıtları döndürecek şekilde: `Future<List<LoggedFood>> copyMeal(...)` (bugün `Future<int>`; çağıranlar `.length` kullanır).
  - `showAddFoodSheet(context, meal:)` → `Future<AddFoodSession>`; `class AddFoodSession { final Meal meal; final List<LoggedFood> added; }` (boşsa hiçbir şey eklenmedi). `AddFoodOpenAmount` / `AddFoodOpenManual` / `AddFoodLogged` sonuç sınıfları kalkar: pencere miktar ve elle giriş ekranlarını kendisi açar.
  - Pencere, ekranları `GoRouter.maybeOf(context)?.push('/kalori/miktar' | '/kalori/elle', extra:)` ile açar (go_router yoksa `Navigator.push`); pencere kapanmaz, dönüşte kayıt oturuma eklenir.
- Davranış (spec §1):
  - Hızlı ekle: kayıt yazılır, satır 1200 ms `justAdded`, `HapticFeedback.lightImpact()`; pencere açık.
  - "Dünkü öğünü tekrarla": kopyalar, kart "✓ Eklendi" ve devre dışı.
  - Alt çubuk (oturum boş değilse): `'${mealLabels[meal]} · $n yemek · ${formatInt(kcal)} kcal'` + dolu `Bitti` (`Key('sheet-done')`), altında "Listede yok mu? Elle gir".
  - Kapanış (Bitti, sürükleme, geri, dışarı dokunma) → `CaloriesScreen` oturum boş değilse SnackBar: `'${mealDative[meal]} $n yemek eklendi.'`, eylem `Geri al` → oturumdaki her kayıt için `repo.delete(id)`; zaten silinmiş kayıt hatası yutulur.

- [ ] **Step 1: Failing testler**
  - `quick add keeps sheet open and shows counter` → iki hızlı ekleme sonrası pencere açık, `find.text('Kahvaltı · 2 yemek · <toplam> kcal')`.
  - `done closes sheet and shows summary snackbar` → `'Kahvaltıya 2 yemek eklendi.'`.
  - `closing by barrier still shows summary snackbar`.
  - `undo all deletes session entries` → depo sahtesinde iki kayıt silindi.
  - `undo all ignores already deleted entries` → biri önceden silinmişken geri al istisna atmaz, diğeri silinir.
  - `amount screen opens above sheet and returns to it` → satıra dokun, miktar ekranında kaydet, pencere hâlâ görünür ve sayaç 1.
  - `manual entry returns to sheet with entry counted`.
  - `repeat yesterday marks card added and keeps sheet open`.
  - `session on past day logs to selected date` → seçili gün dün iken eklenen kaydın `date`'i dün.
  - `empty session shows no snackbar`.
- [ ] **Step 2:** `flutter test test/ui/calories/add_flow_test.dart` → FAIL.
- [ ] **Step 3:** Uygula.
- [ ] **Step 4:** `flutter test` → tümü PASS.
- [ ] **Step 5:** Commit `feat(calories): tek pencerede çoklu ekleme ve toplu geri al`.

### Task 4 (Görev 4): Arama, favoriler bölümü ve pencere ayrıntıları

**Files:**
- Modify: `lib/ui/calories/add_food_sheet.dart`, `lib/domain/food_categories.dart` (yalnızca ızgara sırası), `lib/ui/calories/food_amount_screen.dart` (yıldız)
- Test: `test/ui/calories/add_flow_test.dart`, `test/ui/calories/food_amount_test.dart` (yoksa oluştur)

**Interfaces:**
- Consumes: `favoriteFoodsProvider`, `isFavoriteProvider`, `FoodRepository.setFavorite` (Görev 2); `FoodRow.onLongPress` (Görev 1).
- Produces: `const List<String> foodCategoryGridOrder` = `foodCategoryOrder` eksi `'other'` (16 öğe); `foodCategoryOrder` aynen kalır.
- Davranış:
  - Arama: 150 ms debounce; yeni sonuç gelene dek önceki liste kalır; yükleme sırasında arama alanının altında 2 px `LinearProgressIndicator` (`Key('search-progress')`). Yalnızca son sorgunun sonucu gösterilir.
  - Sonuç yok: `'"<sorgu>" bulunamadı.'` + `MfButton` `'Elle ekle: "<sorgu>"'` (`Key('search-manual-add')`; ek uyumu kurmamak için bu biçim) → elle giriş ekranı `initialName: sorgu`.
  - Favoriler bölümü: son yediklerin üstünde, başlık `'Favoriler'`; boşsa bölüm yok. Satır hızlı ekle = favorinin miktarı.
  - Uzun basma (tüm `FoodRow`'lar, `item` olanlar): alttan küçük menü, tek seçenek `'Favorilere ekle'` / `'Favorilerden çıkar'`.
  - Miktar ekranı başlık çubuğu: yıldız `IconButton` (`Key('favorite-toggle')`), `tooltip` `'Favorilere ekle'`/`'Favorilerden çıkar'`, `Semantics(toggled:)`; yalnızca `item` biliniyorsa görünür.
  - Izgara `foodCategoryGridOrder` (4×4); altında `TextButton` `'Diğer'` (`Key('food-category-other')`).
  - Saat düğmesi: `Icon(Icons.schedule, size: 18)` + saat metni; `▾` kalkar.
  - Pencere yüksekliği: `min(h * 0.82, h - viewInsets.bottom - padding.top - 8)`.
  - Pencere içi başlık/etiketler en az 12 pt (bugün 13 olanlar kalır).

- [ ] **Step 1: Failing testler**
  - `search keeps previous results while loading` → "tav" sonuçları ekrandayken "tavu" yazılır, bekleyen sorgu sırasında "Tavuk göğsü" hâlâ görünür ve `search-progress` var.
  - `stale search result does not replace newer one` → sahte sorgu "ta" için geç, "tav" için erken döner; ekranda "tav" sonucu kalır.
  - `no result offers manual add with name` → `search-manual-add`'e dokun, elle giriş ekranında ad alanı `'levrek ızgara'`.
  - `favorites section lists favorites above recents` ve `no favorites section when empty`.
  - `long press toggles favorite` → `setFavorite(item, favorite: true)` çağrıldı.
  - `amount screen star toggles favorite`.
  - `category grid shows 16 tiles and other link`.
- [ ] **Step 2:** İlgili testler → FAIL.
- [ ] **Step 3:** Uygula.
- [ ] **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat(calories): akıcı arama, favoriler ve pencere ayrıntıları`.

### Task 5 (Görev 5): Kalori sekmesi: hiyerarşi, silme, aşım, iskelet

**Files:**
- Modify: `lib/ui/calories/meal_flow.dart`, `lib/ui/calories/calorie_summary.dart`, `lib/ui/calories/calories_screen.dart`
- Test: `test/ui/calories/meal_flow_test.dart`, `test/ui/calories/calories_screen_test.dart`

**Interfaces:**
- Consumes: `showAddFoodSheet` → `AddFoodSession` (Görev 3).
- Produces: `MealFlow`'dan `selectedMeal` / `onSelectMeal` kalkar; sütun dokunuşu `MealFlow` içinde kaydırır (dış geri çağırma yok). `MealFlow.onDeleteEntry: ValueChanged<LoggedFood>?` eklenir. `CalorieSummary` `burnedKcal`'ı sekmede de gösterir.
- Davranış (spec §2):
  - Kalem satırı: ad 15 pt `t.text`; miktar 13 pt `t.textMuted` adın yanında (`Text.rich`); kcal 15 pt `t.text` sağa yaslı. Öğün adı 17 pt w700; öğün kcal 16 pt.
  - Ekle düğmesi boş ve dolu öğünde aynı: `'+ ekle'` metinli, en az 48 dp; şu anki öğünde dolgu `t.accent` / yazı `t.onAccent`, diğerlerinde `t.border` çerçeve / `t.text` yazı.
  - Seçim ve nabız kalkar (`_pulse`, `isSelected`, `meal-selected-*`). Dilime dokunma → `ensureVisible` + blok arka planı `t.accent` %12 → 0, 600 ms (azaltılmış harekette yok). Sütun dokunma genişliği 48 dp (çizim 14 px, ortalı).
  - Kaydırarak silme: kalem satırı `Dismissible(direction: endToStart)`, arka plan `t.danger` + `Icons.delete_outline` (ikon `Colors.white`); silince mevcut "silindi · Geri al" SnackBar'ı (`_openEdit` içindeki kod bir yardımcıya çıkarılır, iki yol da onu çağırır).
  - Yakılan: `burnedKcal > 0` iken çubuğun altında `'Antrenman · <n> kcal yakıldı'` (12 pt `t.textMuted`, `Key('burned-line')`); kalan hesabı değişmez.
  - Aşım: kalori çubuğu, sütunun hedefi aşan kısmı ve AŞIM değeri `t.danger`. Makro aşımında değerin yanında `'+<fark>'` 12 pt `t.textMuted` (`Key('macro-over-<label>')`).
  - Akış altındaki `'hedef <n>'` metni kalkar.
  - Yükleniyor: spinner yerine iskelet (`Key('calories-skeleton')`): üç sütun yeri, çubuk, 4 öğün satırı; `t.surfaceMuted` bloklar.
  - Grafik semantiği: `'Kahvaltı 420, öğle boş, akşam 680, atıştırmalık boş kilokalori. Hedef 2.200.'` (hedef yoksa son cümle yok).

- [ ] **Step 1: Failing testler**
  - `entry row shows name and kcal in text color` → ad ve kcal `Text` stil rengi `t.text`.
  - `empty and filled meals use same add button` → her öğünde `find.text('+ ekle')` (4 adet).
  - `tapping slice scrolls without selection state` → `meal-selected-*` yok; animasyon `pumpAndSettle` ile biter (sonsuz nabız yok).
  - `swipe deletes entry and offers undo` → `drag` sola, `repo.delete` çağrıldı, `'Geri al'` görünür.
  - `burned line shows only when burned` (0 → yok, 320 → `'Antrenman · 320 kcal yakıldı'`).
  - `over target uses danger color` → `kcal-fill` rengi `t.danger`.
  - `macro over shows plus difference` → protein 142/120 → `'+22'`.
  - `no target text under flow` → `find.textContaining('hedef ')` yok.
  - `loading shows skeleton`.
  - `flow semantics lists meals`.
- [ ] **Step 2:** → FAIL.
- [ ] **Step 3:** Uygula; eskiyen seçim testlerini kaldır/güncelle.
- [ ] **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat(calories): net hiyerarşi, kaydırarak silme, tek aşım rengi`.

### Task 6 (Görev 6): Miktar ekranı

**Files:**
- Modify: `lib/ui/calories/food_amount_screen.dart`
- Test: `test/ui/calories/food_amount_test.dart`

**Interfaces:**
- Consumes: `FoodAmountSaved(entry)` (Görev 3), yıldız (Görev 4).
- Davranış (spec §3):
  - `_LiveMacroStrip` yerine: ortada kcal 36 pt (`Key('amount-kcal')`), altında tek satır `P <p> · K <k> · Y <y> g` 16 pt (harfler `t.macroProtein` / `t.macroCarb` / `t.macroFat`).
  - Hazır çipler adımlayıcının altında: porsiyonda `½`, `1`, `1½`, `2` (değerler 0.5/1/1.5/2), gramda `50`, `100`, `150`, `200`; `Key('preset-<değer>')`; mevcut miktara eşit çip seçili. Çipe dokunma `_manualKcal`'ı sıfırlar.
  - Başlık `maxLines: 2`, `overflow: ellipsis`.
  - Adet birimi: `FoodItem`'da `pieceGrams` yok → davranış değişmez (spec'teki koşullu madde atlandı; not düş).

- [ ] **Step 1: Failing testler**
  - `kcal is the largest number` → `amount-kcal` font boyutu 36, makro satırı 16.
  - `serving presets set amount` → `preset-1.5` → değer `1,5`, kcal = 1,5 porsiyon.
  - `gram presets shown in gram unit` → `preset-150`.
  - `long title wraps to two lines`.
- [ ] **Step 2:** → FAIL.
- [ ] **Step 3:** Uygula.
- [ ] **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat(calories): miktar ekranında büyük kalori ve hazır miktarlar`.

### Task 7 (Görev 7): Okunabilirlik ve kontrast

**Files:**
- Modify: `lib/ui/calories/*.dart` (etiket boyutları, saydamlıklar, metin ölçeği)
- Create: `test/ui/theme/contrast_test.dart`

**Interfaces:**
- Produces: `double contrastRatio(Color a, Color b)` test yardımcısı (test dosyası içinde; WCAG göreli parlaklık formülü).
- Davranış (spec §4):
  - 10 pt ve 11 pt tüm metinler → 12 pt (ALINAN/KALAN/HEDEF/PROTEİN/KARB/YAĞ/MİKTAR/ÖĞÜN/KCAL, makro hedefi, kategori adları, tarih şeridi gün adları dahil).
  - Boş öğün adı ve "boş": `t.textMuted`, saydamlık yok.
  - Büyük sayılar: `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3)` içinde; `FittedBox` taşma emniyeti olarak kalır.

- [ ] **Step 1: Failing testler**
  - `textMuted meets 4.5 on background and surface in all themes` (4 palet × 2 zemin).
  - `macro colors meet 4.5 on background` (her temada `macroCarb`, `macroFat`; vurgu için en düşük kontrastlı vurgu rengi raporlanır, eşik 3,0: büyük/kalın kullanım).
  - `no calorie text below 12pt` → Kalori sekmesi + pencere + miktar ekranı pompalanır, tüm `RenderParagraph`'larda yazı boyutu ≥ 12.
  - `numbers scale up to 1.3` → `textScaler: TextScaler.linear(2)` ile ALINAN değerinin etkin ölçeği 1,3.
- [ ] **Step 2:** → FAIL.
- [ ] **Step 3:** Uygula. Kontrast testi bir paleti geçemezse token değiştirilmez, durum not edilip Claude'a bildirilir (tema kararı kullanıcıda).
- [ ] **Step 4:** `flutter test` → PASS; `flutter analyze` temiz.
- [ ] **Step 5:** Commit `feat(calories): en az 12 pt ve 4 temada kontrast`.

### Task 8 (Görev 8): Telefonda deneme (kullanıcıyla)

- [ ] APK: `flutter build apk --debug --dart-define-from-file=env.json`, `adb install -r build/app/outputs/flutter-apk/app-debug.apk`.
- [ ] 4 temada: kahvaltıya 4 yemek tek pencerede ekle → Bitti → toplu geri al; aramada olmayan yemek → elle ekle; favori yıldızla + pencerede gör; kalemi kaydırarak sil + geri al; sistem yazı boyutunu büyüt → taşma yok.
- [ ] Geri bildirimler yeni görev olarak bu plana eklenir; `DEVAM.md` güncellenir.
