# Maket: Mono'da heykel modeli + heykel iyileştirmesi + dambıl etiketi

Tarih: 2026-11-28. Durum: kullanıcı onayladı (kısa tasarım).

## Neden
- Mono temada (koyu ve açık) nokta-matris maket belirsiz: kas biçimi seçilmiyor, kol "belli belirsiz".
- Canlı açık temada heykel kötü görünüyor: çalışılan bölge düz boya (gölge yok), kenarlar tırtıklı, bölgeler arası beyaz yarıklar.
- Dambıl gibi hareketlerde ağırlığın tek dambıl mı toplam mı olduğu belli değil.

## Kararlar
1. **Mono da heykel (glow) modelini kullanır.** Nokta modeli deney olarak `spike/mono-detay` dalında kalır, ana koda girmez. Renkler temadan (Mono: taş gri + vurgu rengi). Set lejantı Mono'da da heykel stiline uyar.
2. **Heykel iyileştirmesi** (iki aile, açık ve koyu), yalnızca `shaders/body_map.frag` `glow()`:
   - Vurgu rengi kasın ışık-gölgesinin üstüne işlenir (düz boya değil); seviye doygunluğu/yoğunluğu belirler (az → açık ton, çok → doygun).
   - Bölge sınırları yumuşatılır: seviye, en yakın komşu kimliklerinin küçük bir komşulukta ortalamasıyla hesaplanır (kenarda kesirli geçiş).
   - Bölgeler arası deri (kimlik 0) gölgeli taş olarak kalır; beyaz kesik gibi görünmez.
3. **Dambıl etiketi:** `dumbbell` ve `kettlebell` hareketlerinde odak modunda ağırlık kutusunun altında "tek dambıl" / "tek kettlebell". Girilen ağırlık tek aletin ağırlığıdır. Veri, öneri, rekor değişmez.

## Yaklaşımlar
- A (seçildi): Mono'yu heykele geçir + shader'da iyileştir. Tek dosyada, ek bellek yok.
- B: Nokta modelini geliştirmek (sık nokta, güçlü gölge). Telefonda denendi; koyu temada iyi, açık temada soluk/düz. Kullanıcı deney olarak bıraktı.
- C: Maket görüntülerini daha yüksek çözünürlükte yeniden üretmek. GPU belleği ~4 kat; reddedildi.

## Hedef dışı
- Görüntü dosyalarını (assets/body_map) yeniden üretmek.
- Tek kol / çift kol bilgisini kataloğa eklemek.

## Kısıtlar
- Performans: piksel başına birkaç ek doku örneği dışında yük yok; çizim OpenGL ES arka ucunda (Mali Vulkan sorunu, `fbcccd3`).
- Açık zeminde siluet ≥ 3:1 ayrışma korunur; azaltılmış harekette nabız sabit kalır (mevcut kurallar).
- Mevcut seçim (dokununca kas vurgusu, kenar çizgisi, nabız) bozulmaz.

## Uygulayıcıya kalan
- Ton eğrileri ve sayısal katsayılar; telefonda ekran görüntüsüyle (4 tema: Mono/Canlı × açık/koyu) ayarlanır.
