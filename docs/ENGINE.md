# Ses motoru protokolü

Motor arayüzsüz bir Python sürecidir. Uygulama onu başlatır ve standart girdi/çıktı üzerinden, her satırı bir JSON nesnesi olan mesajlarla konuşur.

## Başlatma

```
<runtime>/venv/bin/python -m ses_engine serve      # çalışma dizini: engine/
```

| Ortam değişkeni | Anlamı |
| --- | --- |
| `SES_KLASOR` | Veri klasörü (sesler, metinler, çıktılar, önbellek). Verilmezse macOS'ta `~/Library/Application Support/SesStudyosu`, Windows'ta `%APPDATA%\SesStudyosu`. |
| `HF_HOME` | Model dosyalarının duracağı klasör. Verilmezse `~/.cache/huggingface`. |
| `SES_CIHAZ` | `mps`, `cpu` ya da `cuda`. Verilmezse otomatik seçilir. |

- stdout yalnızca protokol satırlarını taşır. Kütüphane çıktıları ve hata dökümleri stderr'e gider: uygulama stderr'i günlük dosyasına yazmalı.
- Süreç açılır açılmaz `{"event":"ready","engine_version":"1.0.0"}` gelir.
- Liste çağrıları (sesler, geçmiş, metinler, model durumu) hemen yanıt verir. `ping` ve ilk üretim torch'u yüklediği için birkaç saniye sürebilir.
- stdin kapanırsa ya da `shutdown` gelirse motor süren işi durdurup çıkar.

## Mesaj biçimi

```
İstek:  {"id": 7, "method": "voices.list", "params": {}}
Yanıt:  {"id": 7, "result": [...]}
Hata:   {"id": 7, "error": {"message": "Sese bir isim ver.", "kind": "user"}}
Olay:   {"event": "generate.progress", "job": "a1b2c3d4", "done": 3, "total": 144}
```

`error.kind`: `user` ise mesaj kullanıcıya olduğu gibi gösterilir (Türkçe, eyleme dönük). `internal` ise beklenmeyen hatadır.

Aynı anda tek uzun iş çalışır (üretim ya da model indirme). İş sürerken ikinci bir iş başlatılırsa hata döner. Kısa çağrılar iş sürerken de yanıtlanır.

## Yöntemler

### Genel

| Yöntem | Parametreler | Sonuç |
| --- | --- | --- |
| `ping` | | `engine_version`, `device`, `device_name`, `data_dir`, `python`, `busy`, `job_kind` |
| `options` | | `languages` [{code, name}], `models` [{key, name}], `defaults`, `min_ref_seconds`, `max_ref_seconds` |
| `settings.get` | | Kayıtlı üretim ayarları |
| `settings.set` | Ayar alanları | Birleştirilmiş ayarlar |
| `job.stop` | | `stopping`, `job_kind` |
| `shutdown` | | `true`, ardından süreç kapanır |

### Modeller

| Yöntem | Parametreler | Sonuç |
| --- | --- | --- |
| `models.status` | | [{`kind`, `name`, `downloaded`, `files_present`, `files_total`, `bytes_on_disk`, `approx_bytes`}] |
| `models.download` | `kind` | `{job}`; ardından olaylar |

Olaylar: `models.progress` {job, kind, downloaded, total, file}, `models.done`, `models.stopped`, `models.error` {message}.

