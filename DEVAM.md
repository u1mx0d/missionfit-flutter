# MissionFit Flutter: Beyin fırtınası notları (devam noktası)

Son oturum: 2026-11-18. Durum: **tasarım konuşması sürüyor**. Henüz tasarım dokümanı yazılmadı, kod yok.
Akış: superpowers:brainstorming → (yaklaşımlar → tasarım dokümanı → onay) → superpowers:writing-plans.

## Ne yapıyoruz
`~/projelerim/saglik-app` içindeki React Native (Expo SDK 58) MissionFit uygulaması Flutter'da sıfırdan yazılacak.
Kaynak projede ayrıntılı durum ve kararlar için `PROGRESS.md` var. Orijinal spec: `~/Masaüstü/Masaüstü/PROMPT.md`.

Modüller aynı kalıyor:
- Antrenman: şablon veya boş antrenman, set set giriş, vücut haritasında çalışılan bölgeler, seri
- Kalori: hazır yemek veritabanından arama, kişisel yemek ekleme
- Görevler: görev öncesi bildirim

## Kullanıcının kararları
- **Neden Flutter'a geçiliyor:** Tasarım baştan ele alınacak ve daha profesyonel olacak. Modern, işe yarar fikirler de eklenebilir.
- **İlk sürüme eklenecek yeni özellikler (1, 2 ve 5 seçildi):**
  1. Akıllı ağırlık önerisi ("geçen sefer 60×8, bugün 62.5 dene") ve kişisel rekor kutlaması
  2. Kilit ekranında / bildirimde akan dinlenme sayacı
  5. Kilo takibi ve ilerleme grafikleri (kilo, haftalık hacim, egzersiz başına en iyi set)
- **Sonraya bırakılanlar:** Android widget, barkodla yemek ekleme (Open Food Facts), haftalık paylaşılabilir özet kartı, Health Connect.
- **Beğendiği tasarımlar:**
  - Yemeksepeti'nin yüzen navigasyon barı
  - Telegram tarzı çok sayıda tema, kategorilere ayrılmış (ör. "Profesyonel" / "Eğlenceli")
  - Spotify tasarımı
  - En sevdiği marka Nothing (sade, asil, farklı)
