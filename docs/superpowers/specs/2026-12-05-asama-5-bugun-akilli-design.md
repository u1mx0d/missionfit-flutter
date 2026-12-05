# Aşama 5: Bugün ekranı ve akıllı içerik (Tasarım)

Tarih: 2026-12-05. Durum: onay bekliyor.
Görsel taslak: https://claude.ai/artifact/37FbruoW2EKyFyH42vvr27 (Mono koyu + Canlı koyu, örnek veri).

## Neden

Bugün sekmesi şu an bir selam, küçük bir kalori kartı ve "Görevler x/y" satırından ibaret. Kullanıcının sözü:
"fazla basit, profesyonel gözükmüyor". İstediği şey:

- Uygulamayı açınca **her şeyi yukarıdan aşağı, sade ve profesyonel** görmek: yemek, antrenman, görevler.
- **Kalori en üstte ve iyi takip edilebilir** olmalı.
- **Aşağı kaydırınca grafiklerle yüzleşmek** ("Gidişat"): kilo eğrisi ve hedef hareketteki ilerleme.
- Aşama 5'in "akıllı içerik" fikri (amaca göre konuşan uygulama) bu ekranda yaşar: "bugün ne yapmalı" önerisi.

Kalori aşamasında konulan ilke ("insan uygulamaya grafik okumak için değil durumunu takip etmek için bakar") bozulmuyor:
üst katta grafik yok, yalnızca durum; grafikler kaydırılarak bilerek inilen Gidişat bölümünde.

## Hedefler

1. Kalori bloğu en üstte: **halka** (kullanıcı seçti), ortasında büyük kalan kcal; alınan/yakılan/hedef; makrolar;
   4 öğün kutusu; tek dokunuşla şu anki öğüne yemek ekleme.
2. Kurallarla üretilen "Bugün için" öneri kartı (internetsiz, ücretsiz). İleride yapay zekâ koçu aynı yeri doldurabilsin.
3. Antrenman ve Görevler kısa özet satırları.
4. Gidişat: **kilo eğrisi** (yeni tartı geçmişi) ve **hedef hareket ilerlemesi** (profildeki hedef hareketlere göre).
5. Kataloğa calisthenics/fonksiyonel hareketler eklenir; kullanıcının hedefleri (handstand, L-sit, muscle-up…) gerçekten ölçülebilir olur.
6. "Haftalık tartıl" görevi otomatik işaretlenir.

## Hedef dışı

- Yapay zekâ koçu (Aşama sonrası; yalnızca arayüz kapısı bırakılır).
- Hedef kilo alanı (profilde yok; bkz. Kilo kartı).
- Kendi hareketini ekleme (değerlendirildi, elendi: basamaklar ve öneriler sağlam kurulamıyor).
- Rank (Aşama 6), Health Connect, widget, paylaşım kartı.
- Kalori sekmesinin kendisi değişmez.

## Anti-hedefler (çalışsa bile başarısızlık sayılır)

- Üst katın grafikle dolması ya da kalori bloğunun ikinci plana düşmesi.
- Birden çok vurgu rengi: **tek renk kuralı** geçerli (vurgu + nötr griler; aşım için mevcut tek `danger` rengi).
- Suçlayıcı, sert dil ("hedefini kaçırdın"). Dil nötr ve gaz veren kalır (mevcut `home.dart` ilkesi).
- Veri yokken boş/kırık grafik. Az veri varsa sayı kartı, hiç yoksa ne yapılacağını söyleyen boş durum.
- Öneri kartının hiç kullanılamayan hareket önermesi (katalogda olmayan hareket).

## Kısıtlar

- Riverpod + go_router + drift; iş kuralları `lib/domain` altında saf Dart, testli.
- Supabase arka ucu `~/projelerim/saglik-app/supabase` altında; yeni migration'lar oraya. **Önce `supabase db push`
  (kullanıcı onayıyla), sonra APK.**
