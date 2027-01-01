# FePlay'i iPhone'a kurma

iPhone 16 Plus ve iOS 27.3 için hazırlandı (23 Aralık 2026). Bir adım farklı görünürse ekranda yazanı bana söyle.

**Neden SideStore değil?** SideStore'un ihtiyaç duyduğu LocalDevVPN, Aralık 2026'da App Store'dan kaldırıldı. Bu yalnızca Türkiye'ye özgü değil. Onun yerine AltStore Classic kullanıyoruz: telefonda VPN gerekmiyor, ama yenileme için telefonun ara sıra bilgisayara bağlanması gerekiyor. Ortak Wi-Fi şart değil; kablo veya telefonun internet paylaşımı yeterli.

LocalDevVPN'i App Store dışındaki sitelerden indirme.

## Bölüm 1: Bilgisayarda hazırlık

1. iTunes: Bu bilgisayarda Microsoft Store sürümü zaten kurulu.
2. AltServer'ı indir: https://cdn.altstore.io/file/altstore/altinstaller.zip
3. Zip dosyasını aç ve içindeki Setup.exe dosyasını çalıştır.
4. Başlat menüsünde "AltServer" yaz ve "Yönetici olarak çalıştır" seçeneğini kullan.
5. Windows güvenlik duvarı sorarsa özel ağlara izin ver. İzin vermezsen kablosuz yenileme çalışmaz.

AltServer bir pencere açmaz, bildirim alanında simge olarak durur. Klavyeyle ulaşmak için Windows ve B tuşlarına birlikte bas, ok tuşlarıyla AltServer'ı bul ve Enter'a bas. Simge görünmüyorsa "Gizli simgeleri göster" düğmesinin içindedir.

## Bölüm 2: Telefonu bağlama

1. Bilgisayarı internete bağla. Telefonunun Kişisel Erişim Noktası olabilir.
2. Telefonun kilidini aç, kabloyla bilgisayara bağla. Sorarsa "Güven" de.
3. iTunes'u aç ve Apple hesabınla giriş yap.
4. iTunes'ta telefonunu seç, Özet bölümünde Wi-Fi üzerinden eşzamanlama seçeneğini işaretle ve uygula. Bu yalnızca kablosuz yenileme için gerekli; hep kablo kullanacaksan atlayabilirsin.

## Bölüm 3: AltStore'u kurma

1. AltServer simgesinin menüsünden "Install AltStore" seçeneğini, ardından telefonunu seç.
2. Apple hesabını ve şifreni gir. Şifreni yalnızca sen gir, bana yazma. AltStore, bilgilerin yalnızca Apple'a gönderildiğini belirtiyor.
3. "AltStore yüklendi" bildirimini bekle. Telefonda görünmezse telefonu yeniden başlat.
4. Telefonda Ayarlar, Genel, VPN ve Aygıt Yönetimi yolunu izle. Apple hesabını seçip "Güven" de.
5. Ayarlar, Gizlilik ve Güvenlik, Geliştirici Modu'nu aç. Telefon yeniden başlar.

## Bölüm 4: FePlay'i kurma

1. AltServer bilgisayarda çalışıyor, telefon da kabloyla bağlı olsun.
2. Telefonda FePlay.ipa dosyasını indir: https://github.com/bagcifahri/FePlay/releases/download/deneme/FePlay.ipa
3. AltStore'u aç, My Apps sekmesine geç, sol üstteki artı düğmesine bas ve dosyayı seç.
4. Apple hesabı sorulursa aynı hesapla giriş yap.
5. Uygulama eklentileri (App Extensions) sorulursa **eklentiyi tut**. Kaldırırsan FePlay paylaşım menüsünde görünmez.

## Bölüm 5: Deneme

