# Ses Stüdyosu

Kendi sesini klonlayıp uzun metinleri bilgisayarında seslendiren Mac uygulaması. Ses üretimi Chatterbox ile yerelde yapılır; metin ve ses hiçbir yere gönderilmez.

## Kurulum

- **Mac (Apple Silicon):** [Yayınlar](https://github.com/firewallstudio/ses-studyosu/releases/latest) sayfasından `SesStudyosu.zip`.
- **Windows 10/11 (64 bit):** aynı sayfadan `SesStudyosu-Setup-x.y.z.exe`. Kurulum dosyası imzasız olduğu için Windows "Windows kişisel bilgisayarınızı korudu" der: "Ek bilgi" > "Yine de çalıştır". NVIDIA ekran kartı varsa kullanılır, yoksa işlemciyle üretir (daha yavaş).

İki sürüm de ilk açılışta ses motorunun paketlerini kendisi indirir ve güncellemeleri bu sayfadan alır.

## Repo düzeni

| Klasör | İçerik |
| --- | --- |
| `engine/` | Arayüzsüz ses motoru (Python). Hazır ve testli. |
| `Sources/` | Mac uygulaması (SwiftUI) |
| `windows/` | Windows uygulaması (Electron); aynı motoru kullanır |
| `docs/BRIEF.md` | Uygulamanın bir sayfalık tanımı (BAMA biçimi) |
| `docs/STORIES.md` | Kullanıcı hikayeleri ve kabul ölçütleri (BAMA biçimi) |
| `docs/ENGINE.md` | Motor protokolü ve kurulum betiği |
| `docs/HANDOFF.md` | Mac uygulamasını yazacak ajan için devir notu |

SwiftUI uygulaması henüz yazılmadı. Mac'te Claude Code ve [BAMA](https://github.com/daveebbelaar/bama) ile, görünümü [Missing](https://github.com/firewallstudio/Missing) ile aynı olacak şekilde yazılacak.

## Mac'te başlatma

Bu klasörü `~/Developer/SesStudyosu` olarak aç ve Claude Code'a şunu ver:

```text
docs/HANDOFF.md dosyasını oku ve oradaki sırayı izle. Önce "Mac'te ilk doğrulanacaklar"
listesini çalıştırıp sonucu bana söyle. Sonra BAMA ile bu klasörde SesStudyosu uygulamasını
kur (new-mac-app), docs/BRIEF.md ve docs/STORIES.md hazır. Görünüm Missing ile aynı olacak:
Missing'i ../Missing olarak klonla, GlassUI.swift ve Brand.swift parçalarını al.
improve-loop ile M1 hikayelerini sırayla bitir. Her hikayeden sonra ekran görüntülerine bak.
```

## Motoru tek başına deneme

```
bash engine/bootstrap.sh /tmp/ses-runtime engine          # uv, Python ve paketleri kurar
/tmp/ses-runtime/venv/bin/python -m pip install pytest
/tmp/ses-runtime/venv/bin/python -m pytest engine/tests   # hızlı testler
```