- Kataloglar `SyncEngine.catalogVersion` artırılınca hemen yenilenir (şu an `'2'` → `'3'`).
- Yazan Antigravity (`agy`), Claude plan + inceleme (hafıza `agy-code-delegation`).
- 4 tema (Mono/Canlı × açık/koyu) ve 10 vurgu rengi; en az 12 pt metin, 48 dp dokunma alanı, 4,5:1 kontrast.
- Yüzen alt bar içeriği örter: sayfa sonunda alt bar yüksekliği kadar boşluk (Kalori'deki düzeltmeyle aynı).

## Yaklaşımlar

- **A · Bugün ekranı + calisthenics hareketleri birlikte (seçildi).** Ekran, tartı geçmişi, katalog eklemesi, hedef
  eşlemesi ve öneri kuralları tek aşamada; telefonda denenebilir sırayla teslim edilir.
- B · İki aşama (önce ekran + kilo, hareketler sonra). Elendi: kullanıcının hedefleri ilk sürümde boş kalırdı.
- C · Kendi hareketini ekleme. Elendi: esnek ama basamak ve öneri kurulamaz.

## Ekran: Bugün (yukarıdan aşağı)

Tek `ListView`, en geniş 560 px (mevcut). Bölümler kart (`MfCard`), aralarında 14 px.

### 1. Selam
Mevcut `greetingFor` + görünen ad ("Günaydın, Alperen"; ad yoksa yalnız selam) ve tarih. Küçük tutulur; ilk ekranın
çoğu kaloriye kalır.

### 2. Kalori bloğu (halka)
- Başlık satırı: "KALORİ" (Mono'da büyük harf + aralıklı, Canlı'da normal; mevcut kart başlığı stili) ve sağda "Hedef 2.200".
- **Halka** (≈148 dp): doluluk = alınan / hedef. Ortada **kalan kcal** büyük (Mono: Doto, Canlı: Inter 800) ve altında
  "kcal kaldı". Halkanın yanında üç satır: Alınan, Yakılan, Hedef.
  - Hedef aşıldıysa: halka tam dolu ve `danger` renginde, ortada "{n} kcal fazla". Renk tek başına anlam taşımaz; metin değişir.
  - Hedef yoksa: halka boş iz, ortada alınan kcal, altında "Hedefini belirle" bağlantısı (Profil > vücut; mevcut davranış).
  - Kalan = hedef − alınan; aşım = alınan − hedef. Yakılan yalnızca bilgi, kalana eklenmez (mevcut `calorie_sentence.dart`
    mantığı; yeni formül icat edilmez). Aşım durumu yalnız alınan > hedef olunca.
  - Halka açılışta 0'dan dolar (≈600 ms); sistemde "animasyonları azalt" açıksa animasyonsuz.
- Makrolar: 3 sütun (Protein / Karb / Yağ), "92/140 g" ve ince çubuk. Protein vurgu, karb/yağ mevcut nötr tonlar
  (`macroCarb`, `macroFat`). Makro hedefi yoksa yalnız gram.
- **4 öğün kutusu** (Kahvaltı, Öğle, Akşam, Ara): her birinde o öğünün kcal'ı ya da "—". Şu anki öğün (Kalori sekmesindeki
  mevcut saat kuralı) vurgu çerçeveli. **Kutuya dokununca o öğün için ekleme penceresi açılır** (`showAddFoodSheet(meal:)`).
- **Ana düğme:** "+ {Şu anki öğün} ekle" (ör. "Akşam yemeği ekle", "Ara öğün ekle"), tam genişlik, vurgu dolgulu, 50 dp.
  Ekleme penceresini doğrudan o öğünle açar. Pencere kök navigatörde (alt barın üstünde).
- Bloğun boş alanına dokunmak Kalori sekmesini bugünle açar (mevcut davranış korunur).
- Yükleniyor: halka yerinde iskelet; hata: "Günlük kalori verileri yüklenemedi." + Tekrar dene (mevcut metin).

### 3. Bugün için (öneri kartı)
Başlık "BUGÜN İÇİN", kısa başlık (ör. "Omuz günü"), 1-2 cümle gerekçe, tek düğme. Kurallar aşağıda (Öneri kuralları).
Öneri yoksa kart gizlenir (boşluk bırakmaz).

### 4. Antrenman satırı
"ANTRENMAN" + sağda "Bu hafta {n}". Haftanın 7 günü yuvarlak: antrenman yapılan gün vurgu dolgulu, bugün çerçeveli,
diğerleri ince çizgi; altında gün kısaltması (12 pt). Altında son antrenman: "Dün · İtiş · 52 dk · 1 rekor" (rekor yoksa
o parça yok). Aktif antrenman varsa satırın yerine mevcut `ActiveWorkoutCard` bilgisi: "Antrenman sürüyor · 24 dk ·
Dips" ve dokununca antrenmana döner. Hiç antrenman yoksa: "Henüz antrenman yok. İlkini başlat." Dokununca Antrenman sekmesi.

