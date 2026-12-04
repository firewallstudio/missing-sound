# Devir notu: Mac uygulamasını yazacak ajan için

Ses motoru hazır ve testli. Yapılacak iş, motorun üstüne BAMA ile yerel bir SwiftUI uygulaması yazmak ve görünümünü Missing ile aynı yapmak. Önce bu dosyayı, sonra `docs/BRIEF.md`, `docs/STORIES.md` ve `docs/ENGINE.md` dosyalarını oku.

## Durum

| Parça | Durum |
| --- | --- |
| Ses motoru (`engine/ses_engine`) | Hazır. Linux ve işlemci üzerinde test edildi: 13 test geçiyor. |
| Kurulum betiği (`engine/bootstrap.sh`) | Hazır. Linux'ta sıfırdan kurulum 64 saniyede doğrulandı. |
| Model indirme | Hazır. İlerleme olaylarıyla 3,2 GB indirme doğrulandı. |
| SwiftUI uygulaması | Yok. `docs/STORIES.md` sırasıyla yazılacak. |
| Güncelleyici, imza, yayın betikleri | Yok. Missing'deki düzen alınacak. |

## Mac'te ilk doğrulanacaklar

Motor Mac'te hiç çalıştırılmadı. Arayüze başlamadan önce bunları dene, sorun varsa önce motoru düzelt:

1. `bash engine/bootstrap.sh /tmp/ses-runtime engine` Apple Silicon'da sonuna kadar gidiyor mu.
2. `SES_TEST_MODEL=1 /tmp/ses-runtime/venv/bin/python -m pytest engine/tests` (pytest'i o ortama kur): üretim `mps` cihazında çalışıyor mu. Çalışmazsa `SES_CIHAZ=cpu` ile dene ve farkı not et.
3. m4a kayıtla `voices.add`: `afconvert` yolu çalışıyor mu.
4. Turbo modeli referans kayıtla üretim yapıyor mu. `core.py` içinde Turbo için bir float32 düzeltmesi var, kaldırma.

## Mimari

```
SesStudyosu.app
  Contents/Resources/engine/        build.sh, repodaki engine/ klasörünü buraya kopyalar (tests ve __pycache__ hariç)

~/Library/Application Support/SesStudyosu/
  runtime/                          bootstrap.sh'in kurduğu uv, Python ve paketler
  modeller/                         HF_HOME: model dosyaları
  sesler/ metinler/ ciktilar/ onbellek/    SES_KLASOR: kullanıcı verisi

~/Library/Logs/SesStudyosu/engine.log      motorun stderr çıktısı
```

Açılış sırası:

1. `bootstrap.sh <runtime> <Resources/engine>` çalıştır. Kuruluysa birkaç saniyede `skip` döner; değilse kurulum ekranını göster (S-002). Güncelleme `requirements.txt`'i değiştirdiyse eksikleri kendisi kurar.
2. Motoru başlat: `<runtime>/venv/bin/python -m ses_engine serve`, çalışma dizini `Resources/engine`, ortam: `SES_KLASOR`, `HF_HOME`.
3. `ready` olayını bekle, listeleri hemen doldur (`voices.list`, `history.list`, `texts.list`, `models.status`). `ping` torch'u yüklediği için arka planda çağır.

Uygulama motorla yalnızca `docs/ENGINE.md` protokolüyle konuşur. Veriyi motor tutar: SwiftData modeli açma, JSON dosyalarını Swift'ten okuma ya da yazma.

## Missing'ten alınacaklar

Missing'i projenin yanına klonla: `gh repo clone firewallstudio/Missing ../Missing`. Görünümü ekran görüntüsüyle karşılaştırmak için BAMA'nın `design-from-app` becerisini Missing üzerinde kullan.

| İhtiyaç | Missing'deki kaynak |
| --- | --- |
| Cam yüzeyler, seçili satır görünümü | `Sources/GlassUI.swift`: `GlassBlur`, `.glass(radius:)`, `.darkGlass(radius:)`, `SelectionLook` |
| Marka rengi, düğmeler, anahtar | `Sources/Brand.swift`: `Brand.red`, `BrandButtonStyle`, `GlassButtonStyle`, `BrandSwitchStyle` |
| Ayarlar penceresi düzeni | `Sources/Settings.swift` |
| Güncelleyici ve güncelleme penceresi | `Sources/Updater.swift`, `Sources/UpdatePopup.swift` |
| Sürüm notları | `Sources/Changelog.swift`, `CHANGELOG.md`, `VERSION` |
| Yerelleştirme | `Sources/Localization.swift`: `L("...")` |
| Derleme, yayın, kurulum | `build.sh`, `release.sh`, `install.sh`, `signing/` |

Arayüz dili Türkçe. Motorun `user` türündeki hata mesajları zaten Türkçe ve kullanıcıya olduğu gibi gösterilir.

## Kimlik

- Uygulama adı: `SesStudyosu`, görünen ad "Ses Stüdyosu"
- Paket kimliği: `com.firewallstudio.sesstudyosu`
- Yerel klasör: `~/Developer/SesStudyosu`, GitHub: `firewallstudio/ses-studyosu` (gizli)
- İmza: Missing'deki gibi kendi sertifikası ("Ses Studyosu Code Signing"); güncelleyicinin sabit imza kuralı bu kimliğe göre yazılır

## Açık karar: güncellemeler nereden çekilecek

Kaynak repo gizli, bu yüzden Missing'deki anonim GitHub Releases denetimi olduğu gibi çalışmaz. İki yol var, kararı repo sahibi verecek. Karar verilmeden herkese açık hiçbir şey yayınlama.

| Yol | Nasıl | Bedeli |
| --- | --- | --- |
| Herkese açık yayın reposu | `firewallstudio/booksquare-releases` düzeni: kod gizli kalır, imzalı zip ayrı bir açık repoya konur. Missing'in güncelleyicisi neredeyse aynen çalışır. | Zip'in içindeki Python motor kodu herkese açık olur. |
| Gizli yayın | Yayınlar gizli repoda kalır; güncelleyici `gh auth token` ya da Anahtar Zinciri'ndeki bir erişim anahtarıyla indirir. | Her kullanıcının GitHub erişimi gerekir. |

S-020 bu karara kadar bekleyebilir. Güncelleyiciyi yazarken repo adını ve yetkilendirmeyi tek bir yapılandırma noktasında tut.

## Kurallar

- Motoru Swift'e taşıma. Motor değişikliği gerekiyorsa `engine/` içinde yap, `pytest engine/tests` geçsin, protokol değiştiyse `docs/ENGINE.md` güncellensin, `engine/VERSION` artsın.
- `engine/requirements.txt` sabit sürüm tutar (`chatterbox-tts==0.1.7`). Yükseltme ayrı bir iş: `models.py` içindeki dosya listeleri ve Turbo düzeltmesi sürüme bağlı.
- Kullanıcı verisi (sesler, metinler, çıktılar) ve imza sırları repoya girmez.
- Silme işlemleri (ses, üretim) her zaman onay ister.
- Bir hikaye bittiğinde `docs/STORIES.md` içindeki `Status` satırını güncelle.

## Eski Python sürümünden kalanlar

Kullanıcının bilgisayarında eski `ses-studyosu` klasörü duruyor olabilir (içinde `sesler`, `metinler`, `ciktilar`). S-019 bunu içe aktarır. İçe aktarma doğrulandıktan sonra eski klasörün silinebileceğini kullanıcıya söyle; kendin silme.
