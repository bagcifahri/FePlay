# FePlay: Yol Haritası

Hazırlanma tarihi: 23 Aralık 2026. Hedef telefon: iPhone 16 Plus, iOS 27.3.

## 1. Hedef

iPhone'da yüklü ses ve video dosyalarını oynatan, VoiceOver ile eksiksiz kullanılabilen ve görsel olarak da özenli bir uygulama.

## 2. Mac olmadan nasıl çalışacağız?

1. Kod bu bilgisayarda yazılır ve GitHub'a gönderilir.
2. Depodaki `.github/workflows/build.yml` dosyası, GitHub'ın Mac'inde derlemeyi başlatır. Depoya eklenmesi gereken "ayrı dosya" budur.
3. GitHub testleri çalıştırır, ekran görüntüleri alır ve kurulabilir bir IPA dosyası üretir.
4. IPA, iPhone'daki AltStore ile senin Apple hesabınla imzalanıp kurulur. Apple şifren GitHub'a hiç girilmez.

Xcode proje dosyasını elle düzenlememek için XcodeGen kullanacağız: proje ayarları okunabilir bir `project.yml` dosyasında duracak, asıl proje dosyasını GitHub üretecek.

### Maliyet

- Herkese açık depo: Standart Mac makineleri ücretsiz ve sınırsız.
- Özel depo: Ayda 12 dolarlık ücretsiz kullanım var. Mac'in dakikası 0,062 dolar olduğu için bu yaklaşık 193 dakika eder.
- Öneri: Herkese açık depo. Kod görünür olur, ama içine kişisel bilgi veya şifre koymayacağız.

## 3. İmzalama ve 7 gün konusu

### Ücretsiz Apple hesabının sınırları

- Kurulan uygulamanın izni 7 günde dolar. Dolunca uygulama, izin yenilenene kadar açılmaz.
- Aynı anda en fazla 3 uygulama kurulabilir. AltStore da bu sayıya dahildir.
- 7 günlük sürede en fazla 10 uygulama kimliği kullanılabilir. Paylaşım menüsü eklentisi de bir kimlik harcar, yani uygulamamız toplam 2 kimlik kullanır.
- İhtiyacımız olan iki yetenek ücretsiz hesapta var: arka planda çalma (Background Modes) ve eklentiyle dosya paylaşma (App Groups).
- iCloud, anlık bildirim (push) ve Siri yeteneği ücretsiz hesapta yok. Plan bunlara dayanmıyor.

### Seçilen yol: AltStore Classic

- Bilgisayarda AltServer, telefonda AltStore çalışır. Telefonda VPN gerekmez.
- AltStore izni hafta boyunca arka planda yenilemeyi dener. Bunun için AltServer'ın açık, telefonun da ona ulaşabilmesi gerekir. Ortak Wi-Fi olmadığında yenileme kabloyla veya telefonun internet paylaşımı üzerinden yapılır.
- Adımlar `KURULUM.md` dosyasında.
- Son Windows sürümü AltServer 1.8.6, 10 Aralık 2026 tarihli. iOS 27.3 ile çalıştığına dair resmi bir açıklama bulunamadı; telefonda denenecek.

**Plandan çıkarılan özellik:** Uygulamanın içinde "iznin bitmesine kalan gün" sayacı ve buna bağlı hatırlatma. Yenileme, uygulamanın içindeki izin dosyasını değiştirmiyor. Sayaç ilk yenilemeden sonra yanlış bilgi verirdi. Doğru süre AltStore'daki sayaçtadır.

### Neden SideStore değil?

İlk seçimimiz SideStore'du, çünkü yenilemeyi bilgisayarsız yapabiliyor. Ama ihtiyaç duyduğu LocalDevVPN, Aralık 2026'da App Store'dan kaldırıldı (23 Aralık'ta Türkiye, ABD ve Almanya mağazalarında yok).

Yedek yollar, sırasıyla:

