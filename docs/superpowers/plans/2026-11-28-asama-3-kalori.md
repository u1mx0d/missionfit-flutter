# Aşama 3: Kalori — Uygulama planı

> **Ajanlar için:** Kodu Antigravity (`agy`) yazar, görev görev. Claude her görevden sonra `dart format --line-length 100`, `flutter analyze`, `flutter test`, gerekirse telefonda ekran görüntüsüyle inceler ve commit/push eder. Adımlar `- [ ]` ile izlenir.

**Amaç:** Kalori sekmesi (tarih şeridi, konuşan cümle, üç sütun, makro satırı, akış sütunu), ekleme/düzenleme/silme akışı, makro hedefleri (kural + elle) ve Bugün kartı.

**Mimari:** Kurallar saf Dart (`lib/domain/macro_targets.dart`, `lib/domain/calorie_sentence.dart`, mevcut `food.dart`, `nutrition.dart`). Veri `lib/data/food/` (drift sorguları + outbox yazımı, `workout_repository.dart` kalıbı). Sağlayıcılar `lib/app/food_providers.dart`. Ekranlar `lib/ui/calories/`.

**Teknoloji:** Flutter 3.50 / Dart 3.14, Riverpod 3, drift, go_router, Supabase (yalnızca senkron).

**Spec:** `docs/superpowers/specs/2026-11-28-asama-3-kalori-design.md`

## Genel kısıtlar
- Türkçe metin; sayılar `formatInt` (1.650), `formatAmount` (102,5). Satır genişliği 100.
- `lib/domain` Flutter ve `lib/data` içe aktarmaz; `lib/ui` `lib/data` içe aktarmaz (modeller `lib/app/*_providers.dart` `export` satırından).
- Tema: `mf(context)`; Mono/Canlı farkı `t.family == ThemeFamily.mono`; Mono rakamları `t.numberFont`. Mono'da tek vurgu rengi (protein), karb/yağ iki gri; Canlı'da üç ayrı makro rengi (temaya `macroProtein/macroCarb/macroFat` eklenir, zemine ≥ 3:1).
- Dokunma ≥ 48 dp; makrolar ad + gram yazılı (yalnız renk değil).
- Yazımlar outbox ile (çevrimdışı çalışır). Sunucu sınırları: `food_entries.grams > 0`; `custom_foods.kcal_per_100g ≤ 950`, makro/100 g ≤ 100.
- **Yakılan kalori KALAN'a eklenmez** (yalnızca cümlede bilgi).
- Geçmiş günler bugünkü hedefle değerlendirilir. Gelecek gün seçilemez.
- Sunucu sütunu: önce `supabase db push` (kullanıcı onayı), sonra APK.

## İnceleme odağı
1. **Gece yarısı / saat dilimi:** Kayıt `localDate`'i profil saat dilimine göre; saat düzenlemesi günü değiştirmez. Test: Görev 3 `saat düzenlemesi aynı günde kalır`.
2. **Hedef yok** (profil eksik): ekran çökmez, cümle "Bugün X kcal aldın." + "Hedefini belirle"; makro hedefi yoksa yalnız gram. Test: Görev 1 ve 4.
3. **Hedef aşımı:** KALAN yerine "AŞIM 120"; akış sütunu hedefi geçer, aşan kısım vurgu. Test: Görev 4.
4. **Elle giriş sınır aşımı** (10 g / 200 kcal): kayıt eklenir, kişisel yemek yazılmaz. Test: Görev 3.
5. **Sil → Geri al:** aynı kimlikle geri gelir, outbox'ta tek son durum. Test: Görev 3.

---

### Görev 1: Makro hedefi ve konuşan cümle kuralları (saf Dart)

**Dosyalar:** Oluştur `lib/domain/macro_targets.dart`, `lib/domain/calorie_sentence.dart`; testler `test/domain/macro_targets_test.dart`, `test/domain/calorie_sentence_test.dart`.