1. FePlay'i aç. Ayarlar sekmesinin en altında, "Hakkında" bölümünde "Paylaşım alanı, Çalışıyor" yazmalı.
2. Dosyalar uygulamasında bir ses dosyasını paylaş ve FePlay'i seç. Listede yoksa "Daha Fazla" düğmesine bak.
3. "Dosya eklendi" mesajından sonra Bitti'ye bas, FePlay'i aç. Dosya Kaydedilenler'de adı ve süresiyle görünmeli.
4. Aynısını Fotoğraflar'dan bir videoyla dene.
5. VoiceOver ile bir dosyanın üzerindeyken yukarı veya aşağı kaydırarak "Sil" eylemini bul.
6. Dosyaya çift dokunarak oynatıcıyı aç. İki parmakla çift dokunmak çalar veya duraklatır, iki parmakla Z çizmek oynatıcıyı küçültür.
7. Son Açılanlar sekmesinde "Dosya aç" ile bir dosya aç ve oynatıcıda "Kaydedilenlere ekle" düğmesine bas. Dosya Kaydedilenler sekmesinde görünmeli.
8. Dosyalar'da birkaç dosyayı birlikte seçip FePlay ile paylaş. Kaç dosyanın eklendiği söylenmeli.
9. Dosyalar'da bir ses dosyasını FePlay ile paylaş ve çıkan pencerede "Şimdi Oynat"a bas. Dosya oynatıcıda başlamalı.
10. Dosyalar'da bir ses dosyasına çift dokunup basılı tut, "Birlikte Aç"tan FePlay'i seç. Dosya Kaydedilenler'e eklenmeden açılmalı ve Son Açılanlar'da görünmeli.
11. Bir videoda "Küçük pencerede izle"ye bas ve ana ekrana dön. Video küçük pencerede sürmeli.
12. Ayarlar'da "Dosyalarla Birlikte Yedekle"ye bas ve yer olarak iCloud Drive'ı ya da iPhone'umda bölümünü seç. FePlay'i telefondan silmek bu yedeği silmez.
13. Varsa bir MKV, AVI, WebM, OGG veya WMA dosyası aç. Ekranı kilitle, kilit ekranından duraklatıp sürdür. VoiceOver kesilmemeli.
14. Listeler sekmesinde "Yeni Liste"ye bas, ad ver ve "Dosya Ekle" ile Kaydedilenler'den dosya seç. "Oynat" listeyi baştan başlatır.
15. Oynatıcıda "Ekolayzer"e bas ve çalarken hazır ayarları değiştir. Ses hemen değişmeli, kesilmemeli.
16. VoiceOver açıkken zaman çubuğuna çift dokunup basılı tut, parmağını kaydır ve bırak. Oynatma bıraktığın yere gitmeli ve yeni konum söylenmeli.
17. Bir dosyanın Eylemler listesinden "Dosyaya Özel Ayarlar"ı seç ve ileri sarma süresini değiştir. O dosyada yeni süre, diğerlerinde eskisi geçerli olmalı. Aynı ekran oynatıcıda "Bu dosyanın ayarları" düğmesiyle açılır.
18. Oynatıcıda ekolayzeri aç, "Yalnızca bu dosyada"yı açıp hazır bir ayar seç. Sonraki dosyaya geçince ses genel ayara dönmeli.
19. Kaydedilenler'de bir klasörün Eylemler listesinden "Kilitle"yi seç. İlk seferde iOS, FePlay'in Face ID kullanmasına izin isteyebilir. Klasör "Kilitli klasör" diye okunmalı ve açılırken Face ID istemeli. FePlay'den çıkıp dönünce yeniden kilitlenmeli. Kilidi açıkken Eylemler listesindeki "Şimdi Kilitle" de, FePlay'den çıkmadan kilitlemeli.
20. Aynısını Listeler sekmesinde bir çalma listesiyle dene. "Kilidi Kaldır" kilidi tamamen kaldırır.
21. Başka bir uygulamadan FePlay ile dosya paylaş. "Dosya eklendi"den sonra "Nereye eklensin?" bölümünden klasör veya çalma listesi seç, Bitti'ye bas ve FePlay'i aç. Dosya seçtiğin yerde olmalı. Yer seçmezsen Kaydedilenler'in ana listesinde olmalı.
22. Bir dosyayı biraz dinleyip oynatıcıyı küçült. Listede dosyanın adından sonra kaldığın yer, toplam süre ve yüzde okunmalı.
23. Bir dosyanın Eylemler listesinden "Dosya Bilgisi"ni seç. Tür, format, büyüklük ve diğer bilgiler orada olmalı.
24. Kaydedilenler'den bir dosya çalarken oynatıcıda "Sil"e bas ve onayla. Oynatıcı kapanmadan sıradaki dosyaya geçmeli.
25. Bir PDF, EPUB, Word veya metin dosyasını FePlay ile paylaş ya da "Dosya aç" ile seç. Oynatıcı açılınca kitap okunmaya başlamalı.
26. Kitapta "Dolaşma şekli"nin üzerinde tek parmakla yukarı veya aşağı kaydır: cümle, paragraf, sayfa gibi seçenekler değişmeli. Sonra "Duraklat"ın üzerinde yukarı veya aşağı kaydır: kitap seçtiğin şekilde ileri veya geri gitmeli.
27. "Konum"un üzerinde yukarı veya aşağı kaydır. Her kaydırışta yüzde 5 ilerlemeli ya da geri gitmeli.
28. "Belgede ara"ya bas, bir söz yaz ve klavyede Ara'ya bas. Bir sonuca çift dokununca kitap oradan sürmeli.
29. Ayarlar sekmesinde "Kitap okuma" bölümünden okuma sesini ve cümleler arasındaki bekleme süresini değiştir. Ekranı kilitle; okuma sürmeli, kilit ekranındaki düğmeler çalışmalı.
30. Kitap okunurken "Hız" düğmesinden 5 veya 6 katı seç. Her hızın yanında dakikada kaç kelime okunduğu söylenmeli, kalan süre hıza göre kısalmalı. Başka bir kitap açınca hız, Ayarlar'daki "Standart okuma hızı" olmalı.
31. Kitapta "Sayfaya git"e bas, açılan sayısal klavyeyle bir sayfa numarası yaz ve "Sayfaya git"e çift dokun. Kitap o sayfadan sürmeli.
32. Kitapta "Bölümler"e bas. Her bölümün adı, sayfası ve yüzdesi okunmalı. "Bölüm ara"ya bir söz yaz, sonra bir bölüme çift dokun; kitap oradan sürmeli.
33. Ses, video ve kitapta "Hız" düğmesinden 0,25 katı seç.
34. Ayarlar sekmesinde "Voice Dream'den Kitap Aktar" düğmesine bas, "Klasörü Seç"ten iCloud Drive'daki Voice Dream klasörünün içindeki Library klasörünü aç. Kitaplar Kaydedilenler'de Voice Dream klasörüne, kaldığın yerlerle eklenmeli.