1. **Sideloadly:** Windows programı. iOS 27 ve sonrasını desteklediğini söylüyor, Wi-Fi ile otomatik yenileme yapıyor. Ortak dosya alanımızı (App Groups) koruyup korumadığı belgelerinde yazmıyor. Microsoft Store'daki iTunes ile çalışmıyor.
2. **SideStore ve WireGuard:** WireGuard Türkiye mağazasında var. SideStore belgeleri bu yöntemi önermiyor, açık bir yenileme hatası var ve iOS 27'de çalıştığını doğrulayan bir kaynak bulunamadı.

### Ücretli geliştirici hesabı

- Yıllık 99 dolar. Yerel fiyat değişebilir.
- TestFlight ile GitHub'dan doğrudan telefona güncelleme gönderilebilir. Her sürüm 90 gün geçerlidir ve ekip içi test için inceleme gerekmez.
- Öneri: Şimdi alma. Önce ücretsiz yolla ilerleyelim. Yenileme seni bezdirirse veya uygulamayı App Store'a koymak istersen alırsın.
- Dikkat: Geçişte uygulama kimliği değişeceği için telefon onu yeni bir uygulama sayar. Kayıtların kaybolmaması için yedekleme özelliği Faz 5'te var.

## 4. Teknik kararlar

- Dil ve arayüz: Swift ve SwiftUI. Apple'ın kendi bileşenleri VoiceOver ile en uyumlu seçenek.
- En düşük sürüm: iOS 26. Telefonunda 27.3 olduğu için yeterli.
- Derleme: GitHub'da `macos-26` makinesi, Xcode 26.6.
- Birinci oynatma motoru: Apple'ın AVPlayer'ı. MP4, MOV, M4V, MP3, M4A, WAV, AIFF ve FLAC için.
- İkinci oynatma motoru: VLCKit. MKV, AVI, WebM, OGG ve WMA gibi türler için Faz 6'da eklendi. Kararlı sürümü 3.7.5; 4.0 henüz beta. Dosya önce Apple'ın motoruyla denenir, olmazsa VLCKit'e geçilir. VLCKit 3 ile açılan videolar küçük pencerede izlenemez.
- Motorlar ortak bir arayüzün arkasında duracak. Böylece ikinci motor eklenirken ekranlar yeniden yazılmayacak.

## 5. Dosyalar nasıl davranacak?

- Dosya aç düğmesiyle veya "Birlikte Aç" ile açılan: Kopyalanmadan, bulunduğu yerden oynatılır. Son Açılanlar'da yalnızca bunlar görünür.
- Fotoğraflar'dan seçilen: iOS geçici bir kopya verir. Büyük videolarda hazırlık sürebilir; ilerleme gösterilir ve VoiceOver ile duyurulur.
- Paylaşım menüsünden gelen: FePlay açılınca Kaydedilenler'e eklenir; paylaşırken klasör veya liste seçildiyse oraya konur. 0.10.0'a kadar ayrı bir Gelenler bölümü vardı.
- Kaydedilenlere Ekle: Oynatıcı ekranındaki düğme. Dosya ancak buna basınca uygulamanın içinde kalıcı olarak saklanır. Dosya zaten kayıtlıysa düğmenin yerinde "Sil" vardır; onay sorar, silince oynatıcı kapanmadan sıradaki dosyaya geçer.
- Kaydedilmeyen geçici kopyalar, yer kaplamasın diye bir süre sonra temizlenir. Süre ayarlardan değiştirilebilir.

### Paylaşım menüsünde bilmen gereken kısıt

Apple, paylaşım eklentilerinin ana uygulamayı kendiliğinden açmasına resmi olarak izin vermiyor. İki yolu birlikte kullanacağız:

- "Birlikte Aç": Dosyalar'da dosyayı doğrudan oynatıcıda açar. iOS, eklentisi olan uygulamaların "Aç" eylemini paylaşım menüsünde göstermiyor; bu yüzden yalnızca buradadır.
- Paylaşım eklentisi: Fotoğraflar dahil her yerde görünür. Dosyayı Kaydedilenler'e ekler. "Şimdi Oynat" düğmesi FePlay'i açıp dosyayı çalar; Apple bunu resmi olarak desteklemediği için ileride bozulursa uygulama elle açılır.

Eklenti, uygulamanın kitaplığına ulaşamaz. Dosyayı ve paylaşırken seçilen klasör ve listeleri ortak alana bırakır; Kaydedilenler'e FePlay açılınca taşır (`ShareDesk`, `ShareDelivery`).

