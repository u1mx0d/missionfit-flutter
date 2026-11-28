// Maket boyayıcısı: ışıklı gri kare + bölge kimliği haritası → tema görünümü.
// uStyle 0: Mono nokta-matris (ekran ızgarası), 1: Canlı parlayan heykel.
// Koordinatlar, görüntünün sığdırıldığı dikdörtgene göredir (uSize = o dikdörtgen).
// Doku (kare başına tek, opak): R = ışık × alfa, G = kimlik × 17, B = alfa
// (yüklemede 0,5 altı alfa sisi sıfırlanır).
// uShade ve uIds aynı dokuya bağlanır: uShade bilineer, uIds en yakın komşu.
// uBase: Canlı'da heykel taşı rengi. uOffFloor: Mono'da boş (seviye 0) noktaların en
// düşük opaklığı (açık zeminde soluk noktalar kaybolmasın diye > 0); dolu noktalar
// tabana tabi değildir.
// Seçim: uSelected[id] = 1 seçili bölge. uSelecting = 1 iken seçili bölgeler seviye 3 gibi
// tam vurguda, diğerleri ~%70 parlaklıkta; seçili bölgenin kenarına ince çizgi (Mono'da kenar
// noktaları büyür). uPulse 0–1: kenarın yavaş nabzı (azaltılmış harekette sabit 1).
// uLight = 1 açık tema: Canlı'da açık taş, gölgeler uRim'e doğru yumuşak gri; siluet uRim
// renginde ince kenar ve hafif gölgeyle zeminden ayrılır (≥ 3:1). Mono'da boş noktalar
// basılı nokta-matris gibi orta gri (uOff), kabartma nokta boyutuyla.
#version 460 core

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec4 uAccent;
uniform vec4 uBase;
uniform vec4 uOff;
uniform float uStyle;
uniform float uPitch;
uniform float uOffFloor;
uniform float uLevels[15];
uniform float uSelected[15];
uniform float uSelecting;
uniform float uPulse;
uniform float uLight;
uniform vec4 uRim;
// DENEME: 0 şimdiki, 1 boyalı taş (hare yok), 2 boyalı taş + keskin kenar + hafif hare.
uniform float uVariant;

uniform sampler2D uShade;
uniform sampler2D uIds;

out vec4 fragColor;

// Kimlik (0 cilt, 1–14 bölge, 15 boş) en yakın komşu örneklenir; karışmaz.
float regionId(vec2 uv) {
  return floor(texture(uIds, uv).g * 15.0 + 0.5);
}

// Sabit sınırlı döngü: dinamik dizi indeksi gerektirmez.
float levelOf(float id) {
  float lv = 0.0;
  for (int i = 1; i < 15; i++) {
    if (abs(float(i) - id) < 0.5) {
      lv = uLevels[i];
    }
  }
  return lv;
}

// R önceden çarpılmış ışık; ışık değeri = r / alfa.
float lumOf(vec4 s) {
  return s.b > 0.004 ? clamp(s.r / s.b, 0.0, 1.0) : 0.0;
}

float selectedOf(float id) {
  float s = 0.0;
  for (int i = 1; i < 15; i++) {
    if (abs(float(i) - id) < 0.5) {
      s = uSelected[i];
    }
  }
  return s;
}

// Seçim varken etkin seviye (0–1): seçili 1, diğerleri kendi seviyesi.
float levelK(float id) {
  return selectedOf(id) > 0.5 ? 1.0 : levelOf(id) / 3.0;
}

// Seçim varken seçili olmayan bölgelerin sönükleşme çarpanı.
float dimOf(float id) {
  return (uSelecting > 0.5 && selectedOf(id) < 0.5) ? 0.7 : 1.0;
}

bool inside(vec2 uv) {
  return uv.x >= 0.0 && uv.y >= 0.0 && uv.x <= 1.0 && uv.y <= 1.0;
}