**Arayüzler:**
```dart
typedef MacroTargets = ({int? protein, int? carb, int? fat}); // gram
MacroTargets autoMacroTargets({double? weightKg, int? calorieTarget, required bool losing});
MacroTargets effectiveMacroTargets(MacroTargets auto, {int? protein, int? carb, int? fat}); // alan alan: elle > oto
bool macrosDeviate(MacroTargets t, int calorieTarget); // |4p+4c+9f − hedef| > %10
class SentencePart { const SentencePart(this.text, {this.bold = false}); final String text; final bool bold; }
List<SentencePart> calorieSentence({
  required bool isToday, required double consumed, required int? target,
  required double protein, required int? proteinTarget, required double burned, required bool hasEntries,
});
```
Kural: protein = kilo × 1,8 (losing 2,0); yağ = hedef × 0,25 / 9; karb = (hedef − 4p − 9f) / 4, alt sınır 0; 5 g'a yuvarla. Kilo ya da hedef yoksa ilgili alan null (kilo yoksa protein null; hedef yoksa yağ/karb null). Cümle varyantları spec §1.2'deki birebir metinler; yakılan > 0 ise "…aldın, **420** kcal yaktın, hedefe…" (yalnız "Diğer" varyantında).

- [ ] Testler: 80 kg, 2.400 kcal, korumada → protein 145 (144→145), yağ 65 (66,7→65), karb (2400−580−585)/4=308,75→310. losing → protein 160. Kilo yok → protein null. effective: protein elle 150, diğerleri oto. macrosDeviate true/false. Cümle: kayıt yok bugün/geçmiş, aşım 120, kalorin dolmak üzere (kalan 200/2400, protein 100/160), diğer bugün/geçmiş, yakılan 420, hedef yok. `bold` parçalar sayılar.
- [ ] `flutter test test/domain/macro_targets_test.dart test/domain/calorie_sentence_test.dart` başarısız → yaz → geçsin; `flutter analyze`.
- [ ] Commit `feat(calories): makro hedefi ve konuşan cümle kuralları`.

### Görev 2: Profilde elle makro hedefleri (sunucu + yerel)