## Bölüm 6: 7 günlük izni yenileme

Ortak Wi-Fi yoksa iki yol var. Haftada bir kez, süre dolmadan yapmak yeterli; 5 veya 6 günde bir yaparsan payın kalır.

- **Kabloyla (en güvenilir):** Bilgisayar internete bağlı ve AltServer açıkken telefonu kabloyla bağla. AltStore'da My Apps sekmesinde "Refresh All" düğmesine bas.
- **Telefonun internet paylaşımıyla:** Bilgisayar telefonunun Kişisel Erişim Noktası'na bağlıyken ikisi aynı ağda sayılır. AltServer açıksa yine "Refresh All" düğmesine bas. Bulamazsa Windows'ta bu ağın türünü "Özel ağ" yap veya kablo kullan.
- **Kendiliğinden:** AltStore ayarlarında "Background Refresh" açık olsun. Yukarıdaki bağlantılardan biri varken ve AltServer çalışırken AltStore yenilemeyi kendisi de dener. AltServer'ı Windows ile birlikte açılacak şekilde ayarla.
- **Kestirmeler ile (isteğe bağlı):** AltStore ayarlarındaki "Add to Siri" seçeneğiyle oluşan kestirmeyi her gün çalışan bir otomasyona ekleyebilirsin.
- **Süre dolarsa:** Uygulamalar yenilenene kadar açılmaz. AltStore'u da FePlay'i de silme; silersen içindeki dosyalar gider. AltStore açılmıyorsa telefonu kabloyla bağlayıp AltServer'dan "Install AltStore" seçeneğini yeniden kullan, sonra "Refresh All" ile FePlay'i yenile.

## Sorun çıkarsa

- **"Could not find AltServer":** AltServer'ın çalıştığını, bilgisayarın telefonun internet paylaşımına bağlı olduğunu ve güvenlik duvarı iznini kontrol et. En kesin çözüm telefonu kabloyla bağlamak.
- **Telefon AltServer'da görünmüyor:** iTunes'u aç, telefonun kilidini aç ve yeniden "Güven" de.
- **"AltServer could not find this device":** Kablo takılı olsa bile iTunes'un telefon hizmeti takılıp kalmış olabilir. Bilgisayarı yeniden başlat, iTunes'u aç, telefonu kabloyla tak, kilidini aç, sonra AltServer'ı çalıştırıp yeniden dene.
- **iTunes ile ilgili hata:** AltStore'un kurulum sayfası Microsoft Store sürümünü öneriyor, sorun giderme sayfası ise Apple'ın sitesindeki sürümü. Şimdilik değiştirme, önce hatayı bana yaz.

## Kaynaklar

- AltStore Windows kurulumu: https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows
- AltServer: https://faq.altstore.io/altstore-classic/altserver
- Sorun giderme: https://faq.altstore.io/altstore-classic/troubleshooting-guide
- LocalDevVPN'in kaldırılması: https://github.com/SideStore/SideStore/issues/1826
