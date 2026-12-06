# Ses Stüdyosu: kullanıcı hikayeleri

Ses motoru hazır ve testli (docs/ENGINE.md). Bu hikayeler yalnızca Mac uygulamasını kapsar. Ekran adları snapshot sayfalarıdır.

## M1 Çekirdek döngü

### S-001 Motoru başlat ve bağlan
Kullanıcı olarak uygulamayı açarım, ses motoru arka planda başlar ve pencere kullanılabilir olur.
Screens: main-empty
Acceptance:
- [unit] `EngineClient` JSON satırlarını ayrıştırır, yanıtı `id` ile eşler, olayları ayrı akıtır.
- [self] Açılışta `ready` olayı ve `ping` yanıtı alınır; cihaz adı durum satırında görünür.
- [self] Motor süreci ölürse uygulama bir kere yeniden başlatır, ikinci kez ölürse hata gösterir.
- [unit] Uygulama kapanırken `shutdown` gönderir ve süreç kapanır.
Status: done

### S-002 İlk kurulum
Kullanıcı olarak ilk açılışta Terminal açmadan gerekli paketleri uygulama içinden indiririm.
Screens: setup-running, setup-error
Depends: S-001
Acceptance:
- [self] Çalışma ortamı yoksa kurulum ekranı açılır ve `engine/bootstrap.sh` çalıştırılır.
- [snap] Beş adım (araç, Python, ortam, paketler, doğrulama) sırayla işaretlenir; paket adımında son çıktı satırı görünür.
- [snap] Hata durumunda adımın mesajı ve "Tekrar dene" düğmesi görünür.
- [self] Kurulum bitince motor başlar ve ana pencere açılır; sonraki açılışlarda kurulum ekranı görünmez.
Status: done

### S-003 Model indir
Kullanıcı olarak seçtiğim model inmemişse uygulama içinden, ilerlemesini görerek indiririm.
Screens: model-download
Depends: S-001
Acceptance:
- [self] İnmemiş bir modelle "Seslendir"e basınca indirme penceresi açılır, model adı ve boyutu yazar.
- [snap] İlerleme çubuğu inen ve toplam boyutu GB olarak gösterir.
- [self] "Durdur" indirmeyi keser; tekrar başlatınca kaldığı yerden sürer.
- [self] İndirme bitince üretim kendiliğinden başlar.
Status: done

### S-004 Metni seslendir
Kullanıcı olarak metni yapıştırır, sesi, dili ve modeli seçer, "Seslendir"e basarım.
Screens: generate-idle, generate-running
Depends: S-001
Acceptance:
- [snap] Seslendir sayfasında proje adı, ses, dil, model seçimleri ve metin alanı vardır.
- [self] `generate.start` gönderilir; ilerleme çubuğu "12 / 144 parça" biçiminde dolar ve kalan süre görünür.
- [snap] Üretim sürerken ayarlar kilitlenir, "Durdur" etkinleşir.
- [self] Bitince yeni kayıt Geçmiş'te en üstte seçili gelir.
- [self] `generate.error` kullanıcı mesajı uyarı olarak gösterilir.
- [manual] Komut-Return üretimi başlatır.
Status: done

### S-005 Durdur ve sürdür
Kullanıcı olarak uzun bir üretimi durdurur, sonra kaldığı yerden sürdürürüm.
Screens: generate-running
Depends: S-004
Acceptance:
- [self] "Durdur" `job.stop` gönderir; düğme "Duruyor..." olur, `generate.stopped` gelince sayfa boşa döner.
- [self] Aynı metinle tekrar başlatınca üretilmiş parçalar "önbellekten" geçer.
- [manual] Üretim sürerken uygulamayı kapatmak onay ister.
Status: done

### S-006 Sonucu dinle
Kullanıcı olarak üretilen sesi uygulamadan oynatır, ileri geri sararım.
Screens: player
Depends: S-004
Acceptance:
- [self] Oynat/duraklat, sarma çubuğu ve "1:23 / 24:05" süresi çalışır.
- [manual] Boşluk tuşu oynatmayı açıp kapatır (metin alanı odakta değilken).
Status: done

## M2 Sesler