### 5. Görevler satırı
"GÖREVLER" + "3 / 5", ince çubuk, altında "Sıradaki: 18:00 · Esneme 10 dk" (sıradaki tamamlanmamış görev; yoksa
"Bugünkü görevler tamam"). Görev yoksa mevcut "Görev ekle" davranışı. Dokununca Görevler sekmesi.

### 6. Gidişat
Başlık "Gidişat" + ince çizgi. Altında iki kart.

#### 6a. Kilo kartı
- "KİLO" başlığı ve sağda **Tartıl** düğmesi (48 dp dokunma alanı).
- Büyük son kilo (kullanıcının biriminde; `units.dart`) ve sağda 30 günlük değişim: "30 günde −1,2 kg".
  Değişimin yanında hedefe göre yön: profildeki `goal` (lose/maintain/gain) ile karşılaştırılır →
  "doğru yönde" / "sabit" / "ters yönde" (nötr dil; renk yok, yalnız metin).
- **Çizgi grafik:** son 12 hafta, **haftalık ortalama** (bir haftada birden çok tartı varsa ortalaması). Vurgu renkli çizgi,
  %14 dolgu, son noktada daire. Hedef kilo alanı olmadığı için hedef çizgisi yok (taslaktaki "hedef 76" çizgisi kaldırıldı).
  Alt eksen ay adları.
- 4 haftadan az veri: grafik yerine sayı + "Grafik için en az 4 hafta tartı gerekiyor." Hiç veri yok (profil kilosu
  varsa onu tek nokta gösterme): "Haftada bir tartıl, gidişatını burada gör." + Tartıl.
- Grafik erişilebilirliği: `Semantics` etiketi özet cümle ("12 haftada 79,6'dan 78,4 kg'a").

#### 6b. Hedef hareket kartı
- "HEDEF HAREKET" başlığı; profildeki hedef hareketler çip olarak (seçili olan dolgulu). Çip 36 dp görünür, 48 dp dokunma alanı.
  Seçim cihazda hatırlanır (son seçilen).
- Seçili hedefin ölçüsü (bkz. Hedef ölçüleri tablosu): büyük sayı + birim ("31 sn en uzun tutuş") ve sağda
  "8 haftada +19 sn".
- **Sütun grafik:** son 8 haftanın haftalık en iyisi; bu hafta vurgu, diğerleri nötr. Veri olmayan hafta boş sütun (0 değil, iz).
- Altında **basamak cümlesi** (basamaklı hedeflerde): "Bir sonraki basamak: 45 sn duvarsız." Basamağı olmayan hedeflerde yok.
- Hedef seçilmemişse: "Hedef hareket seçersen ilerlemeni burada görürsün." + "Hedef seç" (Profil > Antrenman tarzım).
- Seçili hedefin hiç kaydı yoksa: "Henüz {hareket} kaydın yok." + ilk basamak hareketin adı.

Sayfa sonunda alt bar kadar boşluk.

## Veri

### Tartı geçmişi (yeni tablo `weight_logs`)
- Sunucu: `id uuid pk, user_id uuid (auth.uid), logged_on date, weight_kg numeric, created_at, updated_at, deleted_at`;
  `(user_id, logged_on)` tekil; RLS: yalnız sahibi. Migration `saglik-app/supabase/migrations/20261205…_weight_logs.sql`.
- Yerel: drift tablosu, şema v5 → v6. Senkron Görevler'deki outbox deseniyle (ekle/güncelle/sil).
- **Günde bir kayıt:** aynı güne yeniden tartı girilirse o günün kaydı güncellenir.
- **Tek kaynak:** profilin `weightKg` alanı her zaman **en son tarihli tartı kaydına** eşittir; tüm kilo yazmaları tek
  depodan (repository) geçer. Kalori hedefi elle ayarlanmamışsa mevcut mantıkla yeniden hesaplanır.
  - Tartıl penceresi: kayıt ekler/günceller → en yeniyse profil güncellenir.
  - Profil > vücut ekranı ve onboarding'de kilo değişirse: bugünün kaydı oluşturulur/güncellenir (dolayısıyla profil de).
  - En yeni kayıt silinirse profil bir önceki kayda döner; hiç kayıt kalmazsa profil kilosu olduğu gibi kalır.
  - Geçmiş bir günü düzeltmek profili yalnızca o kayıt en yeniyse değiştirir.
