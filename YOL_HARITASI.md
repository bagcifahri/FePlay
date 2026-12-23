# FePlay: Yol Haritası

Hazırlanma tarihi: 23 Aralık 2026. Hedef telefon: iPhone 16 Plus, iOS 27.3.

## 1. Hedef

iPhone'da yüklü ses ve video dosyalarını oynatan, VoiceOver ile eksiksiz kullanılabilen ve görsel olarak da özenli bir uygulama.

## 2. Mac olmadan nasıl çalışacağız?

1. Kod bu bilgisayarda yazılır ve GitHub'a gönderilir.
2. Depodaki `.github/workflows/build.yml` dosyası, GitHub'ın Mac'inde derlemeyi başlatır. Depoya eklenmesi gereken "ayrı dosya" budur.
3. GitHub testleri çalıştırır, ekran görüntüleri alır ve kurulabilir bir IPA dosyası üretir.
4. IPA, iPhone'daki SideStore ile senin Apple hesabınla imzalanıp kurulur. Apple şifren GitHub'a hiç girilmez.

Xcode proje dosyasını elle düzenlememek için XcodeGen kullanacağız: proje ayarları okunabilir bir `project.yml` dosyasında duracak, asıl proje dosyasını GitHub üretecek.

### Maliyet

- Herkese açık depo: Standart Mac makineleri ücretsiz ve sınırsız.
- Özel depo: Ayda 12 dolarlık ücretsiz kullanım var. Mac'in dakikası 0,062 dolar olduğu için bu yaklaşık 193 dakika eder.
- Öneri: Herkese açık depo. Kod görünür olur, ama içine kişisel bilgi veya şifre koymayacağız.

## 3. İmzalama ve 7 gün konusu

### Ücretsiz Apple hesabının sınırları

- Kurulan uygulamanın izni 7 günde dolar. Dolunca uygulama, izin yenilenene kadar açılmaz.
- Aynı anda en fazla 3 uygulama kurulabilir. SideStore da bu sayıya dahildir.
- 7 günlük sürede en fazla 10 uygulama kimliği kullanılabilir. Paylaşım menüsü eklentisi de bir kimlik harcar, yani uygulamamız toplam 2 kimlik kullanır.
- İhtiyacımız olan iki yetenek ücretsiz hesapta var: arka planda çalma (Background Modes) ve eklentiyle dosya paylaşma (App Groups).
- iCloud, anlık bildirim (push) ve Siri yeteneği ücretsiz hesapta yok. Plan bunlara dayanmıyor.

### Seçilen yol: SideStore

- İlk kurulumda bir kez bilgisayar gerekir: Windows'a iTunes ve iloader kurulur, iPhone kabloyla bağlanır.
- Sonraki yenilemeler telefonda yapılır. Wi-Fi ve LocalDevVPN uygulamasının açık olması gerekir. LocalDevVPN trafiği uzak bir sunucuya göndermez.
- Telefonda ekran kilidi parolası ve Geliştirici Modu açık olmalıdır.
- iPhone güncellemesinden sonra bilgisayarla yeniden eşleştirme gerekebilir.

### Yenilemeyi otomatikleştirme

SideStore arka planda kendisi de yenilemeyi dener. Buna ek olarak Kestirmeler uygulamasında her gün çalışan bir otomasyon kurulur. Adımları `KURULUM.md` dosyasında.

Bu yöntem topluluk rehberlerine dayanıyor ve garantisi yok. iOS 27'de, SideStore kapalıyken "giriş yapılmadı" hatası verdiği bildirildi; bu yüzden otomasyon önce SideStore'u açacak.

**Plandan çıkarılan özellik:** Uygulamanın içinde "iznin bitmesine kalan gün" sayacı ve buna bağlı hatırlatma. SideStore yenileme yaparken uygulamanın içindeki izin dosyasını değiştirmiyor. Sayaç ilk yenilemeden sonra yanlış bilgi verirdi. Doğru süre SideStore'daki sayaçtadır.

### iOS 27.3 durumu (23 Aralık 2026)

- SideStore için iOS 27.3'e özel resmi bir uyumluluk açıklaması bulunamadı.
- Bir kullanıcı iPad'de 27.3 ile yenileme yapamadığını, aynı ayarlarla iPhone'da sorun olmadığını bildirdi.
- Kasım sonundan beri Apple hesabıyla giriş hataları bildiriliyor. iloader 2.4.3 ve sonrası bunun için düzeltmeler içeriyor.

### Yedek yol: AltStore Classic

Yenileme için bilgisayarda AltServer'ın açık, telefonun da aynı Wi-Fi ağında (veya USB ile bağlı) olması gerekir. SideStore sorun çıkarırsa bunu deneriz, ama iOS 27.3 ile çalıştığını doğrulayan bir kaynak da bulunamadı.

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
- İkinci oynatma motoru: VLCKit. MKV, AVI, WebM, OGG ve WMA gibi türler için Faz 6'da eklenir. Kararlı sürümü 3.7.5; 4.0 henüz beta.
- Motorlar ortak bir arayüzün arkasında duracak. Böylece ikinci motor eklenirken ekranlar yeniden yazılmayacak.

## 5. Dosyalar nasıl davranacak?

