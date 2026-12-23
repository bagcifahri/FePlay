# FePlay'i iPhone'a kurma

iPhone 16 Plus ve iOS 27.3 için hazırlandı (23 Aralık 2026). Bir adım farklı görünürse ekranda yazanı bana söyle.

**Neden SideStore değil?** SideStore'un ihtiyaç duyduğu LocalDevVPN, Aralık 2026'da App Store'dan kaldırıldı. Bu yalnızca Türkiye'ye özgü değil. Onun yerine AltStore Classic kullanıyoruz: telefonda VPN gerekmiyor, ama yenileme için bilgisayarın açık ve aynı Wi-Fi ağında olması gerekiyor.

LocalDevVPN'i App Store dışındaki sitelerden indirme.

## Bölüm 1: Bilgisayarda hazırlık

1. iTunes: Bu bilgisayarda Microsoft Store sürümü zaten kurulu.
2. AltServer'ı indir: https://cdn.altstore.io/file/altstore/altinstaller.zip
3. Zip dosyasını aç ve içindeki Setup.exe dosyasını çalıştır.
4. Başlat menüsünde "AltServer" yaz ve "Yönetici olarak çalıştır" seçeneğini kullan.
5. Windows güvenlik duvarı sorarsa özel ağlara izin ver. İzin vermezsen Wi-Fi ile yenileme çalışmaz.

AltServer bir pencere açmaz, bildirim alanında simge olarak durur. Klavyeyle ulaşmak için Windows ve B tuşlarına birlikte bas, ok tuşlarıyla AltServer'ı bul ve Enter'a bas. Simge görünmüyorsa "Gizli simgeleri göster" düğmesinin içindedir.

## Bölüm 2: Telefonu bağlama

1. Telefonu ve bilgisayarı aynı Wi-Fi ağına bağla.
2. Telefonun kilidini aç, kabloyla bilgisayara bağla. Sorarsa "Güven" de.
3. iTunes'u aç ve Apple hesabınla giriş yap.
4. iTunes'ta telefonunu seç, Özet bölümünde Wi-Fi üzerinden eşzamanlama seçeneğini işaretle ve uygula.

## Bölüm 3: AltStore'u kurma

1. AltServer simgesinin menüsünden "Install AltStore" seçeneğini, ardından telefonunu seç.
2. Apple hesabını ve şifreni gir. Şifreni yalnızca sen gir, bana yazma. AltStore, bilgilerin yalnızca Apple'a gönderildiğini belirtiyor.
3. "AltStore yüklendi" bildirimini bekle. Telefonda görünmezse telefonu yeniden başlat.
4. Telefonda Ayarlar, Genel, VPN ve Aygıt Yönetimi yolunu izle. Apple hesabını seçip "Güven" de.
5. Ayarlar, Gizlilik ve Güvenlik, Geliştirici Modu'nu aç. Telefon yeniden başlar.

## Bölüm 4: FePlay'i kurma

1. AltServer bilgisayarda çalışıyor, telefon da aynı Wi-Fi'da veya kabloyla bağlı olsun.
2. Telefonda FePlay.ipa dosyasını indir: https://github.com/bagcifahri/FePlay/releases/download/deneme/FePlay.ipa
3. AltStore'u aç, My Apps sekmesine geç, sol üstteki artı düğmesine bas ve dosyayı seç.
4. Apple hesabı sorulursa aynı hesapla giriş yap.
5. Uygulama eklentileri (App Extensions) sorulursa **eklentiyi tut**. Kaldırırsan FePlay paylaşım menüsünde görünmez.

## Bölüm 5: Deneme

1. FePlay'i aç. "Kurulum denetimi" bölümünde "Paylaşım alanı, Çalışıyor" yazmalı.
2. Dosyalar uygulamasında bir ses dosyasını paylaş ve FePlay'i seç. Listede yoksa "Daha Fazla" düğmesine bak.
3. "Dosya eklendi" mesajından sonra Bitti'ye bas, FePlay'i aç. Dosya Gelenler'de adı ve süresiyle görünmeli.
4. Aynısını Fotoğraflar'dan bir videoyla dene.
5. VoiceOver ile bir dosyanın üzerindeyken yukarı veya aşağı kaydırarak "Sil" eylemini bul.

Bu sürüm dosyaları henüz oynatmıyor. Oynatıcı Aşama 1'de geliyor.

## Bölüm 6: 7 günlük izni yenileme

- **Otomatik:** AltStore ayarlarında "Background Refresh" açık olsun. AltStore hafta boyunca yenilemeyi kendisi dener. Bunun için AltServer çalışıyor ve telefon aynı Wi-Fi'da olmalı. AltServer'ı Windows ile birlikte açılacak şekilde ayarla.
- **Elle:** AltStore'da My Apps sekmesinde "Refresh All" düğmesine bas.
- **Kestirmeler ile (isteğe bağlı):** AltStore ayarlarındaki "Add to Siri" seçeneğiyle oluşan kestirmeyi her gün çalışan bir otomasyona ekleyebilirsin.
- **AltStore'un süresi dolarsa:** Silme. AltServer'dan "Install AltStore" seçeneğini yeniden kullan.

## Sorun çıkarsa

- **"Could not find AltServer":** AltServer'ın çalıştığını, iki cihazın aynı ağda olduğunu ve güvenlik duvarı iznini kontrol et. En kesin çözüm telefonu kabloyla bağlamak.
- **Telefon AltServer'da görünmüyor:** iTunes'u aç, telefonun kilidini aç ve yeniden "Güven" de.
- **iTunes ile ilgili hata:** AltStore'un kurulum sayfası Microsoft Store sürümünü öneriyor, sorun giderme sayfası ise Apple'ın sitesindeki sürümü. Şimdilik değiştirme, önce hatayı bana yaz.

## Kaynaklar

- AltStore Windows kurulumu: https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows
- AltServer: https://faq.altstore.io/altstore-classic/altserver
- Sorun giderme: https://faq.altstore.io/altstore-classic/troubleshooting-guide
- LocalDevVPN'in kaldırılması: https://github.com/SideStore/SideStore/issues/1826