İndirmeyi motor kendisi yapar (`models._fetch`), Hugging Face önbellek düzenine yazar: `blobs/<etag>` ve `snapshots/<commit>/<dosya>` bağlantısı. Hugging Face'in CDN'i bağlantı başına hızı sınırladığı için (ölçüm: tek bağlantı ~0,4 MB/s, 8 bağlantı ~9 MB/s) 16 MB'tan büyük dosyalar 32 MB'lık parçalara bölünüp 8 bağlantıyla paralel iner. Yarım dosya sabit adlı `blobs/<etag>.ses.part` olarak kalır, parçaların ne kadarının indiği `blobs/<etag>.ses.json`'da tutulur; tekrar çağrılınca her parça HTTP Range ile kaldığı bayttan sürer. Bitince sha256 doğrulanır. huggingface_hub 1.x'in kendi indirmesi her denemede yeni, rastgele adlı bir geçici dosya açıp baştan başladığı için kullanılmaz; onun bıraktığı `.incomplete` dosyaları indirme başında silinir. Aynı modeli iki süreç birden indiremez (`.locks/ses-download.lock`); ikincisi `models.error` alır. Büyük dosyalar Hugging Face'te xet deposunda durur ve düz HTTPS adresi yurt dışındaki bir köprüden geçer; bağlantı başına hız 0,03-0,4 MB/s'ye düşebiliyor. Bu yüzden hiç inmemiş ya da 128 MB'tan fazlası kalmış bir dosya önce doğrudan xet istemcisiyle iner (`models._fetch_xet`, ölçüm 2-20 MB/s, sunucuya göre değişiyor), geçici adı `blobs/<etag>.ses.xet`. Xet yarıda kalan dosyayı sürdüremez: durdurulursa `.ses.xet` silinir ve sonraki deneme baştan başlar. Xet hata verirse ya da 90 sn hiç ilerlemezse indirme yukarıdaki parçalı HTTPS yoluyla sürer. Çoğu HTTPS ile inmiş bir dosya HTTPS ile biter. huggingface_hub'ın kendi indirmesi xet'i kullanmasın diye `HF_HUB_DISABLE_XET=1` kalır; `SES_NO_XET=1` xet'i tamamen kapatır.

Model türleri: `standart` (İngilizce), `turbo` (İngilizce, hızlı), `cokdilli` (23 dil). İndirme yarıda kesilirse tekrar çağrılınca kaldığı yerden sürer. Üretim yalnızca inmiş dosyalardan yükler, ağa çıkmaz.

### Sesler

| Yöntem | Parametreler | Sonuç |
| --- | --- | --- |
| `voices.list` | | [{`slug`, `name`, `lang`, `note`, `seconds`, `created`, `file`, `path`, `styles`}] |
| `voices.add` | `name`, `path`, `lang`, `note` | Eklenen ses |
| `voices.remove` | `slug` | `{name}` (duygu kayıtları da silinir) |
| `voices.add_style` | `slug`, `name`, `path` | Ses (yeni `styles` ile). Aynı adlı duygu varsa kaydı değişir |
| `voices.remove_style` | `slug`, `style` | Ses |

**Duygular.** Her sesin altında duygu kayıtları olabilir: `styles` = [{`key`, `name`, `seconds`, `created`, `file`, `path`}]. Duygu, aynı kişinin o duyguyla okuduğu ayrı bir referans kayıttır (`sesler/<slug>--<key>-<rastgele>.wav`); ana kayıtla aynı kurallardan geçer (kırpma, 6-40 sn). Bir parçaya duygu seçilirse o parça bu kayıttan klonlanır; seçilmeyen parçalar ana kayıtla okunur. `options.styles` önerilen adları verir (Mutlu, Üzgün, ...); ad serbesttir.

`voices.add` kaydı okur (wav, mp3, flac; m4a için macOS `afconvert`), baştaki ve sondaki sessizliği kırpar, 40 saniyeyi aşarsa keser, 6 saniyeden kısaysa `user` hatası verir.

### Metinler

| Yöntem | Parametreler | Sonuç |
| --- | --- | --- |
| `texts.list` | | [ad] |
| `texts.load` | `name` | `{name, text}` |
| `texts.save` | `name`, `text` | `{name}` |
| `texts.remove` | `name` | `true` |
| `text.stats` | `text`, `max_chars`, `skip_headings` | `{words, chunks, minutes}` |

### Üretim

`generate.start` parametreleri:

| Alan | Varsayılan | Anlamı |
| --- | --- | --- |
| `text` | zorunlu | Seslendirilecek metin |
| `project` | "Seslendirme" | Çıktı adında ve geçmişte görünür |
| `voice` | "" | Ses `slug`'ı; boşsa modelin hazır sesi |
| `lang` | "en" | Dil kodu |
| `model` | "otomatik" | `otomatik`, `standart`, `turbo`, `cokdilli`. İngilizce dışı dilde her zaman `cokdilli` kullanılır |
| `exaggeration` | 0.5 | Duygu yoğunluğu (Turbo'da etkisiz) |
| `cfg` | 0.5 | Tempo kontrolü |
| `temperature` | 0.8 | Çeşitlilik |
| `seed` | 0 | 0 rastgele; sabit sayı aynı sonucu verir |
| `max_chars` | 280 | Parça başına en fazla karakter |
| `pause_sentence`, `pause_para`, `pause_long` | 220, 550, 1100 | Duraklamalar (ms) |
| `skip_headings` | true | `#` ile başlayan satırları okuma |
| `fresh` | false | Önbelleği yok say |

| `auto_merge` | ayar | Parçalar bitince kendiliğinden birleştir (verilmezse `ayarlar.json`'daki değer; varsayılan `false`) |
| `work`, `parts` | | Var olan bir çalışmayı sürdür: `work` kimliği, `parts` yeniden üretilecek parça indeksleri (boşsa sesi olmayanların hepsi). Bu durumda `text` gerekmez |

Olaylar: `generate.work` {work}, `generate.log` {line}, `generate.progress` {done, total}, `generate.part` {work, part}, `generate.done` {work, ready, total, failed, entry}, `generate.stopped` {done, total}, `generate.error` {message, kind}.

Üretim metni bir **çalışma**ya yazar (`calismalar/<id>/calisma.json` + parça WAV'ları). `generate.done`'daki `entry` yalnızca `auto_merge` açıkken ve bütün parçalar hazırken doludur; yoksa `null`'dır ve parçalar `works.merge` çağrılana kadar bekler. Bir parça hata verirse iş durmaz: parça `hata` durumuna geçer (`error` alanı), `failed` sayılır. Proje adı boş ya da "Seslendirme" ise başlık metnin ilk üç kelimesidir.

### Çalışmalar (parçalar)

| Yöntem | Parametre | Sonuç |
| --- | --- | --- |
| `works.list` | | Yeniden eskiye çalışma özetleri: `id`, `title`, `created`, `voice`, `voice_slug`, `lang`, `model`, `total`, `ready`, `failed`, `seconds`, `merged` |
| `works.get` | `id` | Özet + `parts`: `index`, `text`, `pause`, `status` (`hazir`, `bekliyor`, `hata`), `seconds`, `path`, `error`, `style` |
| `works.create` | `generate.start` alanları (`text`, `voice`, `lang`, ...) | `works.get` ile aynı. Metni parçalara böler, **üretmez**: bütün parçalar `bekliyor`. Sonra `generate.start {work}` ile üretilir |
| `works.set_text` | `id`, `index`, `text` | Parça; eski sesi silinir, `bekliyor` olur, `merged` boşalır |
| `works.set_style` | `id`, `index`, `style` | Parça. `style` çalışmanın sesinin bir duygu anahtarı ya da `""` (ana kayıt); değişirse eski sesi silinir, `bekliyor` olur |
| `works.merge` | `id` | `entry` (+ `work`); bütün parçalar hazır değilse `user` hatası. Çalışma silinmez, `merged` çıktı adını tutar |
| `works.remove` | `id` | `true` (parça sesleri silinir; geçmişteki çıktılar kalır) |

Üretim sürerken `works.set_text`, `works.set_style`, `works.merge`, `works.remove`, `voices.remove_style` `user` hatası verir. Üretimde her duygu kaydı bir kez hazırlanır ve iş boyunca bellekte tutulur; parçalar sırayla üretilir. Duygu kaydı silinmiş bir parça ana kayıtla okunur (günlükte belirtilir).

### Bellek

Apple Silicon'da PyTorch'un ekran kartı havuzu sınırsızken tek parçada 25 GB'a şişip "MPS backend out of memory" veriyordu (gerçek kullanım ~3 GB). Motor torch yüklenmeden önce `PYTORCH_MPS_HIGH_WATERMARK_RATIO` ile havuzu sınırlar: varsayılan 8 GB (RAM'in yarısını geçmez), `SES_GPU_GB` ile değişir. Ölçüm (24 GB Mac, 22 parça): aynı hız, 6,3-6,5 GB. Her parçadan sonra havuz boşaltılır. Bellek yine dolarsa parça önce boşaltılıp yeniden denenir, sonra model işlemciye taşınır (`Engine.move_to_cpu`, süreç boyunca öyle kalır; ~1,4 kat yavaş, ~4 GB).

`entry`: `file`, `path`, `text_path`, `title`, `project`, `voice`, `voice_slug`, `lang`, `model`, `seconds`, `words`, `seed`, `created`.

Metin kuralları: boş satır paragraf duraklaması; çift boş satır ya da tek başına `[beat]` satırı uzun duraklama; köşeli parantezli diğer satırlar okunmaz. Her parça `onbellek` klasörüne yazılır: durdurulan ya da yarıda kalan iş tekrar başlatılınca üretilmiş parçaları atlar.

### Geçmiş ve bakım

| Yöntem | Parametreler | Sonuç |
| --- | --- | --- |
| `history.list` | | Yeniden eskiye `entry` listesi (+ `path`, `text_path`) |
| `history.text` | `file` | `{text}` |
| `history.remove` | `file` | `true` (ses ve metin dosyası silinir) |
| `cache.clear` | | `{removed}` |
| `library.import` | `path` | `{voices, texts, outputs}`: eski bir Ses Stüdyosu klasöründen içe aktarır, var olanın üzerine yazmaz |

## Çalışma ortamı kurulumu

`engine/bootstrap.sh <runtime_klasörü> [engine_klasörü]` sistemde Python ya da Homebrew aramadan ortamı kurar: uv'yi indirir, uv kendi Python 3.11'ini kurar, `requirements.txt` paketlerini yükler, doğrular.

Her adım stdout'a bir JSON satırıdır:

```
{"step":"uv|python|venv|deps|verify","status":"start|done|skip|log|error","message":"..."}
{"step":"all","status":"done","message":"<venv içindeki python yolu>"}
```

Çıkış kodu 0 başarı, 1 hata. Tekrar çalıştırmak güvenlidir: gereksinimler değişmediyse `{"step":"all","status":"skip"}` verip birkaç saniyede çıkar. Uygulama her açılışta çalıştırabilir; motor güncellemesi `requirements.txt`'i değiştirdiyse eksikler kendiliğinden kurulur.

## Windows

Motor Windows'ta da aynı protokolle çalışır (`<runtime>\venv\Scripts\python.exe -m ses_engine serve`); onu `windows/` klasöründeki Electron uygulaması başlatır.

- Kurulum: `engine/bootstrap.ps1 <runtime_klasörü> [engine_klasörü]`, `bootstrap.sh` ile aynı JSON satırlarını verir. `nvidia-smi` çalışıyorsa önce CUDA'lı PyTorch'u kurar (`torch==2.6.0`, `cu124` dizini; PyPI'deki Windows tekerleği yalnızca işlemcilidir). `SES_TORCH=cpu` ya da `cuda` seçimi zorlar. Dosya UTF-8 BOM ile kayıtlıdır (Windows PowerShell 5.1 BOM'suz dosyayı ANSI okur).
- İndirme kilidi `fcntl` yerine `msvcrt.locking`, parça yazımı `os.pwrite` yerine `lseek` + `write` kullanır.
- Sembolik bağ yetki ister: `snapshots/<commit>/<dosya>` bağlantısı kurulamazsa blob oraya taşınır; sonraki çağrı doğru boyuttaki dosyayı orada bulup indirmeyi atlar.
- m4a kayıtlar yalnızca PATH'te `ffmpeg` varsa okunur; uygulama Windows'ta wav, mp3, flac ve ogg önerir.
- Bellek sınırı (`PYTORCH_MPS_HIGH_WATERMARK_RATIO`) yalnızca macOS'ta uygulanır.

## Testler

```
pytest engine/tests                      # hızlı, model gerektirmez
SES_TEST_MODEL=1 pytest engine/tests     # gerçek üretim, önbellekten sürdürme, durdurma
```

`engine/tests/client.py` protokolü elle denemek için küçük bir istemcidir.
