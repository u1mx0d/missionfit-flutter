# Aşama 6 · Rank sistemi — tasarım

Durum: taslak (kullanıcı onayı bekliyor) · 2026-12-05

## 1. Niyet

Kullanıcı rank ekranına iki şey için bakar (kendi sözleri): **"benim durumum ne onu görmek"** ve **"ilerleme hissinin motivasyonu"**. Bu iki istek birbirini zorlar: vücut yavaş değişir (dürüst durum haftalarca kıpırdamaz), ilerleme hissi sık hareket ister. Çözüm (kullanıcı onayladı): **iki katman, tek ekran.**

- **Genel rank = durum.** Vücut ölçümü + uzun dönem düzen (antrenman ve diyet). Yavaş yükselir, yumuşak düşer.
- **Bölge rankları = ilerleme hissi.** 6 vücut bölgesi, antrenmana hafta hafta tepki verir; çalışılmayan bölge düşer.

Rank şimdilik yalnızca kişisel. İki gelecek, kod bugünden bunlara kapı bırakır:
1. **Spor salonlarına satış** (kullanıcı: "en önemlisi cihaz ölçümü"): InBody / akıllı tartı gibi cihazdan yağ ve kas oranı. Şimdi yapılmaz, veri modeli ve motor buna hazır olur.
2. **Daha özelleştirilmiş, geliştirilmiş ayrı bir uygulama:** rank kodu orada yeniden kullanılacak. Motor Flutter'dan ve veritabanından bağımsız ayrı bir Dart paketi olur.

## 2. Hedefler, hedef olmayanlar, başarısızlık sayılanlar

**Hedefler**
- Bugün ekranında her açılışta rank bir bakışta görünür.
- Rank ekranı "neden bu rank" sorusunu cevaplar: puanın vücuttan ve düzenden gelen kısmı, en zayıf bölge, bir sonraki basamağa ne kaldı.
- Mezurayla ölçüm (bel, boyun, kadınlarda kalça) → yağ oranı (ABD Donanması formülü).
- Basamak atlayınca kutlama.

**Hedef olmayanlar (bu aşamada)**
- Cihazdan ölçüm ekranı, cihaz bağlantısı (yalnızca veri modeli + motor girdisi hazır).
- Sıralama tablosu, arkadaşlarla karşılaştırma.
- Fotoğraftan rank (YZ aşaması).
- Bölge ranklarında güç/rekor bileşeni (ayar nesnesi buna yer bırakır; ileride).

**Başarısızlık sayılanlar (çalışsa bile)**
- Çok düşük yağ oranını ödüllendirmek (sağlıksız hedefi teşvik eder).
- Rankın tek kötü haftada çökmesi (motivasyonu öldürür); düşüş yumuşak ve telafi edilebilir olmalı.
- Rankın neden değiştiğinin anlaşılmaması.
- Rank kurallarının uygulama koduna gömülmesi (yeniden kullanım ve salon ayarı imkânsızlaşır).

## 3. Yaklaşımlar

- **A) Telefonda hesaplanan saf kural motoru — SEÇİLDİ.** Rank her seferinde telefondaki geçmişten yeniden hesaplanır (son 90 gün yeniden oynatılır). Ayrı Dart paketi. İnternetsiz, test edilebilir, mevcut mimariye uyar. Eksisi: telefonda hesaplandığı için ileride sıralama tablosunda hile mümkün; o gün sunucu aynı paketi çalıştırıp doğrulayabilir.
- **B) Sunucuda hesaplama (Supabase fonksiyonu).** Salon senaryosunda tek doğru kaynak; ama internetsiz çalışmaz ve kural kodu Flutter'da yeniden kullanılamaz. Tek kullanıcı için gereksiz.
- **C) Birikimli puan sayacı.** Kural değişince eski puanlar yanlış kalır, iki cihazda çakışır, geçmiş silinince bozulur.

## 4. Kademeler

