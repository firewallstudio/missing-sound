# SesStudyosu

Kendi sesini klonlayıp uzun metinleri bilgisayarında seslendiren, faceless YouTube üreticisi için Mac uygulaması. Görünen adı "Ses Stüdyosu".

## Replaces
ElevenLabs aboneliği ve Terminal'den çalıştırılan Python arayüzü.

## Main jobs
1. Metni yapıştır, sesi ve dili seç, seslendir. 24 dakikalık metin dahil.
2. Ses klonla: kayıt yükle ya da mikrofonla kaydet, kütüphanede sakla.
3. Geçmiş: üretilen her sesi dinle, Finder'da göster, metnini geri aç.

## Data
Veriyi ses motoru tutar, uygulama motorun protokolüyle okur (docs/ENGINE.md). SwiftData kullanılmaz.
- Ses: ad, dil, not, süre, eklenme tarihi, referans kayıt
- Metin: ad, içerik
- Üretim: proje adı, ses, dil, model, süre, kelime sayısı, tarih, WAV dosyası, metni
- Model: tür, inmiş mi, disk boyutu

## Shape
Kenar çubuklu tek pencere: Seslendir, Seslerim, Geçmiş. Ayarlar penceresi: Üretim, Modeller, Güncelleme. macOS 26 ya da sonrası.
Veri yerelde. Üretim çevrimdışı çalışır. İnternet yalnızca ilk kurulum, model indirme ve güncelleme için gerekir. Hesap yok.

## System hooks
Dock simgesinde üretim ilerlemesi, üretim bitince bildirim, Finder'a sürükle-bırak. Başka yok.

## Reference
Missing (firewallstudio/Missing).

## Look
Missing ile aynı: koyu cam yüzeyler, kapsül düğmeler, seçili satır görünümü. `Sources/GlassUI.swift` ve `Sources/Brand.swift` parçaları birebir alınır. Vurgu rengi Missing kırmızısı (#E90102) ile başlar; ajan kararıdır, kullanıcı değiştirebilir.

## Not in version one
- Çoklu ses diyaloğu, ses efektleri, müzik
- Video üretimi ya da altyazı
- Bulut eşitleme, hesap, paylaşım
- Intel Mac desteği
