# FePlay

iPhone için, VoiceOver ile eksiksiz kullanılabilen ses ve video oynatıcısı. Aşama 0–5 telefonda çalıştı. Şu an Aşama 6'da: yeni dosya türleri, ekolayzer, çalma listeleri, dosyaya özel ayarlar ve kilit. Altyazılar ayrıca ele alınacak.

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

## Kullanılan kitaplık

iOS'un oynatamadığı türler (MKV, AVI, WebM, OGG, WMA gibi) VideoLAN'ın [VLCKit](https://code.videolan.org/videolan/VLCKit) 3.7.5 kitaplığıyla oynatılır. VLCKit, GNU LGPL 2.1 lisanslıdır; değiştirilmeden, ayrı bir çatı (framework) olarak eklenir.
