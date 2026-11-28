# Aşama 3: Kalori — Tasarım

Tarih: 2026-11-28. Durum: taslak (kullanıcı onayı bekliyor; kontrolcü soruları yanıtlandı).
Aşama sırası değişti (kullanıcı kararı): 3 Kalori → 4 Görevler → 5 Akıllı içerik → 6 Rank.
Görsel taslaklar: `.superpowers/brainstorm/235317-1795863413/content/` (`kalori-grafik.html` seçenek 1, `kalori-baslik.html` seçenek 1 + 2'nin cümlesi, `kalori-ekleme.html`).

## Neden
Kullanıcı kalori takibini her gün kullanmak istiyor ama eski uygulamada ekran karmaşık ve sıradandı. İstekleri (kendi sözleriyle özetlenmiş):
- Kafa karıştırmayan ama **asla sıradan olmayan**; profesyonel, premium, dikkat çeken, özgün tasarım.
- Tarihler olmalı, kolayca seçilmeli; **dün ne yediğini aynen görebilmeli**.
- Kalori, protein, yağ güzel ve detaylı görünmeli; **günün dökümü** + **minimal günler arası gidişat** (ikincisi çok detaya girmeden).
- Her kaydı **değiştirebilmeli, silebilmeli**; kaloriyi, miktarı, gramajı **kendisi girebilmeli**.
- Genelde **benzer şeyler yiyor**: son yedikleri önce gelmeli.

**Yol gösteren ilke (kullanıcının):** "İnsanlar uygulamaya bakarken grafik okumak değil durumunu takip etmek ister; fazla grafikle boğmamak." Ekranda tek grafik: akış sütunu.

## Hedefler
- Kalori sekmesi: tarih şeridi, konuşan cümle, üç sütun özet, makro satırı, akış (grafik + liste tek parça).
- Ekleme: son yedikler önce, "dünkü öğünü tekrarla", arama, miktar ekranı, elle giriş, düzenle/sil.
- Makro hedefleri: kuralla varsayılan + Profil'den elle değiştirme.
- Bugün sekmesinde küçük kalori kartı.

## Hedef dışı
- Barkod, fotoğrafla tanıma, Health Connect (daha önce sonraya bırakıldı).
- Ayrıntılı haftalık/aylık analiz ekranı, ek grafikler.
- Yapay zekâ koçu (Aşama 5); bu aşamada cümle kural tabanlı.
- Eski uygulamadaki kategoriler ve favoriler ekranı (son yedikler onların yerini alıyor; `favorite_foods` tablosu durur, kullanılmaz).
- Su takibi, mikro besinler.

## Anti-hedefler (çalışsa bile başarısızlık sayılır)
- Ekranda birden fazla grafik; sayıları okumak için grafik çözmek gerekmesi.
- Halka gibi akışla uyumsuz, kendi içine kapalı şekiller.
- "Sıradan liste uygulaması" görünümü; temaların karakterini kaybetmek.
- Bir yemeği eklemenin 3 dokunuştan fazla sürmesi (son yedikler için 1 dokunuş).

## Kısıtlar
- Türkçe metin; sayılar `lib/domain/format.dart` (`formatInt` 1.650, `formatAmount` 102,5).
- İki tema ailesi: **Mono** (nokta-matris rakam `t.numberFont`/Doto, tek vurgu rengi, nokta zemin) ve **Canlı** (degrade üst, makrolara ayrı renkler). Açık/koyu. Vurgu rengi kullanıcı seçimi.
- Telefon öncelikli: drift + outbox senkron (mevcut altyapı). Çevrimdışı ekle/düzenle/sil çalışır.
- Sunucuya yeni sütun eklenen sürümde **önce `db push`, sonra APK** (proje kuralı). Migration'lar `~/projelerim/saglik-app/supabase/migrations`. RN uygulaması aynı projeyi kullanıyor: yeni sütunlar nullable olmalı, RN bozulmamalı.
- Dokunma alanı ≥ 48 dp; bilgi yalnızca renkle verilmez (makrolarda ad + gram yazılı).
- Mevcut iş kuralları yeniden kullanılır: `foodEntryCalc`, `gramsFor` (`food.dart`), `dailyNutritionSummary`, `Meal` (`nutrition.dart`), `calorieTargetForProfile` (`calories.dart`), saate göre öğün (`greeting.dart`).

## Yaklaşımlar (makro hedefi)
- A: Kuralla hesaplanan hedef, sunucu değişmez. Esnek değil.
- **B (seçildi): A'nın kuralı varsayılan + Profil'den elle değiştirme.** Yeni nullable sütunlar + migration.
- C: Makro hedefi yok, yalnızca gram/oran. "Durumunu takip et" ilkesine ters; reddedildi.

## Tasarım

### 1. Kalori sekmesi (yukarıdan aşağı)
1. **Tarih şeridi:** Seçili günün haftası, 7 gün (hafta başı profildeki `week_starts_on`). Her günün üstünde ince çubuk: yükseklik = o günün kcal / hedef (en çok 1,15'e kırpılır); hedef aşıldıysa vurgu rengi, seçili gün tam kontrast, kaydı olmayan gün 2 px. Sola/sağa kaydırınca önceki/sonraki hafta. Gelecek günler soluk ve seçilemez. Bu çubuklar "minimal gidişat"tır; ayrı gidişat grafiği yok.
   - Sağ üstte "Takvim": ay görünümü penceresi, geçmiş herhangi bir gün; gelecek seçilemez. Bugüne dönmek için "Bugün" düğmesi (bugün değilken).
2. **Konuşan cümle:** Tek satır (en çok 2), ince yazı, önemli sayılar kalın. Kural tabanlı, ilk uyan:
   - Kayıt yok, bugün: "Bugün henüz bir şey girmedin." / geçmiş gün: "Bu gün için kayıt yok."
   - Hedef aşıldı: "Hedefi **120** kcal aştın." (geçmiş gün: "Hedefi 120 kcal aşmışsın.")
   - Kalan ≤ hedefin %10'u ve protein < hedefin %80'i: "Kalorin dolmak üzere, proteinde **32** g eksik."
   - Diğer: "Bugün **1.650** kcal aldın, hedefe **750** kaldı." (geçmiş: "Bu gün 1.650 kcal almışsın, hedefin 750 altında.")
   - O gün tamamlanmış antrenman varsa cümleye bilgi olarak eklenir: "Bugün 1.650 kcal aldın, **420** kcal yaktın, hedefe 750 kaldı." (`workout_kcal.dart` tahmini).
   - Hedef yoksa (profil eksik): "Bugün **1.650** kcal aldın." + "Hedefini belirle" bağlantısı (Profil).
   - Cümle kuralları saf Dart (`lib/domain`), Aşama 5'te koça yer açar.
3. **Üç sütun:** ALINAN · KALAN · HEDEF; ince ayraçlar; Mono'da nokta-matris rakam; KALAN vurgu renginde. Hedef aşılınca KALAN yerine "AŞIM" ve aşan miktar.
4. **Makro satırı:** "■ Protein 128/160 g · ■ Karb 170/260 · ■ Yağ 52/75". Mono: protein vurgu rengi, karb ve yağ iki gri ton. Canlı: üç ayrı renk (taslaktaki mavi/turuncu/pembe aileden, temada tanımlanır).
5. **Akış (tek grafik):** Solda dikey sütun; her öğün kendi kalorisi oranında yükseklik kaplar (sütunun toplam yüksekliği = hedef; aşımda sütun hedefi geçer ve aşan kısım vurgu renginde). Sağda aynı hizada öğün blokları: saat (öğünün ilk kaydının saati), öğün adı, öğün kcal; altında kalemler "Yulaf 80 g · Yumurta 2 adet". Öğünler ilk kayıt saatine göre sıralanır. Bir kaleme dokununca miktar ekranı (düzenle). Sona "+ <sıradaki öğün> ekle" (saate göre öğün; o öğün zaten varsa sıradaki). Her öğün bloğunda da küçük "+".
6. Sağ altta yüzen "+" yok; ekleme akış içinden (öğüne bağlı) yapılır.

### 2. Ekle penceresi (alttan)
- Başlık "<Öğün>'e ekle", sağda saat (dokununca değişir; varsayılan şimdi, geçmiş günde öğünün tipik saati).
- Arama kutusu (yerel katalog + kişisel yemekler, Türkçe karakter eşlemeli mevcut arama).
- **"Dünkü <öğün>'ü tekrarla"**: seçili günün bir önceki gününde aynı öğün varsa görünür; tek dokunuşla o öğünün tüm kalemlerini aynı miktarlarla seçili güne kopyalar.
- **Son yediklerin:** son 30 gündeki kayıtlardan, yemek başına (katalog id / kişisel id / elle girilen ad) tekil, en son yenen üstte, en çok 15; her satırda en son kullanılan miktar ve kcal. "+" tek dokunuşla o miktarla ekler; satıra dokununca miktar ekranı.
- En altta "Listede yok mu? Elle gir".

### 3. Miktar ekranı (ekle ve düzenle aynı)
- Miktar –/+ (odak modundaki adım mantığı; g için 10, porsiyon/adet için 0,5); rakama dokununca klavye. Birim: g / porsiyon / adet (yemeğin desteklediği).
- ALINAN değerler canlı: kcal · Prot · Karb · Yağ (dört sütun).
- Öğün çipleri, saat, "kcal'i elle düzelt" (mevcut `isManualOverride`).
- Düğme: "<Öğün>'e ekle · 330 kcal" / düzenlemede "Kaydet". Düzenlemede "Sil": siler, ana ekranda "Geri al" bildirimi.

### 4. Elle giriş
- Ad, miktar (g), kalori zorunlu (ad + kalori); protein/karb/yağ isteğe bağlı.
- "Kayıtlı yemeklerime ekle" (varsayılan açık): `custom_foods`'a 100 g'a çevrilip yazılır, son yediklerde ve aramada çıkar. Kapalıysa yalnızca kayıt (ad ile).

### 5. Makro hedefleri
- Kural (saf Dart): protein = kilo × 1,8 g (amaç kilo vermekse 2,0); yağ = kalori hedefinin %25'i / 9; karb = kalan kalori / 4 (alt sınır 0). Yuvarlama: 5 g. Kilo veya kalori hedefi yoksa makro hedefi yok (yalnızca gram gösterilir).
- Elle: Profil > "Beslenme hedeflerim": kalori (mevcut elle kalori hedefi akışı) + protein / karb / yağ gram alanları, "Otomatik" anahtarı. Otomatik açıkken kural; kapalıyken kullanıcı değerleri. Makroların kalorisi kalori hedefinden %10'dan fazla saparsa uyarı (engellemez).
- Şema: `profiles` tablosuna nullable `protein_target_g`, `carb_target_g`, `fat_target_g` (smallint) — üçü de null = otomatik. Yerel drift şeması sürüm artırımı + senkron alanları. Migration `saglik-app` deposunda; önce uzak `db push` (kullanıcı onayıyla), sonra APK.

### 6. Bugün kartı
- Bugün sekmesine küçük kart: konuşan cümle + üç sütun; dokununca Kalori sekmesi (bugün).

## Kullanıcının kararları (bu oturum)
- **Tek renk kuralı her iki ailede (telefonda deneme sonrası):** protein vurgu rengi, karb/yağ iki nötr ton; Canlı'daki ayrı makro renkleri (mavi/turuncu/pembe) kaldırıldı. Kalori sekmesinde konuşan cümle yok (yalnız Bugün kartında); makrolar üç sütun, kaloriden küçük; öğün başına makrolar renkli P/K/Y; dört öğün her zaman görünür; kategori ızgarası.
- **Yakılan kalori KALAN'a eklenmez** (hedef zaten hareket düzeyini içeriyor; çift sayım olmasın). Yalnızca cümlede bilgi olarak.
- Grafik: akış sütunu (taslak 1). Üst: üç sütun + konuşan cümle. Halka reddedildi (akışla uyumsuz).
- Ekleme akışı taslağı onaylandı. Son yedikler önce.
- Makro hedefi: kural + elle değiştirme.
- Kalori ve Görevler ayrı aşamalar (3 ve 4), ikisi de büyük ölçüde yenilenecek.

## Claude'un kararları (kullanıcı itiraz edebilir)
- Takvim penceresi (ay görünümü), gelecek tarih seçilemez.
- Bugün kartı: cümle + üç sütun.
- Kategoriler ve favoriler ekranı kalkıyor.
- Cümle varyantları ve eşikler (%10 kalan, %80 protein).
- Makro kuralı katsayıları (1,8 / 2,0 g/kg, %25 yağ), 5 g yuvarlama, %10 sapma uyarısı.
- Yüzen "+" yok; ekleme öğüne bağlı.
- Mono'da protein vurgu rengi, diğer makrolar gri.

## Kontrolcü sorularına verilen yanıtlar (Claude'un kararları)
- **Elle girişte gram zorunlu** (kullanıcı "miktar, gramaj girebilmeliyim" dedi; sunucu `food_entries.grams > 0` istiyor). 100 g'a çevrilmiş değer `custom_foods` sınırlarını aşarsa (kcal/100 g > 950 ya da makro/100 g > 100) "Kayıtlı yemeklerime ekle" kapanır ve kısa açıklama gösterilir; kayıt yine eklenir. Yemek kimliği olmayan (elle) kaydın miktarı düzenlenirse kcal ve makrolar gramla orantılı ölçeklenir.
- **Birimler: g ve porsiyon.** "Adet" ayrı birim değil; porsiyonun etiketi (`servingLabel`, ör. "1 adet (50 g)") gösterilir. Tanede gram bilgisi kataloğa eklenmez.
- **Geçmiş günler bugünkü hedefle değerlendirilir** (hedef geçmişi tutulmaz). Kabul edilen sadeleştirme.
- **Makro kuralı** `profiles.weightKg` ve etkin kalori hedefini (elle ya da otomatik) kullanır. Makro "Otomatik" anahtarı kalori anahtarından ayrıdır. "Beslenme hedeflerim" mevcut Vücut/hedef ekranının yanında ayrı bir Profil satırıdır; kalori hedefi alanı mevcut akışa bağlanır.
- **Makrolar alan alan:** her makro null ise o makro kuraldan gelir; kullanıcı yalnızca proteini girerse karb ve yağ otomatik kalır. Ekranda her alanın yanında "otomatik" ipucu.
- **Saat düzenlemesi** yalnızca `loggedAt`'i değiştirir ve aynı gün içinde kalır (00:00–23:59). Öğün çiplerle ayrı seçilir; kaydı başka güne taşıma yok.

## Uygulayıcıya kalan
- Akış sütununun animasyonu (ekleyince dolma), geçiş süreleri; azaltılmış harekette animasyonsuz.
- Canlı'daki makro renklerinin kesin değerleri (kontrast ≥ 3:1 zemine).
- Tarih şeridinin kaydırma fiziği; takvim penceresinin görünümü (tema diliyle).
- Ekran okuyucu metinleri.