vec4 dots(vec2 p) {
  vec2 c = (floor(p / uPitch) + 0.5) * uPitch;
  vec2 uv = c / uSize;
  if (!inside(uv)) return vec4(0.0);
  vec4 s = texture(uShade, uv);
  if (s.b < 0.5) return vec4(0.0);
  float l = pow(lumOf(s), 1.3);
  float id = regionId(uv);
  float k = levelK(id);
  float sel = uSelecting > 0.5 ? selectedOf(id) : 0.0;
  // Kenar noktası: komşu nokta merkezlerinden biri seçili değilse.
  float edge = 0.0;
  if (sel > 0.5) {
    vec2 q = vec2(uPitch) / uSize;
    float n = selectedOf(regionId(uv + vec2(q.x, 0.0))) * selectedOf(regionId(uv - vec2(q.x, 0.0))) *
        selectedOf(regionId(uv + vec2(0.0, q.y))) * selectedOf(regionId(uv - vec2(0.0, q.y)));
    edge = 1.0 - n;
  }
  float r;
  vec3 col;
  float a;
  if (k > 0.0) {
    r = uPitch * (0.10 + 0.34 * l * (0.55 + 0.45 * k));
    col = uAccent.rgb;
    // Koyu zeminde parlaklık kabartmayı taşır; açık zeminde (uOffFloor > 0) saydamlık
    // vurguyu pembeye soldurur, bu yüzden tam vurgu ve kabartma yalnız boyutla.
    a = uOffFloor > 0.0 ? 1.0 : (0.35 + 0.75 * l) * (0.7 + 0.3 * k);
  } else {
    r = uPitch * (0.06 + 0.26 * l);
    col = uOff.rgb;
    a = uLight > 0.5 ? mix(uOffFloor, 1.0, l) : mix(uOffFloor, 1.0, 0.12 + 0.78 * l);
  }
  if (sel > 0.5) {
    // Seçili: tam boy; kenar noktaları nabızla biraz daha büyük ve tam opak.
    r = uPitch * (0.34 + 0.10 * edge * (0.4 + 0.6 * uPulse));
    a = max(a, 0.75 + 0.25 * max(l, edge));
  }
  a = clamp(a * dimOf(id), 0.0, 1.0);
  float d = length(p - c);
  float cov = 1.0 - smoothstep(r - 0.5, r + 0.5, d);
  float alpha = a * cov;
  return vec4(col * alpha, alpha);
}

float emission(vec2 uv) {
  if (!inside(uv)) return 0.0;
  vec4 s = texture(uShade, uv);
  float id = regionId(uv);
  return levelK(id) * dimOf(id) * lumOf(s) * s.b;
}

// Kare dokusu 360 × 720 (assets/body_map/manifest.json); bir doku pikseli (uv).
const vec2 kTexel = vec2(1.0 / 360.0, 1.0 / 720.0);

// Yumuşatılmış seviye (0–1): 3 × 3 komşuluktaki dolu piksellerin `levelK` ortalaması.
// Bölge sınırında merdiven yerine kesirli geçiş verir; boş (15) komşular sayılmaz.
float levelSmooth(vec2 uv) {
  float sum = 0.0;
  float n = 0.0;
  for (int dy = -1; dy <= 1; dy++) {
    for (int dx = -1; dx <= 1; dx++) {
      float id = regionId(uv + vec2(float(dx), float(dy)) * kTexel * (uVariant > 1.5 ? 1.0 : 2.5));
      if (id < 14.5) {
        sum += levelK(id);
        n += 1.0;
      }
    }
  }
  return n > 0.0 ? sum / n : 0.0;
}