## 6. Ekranlar

1. **Kitaplık:** Kaydedilenler, Son Açılanlar. Arama, sıralama, klasörler, dosya ekleme düğmesi.
2. **Oynatıcı:** Kapak veya video, başlık, zaman çubuğu, önceki, geri sar, oynat/duraklat, ileri sar, sonraki, hız, yer işareti, uyku zamanlayıcısı, Kaydedilenlere Ekle.
3. **Mini oynatıcı:** Diğer ekranlardayken altta duran küçük kontrol.
4. **Yer işaretleri:** Dosyanın işaretleri; adlandırma, not, silme.
5. **Ayarlar.**

Tasarım: Koyu ve açık tema, kapaktan alınan renklerle yumuşak arka plan, büyük ve net düğmeler, video için tam ekran.

## 7. VoiceOver kuralları

Erişilebilirlik ayrı bir aşama değil; her fazın bitiş koşulu.

- Her düğmenin Türkçe adı, durumu ve gerekiyorsa ipucu olacak.
- İki parmakla çift dokunma her ekranda oynatıp duraklatacak.
- İki parmakla Z hareketi oynatıcıyı kapatacak.
- Zaman çubuğu yukarı/aşağı kaydırmayla ayarlanacak ve "3 dakika 12 saniye, toplam 45 dakika" gibi okunacak.
- Dosya satırları tek öğe olacak. Yeniden adlandır, paylaş, sil, taşı eylemleri rotorun Eylemler bölümünde bulunacak.
- Sıralama hem sürükleyerek hem de "Yukarı taşı", "Aşağı taşı", "En başa taşı" eylemleriyle yapılabilecek.
- Yer işaretleri arasında zaman çubuğunun Eylemler bölümünden gezilebilecek.
- VoiceOver açıkken video kontrolleri kendiliğinden kaybolmayacak.
- Gereksiz duyuru yapılmayacak; duyuruların miktarı ayarlanabilecek.
- Büyük yazı tipi, yüksek kontrast ve hareketi azaltma ayarlarına uyulacak.
- GitHub her derlemede Apple'ın otomatik erişilebilirlik denetimini çalıştıracak. Bu denetim gerçek kullanımın yerini tutmaz; her fazın sonunda telefonda deneme şart.

## 8. Fazlar

### Faz 0: Altyapı ve kurulum denemesi

En riskli kısım bu olduğu için en başta. Uygulama neredeyse boş olacak, ama zincirin tamamı denenecek.

- GitHub deposu, `project.yml`, derleme dosyası, testler
- Basit bir ekran ve paylaşım eklentisinin iskeleti
- AltStore kurulumu ve otomatik yenileme

**Biter, eğer:** Uygulama telefonda açılıyor, paylaşım menüsünde görünüyor, eklentiden gelen dosyaya ulaşabiliyor ve izin en az bir kez yenilenmiş.

### Faz 1: Çalışan oynatıcı

- Dosyalar ve Fotoğraflar'dan ses/video açma
- Oynat, duraklat, ileri/geri sar, önceki/sonraki, zaman çubuğu, hız
- Arka planda çalma, kilit ekranı, kulaklık düğmeleri, AirPlay
- Telefon araması geldiğinde veya kulaklık çıkınca doğru davranma
- Kaldığı yerden devam etme

**Biter, eğer:** Bir ses ve bir video dosyası, ekran kilitliyken ve VoiceOver açıkken sorunsuz yönetiliyor.

### Faz 2: Kaydedilenler

- Oynatıcıdan Kaydedilenlere Ekle
- Ad değiştirme, silme (onaylı), paylaşma
- Düzenle düğmesiyle sürükleyerek sıralama, çoklu seçim
- Arama, sıralama ölçütleri, klasörler

**Biter, eğer:** Bu işlemlerin hepsi hem dokunarak hem VoiceOver ile yapılabiliyor ve uygulama kapanıp açılınca korunuyor.

### Faz 3: Paylaşım menüsü

