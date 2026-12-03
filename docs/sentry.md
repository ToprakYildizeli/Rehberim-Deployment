# Hata izleme — Sentry

Bir şey patladığında haberdar olmanın tek yolu. `SENTRY_DSN` tanımlanmazsa Sentry
**hiç devreye girmez** — yani kurmadan da uygulama çalışır, sadece kör kalırsın.

**Durum: kuruldu (6 Eylül 2026).** `SENTRY_DSN` üretimde tanımlı, proje
**`python-django`** (AB bölgesi). Performans izleme kapalı.

⚠️ **Projenin adı `rehberim-backend` DEĞİL** — burada uzun süre öyle yazıyordu.
Sentry kurulumda platform adını varsayılan proje adı yapıyor ve o gün
değiştirilmemiş. Panelde `rehberim-backend` arayıp bulamazsan sebebi bu
(3 Aralık 2026'da panelden doğrulandı). LGS'ninki `rehberim-lgs-backend`;
LGS kapatılırken o proje arşivlenecek.

## Kurulum

1. Sentry'de hesap aç, **Django** projesi oluştur.
2. Verdiği DSN'i Railway'e gir — panele girmeden de olur:

```bash
printf '%s' '<DSN>' | railway variables --service Rehberim-Backend --set-from-stdin SENTRY_DSN
```

   ya da panelden:

```
SENTRY_DSN=<Sentry'nin verdigi DSN>
SENTRY_ENVIRONMENT=production
```

3. Bir dağıtım yap ve hatanın gerçekten düştüğünü gör (aşağıya bak).

Railway commit özetini `RAILWAY_GIT_COMMIT_SHA` olarak veriyor; kod bunu Sentry'ye
sürüm olarak geçiriyor, yani hangi dağıtımın patladığı belli oluyor. Ekstra bir
şey yapman gerekmez.

## Kişisel veri — burası önemli

Bu uygulama **reşit olmayan öğrencilerin** verisini işliyor. Sentry'nin kendi
varsayılanları istek gövdesini gönderiyor; `POST /api/auth/login/` gövdesinde
**açık şifre**, kayıt gövdesinde ad, soyad ve e-posta var.

Kod bunu üç katmanla kapatıyor (`Django/observability.py`):

| Katman | Ne yapıyor |
|---|---|
| `send_default_pii=False` | Kullanıcı kimliği, IP ve çerezler gönderilmez |
| `max_request_body_size="never"` | İstek gövdesi hiç gönderilmez |
| `before_send=scrub_event` | `Authorization`/`Cookie` başlıkları ve `token`/`uid` sorgu anahtarları temizlenir |

Üçüncüsü ilk ikisine güvenmemek için var: SDK varsayılanları sürümler arasında
değişiyor.

⚠️ **Sentry arayüzünden "PII gönder" gibi bir ayarı açma.** Koddaki koruma
sunucu tarafında; arayüzden açılan bir ayar bunu delmez ama kafa karışıklığı
yaratır. Yeni bir alan hassaslaşırsa kaynak repo'daki `SENSITIVE_HEADERS` /
`SENSITIVE_QUERY_KEYS` listelerine eklenir.

## Kota

Performans izleme **varsayılan olarak kapalı** (`SENTRY_TRACES_SAMPLE_RATE=0`).
Açılırsa ücretsiz kat hiç hata olmadan da dolar. Gerekirse küçük bir oranla:

```
SENTRY_TRACES_SAMPLE_RATE=0.05
```

## Çalıştığını doğrula

Sentry'yi kurduktan sonra gerçekten olay düştüğünü gör — kurulup çalışmayan bir
izleyici, hiç kurmamaktan daha kötü, çünkü haberdar olduğunu sanırsın.

```bash
railway ssh "python manage.py shell -c 'import sentry_sdk; sentry_sdk.capture_message(\"kurulum testi\"); sentry_sdk.flush()'"
```

⚠️ `python -c "import sentry_sdk; sentry_sdk.capture_message(...)"` **çalışmaz** —
`sentry_sdk.init` yalnız Django ayarları okunurken çağrılıyor, düz bir `python -c`
süreci Sentry'yi hiç kurmaz ve olay sessizce kaybolur. `manage.py shell` Django'yu
kurduğu için doğru yol odur. `flush()` de şart: süreç olay gönderilmeden kapanır.

Sentry panelinde birkaç saniye içinde görünmeli. Görünmüyorsa DSN yanlış ya da
girilmemiştir.

Sonra gerçek bir hata denemesi yap ve **olayın içinde şifre ya da JWT olmadığını
gözünle doğrula.** Koruma testli ama canlıda bir kez bakmaya değer.

---

# Tarayıcı tarafı — rehber web (3 Aralık 2026)

**Durum: kuruldu (3 Aralık 2026).** Proje `rehberim-web`, AB bölgesi
(`ingest.de`), yalnız **Error monitoring** ürünü seçili.
`Rehberim-Frontend-Web/src/config/observability.js` içinde DSN tanımlı ve
`ErrorBoundary` yakaladığı hatayı bildiriyor.

⚠️ **Panel ile kod aynı şeyi söylemeli.** Session replay ve Tracing hem
panelde hem kodda kapalı. Biri panelden açılıp öteki unutulursa öğrenci
ekranları kaydedilmeye başlar — ürün seçimi değiştirilecekse
`observability.js`'teki oranlar da değişmeli.

⚠️ Olaylar ancak **dağıtımdan sonra** düşmeye başlar; localhost'ta izleme
bilerek kapalı.

## Neden ayrı bir proje

Backend'in `rehberim-backend` projesi **ayrı kalmalı**. İki tarafın olayları
tek projeye düşerse uyarı eşikleri anlamsızlaşıyor: tarayıcı hataları
(eklenti çakışmaları, ağ kopmaları) sayıca çok daha fazla ve gerçek bir
sunucu arızasını gürültüde boğuyor.

## Kurulum

1. Sentry → **Create Project** → Platform **React** → ad `rehberim-web`.
   ⚠️ Backend AB bölgesinde; aynı bölgeyi seç. ⚠️ Sentry varsayılan adı
   platformdan üretiyor (`javascript-react` gibi); YKS backend'inde bu
   gözden kaçtı ve proje hâlâ `python-django` adıyla duruyor — adı kurulum
   ekranında elle `rehberim-web` yap.
2. Kurulum ekranındaki DSN'i `src/config/observability.js` içindeki
   `SENTRY_DSN` sabitine yaz, commit'le, push et. Vercel kendiliğinden
   dağıtıyor.

⚠️ **DSN neden ortam değişkeni değil.** Vercel repo'daki `.env*` dosyalarını
derlemeye dahil etmiyor ve panelinde `VITE_` önekli değişkeni kaydettirmiyor —
API adresi de aynı gerekçeyle `src/api/client.js` içinde duruyor. Sentry DSN'i
zaten gizli bir değer değil: tasarımı gereği istemciye gömülür ve yalnız olay
göndermeye yetki verir.

## Bilerek kapalı olanlar

| Ayar | Değer | Gerekçe |
|---|---|---|
| `replaysSessionSampleRate` | 0 | Oturum tekrarı ekranı kaydediyor — öğrenci verisini olduğu gibi Sentry'ye taşımak demek |
| `replaysOnErrorSampleRate` | 0 | Aynı sebep |
| `tracesSampleRate` | 0 | Bu üründe sorulan soru performans değil hata |
| `sendDefaultPii` | false | IP ve çerez gönderilmesin |
| Konsol breadcrumb'ları | atılıyor | Geliştirici notları taşıyabiliyor |

## Kişisel veri ayıklaması

`ayikla()` (= backend'deki `scrub_event`'in tarayıcı karşılığı) şunları
çıkarıyor: istek/yanıt gövdeleri (**giriş gövdesinde açık şifre**, kayıt
gövdesinde ad-soyad-e-posta), `Authorization` ve `Cookie` başlıkları, `user`
nesnesi (yalnız `id` kalıyor), breadcrumb'lardaki gövde ve girilen metin, ve
**bütün URL'lerin sorgu dizesi** — veli bağlanma akışında öğrenci id'si,
şifre sıfırlama akışında jeton geçiyor.

## Çalıştığını doğrula

Yerelde **bilerek kapalı** (localhost'ta olay gönderilmiyor): üretim panosunu
kendi denemelerimizle kirletmek gerçek bir arızayı kaybettirir. Doğrulama
dağıtımdan sonra, tarayıcı konsolunda:

```js
await import('/assets/index-*.js')  // sayfa zaten yüklüyse gerek yok
Sentry.captureMessage('kurulum testi')
```

Daha basiti: var olmayan bir öğrenci sayfasına git ve ekranın patlamasını
sağla; `ErrorBoundary` "Bu ekran açılamadı" kartını basmalı **ve** olay
Sentry'ye düşmeli.

Sonra olayın içine bak ve **şifre, JWT ya da öğrenci adı olmadığını gözünle
doğrula.** Ayıklama testli değil (web'de otomatik test yok), bu yüzden bu
kontrol burada daha da önemli.
