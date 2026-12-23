# FePlay

iPhone için, VoiceOver ile eksiksiz kullanılabilen ses ve video oynatıcısı. Şu an Aşama 0'da: derleme, kurulum ve paylaşım menüsü deneniyor.

- [Yol haritası](YOL_HARITASI.md)
- [Telefona kurulum rehberi](KURULUM.md)

## Derleme

Mac gerekmez. `main` dalına gönderilen her değişiklikte `.github/workflows/build.yml` şunları yapar:

1. XcodeGen ile `project.yml` dosyasından Xcode projesini üretir.
2. `FePlay.ipa` dosyasını derler ve "Deneme sürümü" olarak yayımlar.
3. Testleri ve erişilebilirlik denetimini çalıştırır, ekran görüntülerini alır.

## Klasörler

- `App`: Uygulama
- `ShareExtension`: Paylaşım menüsü eklentisi
- `Shared`: İkisinin ortak kodu
- `Tests` ve `UITests`: Testler