- **Tema yönü (görsel taslaklarla seçildi):**
  - Kendisine en yakın: **A · Mono** (Nothing esintili). Siyah-beyaz, noktalı zemin, nokta-matris rakamlar (Doto), Space Grotesk, tek kırmızı vurgu (#d71921).
  - Diğer kullanıcılar muhtemelen **B · Canlı**'yı seçer (Spotify esintili). Koyu zemin, yeşil #1ed760, degrade kartlar, Inter.
  - Kural: Uygulama içinde A ile B arasında geçiş yapılabilmeli. Yapılamıyorsa ya da çok zorluyorsa yalnızca B yapılır.

## Yeni kararlar (2026-11-18, 2. oturum)
- **MissionFit yalnızca mobil (Android) olacak, masaüstü sürümü yok.** Flutter'ın seçilme sebebi ileride yapılacak masaüstü uygulamaları: AKINSOFT ve Wolvox Restoran benzeri restoran/POS yazılımları (Windows + Linux). Bu yüzden Flutter tecrübesi bu projede kazanılıyor.
- **Renk seçimi = yalnızca vurgu rengi (A seçildi).** Tema (Mono/Canlı, açık/koyu) seçildikten sonra 8-10 hazır renkten vurgu rengi seçilir; butonlar, halkalar, grafikler, aktif sekme bu renge geçer. Zemin/yazı sabit kalır (okunabilirlik korunur). Telegram tarzı. Tüm paleti düzenleme reddedildi.
- **Yüzen alt bar: aktif sekme hap şeklinde genişler (C tarzı), seçildi.** Yalnızca aktif sekmenin adı yazar, hap vurgu rengini kullanır, sekme değişince kayarak genişler. 4 sekme: Antrenman, Kalori, Görevler, Profil.
- **Git/GitHub:** Yeni, herkese açık depo: u1mx0d/missionfit-flutter (gh ile bağlı hesap u1mx0d). Plan görevi başına commit + push. Eski RN deposu u1mx0d/missionfit dokunulmadan kalır. Kullanıcı ilerlemeyi Android Studio'dan (Nothing Phone 2a, hot reload, Git log) takip edecek.
- **Antrenman ekranı = Odak modu (kabul edildi).** Mevcut RN ekranının sorunu: tüm egzersiz/setler tek uzun listede, her set için klavye, geçen seferin değerleri görünmüyor, antrenmana yardım etmiyor. Yeni: ekranda yalnızca o anki egzersiz + set; değerler geçen seferden/akıllı öneriden dolu gelir; klavye yerine –/+; tek tuş "Seti tamamla"; ardından tam ekran dinlenme sayacı (kilit ekranında da); kaydırarak sonraki egzersiz; istenirse tam liste; rekor kutlaması.
- **Dinlenme ekranında motivasyon:** "Geçen hafta şöyleydin, bu hafta şöylesin, devam" tarzı, gaz veren karşılaştırmalar.
- **Amaca duyarlı "canlı" uygulama:** Kullanıcı antrenman tarzını/amacını girer (kendisi: bodybuilding'den calisthenics + fonksiyonel'e geçti, "hantallaştım" dedi). Uygulama buna göre tepki verir: ör. "dips ekledin, senin amacına faydası şu". Calisthenics için vücut ağırlığı/ağırlıklı vücut ağırlığı, tutuş süreleri (plank, L-sit) ve ilerleme basamakları düşünülmeli. Mevcut tracking tipleri: weight_reps | reps | duration.
- **Canlı içerik = önce A (hazır kurallar), sonra B (yapay zekâ koçu). Seçildi.** Sebep: LLM maliyetini şu an karşılayamıyor. v1 tamamen kural tabanlı, çevrimdışı, ücretsiz; mimari ileride YZ koçu eklenebilecek şekilde kurulacak.
- **Rank sistemi (yeni istek):** Kullanıcı boy, kilo, yağ oranı, kas oranı girer → başlangıç "görünüş rankı". Rank diyet ve antrenmana göre gün gün yavaş artar. Her vücut bölgesinin ayrı rankı var (o hafta kol çalışmazsa kol rankı düşer). Diyet verisi girilmezse genel rank düşer. Derece derece (kademeli) olacak. İleride YZ'ye fotoğraf verilerek tamamen görüntüden rank (B aşaması). Mevcut RN'de muscleCoverage (bölge/kas eşlemesi) temeli var.
- **Rank şimdilik yalnızca kişisel.** Uygulama şu an yayınlanmayacak; yayınlanırsa rank sıralaması (liderlik tablosu) eklenebilir, veri modeli buna kapı bırakmalı.
- **Claude'un önerisi (itiraz edilmedi):** Rank görünüşe değil sağlıklı aralığa yaklaşma + tutarlılığa bağlı; çok düşük yağ oranı ödüllendirilmez. Düşüş yumuşak ve telafi edilebilir.
- **Aşamalar onaylandı:** 1 Temel → 2 Antrenman → 3 Kalori+Görevler → 4 Akıllı içerik → 5 Rank. Her aşamanın kendi tasarım dokümanı + planı. Şu an: **Aşama 1 tasarımı.**
- Kullanıcı eski sistemin (saglik-app) incelenip geliştirilebilir yerlerin uygulanmasını/sorulmasını istedi. Bulgular: Expo Go kısıtları (bildirim kanalı hatası, tam zamanlı alarm yok, arka planda dinlenme bildirimi yok, oturum şifresiz sqlite'ta) Flutter'da kalkıyor; uygulama ikonu hâlâ Expo şablonu; 5 vurgu rengi vardı.
- **Ana Sayfa kalıyor → 5 sekme:** Bugün (Ana Sayfa), Antrenman, Kalori, Görevler, Profil. İleride rank, motivasyon ve "bugün ne yapmalı" önerisi burada.
- İyileştirmeler (Claude'un kararı, kullanıcıya bildirildi): güvenilir bildirim kanalı + tam zamanlı alarm, arka planda dinlenme sayacı (Aşama 2), oturum flutter_secure_storage'da, 10 vurgu rengi + kontrast testleri, yeni uygulama ikonu.
- **Veri katmanı = B (drift/SQLite telefon öncelikli + Supabase senkronu). Seçildi.** Riverpod + go_router + drift. İş kuralları lib/domain'de saf Dart.
- **Supabase bölgesi eu-west-1 (İrlanda) kalıyor;** Frankfurt taşıması değerlendirildi, anlamlı fark yok (AB içinde, ~20-30 ms), pas geçildi (2026-11-18).
- **Auth: Supabase'de kalınıyor (Appwrite reddedildi).** E-posta Gmail SMTP + uygulama şifresiyle gönderilecek (domain gerekmez, ~500/gün). Ayrıca 'Google ile devam et' (native, signInWithIdToken). Dokümana eklendi.
- **Aşama 1 tasarımı onaylandı ve commitlendi.** Repo: github.com/u1mx0d/missionfit-flutter. Plan: `docs/superpowers/plans/2026-11-18-asama-1-temel.md` (17 görev). **Yürütme = ara yol (kullanıcı seçti):** Görev 5-8 ve 10-11 yardımcı ajanlarla (yazıcı + kontrolcü, superpowers:subagent-driven-development); 1-4, 9, 12-16 Claude kendisi yazar (superpowers:executing-plans); 17 kullanıcıyla birlikte; en sonda tek bağımsız inceleme. İlerleme: Görev 1-16 + son inceleme düzeltmeleri tamam (336 test). Kararlar ve ertelenen küçük bulgular: `docs/superpowers/plans/2026-11-18-asama-1-temel-notlar.md`. **Kalan: Görev 17 (kullanıcıyla):** ~~Gmail SMTP~~ (2026-11-18 tamam; +test1 adresine kod geldi. Not: var olan adresle kayıtta Supabase sessizce e-posta göndermiyor), ~~delete-account deploy~~ (kullanıcı yaptı), ~~Google Cloud OAuth + Supabase Google sağlayıcısı~~ (2026-11-18 tamam; emülatörde giriş çalıştı. Web client ID env.json içinde. Not: Android Studio env.json değişince yeniden derlemeyebilir, gerekirse `flutter clean`), Nothing Phone 2a uçtan uca test (kalan tek adım; telefonun SHA-1'i aynı debug anahtarı olduğu için ek Google ayarı gerekmez). Sonra Aşama 2 (antrenman odak modu) beyin fırtınası. Ayrıca kullanıcı arkadaşlara dağıtım sordu: Android → Firebase App Distribution önerildi; iOS → Apple Developer (99$/yıl) + Codemagic + iOS platform desteği, ayrı aşama.
- Tema kurgusuna (aşağıdaki öneri) itiraz etmedi, renk seçimini ekledi.

## Claude'un önerisi (kullanıcı henüz onaylamadı)
- Tema = tema tanımı (ThemeExtension benzeri). İçinde renkler, yazı tipleri, köşe yuvarlaklığı, kart stili ve birkaç görünüm seçeneği var (ör. kalori: halka mı, büyük sayı + çubuk mu). Ekranlar yalnızca tema tanımını okur. Baştan böyle kurulursa A ile B arasında geçiş zor değil.
- Onboarding'de tema seçimi olacak, B önceden seçili gelecek. Profil'de Telegram tarzı bir Tema galerisi olacak: Profesyonel / Eğlenceli kategorileri, her temanın açık/koyu sürümü.
- C · Sıcak (krem, Yemeksepeti tarzı) bırakıldı.

## Bekleyen sorular (buradan devam)
1. Yukarıdaki tema kurgusu doğru mu?
3. Sonra: kalan ekranlar (antrenman oturumu, kalori, görevler), yaklaşımlar, tasarım dokümanı.

## Teknik notlar (Claude'un kararları, kullanıcı itiraz edebilir)
- **Supabase arka ucu korunacak:** migration'lar, RLS, seed ve `delete-account` fonksiyonu saglik-app/supabase altında. Yalnızca istemci yeniden yazılıyor.
- **İş kuralları Dart'a taşınacak:** `saglik-app/src/domain` (299 Vitest testi) birebir Dart'a çevrilecek, testleriyle birlikte.
- **Ortam:** Flutter 3.50.0 / Dart 3.14 (`~/development/flutter`). Android toolchain hazır. Chrome yok, web hedeflenmiyor. Test cihazı Nothing Phone 2a.
- **Masaüstü (gelecekteki projeler için):** Linux derleme araçları hazır (clang, cmake, ninja, GTK 3.24). Windows sürümü Linux'ta derlenemez; Windows makinesi ya da GitHub Actions gerekir.
- **Tasarım aracı:** ui-ux-pro-max skill'i kullanılacak (Flutter yönergeleri var).
- **Görsel taslaklar:** `.superpowers/brainstorm/` altında (`tema-yonleri.html`). Sunucuyu yeniden başlatmak için brainstorming skill'indeki `scripts/start-server.sh --project-dir <bu klasör> --open` kullanılır.
- **Git:** Bu klasör henüz bir git deposu değil. Depo oluşturulunca `.superpowers/` `.gitignore`'a eklenecek.

## 2026-11-19 durumu
- **Giriş ekranı yeniden tasarımı bitti** (plan `2026-11-19-giris-ekrani.md`): nokta-matris hoş geldin, sporcu kartlı giriş/kayıt, AKTİF damgalı kod ekranı, telefonda kayıtlı kartlar (en çok 5). Genel inceleme + düzeltmeler `e1146b0`.
- **Antrenman tarzı bitti** (plan `2026-11-19-antrenman-tarzi.md`): onboarding 10 adım (Tarzın, Hedeflerin eklendi), Profil > "Antrenman tarzım", yerel şema v3. Uzak migration `20261119130000` canlıda (kullanıcı onayıyla). Son commit `c3e4108`.
- Kural: sunucuda yeni sütun gerektiren sürümde **önce `db push`, sonra APK**. Hedef listesine yeni anahtar eklenirse önce istemci yayınlanmalı (istemci bilinmeyen anahtarları atıp tam satır gönderiyor).
- Telefonda deneme bekleniyor: yeni hesapla 10 adım, atla, Profil'den değiştirme, çevrimdışı değiştirme → senkron, eski hesapta "Profilini tamamla".
- Sonraki büyük adım: **Aşama 2 (Antrenman odak modu) beyin fırtınası.**

## 2026-11-19 akşam: Aşama 2a uygulaması sürüyor (KALDIĞIN YER)
- Spec: `docs/superpowers/specs/2026-11-19-asama-2a-antrenman-design.md` (onaylı). Plan: `docs/superpowers/plans/2026-11-19-asama-2a-antrenman.md` (11 görev, subagent-driven).
- **İlerleme defteri (önce bunu oku):** `.superpowers/sdd/2026-11-19-asama-2a-antrenman/progress.md`. 2026-11-20: Görev 1-10, son inceleme düzeltmeleri, Görev 12 (kas vurgusu + set sayısı) ve Görev 13 (açık temada açık maket + değere dokunarak yazma) tamam ve push'landı (son `c7f30a1`). **Kalan: Görev 11, kullanıcının telefonda denemesi** (APK `c7f30a1` kurulu). Geri bildirim gelirse yeni görev (14…) olarak deftere yazılır.
- Sıra kuralı: Görev 9 (dinlenme) ve 8 (sekme) maketten sonra; aynı anda tek uygulayıcı ajan.
- Push: kullanıcı onay verdi. Her görevin incelemesi temiz çıkınca controller push'lar (alt ajanların push'u izin denetimine takılıyor).
- Blender 5.2.4 LTS taşınabilir: `~/.local/opt/blender/blender` (pacman veritabanı eski, `sudo pacman -Syu` kullanıcıya kaldı). MPFB eklentisi kurulu.
- Önizleme görselleri: `.superpowers/sdd/2026-11-19-asama-2a-antrenman/preview/`.

## 2026-11-20 akşam: Aşama 2b tasarımı kaydedildi (KALDIĞIN YER)
- Aşama 2a tamam (son kod `11ba64b`). Çıkışta veri kaybı düzeltildi (`dae5446`).
- **Aşama 2b tasarımı:** `docs/superpowers/specs/2026-11-20-asama-2b-akilli-antrenman-design.md` (öneri kuralı, rekor, dinlenme motivasyonu; geçmişten anlık hesaplama, şema değişmez). Kullanıcı: "tasarımdan sonra bir şey yapmayacağız". Sıradaki adım istenirse superpowers:writing-plans.
- **Açık hata:** antrenman bitirince özet ekranına geçişte donma (ANR), yeniden üretilemedi. Bir sonraki donmada telefon bağlıyken debug VM service'e bağlanıp Dart yığını alınacak.
- Google girişi çıkıştan 1-2 dk sonra başarısız oluyordu; yeniden üretilemedi. Hata ayrıntısı artık logcat'te `Auth hatası`.
- APK: `flutter build apk --debug --dart-define-from-file=env.json` (env.json unutulursa splash'te takılır).

## 2026-11-25: Antigravity düzeni + hazır programlar (KALDIĞIN YER)
- **Yeni çalışma düzeni:** Kodu Antigravity CLI (`agy`, Gemini aboneliği) yazar, Claude plan + inceleme (format/analyze/test/commit) yapar. Gemini CLI artık abonelerde çalışmıyor. Çağrı ve kurallar Claude hafızasında (`agy-code-delegation`). `--dangerously-skip-permissions` güvenlik denetimine takılıyor → `--mode accept-edits`.
- **Hazır programlar yeniden tasarlandı** (`b920900`, plan `docs/superpowers/plans/2026-11-25-hazir-programlar.md`): seviyeye göre gruplu liste, dokununca ayrıntı penceresi + Başlat. Antigravity yazdı, 1 satır düzeltme. APK telefona kuruldu; kullanıcının denemesi bekleniyor.
- **Push edilmedi:** `3e7b806` (2b planı) ve `b920900`. `git push` auto mode denetimine takıldı; kullanıcı `! git push` ile ya da izin vererek gönderecek.
- **Sıradaki:** Aşama 2b planı `docs/superpowers/plans/2026-11-25-asama-2b-akilli-antrenman.md` (9 görev) kullanıcı onayını bekliyor. Onaydan sonra Görev 1-3 (saf kurallar) Antigravity'ye verilir. Tek açık soru: motivasyon satırı `Dips: bu hafta …` biçimi (spec'teki `Dips'te` yerine) uygun mu.

## 2026-11-28: Aşama 2b kodu bitti (KALDIĞIN YER)
- Görev 1-7 Antigravity ile yazıldı, Claude inceledi; hepsi push'landı (son `3738061`, 894 test).
- Plan değişikliği (Görev 5 incelemesi): bugünkü önceki set öneriden **iki yönde** saparsa (ör. 1. set daha ağır) sonraki set onu takip eder; 50 set sınırında çökme giderildi.
- Motivasyon satırı biçimi: `Dips: bu hafta 27 tekrar, geçen hafta 24.` (kullanıcı onayladı).
- **Özet ekranı donması çözüldü (2026-11-28):** Dart değil GPU çökmesiydi. Mali-G610 sürücüsü Impeller'ın Vulkan işinde page fault (CS_BUS_FAULT) → ErrorDeviceLost → ekran son karede kalıyor. Düzeltme: AndroidManifest'te `io.flutter.embedding.android.ImpellerBackend = opengles`. Kullanıcı denedi, donma yok. Görev 8'in önü açıldı.
- **Sıradaki: Görev 9, telefonda deneme.** APK derlendi (`build/app/outputs/flutter-apk/app-debug.apk`), telefon bağlı değildi; bağlanınca `adb install -r` ile kurulacak. Denenecek: bir hareketi 2. kez yapınca kutuda öneri + "Geçen sefer … · bugün … dene", rekor rozeti + çift titreşim, dinlenmede motivasyon satırı.

## 2026-11-28 öğleden sonra: Maket yenilendi
- Görev 8 (özette rekorlar) yapıldı (`bef930e`). Aşama 2b bitti; yalnızca Görev 9 (telefonda uzun deneme) kullanıcıda.
- Maket (spec `2026-11-28-maket-heykel-ve-dambil-design.md`, plan aynı tarih): Mono da heykel kullanıyor; nokta modeli `spike/mono-detay` dalında deney. Figür ekranın ~%55'i. Durunca 720×1440 keskin kare (`assets/body_map_hd`, Blender `--height 1440`). Renk "boyalı taş": vurgu taşın gölgesiyle çarpılır, griyle karışmaz; keskin kenar, hafif hare (kullanıcı `spike/renk` C seçeneğini seçti).
- Dambıl/kettlebell ağırlığının altında "tek dambıl"/"tek kettlebell".
- Sıradaki: kullanıcı 4 temada (Mono/Canlı × açık/koyu) bakıp geri bildirim verir; ardından Aşama 3 (Kalori + Görevler) beyin fırtınası.

## 2026-11-28 akşam: Aşama 3 (Kalori) tasarlandı (KALDIĞIN YER)
- **Aşama sırası değişti (kullanıcı):** 3 Kalori → 4 Görevler → 5 Akıllı içerik → 6 Rank. Kalori ve Görevler ayrı, ikisi de büyük ölçüde yenileniyor.
- Spec `docs/superpowers/specs/2026-11-28-asama-3-kalori-design.md` (onaylı). Plan `docs/superpowers/plans/2026-11-28-asama-3-kalori.md` (9 görev; Antigravity yazar, Claude inceler).
- İlke (kullanıcı): "İnsan uygulamaya grafik okumak için değil durumunu takip etmek için bakar"; ekranda tek grafik (akış sütunu).
- Görev 2 sunucuya sütun ekliyor: `supabase db push` kullanıcı onayıyla, APK'dan önce.

## 2026-11-28 gece: Aşama 3 kodu bitti, telefonda görsel onay alındı (KALDIĞIN YER)
- Plan görevleri 1-8 + ek 10-12 tamam ve push'landı (son `b4f7aba`, 991 test). Sunucuya iki migration uygulandı: `20261128120000_macro_targets`, `20261128130000_more_foods` (226 yemek, katalog 385). İstemci `catalogVersion = '2'` ile kataloğu hemen yeniler.
- Telefondaki geri bildirimle yapılanlar: Kalori sekmesinde cümle yok (yalnız Bugün kartı); makrolar üç sütun, ortalı, kaloriden küçük; kalori çubuğu; öğün başına renkli P/K/Y; dört öğün her zaman görünür, şu anki öğün vurgulu, sütundan seçim (nabız); ekleme penceresinde açılır son yedikler + 17 kategori ızgarası; öğün adları büyük; **iki temada tek renk kuralı** (protein vurgu, karb/yağ nötr). Kullanıcı Mono'yu "tam istediğim gibi", Canlı'yı "bu hali ile onaylıyorum" dedi.
- **Görev 9'da henüz denenmeyenler:** kategoriler ve yeni yemekler aramada, elle giriş, düzenle/sil/geri al, dünkü öğünü tekrarla, takvim, Beslenme hedeflerim.
- Telefon bağlantısı notu: Nothing'de Developer options kendiliğinden kapanabiliyor → USB debugging de kapanır, izin penceresi çıkmaz. Ayarlarda "Build number" ara, 7 kez dokun.
- Sonraki büyük adım: **Aşama 4 (Görevler)** beyin fırtınası.

## 2026-12-04: Kalori UX düzeltmeleri kodu bitti (KALDIĞIN YER)
- ui-ux-pro-max denetimi 28 sorun buldu. Spec `docs/superpowers/specs/2026-12-04-kalori-ux-duzeltmeleri-design.md`, plan `docs/superpowers/plans/2026-12-04-kalori-ux-duzeltmeleri.md`. Defter: `.superpowers/sdd/2026-12-04-kalori-ux-duzeltmeleri/progress.md`.
- Görev 1-7 tamam (1044 test): tek pencerede çoklu ekleme + toplu geri al, favoriler (yıldız / uzun basma; id uuid v5), akıcı arama + "Elle ekle", kaydırarak silme, tek aşım rengi (danger), yakılan kalori satırı, miktar ekranında büyük kalori + hazır miktarlar, en az 12 pt, 4 temada kontrast (açık temada macroFat #6E6863).
- Görev 8: telefonda denendi, çalışıyor (2026-12-04).
- Antrenman sekmesi de denetlendi (konuşmada 10 madde): en büyükleri "Antrenmana başla" ilk ekranda görünmüyor, hareket seçimi boş açılıyor, seçilenler görünmüyor, antrenmanda hareket çıkarılamıyor. Kalori denemesinden sonra Antrenman için tasarım + plan.
- Sonra: Aşama 4 (Görevler); tasarımda senaryo yürüyüşü + kontrol listesi zorunlu (hafıza `design-flow-walkthrough`).

## 2026-12-04 (devam): Antrenman UX düzeltmeleri kodu bitti
- Spec `docs/superpowers/specs/2026-12-04-antrenman-ux-duzeltmeleri-design.md`, plan `docs/superpowers/plans/2026-12-04-antrenman-ux-duzeltmeleri.md`. 5 kod görevi tamam (1078 test).
- Sekmede üstte başlat bloğu (Başla / Tekrarla / Hazır programlar penceresi), maket ipucu bir kez; seçim ekranı "Son yaptıkların" + seçilenler şeridi + akıcı arama; antrenmanda hareket çıkar/sırala; 12 pt.
- Telefon raporu düzeltildi: pencereler yüzen alt barın altında kalıyordu → kök navigatör (ekleme, takvim, avatar, program pencereleri).
- **Kalan: telefonda birlikte deneme (Kalori Görev 8 + Antrenman Görev 6).** APK derli: `adb install -r build/app/outputs/flutter-apk/app-debug.apk`.
- Sonra: Aşama 4 (Görevler) beyin fırtınası.

## 2026-12-04 (akşam): Aşama 4 Görevler tasarım taslağı
- Kalori + Antrenman düzeltmeleri telefonda denendi, hepsi çalışıyor (kullanıcı).
- Taslak: `docs/superpowers/specs/2026-12-04-asama-4-gorevler-design.md` (**onay bekliyor**). ui-ux-pro-max denetimi uygulandı. Öneri: Yaklaşım B (elle işaretlenen günlük liste + uygulamanın ölçtüğü 4 otomatik görev).
- Kullanıcı 4 soruyu yanıtladı (amaç: harekete geçirme + bilinç; sayaç yok; Durdur+Sil; seri esnek). Taslak 2 yazıldı. Görsel taslaklar (5 ekran): https://claude.ai/artifact/B14f9VCWWPrZnpepzCUhQ3
- **Buradan devam:** görsel taslak + taslak 2 onayı, seri yuvarlama kararı → plan (writing-plans).

## 2026-12-04 (gece): Aşama 4 Görevler kodu bitti
- Spec `docs/superpowers/specs/2026-12-04-asama-4-gorevler-design.md` (onaylı), plan `docs/superpowers/plans/2026-12-04-asama-4-gorevler.md`, görsel taslak https://claude.ai/artifact/B14f9VCWWPrZnpepzCUhQ3
- 7 kod görevi tamam (1157 test): esnek seri (5+ görevde %80, 2-4'te 1 eksik), 7 gün şeridi, sıradaki kartı, otomatik görevler (antrenman / öğünler / protein), bildirim 10 dk önce + "Yaptım" (uygulama kapalıyken de), neden (`note`), Bugün tamam anı, haftalık bakış, ekle/düzenle penceresi (Durdur/Sil + Geri al), Bugün sekmesinde "Görevler x/y".
- "Haftalık tartıl" otomatik değil: kilo geçmişi tablosu yok.
- Görev 8: telefonda denendi, hepsi çalışıyor (2026-12-05). Görevler aşaması bitti, push edildi.
- Ertelenen küçük: çok büyük sistem yazısında alt bar hapı taşabilir.

## 2026-12-05: Aşama 5 (Bugün ekranı + akıllı içerik) tasarımı
- Kullanıcı: Bugün ekranı "fazla basit, profesyonel değil". Üstte kalori (**halka**, kullanıcı seçti), altında öneri, antrenman, görevler; kaydırınca "Gidişat": kilo eğrisi + hedef hareket ilerlemesi. Yaklaşım A seçildi (calisthenics hareketleri kataloğa eklenir; katalogda handstand/L-sit/muscle-up yoktu).
- Spec `docs/superpowers/specs/2026-12-05-asama-5-bugun-akilli-design.md` (onaylı). Görsel taslak: https://claude.ai/artifact/37FbruoW2EKyFyH42vvr27
- Onaydan sonra: superpowers:writing-plans.

## 2026-12-05 (akşam): Aşama 5 bitti (KALDIĞIN YER)
- Plan `docs/superpowers/plans/2026-12-05-asama-5-bugun-akilli.md`; defter `.superpowers/sdd/2026-12-05-asama-5-bugun-akilli/progress.md` (tüm kararlar `Ruling:` satırlarında). Kullanıcı yokken kararları Claude aldı.
- Bitti (1272 test, analyze temiz): kalori halkası + öğün kutuları + "… ekle", Bugün için öneri kartı (7 kural, antrenmanı tek dokunuşla başlatır), antrenman/görev satırları, Gidişat: Kilo kartı (12 hafta grafik, Tartıl penceresi, uzun basınca sil + geri al) ve Hedef hareket kartı (8 hafta çubuk, sonraki basamak). Tartı geçmişi tablosu + senkron; "Haftalık tartıl" artık otomatik. 20 calisthenics hareketi (katalog sürümü 3).
- Bağımsız son inceleme: 4 önemli bulgu düzeltildi (lb yuvarlaması, senkron sonrası bayat kartlar, tartı silmenin diğer cihaza gitmemesi). 6 küçük bulgu ertelendi (defterde `minor (deferred)`).
- **Tamamlandı (2026-12-05):** migration'lar canlıda, telefonda denendi ("her şey çalışıyor"), iki depo push edildi. Aşama 5 bitti.
- Not: Supabase CLI v3 varsayılan olarak YEREL veritabanına yazar. Canlı için: `cd ~/projelerim/saglik-app && npx supabase db push --remote` (önce `--dry-run`).
- Ertelenen küçükler: body_goal kiloyu iki ayrı yazımda kaydediyor; tartı kaydı profil indirmeyi drift işlemi içinde yapabiliyor; ileri tarihli tartı varken silme profili geri almıyor; lb sınır mesajı tutarsız; alt bar ~400 dp'de taşıyor; antrenman/görev satırları yeniden denemede hata yerine yükleniyor gösteriyor; task_completions'da geri al + silme senkronu sorunu (Aşama 4'ten).
- Sıradaki: yeni aşama için kullanıcıya sor.

## 2026-12-05 (gece): Aşama 6 Rank tasarım taslağı (KALDIĞIN YER)
- Kullanıcının istekleri: rank = "durumumu görmek" + "ilerleme hissi". İki katman: Genel rank (vücut + düzen, yavaş) ve 6 bölge rankı (hızlı). Kademeler Bronz/Gümüş/Altın/Platin/Elmas, her biri III-II-I (15 basamak).
- Ölçüm: şimdi mezura (ABD Donanması formülü). Cihaz ölçümü (InBody, akıllı tartı) altyapıda hazır olacak: ileride yerel spor salonlarına satış düşünülüyor, orada en önemlisi bu.
- Kod ileride daha gelişmiş ayrı bir uygulamada yeniden kullanılacak. Bu yüzden motor ayrı saf Dart paketi (`packages/rank_engine`), ayarlar tek config nesnesinde, formül sürümlü.
- Yaklaşım A seçildi: telefonda hesaplanan saf kural motoru, son 90 gün yeniden oynatılır.
- Konum: Bugün'de rozet + Gidişat'ta Rank kartı, tam sayfa Rank ekranı (/rank).
- Spec taslağı: `docs/superpowers/specs/2026-12-05-asama-6-rank-design.md`. Bağımsız okuyucu kontrolü bitti; 3 sorusu Claude kararıyla speke işlendi (bölge set sayımı en fazla 1.0, rank_snapshots outbox ile, manual kaynağın ekranı yok). Kullanıcıya soru kalmadı. Sıradaki: kullanıcı spec onayı → writing-plans.

## 2026-12-06: Aşama 6 planı yazıldı
- Kullanıcı: "projede kalanları bitirelim, sonra başka projeye geçeceğiz". Rank spec'i onaylandı; ertelenen küçük hatalar da bu turda düzeltilecek.
- Plan: `docs/superpowers/plans/2026-12-06-asama-6-rank.md` (8 görev: 1-2 rank_engine paketi, 3 tablolar + migration (task_completions forget-deletion dahil), 4 depolar/sağlayıcı, 5 Rank ekranı + mezura, 6 Bugün rozet/kart/kutlama, 7 küçük hatalar, 8 canlıya alma + telefon).
- Speke göre karar: rank_snapshots'ta `id` birincil anahtar + `unique(user_id, day)` (senkron motoru id/updated_at ister). Yeniden oynatma ilk veri gününden başlar (en fazla 90 gün).
- Sıradaki: kullanıcı plan onayı → yürütme (agy yazar, Claude inceler).

## 2026-12-06 (devam): Aşama 6 kodu bitti (KALDIĞIN YER)
- Plan görevleri 1-7 tamam (1315 test + rank_engine 35 test, analyze temiz). Defter: `.superpowers/sdd/2026-12-06-asama-6-rank/progress.md` (kararlar `Ruling:` satırlarında).
- Bağımsız son inceleme: kritik yok. Önemli bulgu düzeltildi: yeni cihazda ilk senkron bitmeden snapshot yazılıp sunucu kaydını eziyordu ve sahte "yeni basamak" kutlaması çıkıyordu (`rankDataReadyProvider`). Sunucu migration'ına indeksler eklendi.
- Ertelenen küçükler: cihaz ölçümünde geri al device_name'i kaybeder; profil 2 sn'den geç yüklenirse mezura penceresi "Önce boyunu gir" der; ileri tarihli tartı varken vücut hedefi ekranındaki kilo profile yazılmaz; Rank ekranı yeniden denemede spinner gösterir.
- **Kalan (Görev 8, kullanıcıyla):**
  1. `cd ~/projelerim/saglik-app && npx supabase db push --remote --dry-run` → yalnızca `20261206120000_rank.sql` → `npx supabase db push --remote`.
  2. APK derli: `adb install -r build/app/outputs/flutter-apk/app-debug.apk`.
  3. Telefonda: Bugün rozeti + Rank kartı, Rank ekranı, Ölç (cm ve mümkünse inç), ölçüm sil + Geri al, kadın profilinde kalça, 4 tema. Mümkünse ikinci cihazda görev işaretle/kaldır/geri işaretle.
  4. İki depo push (`git push` her iki depoda; push edilmemiş commitler var).
- Bunlar bitince MissionFit tamam; kalanlar yalnızca sonraya bırakılan özellikler (widget, barkod, paylaşım kartı, Health Connect, YZ koçu, fotoğraftan rank).

## 2026-12-06 kapanış
- Aşama 6 (Rank) canlıda: migration `20261206120000_rank.sql` uygulandı, telefonda denendi, iki depo push edildi.
- Yayın APK'sı: `flutter build apk --release --dart-define-from-file=env.json`, imza `~/keys/missionfit-upload.jks` + `android/key.properties` (git dışı, yedekli tut). Google Cloud'a release SHA-1'li Android OAuth istemcisi eklendi.
- Sonraki sürümde: `pubspec.yaml` `version`'ı artır (ör. 1.0.1+2), aynı anahtarla derle.
- Ertelenen küçük bulgular: cihaz ölçümü geri alınınca device_name kaybı; profil 2 sn'den geç yüklenirse mezura penceresi "Önce boyunu gir" der; ileri tarihli tartı varken vücut hedefi kilosu profile yazılmaz; Rank ekranı yeniden denemede spinner gösterir.
- Sonraya bırakılan özellikler: widget, barkod, paylaşım kartı, Health Connect, YZ koçu, fotoğraftan rank.