### S-007 Ses kütüphanesini gör
Kullanıcı olarak klonladığım tüm sesleri adı, dili, süresi ve tarihiyle listede görürüm.
Screens: voices-list, voices-empty
Acceptance:
- [snap] Her satırda ad, dil, süre ve tarih vardır; en üstte "Hazır ses" durur.
- [snap] Hiç ses yokken boş durum metni ve "Ses klonla" düğmesi görünür.
- [self] Seçili ses Seslendir sayfasındaki ses seçimine yansır ve açılışta hatırlanır.
Status: done

### S-008 Dosyadan ses klonla
Kullanıcı olarak bir kayıt dosyası seçerek ya da pencereye sürükleyerek yeni ses eklerim.
Screens: voice-add-sheet
Depends: S-007
Acceptance:
- [snap] Sayfada ad, dosya, dil, not alanları ve kısa kayıt tavsiyesi vardır.
- [self] wav, mp3, m4a kabul edilir; `voices.add` sonrası ses listede seçili gelir.
- [self] 6 saniyeden kısa kayıtta motorun mesajı sayfada gösterilir, sayfa kapanmaz.
- [manual] Dosyayı Finder'dan ses listesine sürüklemek sayfayı dosya dolu açar.
Status: done

### S-009 Mikrofonla ses kaydet
Kullanıcı olarak referans kaydı uygulamanın içinden mikrofonla alırım.
Screens: voice-record-sheet
Depends: S-008
Acceptance:
- [self] Kayıt sırasında süre sayar ve seviye göstergesi oynar; 6 saniyeden önce "Kaydet" kapalıdır.
- [self] Kayıt WAV olarak geçici klasöre yazılır ve `voices.add` ile eklenir.
- [manual] Mikrofon izni ilk kayıtta istenir; reddedilirse Sistem Ayarları'na yönlendiren mesaj görünür.
Status: done

### S-010 Referansı dinle ve sesi sil
Kullanıcı olarak bir sesin referans kaydını dinler, istemediğim sesi silerim.
Screens: voices-list
Depends: S-007
Acceptance:
- [self] Satıra çift tıklamak ya da "Dinle" referans kaydı oynatır.
- [self] "Sil" onay ister, `voices.remove` sonrası ses listeden kalkar.
Status: done

## M3 Geçmiş ve metinler

### S-011 Geçmişi gör
Kullanıcı olarak ürettiğim tüm sesleri yeniden eskiye görürüm.
Screens: history-list, history-empty
Acceptance:
- [snap] Her satırda proje adı, tarih, süre ve kullanılan ses vardır; seçili kayıtta dil, model ve kelime sayısı görünür.
- [snap] Hiç üretim yokken boş durum metni görünür.
Status: done

### S-012 Geçmişten dışarı aktar
Kullanıcı olarak bir üretimi Finder'da gösterir ya da başka uygulamaya sürüklerim.
Screens: history-list
Depends: S-011
Acceptance:
- [self] "Finder'da göster" dosyayı seçili açar.
- [manual] Satır DaVinci Resolve ya da Finder'a sürüklenince WAV dosyası bırakılır.
Status: done

### S-013 Üretimin metnini geri aç
Kullanıcı olarak eski bir üretimin metnini Seslendir sayfasına geri yüklerim.
Screens: history-list
Depends: S-011
Acceptance:
- [self] "Metnini aç" `history.text` ile metni ve proje adını Seslendir sayfasına koyar.
- [snap] Metni kayıtlı olmayan eski kayıtlarda düğme kapalıdır.
Status: done

### S-014 Üretimi sil
Kullanıcı olarak istemediğim üretimi silerim.
Screens: history-list
Depends: S-011
Acceptance:
- [self] "Sil" onay ister; `history.remove` sonrası kayıt listeden kalkar, çalıyorsa oynatma durur.
Status: done

### S-015 Metinleri kaydet ve aç
Kullanıcı olarak seslendirme metinlerimi adıyla kaydeder, sonra listeden açarım.
Screens: generate-idle
Acceptance:
- [self] "Metni kaydet" proje adıyla `texts.save` çağırır; kayıtlı metinler menüsünde görünür.
- [self] Menüden seçilen metin alanı ve proje adını doldurur.
- [self] .txt ve .md dosyası "Dosyadan aç" ile ya da sürükleyerek yüklenir.
Status: done

### S-016 Metin istatistiğini gör
Kullanıcı olarak yazarken kelime sayısını, parça sayısını ve tahmini süreyi görürüm.
Screens: generate-idle
Acceptance:
- [self] Yazmayı bıraktıktan kısa süre sonra `text.stats` sonucu "3615 kelime · 144 parça · yaklaşık 24.1 dk" biçiminde görünür.
Status: done

