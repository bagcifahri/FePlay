# FePlay

iPhone için, VoiceOver ile eksiksiz kullanılabilen ses ve video oynatıcısı; kitap ve belgeleri de telefonun sesleriyle okur. Aşama 0–5 telefonda çalıştı. Şu an Aşama 6'da: yeni dosya türleri, ekolayzer, çalma listeleri, dosyaya özel ayarlar, kilit ve kitap okuma. Altyazılar ayrıca ele alınacak.

- [Yol haritası](YOL_HARITASI.md)
- [Telefona kurulum rehberi](KURULUM.md)

## Derleme

Mac gerekmez. `main` dalına gönderilen her değişiklikte `.github/workflows/build.yml` şunları yapar:

1. `scripts/vlckit-indir.sh` ile VLCKit'i indirir ve özetini denetler.
2. XcodeGen ile `project.yml` dosyasından Xcode projesini üretir.
3. `FePlay.ipa` dosyasını derler.
4. Testleri ve erişilebilirlik denetimini çalıştırır, ekran görüntülerini alır.
5. Hepsi geçerse IPA'yı "Deneme sürümü" olarak yayımlar.

`deneme/` ile başlayan dallar aynı yoldan geçer ama yayımlanmaz.

## Klasörler

- `App`: Uygulama
- `ShareExtension`: Paylaşım menüsü eklentisi
- `Shared`: İkisinin ortak kodu
- `Tests` ve `UITests`: Testler

## Kitap okuma

PDF, EPUB, DOCX, DOC, ODT, RTF, FB2, HTML, Markdown ve düz metin okunur (`App/Books`). Belgeler ek bir kitaplık olmadan, uygulamanın kendi okuyucularıyla açılır; sesi iOS'un `AVSpeechSynthesizer`'ı verir. Hız 0,5–6 kattır; 4 kattan hızlısında üretilen ses ayrıca hızlandırılır. Parolalı, kopya korumalı (DRM) ve yalnızca resimden oluşan (taranmış) belgeler okunamaz.

Voice Dream'in iCloud'daki kitaplığı Ayarlar'dan aktarılır (`App/VoiceDream`): kitaplar, kaldığın yerler ve yer işaretleri alınır, Voice Dream'e dokunulmaz.

## Kullanılan kitaplık

iOS'un oynatamadığı türler (MKV, AVI, WebM, OGG, WMA gibi) VideoLAN'ın [VLCKit](https://code.videolan.org/videolan/VLCKit) 3.7.5 kitaplığıyla oynatılır. VLCKit, GNU LGPL 2.1 lisanslıdır; değiştirilmeden, ayrı bir çatı (framework) olarak eklenir.