- Dosyalar uygulamasından açılan: Kopyalanmadan, bulunduğu yerden oynatılır. Son Açılanlar'da görünür.
- Fotoğraflar'dan seçilen: iOS geçici bir kopya verir. Büyük videolarda hazırlık sürebilir; ilerleme gösterilir ve VoiceOver ile duyurulur.
- Paylaşım menüsünden gelen: Uygulamanın Gelenler bölümüne düşer.
- Kaydedilenlere Ekle: Oynatıcı ekranındaki düğme. Dosya ancak buna basınca uygulamanın içinde kalıcı olarak saklanır. Zaten kayıtlıysa düğme "Kaydedildi" der.
- Kaydedilmeyen geçici kopyalar, yer kaplamasın diye bir süre sonra temizlenir. Süre ayarlardan değiştirilebilir.

### Paylaşım menüsünde bilmen gereken kısıt

Apple, paylaşım eklentilerinin ana uygulamayı kendiliğinden açmasına resmi olarak izin vermiyor. İki yolu birlikte kullanacağız:

- "Uygulamada aç" seçeneği: Desteklenen yerlerde (örneğin Dosyalar) dosyayı doğrudan oynatıcıda açar.
- Paylaşım eklentisi: Fotoğraflar dahil her yerde görünür. Dosyayı Gelenler'e ekler, "Eklendi" der; uygulamayı açtığında dosya hazır olur.

## 6. Ekranlar

1. **Kitaplık:** Kaydedilenler, Son Açılanlar, Gelenler. Arama, sıralama, klasörler, dosya ekleme düğmesi.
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
- Yer işaretleri arasında rotorla gezilebilecek.
- VoiceOver açıkken video kontrolleri kendiliğinden kaybolmayacak.
- Gereksiz duyuru yapılmayacak; duyuruların miktarı ayarlanabilecek.
- Büyük yazı tipi, yüksek kontrast ve hareketi azaltma ayarlarına uyulacak.
- GitHub her derlemede Apple'ın otomatik erişilebilirlik denetimini çalıştıracak. Bu denetim gerçek kullanımın yerini tutmaz; her fazın sonunda telefonda deneme şart.

## 8. Fazlar

### Faz 0: Altyapı ve kurulum denemesi

En riskli kısım bu olduğu için en başta. Uygulama neredeyse boş olacak, ama zincirin tamamı denenecek.

- GitHub deposu, `project.yml`, derleme dosyası, testler
- Basit bir ekran ve paylaşım eklentisinin iskeleti
- SideStore kurulumu ve Kestirmeler otomasyonu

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
- Gelenler bölümü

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

- VLCKit ile MKV, AVI, WebM, OGG ve WMA desteği
- Altyazı dosyaları ve ses parçası seçimi
- Ekolayzer ve konuşma sesini güçlendirme
- Çalma listeleri
- Kestirmeler eylemleri, ana ekran araç takımı (araç takımı bir uygulama kimliği daha harcar)

## 9. Ayarlar listesi

**Oynatma**
- İleri sarma süresi ve geri sarma süresi, ayrı ayrı: 5, 10, 15, 30, 45, 60 saniye veya özel
- Önceki ve sonraki düğmelerinin görevi: dosya değiştir, sar veya yer işaretine git
- Önceki düğmesi, dosyanın ortasındayken: başa dön veya doğrudan önceki dosyaya geç
- Kulaklık ve kilit ekranı düğmelerinin görevi, uygulama içinden bağımsız
- Varsayılan hız ve hız adımı
- Dosya bitince: dur, sonrakine geç veya tekrarla
- Kaldığı yerden devam: her zaman, yalnızca uzun dosyalarda veya hiç
- Duraklatmadan sonra devam ederken birkaç saniye geri sarma
- Video arka plana geçince sesi sürdürme

**Erişilebilirlik**
- Duyuru miktarı
- Zaman çubuğunun VoiceOver adım büyüklüğü
- Titreşimli geri bildirim

**Görünüm ve depolama**
- Tema ve vurgu rengi
- Kullanılan alan, geçici dosyaları temizleme
- Yedekleme

## 10. Riskler

- **Paylaşım eklentisi SideStore ile çalışmazsa:** SideStore'un kaynak koduna göre eklenti ile uygulama arasındaki ortak alan destekleniyor, ama telefonda henüz denemedik. Faz 0'da denenecek. Olmazsa "Uygulamada aç" yolu kalır; Fotoğraflar için uygulama içi seçici kullanılır.
- **SideStore bir iOS güncellemesiyle bozulursa:** Büyük iOS güncellemelerini hemen kurma. Yedek yol AltStore Classic, kalıcı çözüm ücretli hesap.
- **Mac'siz hata ayıklama daha yavaş:** Otomatik testler, GitHub'daki ekran görüntüleri ve uygulama içinden paylaşılabilen bir hata kaydıyla telafi edilecek.
- **VLCKit uygulamanın boyutunu büyütür:** Bu yüzden sona bırakıldı.

## 11. Teknik notlar

- IPA tamamen imzasız bırakılmamalı. SideStore, App Groups bilgisini uygulamanın imzasındaki yetkilerden okuyor; GitHub'da geçici (ad-hoc) imza ile yetkiler hem uygulamaya hem eklentiye gömülmeli.
- SideStore uygulama grubunun adının sonuna ekip kimliğini ekliyor. Gerçek ad, uygulamadaki `embedded.mobileprovision` dosyasından okunuyor (`Shared/SigningProfile.swift`). AltStore'un `ALTAppGroups` anahtarını SideStore yazmıyor.
- SideStore kurulumda eklentileri tutup tutmayacağını sorarsa eklenti tutulmalı.
- `project.yml` ve kodda gerçek ad, e-posta veya Apple ekip kimliği bulunmamalı.

## 12. Kaynaklar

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