## M4 Ayarlar ve güncelleme

### S-017 Üretim ayarları
Kullanıcı olarak duygu, tempo, çeşitlilik, seed ve duraklama sürelerini ayarlarım.
Screens: settings-generation
Acceptance:
- [snap] Ayarlar > Üretim sekmesinde docs/ENGINE.md'deki üretim alanları vardır.
- [self] Değerler `settings.set` ile saklanır ve açılışta `settings.get` ile yüklenir.
Status: done

### S-018 Modelleri yönet
Kullanıcı olarak hangi modellerin indiğini ve ne kadar yer kapladığını görür, eksik olanı indiririm.
Screens: settings-models
Depends: S-003
Acceptance:
- [snap] Üç model adı, durumu ("İndirildi 3,2 GB" ya da "İndirilmedi, yaklaşık 4 GB") ve "İndir" düğmesiyle listelenir.
- [self] İndirme ilerlemesi satırda görünür.
Status: done

### S-019 Eski klasörden içe aktar
Kullanıcı olarak eski Python sürümünün klasörünü seçip seslerimi ve üretimlerimi taşırım.
Screens: settings-generation
Acceptance:
- [self] Klasör seçilince `library.import` çağrılır; sonuç "2 ses, 1 metin, 5 üretim aktarıldı" olarak görünür.
- [self] Aynı klasörü ikinci kez seçmek çift kayıt oluşturmaz.
Status: done

### S-020 Uygulama içinden güncelle
Kullanıcı olarak yeni sürüm çıktığında uygulama haber verir ve kendini günceller.
Screens: update-popup, settings-update
Acceptance:
- [unit] Sürüm karşılaştırması ("2.10.0" > "2.9.3") Missing'deki `Updater.isNewer` ile aynı sonucu verir.
- [self] Güncelleyici Missing'in `Updater.swift` düzenini izler: denetle, indir, imzayı sabit kurala göre doğrula, yerine koy, yeniden aç.
- [self] Güncellemeden sonra çalışma ortamı kurulumu yeniden çalışır; gereksinim değişmediyse anında geçer.
- [manual] Sesler, üretimler ve modeller güncellemeden sonra yerinde durur.
Status: done

### S-021 Sürüm yayınla
Geliştirici olarak tek komutla imzalı sürüm yayınlarım.
Screens: yok
Depends: S-020
Acceptance:
- [manual] `./release.sh` Missing'deki betiğin düzeniyle derler, imzalar, doğrular ve yayınlar.
- [manual] `install.sh` son sürümü indirip imzayı doğrulayarak /Applications'a kurar.
Status: done

## M5 Cila

### S-022 Üretim bitince haber ver
Kullanıcı olarak uzun üretim sürerken başka işe geçerim, bitince bildirim gelir.
Screens: yok
Depends: S-004
Acceptance:
- [manual] Üretim sürerken Dock simgesinde ilerleme görünür.
- [manual] Uygulama önde değilken biten üretim bildirim gönderir; bildirime tıklamak Geçmiş'i açar.
Status: done

### S-023 Uygulama simgesi
Kullanıcı olarak Dock'ta Ses Stüdyosu'nu kendi simgesiyle görürüm.
Screens: yok
Acceptance:
- [manual] Simge ses dalgası motifi taşır ve açık, koyu, renkli görünümlerde okunur.
- Not: Xcode olmadığı için klasik AppIcon.icns (`tools/classic_icon.swift`, iconutil). Xcode gelince Icon Composer ile Liquid Glass simgeye geçilir.
Status: done

### S-024 Parçaları birleştirmeden önce gör ve düzelt
Kullanıcı olarak metnim parçalara bölünüp üretildikten sonra parçaları tek tek dinlerim, hatalı olanın metnini düzeltip yalnızca onu yeniden ürettiririm, sonra kendim birleştiririm.
Screens: parts-list, parts-running, parts-empty
Depends: S-004
Acceptance:
- Seslendir bitince Parçalar sayfası açılır; Geçmiş'e bir şey eklenmez.
- Her parça dinlenir; metni değişen parça turuncu görünür ve yeniden üretilince yeni metinle okunur.
- Bir parça hata verirse iş durmaz: parça kırmızı görünür, diğerleri üretilir.
- "Eksikleri üret" yalnızca sesi olmayan parçaları üretir; "Birleştir" bütün parçalar hazırken çalışır ve Geçmiş'e tek ses ekler.
- Parçaları silmek sorar. Ayarlar'da "Bitince kendiliğinden birleştir" açılırsa eski davranış döner.
Status: done

