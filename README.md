# FePlay

iPhone için, VoiceOver ile eksiksiz kullanılabilen ses ve video oynatıcısı. Aşama 0 (derleme ve kurulum), Aşama 1 (oynatıcı) ve Aşama 2 (Kaydedilenler) telefonda çalıştı; şu an Aşama 3'te, yani paylaşım menüsünde ve başka uygulamalardan dosya açmada.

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