vec4 glow(vec2 p) {
  vec2 uv = p / uSize;
  vec4 s = texture(uShade, uv);
  float a = s.b;
  float id = regionId(uv);
  float t = levelSmooth(uv);
  // Kas ayrıntısı: ışığın çevresinden farkı büyütülür (yerel kontrast); girinti ve
  // kas çizgileri belirginleşir. Boş komşu (alfa 0) ortalamaya girmez.
  float lum0 = lumOf(s);
  float lb = 0.0;
  float lw = 0.0;
  for (int j = 0; j < 4; j++) {
    vec2 o = vec2(j == 0 ? 1.0 : (j == 1 ? -1.0 : 0.0), j == 2 ? 1.0 : (j == 3 ? -1.0 : 0.0));
    vec4 n = texture(uShade, uv + o * kTexel * 3.0);
    lb += lumOf(n) * n.b;
    lw += n.b;
  }
  float lum = lw > 0.0 ? clamp(lum0 + 0.9 * (lum0 - lb / lw), 0.0, 1.0) : lum0;

  vec3 stone;
  vec3 lit;
  if (uLight > 0.5) {
    // Açık taş: ışık tabana, gölge kenar grisine doğru; koyu bir figüre dönmez.
    stone = mix(uRim.rgb, uBase.rgb, pow(clamp(lum * 1.08, 0.0, 1.0), 1.6));
    // Kasın ışık-gölgesi korunur: gölgede koyu vurgu, ışıkta tam vurgu + hafif beyaz.
    lit = uAccent.rgb * (0.30 + 1.05 * pow(lum, 1.5)) + vec3(0.32) * pow(lum, 4.0);
  } else {
    stone = uBase.rgb * lum;
    // Koyu zeminde parlak vurgu (ör. Canlı yeşili) doymasın: tepe ~0,95, parlama hafif.
    lit = uAccent.rgb * (0.12 + 0.83 * pow(lum, 1.6)) + vec3(0.10) * pow(lum, 5.0);
  }
  // En yoğun seviyede bile ~%70 renk: kasın kendi gölgesi altından görünür.
  float m = 0.7 * pow(t, 0.8);
  if (uVariant > 0.5) {
    // Boyalı taş: renk griyle karışmaz; taşın ışık-gölgesi vurgu tonuyla çarpılır.
    vec3 hue = uAccent.rgb / max(max(uAccent.r, uAccent.g), max(uAccent.b, 0.001));
    float sl = uLight > 0.5 ? stone.r : clamp(stone.r * 1.35, 0.0, 1.0);
    lit = clamp(hue * sl * (uLight > 0.5 ? 0.92 : 1.1), 0.0, 1.0);
    m = pow(t, 0.8);
  }
  vec3 col = clamp(mix(stone, lit, m), 0.0, 1.0) * dimOf(id);

  // Seçili bölgenin kenarı: ~1,25 px uzaktaki dört komşudan biri seçili değilse çizgi.
  if (uSelecting > 0.5 && selectedOf(id) > 0.5 && a > 0.0) {
    vec2 q = vec2(1.25) / uSize;
    float n = selectedOf(regionId(uv + vec2(q.x, 0.0))) * selectedOf(regionId(uv - vec2(q.x, 0.0))) *
        selectedOf(regionId(uv + vec2(0.0, q.y))) * selectedOf(regionId(uv - vec2(0.0, q.y)));
    if (n < 0.5) {
      col = mix(col, uAccent.rgb, 0.6 + 0.4 * uPulse);
      a = 1.0;
    }
  }

  // Yumuşak ışıma: üç halkada 8'er örnek (yaklaşık Gauss, sigma ≈ yüksekliğin %1'i).
  vec2 unit = vec2(uSize.y / uSize.x, 1.0) * 0.01;
  float sum = emission(uv);
  float wsum = 1.0;
  for (int ring = 1; ring <= 3; ring++) {
    float rr = float(ring) * 1.1;
    float w = exp(-0.5 * rr * rr) * float(ring);
    for (int j = 0; j < 8; j++) {
      float ang = (float(j) + 0.5 * float(ring)) * 0.785398;
      sum += emission(uv + vec2(cos(ang), sin(ang)) * rr * unit) * w;
      wsum += w;
    }
  }
  float h = sum / wsum * (uLight > 0.5 ? 0.5 : 0.35);
  h *= uVariant > 1.5 ? 0.35 : (uVariant > 0.5 ? 0.0 : 1.0);

  if (uLight > 0.5) {
    // Siluet kenarı: ~1,5 px içerideki komşulardan biri boşsa kenar grisi.
    vec2 q = vec2(1.5) / uSize;
    float inner = texture(uShade, uv + vec2(q.x, 0.0)).b * texture(uShade, uv - vec2(q.x, 0.0)).b *
        texture(uShade, uv + vec2(0.0, q.y)).b * texture(uShade, uv - vec2(0.0, q.y)).b;
    float rim = a * (1.0 - smoothstep(0.3, 0.9, inner));
    col = mix(col, uRim.rgb * dimOf(id), rim);
    // Hafif gölge: figürün çevresine sağ-alta kayık yumuşak koyuluk (açık zeminde ayrışma).
    vec2 sh = uv - vec2(1.5, 2.5) / uSize;
    float shadow = 0.0;
    for (int j = 0; j < 8; j++) {
      float ang = float(j) * 0.785398;
      shadow += texture(uShade, sh + vec2(cos(ang), sin(ang)) * 3.0 / uSize).b;
    }
    shadow = shadow / 8.0 * 0.10 * (1.0 - a);
    // Önce gölge (siyah), üstüne ışıma, en üstte figür.
    float alpha = clamp(a + (h + shadow) * (1.0 - a), 0.0, 1.0);
    vec3 rgb = min(col * a + uAccent.rgb * h * (1.0 - a), vec3(alpha));
    return vec4(rgb, alpha);
  }

  float alpha = clamp(a + h * (1.0 - a), 0.0, 1.0);
  vec3 rgb = min(col * a + uAccent.rgb * h, vec3(alpha));
  return vec4(rgb, alpha);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  fragColor = uStyle < 0.5 ? dots(p) : glow(p);
}