- Eklentinin tam hali: tek veya birden çok dosya, ilerleme, hata mesajları
- "Uygulamada aç" desteği
- Gelenler bölümü (0.10.0'da kaldırıldı)

**Biter, eğer:** Dosyalar, Fotoğraflar ve bir mesajlaşma uygulamasından dosya eklenebiliyor.

### Faz 4: Yer işaretleri ve ayarlar

- Adlandırılabilen, not eklenebilen yer işaretleri
- Uyku zamanlayıcısı (sesi yavaşça kısarak)
- İki nokta arasını tekrarlama
- Ayarlar ekranının tamamı (bölüm 9)

**Biter, eğer:** Her ayar anında etkili oluyor ve kilit ekranı düğmelerine de yansıyor.

### Faz 5: Tasarım cilası ve güvence

- Uygulama simgesi, renkler, geçişler, tema seçenekleri
- Video için resim içinde resim
- Yedekleme ve geri yükleme
- Uzun dosya ve büyük kitaplık performansı

**Biter, eğer:** Günlük kullanımda birinci oynatıcın olabilecek durumda.

### Faz 6: Genişletme

Sırası isteğine göre belirlenir:

- 0.7.0'da: VLCKit ile MKV, AVI, WebM, OGG ve WMA desteği
- 0.7.0'da: Ekolayzer ve ses yükseltme
- 0.7.0'da: Çalma listeleri
- 0.8.0'da: Dosyaya özel ayarlar
- 0.9.0'da: Klasör ve çalma listelerini Face ID ile kilitleme
- 0.9.0'da: Paylaşma ekranında klasör ve çalma listesi seçme
- 0.9.1'de: Uygulamadan çıkmadan "Şimdi Kilitle"
- 0.10.0'da: Gelenler kaldırıldı, paylaşılan dosyalar doğrudan Kaydedilenler'e eklenir
- 0.11.0'da: Dosya satırlarında boyut yerine kalınan yer, toplam süre ve yüzde; eylemlerde "Dosya Bilgisi"; oynatıcıda "Sil"
- 0.12.0'da: Kitap okuma: PDF, EPUB, Word, metin ve benzeri belgeler telefonun sesleriyle okunur
- 0.13.0'da: Kitapta 6 kata kadar hız ve dakikada okunan kelime; gerçek okuma hızına göre kalan süre; standart okuma hızı ve kitaba özel hız; dosya adında kaybolmuş Türkçe harflerin düzeltilmesi; Türkçe harfleri tanıyan arama; takılan ses motorunun yeniden başlatılması
- 0.14.0'da: Voice Dream'deki kitapların kaldığın yerlerle aktarılması; 4 kattan hızlı okuyamayan seste okumanın 4 katla sürmesi ve nedeninin söylenmesi
- 0.15.0'da: Taranmış PDF'lerin, fotoğrafların ve kamerayla çekilen kâğıtların okunması (OCR); yabancı adları bozan ad düzeltmenin ("krıstın") giderilmesi
- 0.16.0'da: Kitapta sayfa numarası yazarak gitme; aranabilen bölümler listesi; ses, video ve kitapta 0,25 kat hız; içindekiler listesi daha ayrıntılı okunur (PDF'te iki düzey, EPUB'da aynı dosyadaki bölümler)
- 0.16.1'de: PDF'lerdeki bozuk ya da hiç gelmeyen harflerin onarılması; Markdown'da satır başındaki sayıların ("19. yüzyıl", "1. Elma") ve "C#" gibi işaretlerin okunması
- Altyazı dosyaları ve ses parçası seçimi (önce ayrıntılı değerlendirilecek)
- Kestirmeler eylemleri, ana ekran araç takımı (araç takımı bir uygulama kimliği daha harcar)

## 9. Ayarlar listesi

**Oynatma**
- İleri sarma süresi ve geri sarma süresi, ayrı ayrı: 5, 10, 15, 30, 45, 60 saniye veya özel
- Önceki ve sonraki düğmelerinin görevi: dosya değiştir, sar veya yer işaretine git
- Önceki düğmesi, dosyanın ortasındayken: başa dön veya doğrudan önceki dosyaya geç
- Kulaklık ve kilit ekranı düğmelerinin görevi, uygulama içinden bağımsız
- Yeni ses veya videonun hızı ve hız adımı
- Dosya bitince: dur, sonrakine geç veya tekrarla
- Kaldığı yerden devam: her zaman, yalnızca uzun dosyalarda veya hiç
- Duraklatmadan sonra devam ederken birkaç saniye geri sarma
- Video arka plana geçince sesi sürdürme veya küçük pencerede oynatma

**Kitap okuma**
- Standart okuma hızı, dakikadaki kelime sayısıyla (0,25–6 kat). Kitap okunurken seçilen hız yalnızca o kitapta kalır.
- Okuma sesi: otomatik (kitabın diline göre) ya da telefondaki seslerden biri
- Cümleler arasında bekleme süresi
- Duraklattıktan sonra cümlenin başından sürme
- Dolaşma şekli: cümle, paragraf, sayfa, bölüm, yer işareti, 15, 30 veya 60 saniye

**Dosyaya özel ayarlar**
- Oynatmayla ilgili her ayar tek bir dosya için ayrıca seçilebilir; seçilmeyenler genel ayarı izler. Hem oynatıcıdan hem dosyanın eylemlerinden açılır.
- Tema, vurgu rengi, duyuru miktarı ve geçici dosyaların süresi bütün uygulamaya aittir, dosyaya özel olmaz.
- Yeni eklenen her oynatma ayarı dosyaya özel de yapılabilmeli (`PlaybackSettings`, `FileSettings`). Biri unutulursa testler uyarır.

**Kilit**
- Klasörler ve çalma listeleri tek tek kilitlenir; Face ID, Touch ID ya da iPhone parolasıyla açılır. Bir kez açınca hepsi açılır, FePlay arka plana geçince ya da bir klasörün veya listenin "Şimdi Kilitle" eylemi seçilince hepsi yeniden kilitlenir.
- Kilitli klasörün dosyaları aramada ve çalma listelerinde de gizlenir. Kilitli listenin dosyaları Kaydedilenler'de görünmeye devam eder.
- Kilit, telefonu eline alan birinden gizler; dosyaları şifrelemez. Yedek alırken kimlik sorulur, ama yedeğin kendisi kilitli değildir. Çalan dosyanın adı oynatıcıda ve kilit ekranında görünür.

**Erişilebilirlik**
- Duyuru miktarı
- Zaman çubuğunun VoiceOver adım büyüklüğü
- Titreşimli geri bildirim

**Görünüm ve depolama**
- Tema ve vurgu rengi
- Kullanılan alan, geçici dosyaları temizleme
- Yedekleme

## 10. Riskler

- **Paylaşım eklentisi telefonda çalışmazsa:** AltStore'un kaynak koduna göre eklenti ile uygulama arasındaki ortak alan destekleniyor, ve 23 Aralık 2026'da telefonda çalıştığı görüldü. İleride bozulursa "Uygulamada aç" yolu kalır; Fotoğraflar için uygulama içi seçici kullanılır.
- **Kurulum aracı bir gün çalışmaz olursa:** LocalDevVPN'de olduğu gibi bu araçlar ansızın kaldırılabiliyor. Büyük iOS güncellemelerini hemen kurma. Yedek yollar bölüm 3'te, kalıcı çözüm ücretli hesap.
- **Mac'siz hata ayıklama daha yavaş:** Otomatik testler, GitHub'daki ekran görüntüleri ve uygulama içinden paylaşılabilen bir hata kaydıyla telafi edilecek.
- **VLCKit uygulamanın boyutunu büyütür:** Bu yüzden sona bırakıldı. Eski telefonlara ait parçaları derlemede atılıyor.
- **VLCKit'in iç yapısına bağlı bir çözüm var:** VLC'nin her duraklatmada ses oturumunu kapatması VoiceOver'ı kesebildiği için önleniyor (`VLCRuntime.swift`). VLCKit güncellenirse testler bunun hâlâ çalıştığını denetler.

## 11. Teknik notlar

- Kitapta konumlar sabit bir okuma hızına göre saniyeyle saklanır (`Book.charactersPerSecond`). Bu sayı değiştirilmemeli; değişirse eski yer işaretleri ve kalınan yerler kayar. Ekranda gösterilen süre bunun `PlayerController.timeScale` ile çarpılmış hâlidir; seçilen hıza, cümle aralarındaki beklemeye ve sesin okudukça ölçülen gerçek hızına (`ReadingPace`) uyar.
- iOS'un ses motoru en az 0,5, en çok 4 kat hızla okur. Bunun dışında cümlenin sesi önce ürettirilir, sonra perdesi korunarak hızlandırılır ya da yavaşlatılır (`StretchedSpeaker`). Bir ses buna uygun değilse en yakın hızda kalır ve nedeni ekranda söylenir.
- Voice Dream'de yerler, kitabın düz yazısındaki (`AbsoluteText.txt`) harf sırasıdır. FePlay aynı kitabın yazısını biraz farklı çıkardığı için yer, çevresindeki sözler aranarak bulunur (`TextAlignment`).
- iOS'un ses motoru bazen hata vermeden susar. `BookEngine` ses gelmediğini fark edince motoru yeniler ve kalınan sözcükten sürdürür; üç denemede de olmazsa durup söyler.
- Kitap okunurken sessiz bir kayıt da döner (`SystemSpeaker`); yoksa iOS, cümle aralarında uygulamayı uyutabilir.
- IPA tamamen imzasız bırakılmamalı. AltStore ve SideStore, App Groups bilgisini uygulamanın imzasındaki yetkilerden okuyor; GitHub'da geçici (ad-hoc) imza ile yetkiler hem uygulamaya hem eklentiye gömülmeli.
- İki araç da uygulama grubunun adının sonuna ekip kimliğini ekliyor. Gerçek ad, uygulamadaki `embedded.mobileprovision` dosyasından okunuyor (`Shared/SigningProfile.swift`).
- Kurulum aracı eklentileri tutup tutmayacağını sorarsa eklenti tutulmalı.
- `project.yml` ve kodda gerçek ad, e-posta veya Apple ekip kimliği bulunmamalı.

## 12. Kaynaklar

- [AltStore Classic, Windows kurulumu](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)
- [AltServer sürüm notları](https://faq.altstore.io/release-notes/altserver)
- [LocalDevVPN'in kaldırılması](https://github.com/SideStore/SideStore/issues/1826)
- [SideStore'un WireGuard yöntemi](https://docs.sidestore.io/docs/advanced/alternative)
- [Sideloadly](https://sideloadly.io/faq.html)
- [SideStore: iOS 27.3 iPad yenileme kaydı](https://github.com/SideStore/SideStore/issues/1847)
- [SideStore: iOS 27 Kestirmeler hatası](https://github.com/SideStore/SideStore/issues/1584)
- [iloader sürümleri](https://github.com/nab138/iloader/releases)
- [GitHub Actions ücretlendirmesi](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
- [GitHub Mac makinesi fiyatları](https://docs.github.com/en/billing/reference/actions-runner-pricing)
- [GitHub macOS 26 makinesinin içeriği](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)
- [Apple: üyelik karşılaştırması](https://developer.apple.com/support/compare-memberships/)
- [Apple: hesaba göre desteklenen yetenekler](https://developer.apple.com/help/account/reference/supported-capabilities-ios)
- [Apple: geliştirici programına kayıt](https://developer.apple.com/programs/enroll/)
- [Apple: TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
- [Apple forumu: paylaşım eklentisinden uygulama açma](https://developer.apple.com/forums/thread/776488)
- [SideStore gereksinimleri](https://docs.sidestore.io/docs/installation/prerequisites)
- [SideStore sık sorulan sorular](https://docs.sidestore.io/docs/faq)
- [SideStore kaynak kodu](https://github.com/SideStore/SideStore)
- [Kestirmeler ile yenileme rehberi (topluluk)](https://ifixzone.net/fix-sidestore-auto-refresh-shortcut-sidestore-url/)
- [iOS Hub sorun listesi (topluluk)](https://caseycz.github.io/iOS-Hub/guide.html)
- [AltServer](https://faq.altstore.io/altstore-classic/altserver)
- [VLCKit](https://code.videolan.org/videolan/VLCKit)
