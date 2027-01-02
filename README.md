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

PDF, EPUB, DOCX, DOC, ODT, RTF, FB2, HTML, Markdown ve düz metin okunur (`App/Books`). Belgeler ek bir kitaplık olmadan, uygulamanın kendi okuyucularıyla açılır; sesi iOS'un `AVSpeechSynthesizer`'ı verir. Hız 0,25–6 kattır; 4 kattan hızlısında ve 0,5 kattan yavaşında üretilen sesin hızı ayrıca değiştirilir. Parolalı ve kopya korumalı (DRM) belgeler okunamaz.

Taranmış PDF'lerin ve kâğıt fotoğraflarının yazısı telefonda, iOS'un `Vision` çatısıyla okunur (`App/Books/Scan`); hiçbir sayfa telefondan çıkmaz. Sayfalar bir kez taranır, okunan yazı saklanır, yarıda kalan tarama kaldığı sayfadan sürer. Kamerayla ya da Fotoğraflar'dan alınan sayfalar tek bir PDF'te toplanır.

iOS'un Türkçede karıştırdığı harfler ("rüzgår", "ağzındakı", "Istanbul") uygulamayla gelen bir sözcük sıklığı listesiyle düzeltilir (`ScanSpelling`). `App/Books/Scan/Sozluk` içindeki listeleri `scripts/sozluk.py`, [Türkçe Vikipedi](https://tr.wikipedia.org)'nin metinlerinden ve [FrequencyWords](https://github.com/hermitdave/FrequencyWords)'ün altyazı sayımlarından üretir. İki kaynak da [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/deed.tr) lisanslıdır; bu listeler de aynı lisansla dağıtılır.

Bazı PDF'lerde harflerin hangi harf olduğu yazmaz; sayfada doğru görünen "Kitabı", yazı olarak "Kitab" diye gelir. Böyle harfler aynı sözcük listesiyle bulunur (`BrokenLetters`), bulunamayanlar sayfanın resminden okunur.

Voice Dream'in iCloud'daki kitaplığı Ayarlar'dan aktarılır (`App/VoiceDream`): kitaplar, kaldığın yerler ve yer işaretleri alınır, Voice Dream'e dokunulmaz.

## Kullanılan kitaplık

iOS'un oynatamadığı türler (MKV, AVI, WebM, OGG, WMA gibi) VideoLAN'ın [VLCKit](https://code.videolan.org/videolan/VLCKit) 3.7.5 kitaplığıyla oynatılır. VLCKit, GNU LGPL 2.1 lisanslıdır; değiştirilmeden, ayrı bir çatı (framework) olarak eklenir.