- **Tartıl penceresi** (alt pencere, kök navigatör): son kilo (yoksa profil kilosu) dolu gelir; –/+ 0,1 adım (lb'de 0,2),
  sayıya dokununca klavyeyle yazma (Antrenman'daki `value_input` deseni); tarih varsayılan bugün, "Dün" seçilebilir; Kaydet.
  Geçerli aralık 30–300 kg.
- Kilo kartında son kayda uzun basınca o günün kaydı silinebilir (Geri al ile). Tam geçmiş listesi bu aşamada yok.

### "Haftalık tartıl" otomatik
`auto_tasks.dart`: `weigh-in` slug'ı → yeni `AutoKind.weighIn`. Görev haftalık (seed: Pazartesi). **O haftanın
(kullanıcının `weekStartsOn` ayarıyla) herhangi bir gününde tartı kaydı varsa** haftanın görevi tamamlanmış sayılır
(Salı tartılan da o haftanın görevini kapatır). Bunun için `AutoTaskSignals`'a "bu hafta tartı var mı" sinyali eklenir.
Görevler'deki mevcut otomatik senkron yolu kullanılır.

### Katalog: yeni hareketler
Migration `…_calisthenics_exercises.sql` (`exercises` + `exercise_muscles`), `catalogVersion` `'3'`.
Liste (slug · ad · tracking):

| slug | ad | tracking |
|---|---|---|
| handstand-hold | Handstand (duvarsız tutuş) | duration |
| wall-handstand | Duvarda handstand | duration |
| pike-push-up | Pike şınav | reps |
| handstand-push-up | Handstand şınav | reps |
| l-sit | L-sit | duration |
| tuck-l-sit | Toplu L-sit | duration |
| muscle-up | Muscle-up | reps |
| negative-pull-up | Negatif barfiks | reps |
| australian-row | Australian row | reps |
| front-lever | Front lever | duration |
| tuck-front-lever | Toplu front lever | duration |
| planche-lean | Planche lean | duration |
| tuck-planche | Toplu planche | duration |
| pistol-squat | Pistol squat | reps |
| assisted-pistol-squat | Destekli pistol squat | reps |
| hollow-hold | Hollow body tutuş | duration |
| rope-climb | Halat tırmanışı | reps |
| box-jump | Box jump | reps |
| turkish-get-up | Turkish get-up | weight_reps |
| mobility-flow | Esneme / mobilite | duration |

`equipment`, `type`, kas eşlemeleri ve MET değerleri builder'a bırakılır (mevcut kataloğun değer kümesiyle;
`muscle_coverage` bölgeleri doğru dolmalı: ör. handstand → omuz + kol + karın).

### Hedef ölçüleri (saf Dart, `lib/domain/goal_progress.dart`)
Her hedef anahtarı → izlenen hareket(ler) ve haftalık ölçü. "Haftalık en iyi" = o haftaki tamamlanmış antrenmanlarda,
izlenen hareketlerin tek setteki en iyi değeri.

| Hedef | Hareket(ler) | Ölçü | Basamaklar (sırayla) |
|---|---|---|---|
| first_pullup | pull-up | tek sette en çok tekrar | negative-pull-up 5 → pull-up 1 → 5 → 10 |
| muscle_up | muscle-up (yoksa pull-up) | en çok tekrar | pull-up 10 → muscle-up 1 → 5 |
| handstand | handstand-hold (yoksa wall-handstand) | en uzun tutuş sn | duvar 30 → duvar 60 → duvarsız 10 → 30 → 45 → 60 |
| front_lever | front-lever (yoksa tuck-front-lever) | en uzun tutuş sn | toplu 10 → toplu 20 → tam 5 → 10 |
| pistol_squat | pistol-squat (yoksa assisted) | en çok tekrar | destekli 10 → pistol 1 → 5 → 10 |
| l_sit | l-sit (yoksa tuck-l-sit) | en uzun tutuş sn | toplu 15 → toplu 30 → L-sit 10 → 20 → 30 |
| planche | tuck-planche (yoksa planche-lean) | en uzun tutuş sn | lean 30 → toplu 5 → 10 → 20 |
| bench_up / squat_up / deadlift_up / ohp_up | bench-press / back-squat / deadlift / overhead-press | tahmini 1RM (Epley; mevcut `records.dart` varsa onu kullan) | yok |
| bigger_arms / wider_back / shoulders | bölge: kol / sırt / omuz | haftalık set sayısı | yok |
| rope_climb / box_jump | rope-climb / box-jump | en çok tekrar | yok |
| kb_swing / get_up | kettlebell-swing / turkish-get-up | en ağır ağırlık | yok |
| run_5k / run_10k | treadmill-run | en uzun koşu süresi (dk) | yok |
| hiit_endurance | type = cardio hareketler | haftalık dakika | yok |
| consistency | tümü | haftalık antrenman sayısı | yok |
| flexibility | mobility-flow | haftalık dakika | yok |
| posture | face-pull, back-extension, hollow-hold | haftalık set sayısı | yok |

"Bir sonraki basamak" = haftalık en iyinin henüz geçmediği ilk basamak. "Yoksa" = birinci hareketin hiç kaydı yoksa ikinci
izlenir (ekran hangi hareketi gösterdiğini yazar: "Duvarda handstand · en uzun tutuş").

### Öneri kuralları (saf Dart, `lib/domain/today_tip.dart`)
Girdi: şimdiki saat, bugünkü kalori/protein durumu, aktif antrenman, son 14 günün antrenmanları (bölge bazında son
çalışılma günü, `muscle_coverage`), profildeki hedefler ve tarz. Çıktı: `TodayTip { title, body, action }` ya da yok.
`action` ∈ {antrenmana dön, antrenman başlat (önerilen hareket listesiyle), yemek ekle (öğün), yok}.
Kurallar sırayla; ilk uyan kazanır:

1. **Aktif antrenman** → kart gösterilmez (Antrenman satırı zaten "sürüyor" der).
2. **Bugün antrenman tamamlandı** → beslenme: protein hedefinin altındaysa "Protein: {kalan} g kaldı" + "Yemek ekle";
   değilse "Bugünkü iş tamam" + gerekçe ("Toparlanma kas yapar.") + eylem yok.
3. **Son 3 gün üst üste antrenman** → "Dinlenme günü" + gerekçe; eylem: "Esneme yap" → antrenmanı yalnız
   `mobility-flow` ile başlatır.
4. **Saat 21:00 sonrası** → antrenman önerilmez; protein eksikse 2'deki beslenme kartı, değilse kart yok.
5. **Hedefe bağlı bölge en uzun süredir çalışılmadı (≥3 gün)** → "{Bölge} günü". Bölge = mevcut 6 `BodyRegion`
   (Göğüs/Sırt/Omuz/Kol/Karın/Bacak; yeni itiş/çekiş gruplaması yok). Bir hedef birden çok bölgeye bağlıysa
   (`goalMovesByRegion`, ör. front_lever → sırt + karın) en uzun süredir çalışılmayanı seçilir. Gerekçe
   "{n} gündür {bölge} çalışmadın. {Hedef} hedefin için {hareket1} ve {hareket2} seni en hızlı ilerletir." Hareketler:
   o hedefin basamak hareketleri + bölgenin katalogdaki tamamlayıcıları (hedef başına sabit liste, en çok 4). Eylem:
   antrenmanı bu hareketlerle başlat (`ActiveWorkoutController.start(plan)`; değerler Aşama 2b öneri kuralından dolar).
6. **Hedef yok, ya da hedef bölgelerinin hepsi son 3 günde çalışılmış** → son 7 günde en az çalışılan bölge, aynı
   biçimde (gerekçede hedef cümlesi yok; hareketler o bölgenin katalog hareketlerinden).
7. Hiç antrenman geçmişi yok → "İlk antrenmanını başlat" + Antrenman sekmesi.

Bölge adları ve "itiş/çekiş" eşlemesi `motivation.dart`'taki `goalMovesByRegion` ile tutarlı olmalı.
Yapay zekâ koçu kapısı: `TodayTipSource` arayüzü; v1 uygulaması kural tabanlı. Kart yalnız `TodayTip` okur.

## Senaryolar (dokunuş sayısı)

1. **Akşam yemeğini ekle (son yediklerden):** Bugün → "Akşam yemeği ekle" (1) → son yediklerden yemek (1) → miktar onay (1)
   → pencereyi kapat (1). **4** (eskiden: Kalori sekmesi + öğün seç + … 5-6).
2. **Unutulan kahvaltıyı sonradan ekle:** Kahvaltı kutusu (1) → yemek (1) → onay (1) → kapat (1). **4**.
3. **Bugün kalan kaloriyi görmek:** uygulamayı aç. **0**: ilk ekranda halka.
4. **Tartılmak:** kaydır → Tartıl (1) → –/+ (0-3) → Kaydet (1). **2-5**. "Haftalık tartıl" görevi kendiliğinden tamamlanır.
5. **Öneriyi uygulamak:** "Antrenmana başla" (1) → antrenman önerilen hareketlerle açılır. **1**.
6. **Başka hedefin ilerlemesine bakmak:** kaydır → çip (1). **1**.
7. **Yeni kullanıcı (hiç veri yok):** halka "Hedefini belirle" ya da 0 alınan; öneri "İlk antrenmanını başlat";
   Antrenman/Görevler boş durum metinleri; Kilo ve Hedef kartları ne yapılacağını söyler. Hiçbir yerde boş grafik yok.
8. **Hedef aşıldı:** halka `danger`, ortada "180 kcal fazla"; öneri kuralı 2/4'e göre değişir, suçlayıcı metin yok.

## Kontrol listesi (teslim öncesi, 4 temada)

- Metin en az 12 pt; gün kısaltmaları, grafik eksenleri dahil.
- Kontrast 4,5:1 (hesaplanır): `textMuted` her temada `surface` üzerinde; halka ortasındaki sayı; vurgu düğmesinde
  `onAccent`; 10 vurgu renginde halka ve çubukların `surface` üzerinde en az 3:1 (grafik öğesi).
- Dokunma alanı 48 dp: öğün kutuları, çipler, Tartıl, satır kartları.
- Her bölüm için yükleniyor / hata / boş durumu.
- Halka ve grafikler renk dışında metinle de anlaşılır; `Semantics` etiketleri.
- Büyük sistem yazısında (1,3×) taşma yok; halka ve öğün kutuları sarar ya da küçülür.
- Animasyonları azalt açıkken halka animasyonsuz.
- Alt bar son kartı örtmez.

## Teslim sırası (telefonda denenebilir parçalar)

1. Üst kat: selam, kalori halkası, makrolar, öğün kutuları, ekle düğmesi, Antrenman ve Görevler satırları. **Telefonda deneme.**
2. Kilo: migration + yerel tablo + senkron + Tartıl penceresi + Kilo kartı + `weighIn` otomatik görev. **db push → APK → deneme.**
3. Katalog: hareket migration'ı + `catalogVersion '3'`. **db push.**
4. Hedef ölçüleri + Hedef hareket kartı.
5. Öneri kuralları + Bugün için kartı. **Telefonda son deneme.**

## Builder'a bırakılanlar

- Yeni hareketlerin `equipment`, `type`, kas eşlemesi, MET değerleri.
- Widget bölümlemesi, provider yapısı, dosya adları (`lib/domain` saf kural dosyaları dışında).
- Halka animasyon eğrisi, iskelet görünümü.
- Öneri kuralı 5'teki hedef başına tamamlayıcı hareket listeleri (katalogdaki hareketlerden, en çok 4).
- Grafiklerin çizimi (CustomPainter ya da kütüphane; mevcut bağımlılıklara bakılarak).

## Claude'un kararları (kullanıcı kontrol etsin)

- Hedef kilo alanı eklenmedi; kilo kartı hedef çizgisi yerine `goal` yönüne göre "doğru yönde / ters yönde" yazar.
- Günde tek tartı kaydı; haftalık ortalama çizilir.
- Tartı girişi profil kilosunu (dolayısıyla otomatik kalori hedefini) günceller.
- Öneri kartı akşam 21:00'den sonra antrenman önermez; 3 gün üst üste antrenmandan sonra dinlenme önerir.
- Hedef çipi seçimi cihazda hatırlanır, sunucuya gitmez.
- Profil kilosu her zaman en yeni tartı kaydına eşit; profil/onboarding'de kilo değişimi bugünün kaydını yazar.
- Haftalık tartıl görevi, haftanın herhangi bir günündeki tartıyla kapanır.
- Öneri bölgeleri mevcut 6 bölge (taslaktaki "İtiş günü" yerine ör. "Omuz günü"); dinlenme gününde esneme önerilir.