### S-025 Geçmiş günlere ayrılır, isim metinden gelir
Kullanıcı olarak Geçmiş'te üretimleri gün gün katlanır başlıklar altında görürüm; isim vermediğim üretim metnin ilk kelimeleriyle anılır.
Screens: history-list
Depends: S-011
Acceptance:
- Proje adı boş ya da "Seslendirme" ise başlık metnin ilk üç kelimesidir (eski kayıtlarda da).
- Günler "Bugün", "Dün", "1 Aralık" başlıklarıyla gruplanır; başlığa tıklamak günü kapatır ya da açar.
Status: done

### S-026 Bellek dolmadan üret
Kullanıcı olarak uzun metinleri "MPS backend out of memory" hatası almadan üretirim.
Screens: yok
Acceptance:
- Ekran kartı belleği sınırlıdır (varsayılan 8 GB); 22 parçalık üretimde kullanım 6,5 GB'ı geçmez.
- Bellek yine de dolarsa parça önce bellek boşaltılıp yeniden denenir, sonra işlemciyle üretilir; iş durmaz.
Status: done

### S-027 Windows'ta kullan
Kullanıcı olarak aynı uygulamayı Windows bilgisayarımda kurar, Mac'tekiyle aynı sayfalarla seslendirir, güncellemeleri GitHub'dan alırım.
Screens: `tools/win-dev.sh shots` (generate-idle, generate-running, voices, voice-form, parts-list, parts-running, history, settings-*, setup, failed, download-confirm, update-available)
Depends: S-024, S-025
Acceptance:
- `windows/` Electron uygulaması aynı Python motorunu çalıştırır; ilk açılışta `engine/bootstrap.ps1` ortamı kurar (NVIDIA kart varsa CUDA'lı PyTorch).
- Seslendir, Seslerim (dosyadan ve mikrofonla), Parçalar, Geçmiş, Ayarlar ve model indirme Mac'tekiyle aynı metin ve akışla çalışır.
- Her yayında GitHub Actions `SesStudyosu-Setup-x.y.z.exe` ve `latest.yml` dosyalarını yayına ekler; kurulu uygulama yeni sürümü kendisi indirip kurar.
- `tools/win-dev.sh selftest` gerçek motorla üretir, parça düzeltir, birleştirir, siler (Mac'te çalışır).
Status: done (Mac'te gerçek motorla ve GitHub'ın Windows makinesinde derleme ve motor testleriyle doğrulandı; gerçek bir Windows bilgisayarda elle denenmedi)

### S-028 Parçalara duygu seç
Kullanıcı olarak metnimi önce parçalara bölerim, her parçaya sesimin bir duygusunu (mutlu, üzgün...) seçerim; o parça benim o duyguyla okuduğum kayıttan klonlanır.
Screens: voices-list, voice-style-sheet, parts-split (Windows: voices, voice-style-form, parts-split)
Depends: S-024, S-008
Acceptance:
- Seslerim'de her sesin altında duyguları görünür; "Duygu ekle" dosyadan ya da mikrofonla o duyguya bir kayıt ekler, kayıt dinlenir, silmek önce sorar.
- Seslendir sayfasında "Parçalara böl" (⌘⇧↩) metni üretmeden Parçalar'a böler; hiçbir şey seslendirilmez, Geçmiş'e bir şey eklenmez.
- Sesin duygusu varsa her parçada duygu seçimi görünür; seçilmeyen parça "Ana ses" ile okunur. "Üret" bütün parçaları üretir.
- Hazır bir parçanın duygusu değişirse sesi silinir ve yalnızca o parça yeniden üretilir.
Status: done

## Dropped
- Hesap, paylaşım, bulut eşitleme: tek kullanıcı, veri yerelde.
- Ses motorunu Swift'e taşımak: motor Python'da kalır, uygulama protokolle konuşur.
- Intel Mac: yalnızca Apple Silicon.

## Later
- Çoklu ses diyaloğu
- Çevrimdışı kurulum paketi