**Dosyalar:** `~/projelerim/saglik-app/supabase/migrations/20261128120000_macro_targets.sql` (yeni), `lib/data/db/tables.dart` (`Profiles`'a `proteinTargetG`, `carbTargetG`, `fatTargetG` nullable int), `lib/data/db/database.dart` (schemaVersion 5; `from < 5`: üç `addColumn` + `profiles` imlecini sil, v3 kalıbı), `build_runner`, `lib/data/profile/profile_repository.dart` (`Profile` alanları, `fromRow`, payload, `fromRemote`, `copyWith`), sütun yetkisi migration'da (training_style migration'ındaki `grant update (...)` kalıbı). Testler: mevcut profil repo/senkron test dosyaları.

Migration: `alter table public.profiles add column protein_target_g smallint check (protein_target_g between 0 and 500), add column carb_target_g smallint check (between 0 and 1000), add column fat_target_g smallint check (between 0 and 400);` + `grant update (protein_target_g, carb_target_g, fat_target_g) on public.profiles to authenticated;`. RN etkilenmez (nullable).

- [ ] Test: profil yaz/oku/ payload'da üç alan; v4→v5 göç testi varsa kalıbı izle.
- [ ] Uygula; `dart run build_runner build --delete-conflicting-outputs`; `flutter test` + analyze.
- [ ] Commit `feat(profile): elle makro hedefleri`. **Claude:** kullanıcı onayıyla `supabase db push` (saglik-app), sonra devam.

### Görev 3: Yemek veri katmanı

**Dosyalar:** Oluştur `lib/data/food/food_queries.dart`, `lib/data/food/food_repository.dart`, `lib/app/food_providers.dart`; testler `test/data/food/food_queries_test.dart`, `test/data/food/food_repository_test.dart` (`test/data/workout/` kurulum kalıbı).

**Arayüzler:**
```dart
class FoodItem { // katalog ya da kişisel yemek
  final String? foodId, customFoodId; final String name; final FoodNutrients per100; // food.dart
  final double servingGrams; final String servingLabel; }
class LoggedFood { final String id; final LocalDate date; final Meal meal; final String name;
  final String? foodId, customFoodId; final double amount; final AmountUnit unit; final double grams;
  final double kcal, protein, carb, fat; final bool manualKcal; final DateTime loggedAt; }
class RecentFood { final FoodItem? item; final String name; final double amount; final AmountUnit unit;
  final double kcal; final DateTime lastAt; }
// FoodQueries
Stream<List<LoggedFood>> watchDay(String userId, LocalDate date); // loggedAt sırasıyla
Future<Map<LocalDate, double>> kcalByDay(String userId, LocalDate from, LocalDate to);
Stream<Map<LocalDate, double>> watchKcalByDay(String userId, LocalDate from, LocalDate to);
Future<List<RecentFood>> recents(String userId, {int days = 30, int limit = 15}); // yemek başına tekil
Future<List<LoggedFood>> mealOn(String userId, LocalDate date, Meal meal);
Future<List<FoodItem>> search(String userId, String query, {int limit = 30}); // turkishKey ile
// FoodRepository
Future<LoggedFood> add({required LocalDate date, required Meal meal, required DateTime loggedAt,
  FoodItem? item, required String name, required double amount, required AmountUnit unit,
  required double grams, required double kcal, required double protein, required double carb,
  required double fat, bool manualKcal = false});
Future<void> update(LoggedFood e); Future<void> delete(String id); Future<void> restore(LoggedFood e);
Future<int> copyMeal({required LocalDate from, required LocalDate to, required Meal meal, required DateTime at});
Future<FoodItem?> saveCustom({required String name, required double grams, required double kcal,
  double protein = 0, double carb = 0, double fat = 0}); // sınır aşımında null, yazmaz
```
Değerler `foodEntryCalc` ile hesaplanır; elle kayıtta miktar değişirse kcal/makro gramla orantılı. Saat düzenlemesi `loggedAt`'i aynı `date` içinde tutar (UI 00:00–23:59 sınırlar; repo `date`'i değiştirmez). Sağlayıcılar: `dayFoodsProvider(LocalDate)`, `weekKcalProvider(LocalDate weekStart)`, `recentFoodsProvider`, `foodSearchProvider(String)`, `foodRepositoryProvider`, `macroTargetsProvider` (profil + Görev 1), `selectedFoodDateProvider` (Notifier<LocalDate>, varsayılan bugün).

- [ ] Testler: watchDay sırası; kcalByDay; recents tekilleştirme + son miktar; mealOn; search Türkçe ("tavuk"/"TAVUK"/"tavük" değil); add→outbox `food_entries` upsert; delete+restore aynı id; copyMeal 2 kalem; saveCustom sınır aşımında null; **saat düzenlemesi aynı günde kalır**; elle kayıt miktar ölçekleme.
- [ ] Başarısız → yaz → geçsin; analyze. Commit `feat(calories): yemek veri katmanı`.

### Görev 4: Kalori sekmesi ana ekranı

**Dosyalar:** Oluştur `lib/ui/calories/calories_screen.dart`, `date_strip.dart`, `calorie_summary.dart` (cümle + üç sütun + makro satırı), `meal_flow.dart` (akış sütunu + öğün blokları); `lib/ui/router.dart` (yer tutucu yerine `CaloriesScreen`); tema `lib/ui/theme/mf_theme.dart` (makro renkleri); test `test/ui/calories/calories_screen_test.dart`.

Davranış spec §1 birebir: şerit (hafta başı `weekStartsOn`, çubuk = kcal/hedef ≤ 1,15, aşım vurgu, gelecek soluk/seçilemez, yatay kaydırma hafta), sağ üst "Takvim" (Görev 6 açar) ve bugün değilken "Bugün"; cümle `calorieSentence` → `RichText` (bold sayılar); üç sütun ALINAN/KALAN/HEDEF (aşımda KALAN → "AŞIM"); makro satırı `■ Protein 128/160 g` (hedef yoksa `128 g`); akış: sütun yüksekliği = hedef, öğün dilimleri kcal oranında, aşımda taşan kısım vurgu; öğün bloğu: ilk kayıt saati, öğün adı, kcal, kalemler `Ad 80 g`; kaleme dokununca düzenle (Görev 5), öğün "+" ve sonda "+ <sıradaki öğün> ekle" (`greeting.dart` saate göre öğün). Yüzen + yok. Azaltılmış harekette animasyon yok.

- [ ] Widget testleri (sahte sağlayıcılar): cümle metni; üç sütun 1.650/750/2.400; aşım "AŞIM" 120; hedef yok → "Hedefini belirle"; makro satırı gramlar; şeritte gelecek gün dokunulmaz; öğün sırası loggedAt; "+ Akşam yemeği ekle" metni; Mono'da Doto font.
- [ ] Uygula; test + analyze; telefonda 4 tema ekran görüntüsü. Commit `feat(calories): kalori ana ekranı`.

### Görev 5: Ekle penceresi, miktar ekranı, elle giriş, düzenle/sil

**Dosyalar:** Oluştur `lib/ui/calories/add_food_sheet.dart`, `food_amount_screen.dart`, `manual_food_screen.dart`; rotalar `router.dart`; test `test/ui/calories/add_flow_test.dart`.

Davranış spec §2–4: pencere başlığı "<Öğün>'e ekle" + saat; arama; "Dünkü <öğün>'ü tekrarla" (yalnız önceki günde o öğün varsa; `copyMeal`); son yedikler (+ tek dokunuş ekler, satır miktar ekranı); "Elle gir". Miktar: –/+ (g 10, porsiyon 0,5), rakama dokununca klavye, birim g/porsiyon (porsiyon etiketi `servingLabel`), canlı kcal·Prot·Karb·Yağ, öğün çipleri, saat (aynı gün), "kcal'i elle düzelt"; düğme "<Öğün>'e ekle · 330 kcal" / düzenlemede "Kaydet" + "Sil" → ana ekranda SnackBar "Geri al" (`restore`). Elle: ad, gram (zorunlu), kcal (zorunlu), makrolar isteğe bağlı, "Kayıtlı yemeklerime ekle" (sınır aşımında kapalı + açıklama).

- [ ] Testler: son yemek + ile tek dokunuşta eklenir; tekrarla düğmesi yalnız dünde öğün varken; miktar + ile 210 g ve kcal güncellenir; elle girişte gram boş → kaydet pasif; 10 g/200 kcal → anahtar kapalı; sil → Geri al geri getirir.
- [ ] Uygula; test + analyze; telefonda dene. Commit `feat(calories): yemek ekleme ve düzenleme`.

### Görev 6: Takvim penceresi

**Dosyalar:** `lib/ui/calories/calendar_sheet.dart`; test `test/ui/calories/calendar_sheet_test.dart`.
Ay görünümü (hafta başı profile göre), kaydı olan günlerde küçük nokta (`kcalByDay`), gelecek pasif, ay ileri/geri (bu aydan ileri yok). Seçince `selectedFoodDateProvider` güncellenir, şerit o haftaya gider.
- [ ] Testler: gelecek gün pasif; seçim tarihi değiştirir; kayıtlı gün noktası. Uygula; commit `feat(calories): takvim`.

### Görev 7: Beslenme hedeflerim (Profil)

**Dosyalar:** `lib/ui/profile/nutrition_goals_screen.dart`, `profile_screen.dart` (satır), `profile_routes.dart`; test `test/ui/profile/nutrition_goals_screen_test.dart`.
Kalori hedefi satırı mevcut vücut/hedef ekranına gider. Protein/karb/yağ alanları: boşsa "otomatik · 145 g" ipucu; yazılınca elle. "Otomatik"e dön düğmesi üçünü null yapar. `macrosDeviate` → uyarı satırı (engellemez). Kayıt profil repo'su ile (outbox).
- [ ] Testler: yalnız protein girilir, karb/yağ oto kalır; sapma uyarısı; otomatiğe dön. Commit `feat(profile): beslenme hedeflerim`.

### Görev 8: Bugün kartı

**Dosyalar:** `lib/ui/today/today_screen.dart` (kalori kartı yeri), gerekirse `lib/domain/home.dart` (`buildSummaryText` kalori kısmı `calorieSentence`'e bağlanır); test `test/ui/today/today_screen_test.dart`.
Kart: cümle + üç sütun; dokununca Kalori sekmesi (bugün).
- [ ] Test: kart metni; dokununca rota. Commit `feat(today): kalori kartı`.

### Görev 9: Telefonda deneme (kullanıcıyla)
- [ ] `supabase db push` yapıldı mı kontrol; APK `flutter build apk --debug --dart-define-from-file=env.json`; kur.
- [ ] Kullanıcı: dün ekle/gör, tekrarla, elle giriş, düzenle/sil/geri al, takvim, makro hedefi değiştir, 4 tema. Geri bildirim yeni görev olarak eklenir.

---

## Ek görevler (2026-11-28, telefonda deneme geri bildirimi)

### Görev 10: Akışta dört öğün, şu anki öğün vurgulu, sütundan seçim
- `lib/ui/calories/meal_flow.dart`: dört öğün (`Meal.values` sırası: kahvaltı, öğle, akşam, atıştırmalık) her zaman görünür. Boş öğün soluk satır: öğün adı + "boş" + "+ ekle" (≥48 dp). Kayıtlı öğünler ilk kayıt saatine göre değil **sabit öğün sırasıyla**.
- **Şu anki öğün** (`suggestedMealFor(şimdiki dakika)`, yalnızca seçili gün bugünse) dolu ya da boş, parlak: öğün adı vurgu renginde, bloğun solunda ince vurgu çizgisi; sütunda o öğünün dilimi tam opak, diğerleri hafif soluk.
- **Sütundan seçim:** sütun dört öğün dilimine bölünür (boş öğün en az 14 px'lik ince dilim). Dilime ya da öğün başlığına dokununca o öğün seçilir: dilim vurgu renginde nabız gibi parlar (maketteki seçim gibi, 1,2 sn yavaş nabız; azaltılmış harekette sabit), blok vurgu çerçevesiyle işaretlenir, "+ ekle" öne çıkar ve sayfa o bloğa kayar. Aynı dilime tekrar dokununca seçim kalkar. Seçim yalnızca ekran içi durum (kalıcı değil).
- Akış sonundaki "+ <sıradaki öğün> ekle" düğmesi kalkar (boş öğün satırları onun yerini alır).
- Testler: dört öğün başlığı her zaman var; boş öğünde "+ ekle" → `onAdd(meal)`; şu anki öğün vurgulu (`Key('meal-current-<meal>')`); dilime dokununca seçim (`Key('meal-selected-<meal>')`), tekrar dokununca kalkar; azaltılmış harekette animasyon yok.

### Görev 11: Ekle penceresi: açılır son yedikler + kategori ızgarası
- `lib/domain/food_categories.dart` (yeni): `foodCategoryLabels` (Türkçe ad) ve kategori sırası: balık, et, ana yemek, çorba, baklagil, sebze, meyve, tahıl, ekmek, kahvaltılık, süt-yumurta, kuruyemiş, atıştırmalık, tatlı, fast food, içecek, diğer (`fish, meat, main_dish, soup, legume, vegetable, fruit, grain, bread, breakfast, egg_dairy, nut, snack, dessert, fast_food, drink, other`).
- `lib/ui/calories/food_category_icons.dart`: kategori → Material çizgi ikon (emoji yok).
- `FoodQueries.byCategory(String userId, String category)` + `foodsByCategoryProvider`; kişisel yemekler kendi kategorileriyle (varsayılan `other`).
- Pencere: arama; **"Son yediklerin (n)"** başlığı açılıp kapanır (varsayılan açık, en çok 5 satır görünür + "tümü"); altında **Kategoriler** 4 sütunlu ızgara (ikon + ad, ≥48 dp); kategoriye dokununca pencere içinde o kategorinin listesi (geri oku ile ızgaraya dönüş), satıra dokununca miktar ekranı, "+" tek dokunuşla varsayılan porsiyon. "Dünkü …yi tekrarla" ve "Elle gir" kalır.
- Testler: son yedikler katlanır/açılır; kategori ızgarası 17 kategori; kategoriye dokununca o kategori yemekleri; geri dönüş.

### Görev 12: Katalog genişletme
- `saglik-app/supabase/migrations/20261128130000_more_foods.sql`: ~190 yemek, `on conflict (slug) do nothing`; kaynak `draft:usda-fdc` / `draft:estimate` (seed 04 açıklamasıyla aynı). Kullanıcı `db push` onayı verdi (2026-11-28).
- `lib/data/sync/sync_engine.dart`: `catalogVersion` sabiti; işaretçide saklanır, sürüm değişince katalog 7 gün beklemeden yeniden indirilir. Test: sürüm farkında yeniden indirme.