Bronz, Gümüş, Altın, Platin, Elmas (kullanıcı seçti); her biri III → II → I (Claude'un önerisi, itiraz edilmedi). 15 basamak, her basamak 100 puan: puan aralığı **0–1500**.

| Puan | Basamak |
|---|---|
| 0–99 | Bronz III |
| 100–199 | Bronz II |
| … | … |
| 1300–1399 | Elmas II |
| 1400–1500 | Elmas I |

Basamak içindeki ilerleme (`puan mod 100`) yüzde olarak gösterilir: rank aynı kalsa bile çubuk ilerler.

## 5. Motor (`packages/rank_engine`)

Saf Dart paketi; Flutter, drift, Supabase, Riverpod import etmez. Uygulama `pubspec.yaml`'da `path:` bağımlılığı olarak kullanır. Kendi testleri paketin içinde (`dart test`).

### 5.1 Girdi / çıktı

```
RankInput {
  today: tarih
  sex: male | female
  heightCm, birthYear
  weights: [(tarih, kg)]                  // weight_logs
  measurements: [BodyMeasurement]          // §6
  trainingDays: [(tarih, {bölge: ağırlıklı set})]   // tamamlanmış oturumlar
  dietDays: [(tarih, kcal, proteinG)]      // yalnızca kaydı olan günler
  calorieTarget, proteinTargetG            // bugünkü hedefler (geçmiş günlere de uygulanır)
}
RankResult {
  engineVersion: int
  general: TierScore { score 0..1500, tier, division, progressInDivision }
  generalBreakdown: { body: 0..1 | null, training: 0..1, diet: 0..1 }
  regions: { bölge: TierScore + change7d (int, puan) + daysSinceTrained (int?) }
  history: [(tarih, generalScore)]   // son 90 gün, grafik için
  measurementStale: bool              // son ölçüm 60 günden eski
}
computeRank(RankInput, RankConfig) -> RankResult
```

`RankConfig` tüm eşikleri, ağırlıkları ve hızları tutar; `defaultRankConfig` bu dokümandaki değerlerdir. Salon/yeni uygulama yalnızca config verir. `engineVersion` formül değiştikçe artar (başlangıç 1).

### 5.2 Vücut skoru (0..1)

Yağ oranı ve yağsız kütle indeksinden (FFMI = yağsız kg / boy m²). Kullanılan ölçüm: `today` ve öncesindeki **en son** ölçüm; kilo o ölçüm gününe en yakın tartıdan (yoksa profildeki kilo).

- **Yağ oranı skoru** (erkek / kadın):
  - Sağlıklı aralıkta 1.0: erkek %10–15, kadın %18–24.
  - Üstünde doğrusal düşüş: erkek %35'te 0, kadın %45'te 0.
  - **Altında da düşüş** (aşırı düşük ödüllendirilmez): erkek %10 → %5 arası 1.0 → 0.6, kadın %18 → %12 arası 1.0 → 0.6; daha altı 0.6'da kalır.
- **FFMI skoru:** erkek 17 → 0, 23 → 1; kadın 14 → 0, 19 → 1; arası doğrusal, dışı kırpılır.
- **Vücut = 0.6 × yağ skoru + 0.4 × FFMI skoru.**
- Kaynak cihazsa (`device`) ve `muscle_pct` varsa yağsız kütle yine `kilo × (1 − yağ%)` ile hesaplanır; kas oranı şimdilik yalnızca saklanır ve gösterilir (cihazlar arası tanımı tutarsız).
- **Ölçüm yoksa:** vücut = null; genel hedef puan yalnızca düzenden hesaplanır ama **Gümüş I'in tepesinde (599) kırpılır** ve ekran "Ölç, rankın netleşsin" der.

**Mezura formülü (ABD Donanması, cm):**
- Erkek: `%yağ = 495 / (1.0324 − 0.19077·log10(bel − boyun) + 0.15456·log10(boy)) − 450`
- Kadın: `%yağ = 495 / (1.29579 − 0.35004·log10(bel + kalça − boyun) + 0.22100·log10(boy)) − 450`
- Sonuç %3–60 dışına çıkarsa ölçüm reddedilir (form hatası: "Ölçüleri kontrol et").

### 5.3 Düzen skoru (0..1), son 28 gün

- **Antrenman = min(1, antrenman günü / 12)** (hedef haftada 3 gün).
- **Diyet:** her gün için kayıt yoksa 0; kayıt varsa 0.5 + 0.25 (kalori hedefin ±%10'u içinde) + 0.25 (protein hedefe ulaştı); 28 günün ortalaması. Hedef yoksa ilgili 0.25 kayıt varlığına verilir.
- **Düzen = 0.5 × antrenman + 0.5 × diyet.**

### 5.4 Genel rank: hedef ve yavaş hareket

- Günlük **hedef puan** T(d) = 1500 × (ölçüm varsa 0.5 × vücut + 0.5 × düzen, yoksa düzen [599'da kırpılır]). Her gün, o güne kadarki veriyle hesaplanır.
- Gösterilen puan S yeniden oynatmayla bulunur: başlangıç S(today−89) = T(today−89); sonra her gün `S(d) = S(d−1) + clamp(T(d) − S(d−1), −4, +8)`.
  - Yükseliş en fazla 8 puan/gün (bir basamak ≈ 12-13 gün), düşüş en fazla 4 puan/gün (yumuşak). İlk kurulumda geçmiş veri varsa rank doğrudan oradan başlar.
- Veri hiç yoksa (yeni kullanıcı) Bronz III, 0.

### 5.5 Bölge rankları

Bölge başına (göğüs, sırt, omuz, kol, karın, bacak; mevcut `BodyRegion` ve kas eşlemesi):
- **Set sayımı (Claude'un kararı):** bir set bir bölgeye **en fazla 1.0** sayılır: hareketin o bölgede birincil kası varsa 1.0, yalnızca ikincil kası varsa 0.5. Kaslar toplanmaz (yoksa bacak/sırt gibi çok kaslı bölgeler göğüs/omuzdan 2-3 kat hızlı dolar ve "en zayıf bölge" anlamsızlaşır). Mevcut `muscleCoverage` toplamasından farklıdır; motor kendi sayımını yapar.
- Hedef = 1500 × (0.6 × min(1, son 7 gün set / 10) + 0.4 × min(1, son 28 gün haftalık ortalama set / 10)).
- Aynı yeniden oynatma, daha hızlı: yükseliş en fazla +30/gün, düşüş en fazla −20/gün.
- `change7d` = bugünkü puan − 7 gün önceki puan (▲ / ▼ / —).

## 6. Veri

**Yeni tablo `body_measurements`** (telefonda drift + Supabase, mevcut senkron düzeniyle, `weight_logs` örneği):
`id uuid, user_id, measured_on date, source text ('tape' | 'device' | 'manual'), waist_cm, neck_cm, hip_cm (nullable), body_fat_pct numeric(4,1), muscle_pct numeric(4,1) nullable, device_name text nullable, created_at, updated_at`. Günde kaynak başına tek kayıt (`unique(user_id, measured_on, source)`), deterministik id (tartıdaki gibi). `body_fat_pct` her kaynakta dolu (mezurada uygulama hesaplar ve yazar); motor yalnızca `body_fat_pct` ve `muscle_pct` okur. Silme senkronu `weight_logs` ile aynı (record_deletion + geri alma için forget-deletion tetikleyicisi). RLS: kullanıcı yalnızca kendi satırları.

**Yeni tablo `rank_snapshots`** (yalnızca yazılır, hesapta okunmaz; ileride sıralama tablosu ve sunucu doğrulaması için):
`user_id, day date, engine_version int, general_score int, region_scores jsonb, primary key(user_id, day)`. Senkron mevcut outbox düzeniyle (Claude'un kararı): tabloya deterministik `id uuid` eklenir (uuid v5 `missionfit:rs:<userId>:<day>`), telefonda drift tablosu olur, internetsiz de yazılır. Rank yeniden hesaplandığında bugünün satırı yalnızca değer değiştiyse güncellenir (upsert, aynı id). Silme senkronu gerekmez (satırlar silinmez; hesap silinince cascade).

`source = 'manual'` bu aşamada yalnızca şemada izinli; onu yazan ekran yok (Claude'un kararı). Aynı gün birden çok kaynak varsa motor şu sırayla seçer: `device` > `manual` > `tape`.

Dışa aktarma (`export_service`) iki tabloyu da içerir.

## 7. Ekranlar

**Bugün ekranı**
- Selamın sağında **rozet**: kademe simgesi + "Altın II". Dokununca Rank ekranı. Yükleniyorsa yer tutucu, hata ise rozet gizli.
- Gidişat'ta, Kilo kartının **üstünde** **Rank kartı**: genel basamak + basamak içi çubuk + tek satır "En zayıf: Bacak · Bronz I". Dokununca Rank ekranı.
- **Basamak atlama kutlaması:** genel rank, son görülen basamaktan yükseldiyse Bugün açılışında bir kez kart üstünde kutlama (mevcut rekor kutlamasının dili). Son görülen basamak SharedPreferences'ta (kullanıcıya göre). Düşüşte kutlama yok, kart sessizce günceller.

**Rank ekranı** (`/rank`, alt menünün üstüne açılır)
1. Genel: büyük kademe adı, çubuk, "Bir sonraki: Altın I · 38 puan" ve "≈ 5 gün" tahmini (bugünkü hızla; hedef puan aşağıdaysa tahmin yok).
2. **Neden bu rank:** üç satır çubuk — Vücut (yağ %, FFMI), Antrenman (28 günde X gün), Diyet (28 günde Y gün kayıt, Z gün hedefte). Ölçüm yoksa Vücut satırı "Ölçüm yok · rankın Gümüş I'de sınırlı".
3. 90 günlük genel puan çizgisi (basamak sınırları ince çizgi; kütüphanesiz, mevcut grafik çizicilerin dili).
4. **6 bölge:** ad, basamak, ▲/▼ puan; 7+ gündür çalışılmayanda "9 gün" uyarısı.
5. **Ölç** düğmesi → mezura penceresi. Son ölçüm tarihi; 60 günden eskiyse "Ölçüm eski" vurgusu.
6. Kademe yol haritası: 5 kademe, bulunduğun yer işaretli.

**Mezura penceresi** (alt sayfa, Tartıl penceresinin dili)
- Bel, boyun, (kadınsa) kalça; birim profildeki ölçü sistemine göre cm / inç. Kısa "nasıl ölçülür" ipucu (bel: göbek hizası; boyun: gırtlağın altı; kalça: en geniş yer).
- Canlı hesaplanan yağ oranı. Kaydet → `body_measurements` (source 'tape').
- Aynı gün tekrar ölçüm üzerine yazar. Son ölçüme uzun bas → sil + "Geri al" (Tartı kartıyla aynı).

Tasarım kuralları: `mf(context)` belirteçleri, tek vurgu rengi; kademe renkleri yalnızca kademe simgesinde (5 sabit ton, tema dışı ama koyu/açıkta okunur), metin ve çubuklar tema vurgusunda. 48 dp dokunma alanları, ekran okuyucu etiketleri ("Genel rank Altın 2, yüzde 62").

## 8. Senaryolar

1. **Yeni kullanıcı, veri yok:** rozet Bronz III; Rank ekranı "Ölç" ve "İlk antrenmanını kaydet" yönlendirir. (Bugün → rozet → Ölç: 2 dokunuş.)
2. **İlk ölçüm:** Rank → Ölç → 2 değer → Kaydet; genel hedef puan değişir, Gümüş I sınırı kalkar; rank bir günde en fazla 8 puan hareket eder (geçmiş verisi olan kullanıcıda ilk hesap doğrudan geçmişten).
3. **Düzenli hafta:** 3 antrenman + her gün kayıt; bölge rankları birkaç günde basamak atlar; genel çubuk ilerler.
4. **Basamak atlama:** Bugün açılışında bir kez kutlama.
5. **Kol 9 gün çalışılmadı:** kol rankı düşer, satırda "9 gün"; genel rank hemen hemen kıpırdamaz.
6. **İki hafta tatil:** genel en fazla 4 puan/gün düşer (14 günde ≤ 56 puan, yarım basamak); dönünce geri kazanılır.
7. **Ölçüm hatası** (boyun > bel): form "Ölçüleri kontrol et", kaydetmez.
8. **İkinci cihaz:** ölçüm senkronla gelir; rank aynı veriden aynı sonucu verir.

## 9. Builder'a kalanlar

- Kademe simgelerinin çizimi (sade, kütüphanesiz), rozet ölçüleri, kutlama animasyonu süresi (mevcut rekor kutlamasıyla tutarlı).
- Provider ayrıntıları: motor girdisini mevcut sağlayıcılardan (profil, tartı, `goalSessions` benzeri oturum sorgusu 90 gün, kalori günlükleri) toplamak; tazelenme `workoutDataVersionProvider` ve tartı/ölçüm akışlarıyla.
- Performans: 90 gün × 6 bölge yeniden oynatma basit döngü; ana iş parçacığında yeterli olmalı, değilse `compute`.
