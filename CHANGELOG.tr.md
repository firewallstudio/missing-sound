# Değişiklikler

English: [CHANGELOG.md](CHANGELOG.md)

## 0.2.1

- Uygulamanın adı artık Missing Sound. Seslerin, metinlerin, üretimlerin ve indirdiğin modeller yerinde durur.
- Mac: uygulama dosyası ilk açılışta kendini "Missing Sound.app" olarak yeniden adlandırıp tekrar açılır. Dock'a sabitlediysen bir kere yeniden sabitlemen gerekebilir.
- Windows: kurulum dosyasının adı `MissingSound-Setup-x.y.z.exe` oldu, kısayol "Missing Sound" olarak gelir.
- Uygulama artık varsayılan olarak İngilizce açılır. Türkçe için: Settings > General > Language > Türkçe (Ayarlar > Genel > Dil). Değişiklik hemen uygulanır; menüler ve ses motorunun mesajları da değişir.
- Güncelleme notları uygulamanın dilinde görünür.

## 0.2.0

- Yeni Parçalar sayfası: metin parçalara bölünüp üretilince parçalar burada bekler. Her birini dinler, hatalı olanın metnini düzeltip yalnızca onu yeniden üretir, sonra Birleştir'e basarsın. Eskisi gibi kendiliğinden birleşsin istersen Ayarlar > Üretim'de açılır.
- "MPS backend out of memory" hatası giderildi: ekran kartı belleği 8 GB ile sınırlı (önceden 25 GB'a şişiyordu), hız aynı. Bellek yine dolarsa parça yeniden denenir, olmazsa işlemciyle üretilir.
- Bir parça hata verirse iş durmaz ve üretilenler kaybolmaz: hatalı parça kırmızı görünür, tek tıkla yeniden üretilir.
- Duygular: Seslerim'de her sesin altına o duyguyla (mutlu, üzgün, heyecanlı...) okuduğun kayıtları eklersin. Seslendir'de yeni "Parçalara böl" düğmesi metni üretmeden parçalara ayırır; her parçaya duygu seçip "Üret"e basarsın. Duygu seçilen parça o kayıttan, seçilmeyen ana kayıttan klonlanır.
- Windows sürümü: aynı sayfalar, aynı ses motoru. Yayınlar sayfasındaki `SesStudyosu-Setup-0.2.0.exe` ile kurulur, güncellemeleri kendisi alır. NVIDIA ekran kartı varsa onu kullanır. Kurulum dosyası imzasız olduğu için Windows ilk açılışta "Windows kişisel bilgisayarınızı korudu" uyarısı gösterir: "Ek bilgi" > "Yine de çalıştır".
- Geçmiş günlere ayrıldı (Bugün, Dün, ...), günler katlanır. İsim verilmeyen üretimler "Seslendirme" yerine metnin ilk kelimeleriyle görünür.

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
