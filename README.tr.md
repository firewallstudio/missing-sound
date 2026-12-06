# Missing Sound

[English](README.md) | **Türkçe**

Bir sesi klonla ve uzun metinleri tamamen kendi bilgisayarında seslendir. Missing Sound,
[Chatterbox](https://github.com/resemble-ai/chatterbox) üzerine kurulu tek bir yerel ses motorunu
kullanan bir macOS uygulaması (SwiftUI) ve bir Windows uygulamasıdır (Electron). Metnin ve
kayıtların bilgisayardan çıkmaz; hesap da abonelik de yok.

![Seslendir sayfası](docs/images/tr/generate-idle.png)

Uygulama varsayılan olarak İngilizce açılır; Türkçe için Ayarlar > Genel > Dil (Settings > General > Language).

## İçindekiler

- [Ne yapar](#ne-yapar)
- [Kurulum](#kurulum)
- [İlk açılış](#i̇lk-açılış)
- [Nasıl kullanılır](#nasıl-kullanılır)
- [Modeller](#modeller)
- [Klavye kısayolları](#klavye-kısayolları)
- [Verilerin nerede durur](#verilerin-nerede-durur)
- [Güncellemeler](#güncellemeler)
- [Nasıl yapıldı](#nasıl-yapıldı)
- [Kaynaktan derleme](#kaynaktan-derleme)
- [Katkıda bulunanlar](#katkıda-bulunanlar)

## Ne yapar

- **Uzun metinleri okur.** İstediğin uzunlukta metni yapıştır; 24 dakikalık bir metin yaklaşık
  140 parçaya bölünür, parçalar tek tek üretilir ve tek bir WAV dosyasında birleşir.
- **Ses klonlar.** 6 ile 40 saniye arası bir kayıt yeter: dosya, sürükle bırak ya da mikrofon.
  En iyi sonuç 15-20 saniyelik temiz konuşmayla çıkar.
- **Parça başına duygu.** Aynı sesin bir duyguyla (mutlu, üzgün, heyecanlı, fısıltı...) okunmuş
  kayıtlarını eklersin. Önce metni parçalara böl, her parçaya duygu seç, sonra üret: her parça
  seçtiğin kayıttan klonlanır.
- **Birleştirmeden önce denetle.** Parçalar kendi sayfasında bekler. Her birini dinle, kötü
  olanın metnini düzelt, yalnızca onu yeniden üret, sonra birleştir.
- **Yarıda kalmaz.** İşi durdur, uygulamayı kapat ya da elektrik kesilsin: biten parçalar durur,
  iş kaldığı yerden sürer. Hata veren parça diğerlerini durdurmaz.
- **23 dil** çok dilli modelle; İngilizce için standart ve turbo modeller.
- **Geçmiş** günlere ayrılır: dinle, dosyayı göster, kurgu programına sürükle, metnini geri aç.
- İlk kurulum ve model indirmesinden sonra **internetsiz çalışır**.

## Kurulum

Her şey [Yayınlar sayfasında](https://github.com/firewallstudio/missing-sound/releases/latest).

### macOS

Apple Silicon Mac ve macOS 26 ya da üstü gerekir.

`MissingSound.zip` dosyasını indir, aç ve **Missing Sound**'u Uygulamalar'a taşı. Ya da Terminal'den:

```bash
curl -fsSL https://raw.githubusercontent.com/firewallstudio/missing-sound/master/install.sh | bash
```

Betik son sürümü indirir, yalnızca firewallstudio sertifikasıyla imzalıysa kurar ve açar.

### Windows

Windows 10 ya da 11, 64 bit gerekir. NVIDIA ekran kartı varsa o kullanılır; yoksa işlemciyle
üretir, bu daha yavaştır.

`MissingSound-Setup-x.y.z.exe` dosyasını indirip çalıştır. Kurulum dosyası henüz imzalı değil;
Windows "Windows kişisel bilgisayarınızı korudu" der: **Ek bilgi**, sonra **Yine de çalıştır**.

## İlk açılış

1. **Kurulum.** Uygulama kendi Python'unu ve ses motorunun paketlerini indirir (Terminal gerekmez,
   sisteme bir şey kurulmaz). Bir kereliğine birkaç dakika sürer.
2. **Model.** İlk seslendirmede uygulama modeli indirmeyi önerir (3-4 GB). İndirme sol altta hız
   ve kalan süreyle görünür; durdurulup sürdürülebilir.

## Nasıl kullanılır

Kenar çubuğunda dört sayfa, en altta Ayarlar ve Güncelleme vardır.

### Seslendir

Projeye ad ver, sesi, dili ve modeli seç, metni yapıştır.

- Boş satır yeni paragraf başlatır (daha uzun duraklama).
- Tek başına `[beat]` yazan satır ya da iki boş satır uzun duraklama yapar.
- Markdown başlıkları (`# Bölüm 1`) okunmadan atlanabilir (Ayarlar).
- Metnin altında kelime sayısı, parça sayısı ve tahmini süre görünür.
- `.txt` ve `.md` dosyaları açılabilir ya da metnin üstüne bırakılabilir; metinler proje adıyla kaydedilir.

**Seslendir** metni böler ve üretmeye başlar. **Parçalara böl** yalnızca böler; böylece önce
duyguları seçebilirsin.

### Seslerim

![Seslerim sayfası](docs/images/tr/voices-list.png)

**Ses klonla** bir dosyadan ya da mikrofondan kayıt, bir ad ve bir dil alır. Her sesin altındaki
**Duygu ekle**, aynı kişinin o duyguyla okuduğu başka bir kaydı alır. Her kayıt dinlenebilir ve
silinebilir; silmeden önce her zaman sorulur.

### Parçalar

![Parçalara bölünmüş metin, iki parçada duygu seçili](docs/images/tr/parts-split.png)

Her iş parçalardan oluşan bir çalışmadır. Her parça için:

- dinleyebilir,
- metnini düzeltip yalnızca o parçayı yeniden üretebilir,
- duygu seçebilir ("Ana ses" ana kayıt demektir),
- hata verdiyse nedenini kırmızı olarak görüp yeniden deneyebilirsin.

**Üret** eksik parçaları üretir, **Birleştir** hazır parçaları tek dosyada birleştirip Geçmiş'e
ekler. Kendiliğinden birleşsin istersen Ayarlar'da otomatik birleştirmeyi aç.

### Geçmiş

![Geçmiş sayfası](docs/images/tr/history-list.png)

Birleştirilmiş dosyalar, günlere ayrılmış olarak. Uygulamadaki oynatıcıda dinle, Finder'da ya da
Dosya Gezgini'nde göster, başka uygulamaya sürükle, üretildiği metni geri aç ya da sil.

### Ayarlar

- **Genel:** uygulamanın dili (English ya da Türkçe), eski bir klasörden sesleri, metinleri ve üretimleri içe aktar.
- **Üretim:** duygu yoğunluğu, tempo (CFG), sıcaklık, tohum, en uzun parçanın karakter sayısı,
  cümle, paragraf ve `[beat]` duraklamaları, başlıkları atlama, otomatik birleştirme.
- **Modeller:** her modeli boyutuyla gör, indir ya da kaldır.
- **Güncelleme:** yüklü sürüm, şimdi denetle, otomatik denetim.

## Modeller

| Model | Diller | İndirme | Not |
| --- | --- | --- | --- |
| Standart | İngilizce | yaklaşık 3,2 GB | İngilizce için varsayılan. |
| Turbo | İngilizce | yaklaşık 4,0 GB | Daha hızlı. |
| Çok dilli | Türkçe dahil 23 dil | yaklaşık 3,2 GB | İngilizce dışındaki her dil için. |

"Otomatik" modeli dile göre seçer. Modeller Resemble AI'ın
[Chatterbox](https://huggingface.co/ResembleAI/chatterbox) ve Chatterbox Turbo modelleridir,
Hugging Face'ten iner. Bu modellerle üretilen ses, Resemble AI'ın duyulmayan Perth filigranını taşır.

## Klavye kısayolları

Windows'ta ⌘ yerine Ctrl.

| Kısayol | İş |
| --- | --- |
| ⌘↩ | Seslendir |
| ⌘⇧↩ | Parçalara böl |
| ⌘. | Durdur |
| ⌘B | Parçaları birleştir |
| ⌘R | Eksik parçaları üret |
| ⌘N | Ses klonla |
| ⌘O / ⌘S | Metin dosyası aç / metni kaydet |
| ⌘1 - ⌘4 | Sayfa değiştir |
| Boşluk | Oynat / duraklat |

## Verilerin nerede durur

| | macOS | Windows |
| --- | --- | --- |
| Sesler, metinler, çalışmalar, üretilen sesler | `~/Library/Application Support/SesStudyosu` | `%APPDATA%\SesStudyosu` |
| Modeller ve Python ortamı | aynı klasör (`modeller`, `runtime`) | aynı klasör |

Klasör, kurulu kopyalar verisini kaybetmesin diye uygulamanın ilk adını ("Ses Stüdyosu") taşır.
Uygulamayı kaldırmak bu klasörü silmez.

## Güncellemeler

İki uygulama da GitHub Yayınlar sayfasını denetler ve kendini günceller. Mac uygulaması yalnızca
firewallstudio sertifikasıyla imzalı paketi kurar. Sürüm notları: [CHANGELOG.tr.md](CHANGELOG.tr.md).

## Nasıl yapıldı

```
Sources/SesStudyosu      Mac uygulaması (SwiftUI)
Sources/SesStudyosuKit   protokol, biçimlendirme, kurulum adımları (arayüzsüz, testli)
windows/                 Windows uygulaması (Electron, düz JavaScript)
engine/                  ses motoru (Python, Chatterbox), iki uygulama da bunu kullanır
docs/                    tanım, kullanıcı hikayeleri, motor protokolü (İngilizce)
```

Uygulamalar motoru alt süreç olarak başlatır ve stdin/stdout üzerinden, her satırı bir JSON nesnesi
olan mesajlarla konuşur ([docs/ENGINE.md](docs/ENGINE.md)). Bütün veri motorundur; uygulamalar
dosyalarına dokunmaz. Koddaki iç adlar (Swift hedefleri, paket kimliği, motorun klasör ve durum
adları) ilk adı ya da Türkçe kelimeleri kullanmayı sürdürür; bunlar kimliktir, kurulu kopyalar
çalışmaya devam etsin diye değiştirilmedi.

## Kaynaktan derleme

**Mac** (Command Line Tools yeter, Xcode gerekmez):

```bash
./build.sh --open        # derle, imzala, kur, aç
tools/test.sh            # birim testleri
tools/selftest.sh        # uygulama gerçek motoru /tmp verisiyle sınar
tools/snap.sh            # örnek veriyle her ekranın PNG'si
```

**Motor** tek başına:

```bash
bash engine/bootstrap.sh /tmp/ses-runtime engine
/tmp/ses-runtime/venv/bin/python -m pip install pytest
/tmp/ses-runtime/venv/bin/python -m pytest engine/tests
```

**Windows uygulaması:** Windows'ta `cd windows && npm ci && npm start`, Mac'te `tools/win-dev.sh`.
Kurulum dosyasını her yayında GitHub Actions üretir ([windows.yml](.github/workflows/windows.yml)).

## Katkıda bulunanlar

- [Ahmet Debelemez](https://github.com/debelemez) ([firewallstudio](https://github.com/firewallstudio)): fikir, tasarım, yönlendirme, test
- [Claude](https://claude.com/claude-code) (Anthropic): kod, Claude Code ile yazıldı

Görünüm, firewallstudio'nun diğer Mac uygulaması [Missing](https://github.com/firewallstudio/Missing)'ten
gelir. Ses modelleri Resemble AI'ın [Chatterbox](https://github.com/resemble-ai/chatterbox) modelleridir.
