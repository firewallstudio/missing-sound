# Değişiklikler

## 0.1.3

- Model dosyaları Hugging Face'in xet yolundan iner (ölçümlerde 2-20 MB/sn arasında; önceki yol 0,5 MB/sn'nin altına düşüyordu).
- Hızlı yol takılırsa ya da hata verirse indirme eski yoldan kaldığı yerden sürer.
- Hızlı yolla inen dosya durdurulursa o dosya baştan iner; çoğu inmiş dosya eski yoldan bitirilir.

## 0.1.2

- Model indirmesi çok daha hızlı: dosya parçalara bölünüp 8 bağlantıyla birlikte iner (ölçümde 0,4 MB/sn yerine 7 MB/sn). Hugging Face sunucusu bağlantı başına hızı sınırlıyordu.
- Durdur ve sürdür parçalı indirmede de kaldığı yerden devam eder.
- Ayarlar ve Güncelleme sol altta: Güncelleme satırı sürümü gösterir, yeni sürüm varsa kırmızı "Yeni" etiketi çıkar.

## 0.1.1

- Model indirmesi durdurulup sürdürülünce artık gerçekten kaldığı yerden devam eder; önceden büyük dosyalar baştan iniyordu.
- İndirme hızı sıfıra düşüp çıkmıyor: ilerleme, yarım kalmış eski dosyaları saymadan gerçekten inen baytlardan hesaplanır.
- Aynı model iki işlem tarafından birden indirilemez.
- İndirilen model dosyası sağlamasıyla doğrulanır.

## 0.1.0

- İlk sürüm: ilk açılışta ses motoru kendiliğinden kurulur, model uygulamanın içinden indirilir.
- Metni seçilen ses, dil ve modelle seslendir; durdur, kaldığı yerden sürdür, uygulamada dinle.
- Dosyadan, sürükleyerek ya da mikrofonla ses klonla; referansı dinle, sesi sil.
- Geçmiş: üretimleri dinle, Finder'da göster, başka uygulamaya sürükle, metnini geri aç, sil.
- Metinleri kaydet ve aç, .txt ve .md dosyası yükle, kelime, parça ve süre tahminini gör.
- Ayarlar: üretim ayarları, modeller, eski klasörden içe aktarma, GitHub'dan güncelleme.
- İndirmeler sol altta hız (MB/sn) ve kalan süreyle görünür.
