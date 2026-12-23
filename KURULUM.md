# FePlay'i iPhone'a kurma

iPhone 16 Plus ve iOS 27.3 için hazırlandı (23 Aralık 2026). SideStore'un iOS 27.3'teki durumu hızlı değişiyor; bir adım farklı görünürse ekranda yazanı bana söyle.

Önce GitHub'daki derlemenin bitmiş ve "Deneme sürümü" bağlantısının hazır olması gerekir.

## Bölüm 1: Bilgisayarda hazırlık

1. iTunes'u kur: Microsoft Store'dan veya Apple'ın sitesinden.
2. iloader'ı kur: https://github.com/nab138/iloader/releases adresinden en son sürümün MSI dosyası.

## Bölüm 2: iPhone'da hazırlık

1. Telefonda ekran kilidi parolası olmalı.
2. App Store'dan LocalDevVPN'i yükle.
3. LocalDevVPN'i açıp Connect düğmesine bas. VPN izni sorulursa izin ver.
4. Telefonu Wi-Fi'a bağla.

## Bölüm 3: SideStore'u kurma

1. iPhone'u kabloyla bilgisayara bağla. Telefon sorarsa "Güven" de.
2. iloader'ı aç, Apple hesabınla giriş yap ve telefonunu seç. Şifreni yalnızca sen gir; bana yazma.
3. "Install SideStore" seçeneklerinden birini seç: önce Stable, sorun çıkarsa Nightly.
4. Giriş hatası alırsan iloader'daki "Reset Anisette State" seçeneğini kullanıp yeniden dene.
5. iPhone'da Ayarlar, Genel, VPN ve Aygıt Yönetimi yolunu izle. Apple hesabını seçip "Güven" de.
6. Ayarlar, Gizlilik ve Güvenlik, Geliştirici Modu'nu aç. Telefon yeniden başlar.
7. LocalDevVPN bağlıyken SideStore'u aç ve aynı Apple hesabıyla giriş yap.
8. My Apps sekmesinde SideStore'un yanındaki gün sayacına basıp yenilemeyi dene.

## Bölüm 4: FePlay'i kurma

1. iPhone'da deponun "Deneme sürümü" sayfasından FePlay.ipa dosyasını indir.
2. LocalDevVPN bağlıyken SideStore'da My Apps sekmesini aç, artı düğmesine bas ve dosyayı seç.
3. Uygulama eklentileri (App Extensions) sorulursa **eklentiyi tut**. Kaldırırsan FePlay paylaşım menüsünde görünmez.

## Bölüm 5: Deneme

1. FePlay'i aç. "Kurulum denetimi" bölümünde "Paylaşım alanı, Çalışıyor" yazmalı.
2. Dosyalar uygulamasında bir ses dosyasını paylaş ve FePlay'i seç. Listede yoksa "Daha Fazla" düğmesine bak.
3. "Dosya eklendi" mesajından sonra Bitti'ye bas, FePlay'i aç. Dosya Gelenler'de adı ve süresiyle görünmeli.
4. Aynısını Fotoğraflar'dan bir videoyla dene.
5. VoiceOver ile bir dosyanın üzerindeyken yukarı veya aşağı kaydırarak "Sil" eylemini bul.

Bu sürüm dosyaları henüz oynatmıyor. Oynatıcı Aşama 1'de geliyor.

## Bölüm 6: Otomatik yenileme

Kestirmeler uygulamasında Otomasyon sekmesinden, her gün belirli bir saatte ve sormadan çalışacak bir otomasyon oluştur. Eylemler sırayla:

1. LocalDevVPN'i başlat.
2. URL aç: `sidestore://`
3. 10 saniye bekle.
4. SideStore'un "Refresh All Apps" eylemi.
5. 30 saniye bekle.
6. LocalDevVPN'i durdur.

İkinci adım önemli: iOS 27'de SideStore kapalıyken yenileme "You are not signed in" hatası verebiliyor. Telefon kilitliyken uygulama açılamayacağı için telefonu kullandığın bir saat seç.

Çalıştığını SideStore'daki gün sayacından anlarsın. İlk hafta sayacı ara sıra kontrol et.

## Kaynaklar

- SideStore gereksinimleri: https://docs.sidestore.io/docs/installation/prerequisites
- SideStore kurulumu: https://docs.sidestore.io/docs/installation/install
- iOS 27 yenileme hatası kaydı: https://github.com/SideStore/SideStore/issues/1584
- Kestirmeler ile yenileme: https://ifixzone.net/fix-sidestore-auto-refresh-shortcut-sidestore-url/
