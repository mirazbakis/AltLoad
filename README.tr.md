<div align="center">

<img src="docs/assets/logo.svg" width="120" height="120" alt="AltLoad">

# AltLoad

**AltStore, SideStore ve LiveContainer'ı iPhone'unuzdan, kendi Apple ID'nizle imzalanmış olarak yükleyin. Bilgisayar yok, ortak sertifika yok.**

**iOS 27 dahil, iOS 17.4 ve üzerinde çalışır.** iOS 27'de bilgisayar gerekmez. Daha eski sürümlerde, bilgisayarda bir kez oluşturulan bir eşleştirme dosyası gerekir.

[![Latest release](https://img.shields.io/github/v/release/mirazbakis/AltLoad?label=release&style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/mirazbakis/AltLoad/total?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases)
[![iOS](https://img.shields.io/badge/iOS-17.4%2B-blue?style=for-the-badge)](#gereksinimler)
[![Stars](https://img.shields.io/github/stars/mirazbakis/AltLoad?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/stargazers)
[![Discord](https://img.shields.io/badge/JOIN-5865F2?logo=discord&logoColor=white&style=for-the-badge)](https://discord.gg/KZQFCpcrss)

[Yükle](https://altload.org/) · [IPA'yı indir](https://github.com/mirazbakis/AltLoad/releases/latest/download/AltLoad.ipa) · [Kaynağı ekle](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json) · [Sürümler](https://github.com/mirazbakis/AltLoad/releases) · [Discord](https://discord.gg/KZQFCpcrss)

[English](README.md) · [简体中文](README.zh-Hans.md) · [Русский](README.ru.md) · [Français](README.fr.md) · [한국어](README.ko.md) · Türkçe

</div>

> [!CAUTION]
> **altload.org** ve bu depo tek resmî kaynaklardır. AltLoad ücretsizdir ve Apple ID parolanızı ile eşleştirme verilerinizi işler; bu yüzden başka bir yerden alınan kopya bunları çalmak için değiştirilmiş olabilir. Birini kullandınız mı? Silin ve Apple ID parolanızı [account.apple.com](https://account.apple.com) adresinden değiştirin.

## Her şey iPhone'unuzda

<table>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/install.svg" width="56" alt=""><br><b>Her şeyi yükleyin</b><br><sub>Mağazalar, emülatörler, kaynaklar, bağlantılar ve kendi IPA'larınız; tek tek ya da bir kuyrukta</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/friend.svg" width="56" alt=""><br><b>Arkadaşlarınızın iPhone'ları da</b><br><sub>iOS 27'de bir arkadaşın iPhone'unu eşleştirin ve doğrudan sizin iPhone'unuzdan ona bir mağaza ya da IPA yükleyin</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/refresh.svg" width="56" alt=""><br><b>Saniyeler içinde yenileyin</b><br><sub>Yeniden yüklemeden, yerinde yeni bir profil. Uygulamaların süresi dolmadan, kendiliğinden</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/signing.svg" width="56" alt=""><br><b>Kendi sertifikanız</b><br><sub>Ücretsiz ya da ücretli kendi Apple ID'nizle imzalanır. Kimse bunu herkes için iptal edemez</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/customize.svg" width="56" alt=""><br><b>Kendinize göre yapın</b><br><sub>Ad, simge, tweak'ler, paket kimliği, yetkiler ve daha fazlası; her güncellemede korunur</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/jit.svg" width="56" alt=""><br><b>Yerleşik JIT</b><br><sub>Tek dokunuş, Siri ya da Ana Ekran; betik ve LiveContainer desteğiyle</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/data.svg" width="56" alt=""><br><b>Verilerinizi koruyun</b><br><sub>Bir uygulamayı yedekleyin ya da iPhone'dan kaldırıp bıraktığınız gibi geri getirin</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/location.svg" width="56" alt=""><br><b>Konumunuzu ayarlayın</b><br><sub>Yerler, birden çok duraklı rotalar ve GPX, KML ya da GeoJSON dosyaları</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/history.svg" width="56" alt=""><br><b>Eski bir sürüme dönün</b><br><sub>Yüklediğiniz her sürüm tek dokunuş uzakta, AltLoad'da ya da bir kaynakta bulunduğu sürece</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/shortcuts.svg" width="56" alt=""><br><b>Otomatikleştirin</b><br><sub>31 Kestirmeler eylemi, Siri, bağlantılar, araç takımları ve anımsatıcılar</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/help.svg" width="56" alt=""><br><b>Neyin ters gittiğini öğrenin</b><br><sub>Tek düğme kurulumunuzu denetler; çökme raporları bir uygulamanın neden kapandığını sade bir dille anlatır</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/logs.svg" width="56" alt=""><br><b>Bir uygulamayı canlı izleyin</b><br><sub>Kullanırken bir uygulamanın günlüğe ne yazdığını okuyun, ardından süzün ve paylaşın</sub></td>
</tr>
</table>

## iPhone'unuz yeter

**Bir kez eşleştirin, bir kez giriş yapın; gerisini AltLoad halleder.** Uygulamaları kendi Apple ID'nizle imzalar, yükler ve süreleri dolmadan kendiliğinden yenileyebilir. Kablo yok, bilgisayar beklemek yok, bir gecede çalışmayı bırakan sertifika yok.

<table>
<tr>
<td width="25%" align="center"><b>0</b><br><sub>iOS 27'de gereken bilgisayar</sub></td>
<td width="25%" align="center"><b>Saniyeler</b><br><sub>içinde uygulama yenileme, yeniden yüklemeden</sub></td>
<td width="25%" align="center"><b>31</b><br><sub>Kestirmeler eylemiyle otomatikleştirin</sub></td>
<td width="25%" align="center"><b>80</b><br><sub>dil</sub></td>
</tr>
</table>

- **Arkadaşlarınız için de.** Arkadaşınızın iPhone'una sizin iPhone'unuzdan uygulama yükleyin. Onlara da bilgisayar gerekmez
- **Ücretsiz Apple ID ile çalışır.** Ücretli olan da çalışır ve uygulamaları çok daha uzun süre kalır
- **Her şey tek uygulamada.** Mağazalar, kendi IPA'larınız, tweak'ler, JIT, yedeklemeler ve bir geliştirici portalı
- **AltStore ile çalışır.** AltLoad da bir AltServer'dır; bu yüzden AltStore bilgisayar olmadan yenileyebilir
- **Ücretsiz, reklamsız.** Parolanız yalnızca Apple'a gider

## Gereksinimler

AltLoad'un bilgisayarsız çalışması için iOS 27 veya üzeri gerekir. İçe aktarılmış bir eşleştirme dosyasıyla iOS 17.4 ile 26 arasında da çalışır.

| iOS | Yükleme ve imzalama | Eşleştirme |
| :-- | :-- | :-- |
| **27 ve üzeri** | Desteklenir | iPhone'da, bilgisayarsız |
| **26.4 ile 26.x** | Desteklenir | [iloader](https://github.com/nab138/iloader) veya [idevice_pair](https://github.com/jkcoxson/idevice_pair) ile bir bilgisayarda bir kez oluşturulmuş uzak eşleştirme dosyasını içe aktarın |
| **17.4 ile 26.3** | Desteklenir | İki araçtan biriyle bir bilgisayarda bir kez oluşturulmuş eşleştirme dosyasını içe aktarın |
| **17.3 ve öncesi** | Desteklenmez | Desteklenmez |

Ayrıca şunlar gerekir:

- [Geliştirici Modu](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) açık
- App Store'dan [WireGuard](https://apps.apple.com/app/wireguard/id1441195209). AltLoad "AltLoad" tünelini sizin için ona ekler
- Her yükleme yolu için gereken **AltLoad DNS** yapılandırma profili
- Bir Apple ID. Ücretsiz bir Apple ID ile uygulamalar 7 gün dayanır

## Yükleme

**1. AltLoad'u edinin.** Bir yol seçin:

| Yol | En uygun olduğu durum | Nasıl |
| :-- | :-- | :-- |
| **Doğrudan Yükleme** | En hızlı yol. Ortak sertifika kullanır, bu yüzden iptal edilebilir | Safari'de [altload.org](https://altload.org/) adresini açın, Şartlar'ı kabul edin, DNS profilini ekleyin ve imzalı bir yüklemeye dokunun |
| **AltStore veya SideStore** | Zaten birini kullanıyorsunuz | [Kaynağı ekleyin](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json) ve güncellemeleri oradan alın |
| **Kendi imzalayıcınız** | IPA'ları kendiniz imzalıyorsunuz | `AltLoad.ipa` dosyasını [Sürümler](https://github.com/mirazbakis/AltLoad/releases) sayfasından indirin |

**2. iPhone'unuzu eşleştirin.** iOS 27 ve üzerinde AltLoad'da **Araçlar › Eşleştir** bölümünü açın, ardından **Ayarlar › Gizlilik ve Güvenlik › Geliştirici Modu › AltLoad ile Eşleştir** bölümüne gidip kodu girin. iOS 17.4 ile 26'da **Araçlar › Eşleştir** içinde **Eşleştirme Dosyasını İçe Aktar**'a dokunun ve bir bilgisayarda oluşturduğunuz dosyayı seçin.

**3. Bir mağaza yükleyin.** WireGuard'da AltLoad tünelini açın (AltLoad onu **Ayarlar › VPN** bölümünden veya Yükle sekmesindeki VPN adımından ekler), **Yükle** sekmesinde bir mağaza seçin ve giriş yapın.

**4. Daha fazla uygulama yükleyin (isteğe bağlı).** Yükle sekmesindeki **+** menüsünde, bir kaynak ekleyip uygulamalarını yüklemek için **Kaynaklar**'ı açın ya da elinizdeki bir IPA için **Dosyalar'dan IPA**'yı seçin. Bkz. [Kaynaklar](docs/SOURCES.md).

## Tüm özellikler

<details>
<summary><img src="docs/assets/icons/install.svg" width="20" align="top" alt=""> <b>Yükleme</b></summary>
<br>

- **Mağazalar:** AltStore Classic ve Beta, SideStore ve SideStore + LiveContainer, kararlı ya da nightly. Ayrıca Husk, UTM, MeloNX ve Madeira
- **Kendi IPA'larınız:** Dosyalar'dan, bir bağlantıdan ya da başka bir uygulamanın paylaşma menüsünden. Artırılmış Bellek Sınırı'nı kendiliğinden alırlar
- **Kaynaklar:** AltStore, ESign, Scarlet ve düz uygulama listeleri ekleyin. Uygulama sayfalarında ekran görüntüleri, izinler, sürüm notları ve eski sürümler bulunur
- **Haberler:** kaynaklarınızın gönderileri tek sayfada
- **Yüklemeden önce kontroller:** boyut, sürüm, paket kimliği ve SHA-256 kaynakla karşılaştırılır; uygulamanın neler isteyebileceği de gösterilir
- **Geçmiş:** yüklediğiniz her sürüm ve onlara geri dönmenin bir yolu
- **Kuyruk:** birkaç uygulama seçip arka arkaya yükleyin
- **Arkadaşınızın iPhone'u:** iOS 27'deki başka bir iPhone'u eşleştirin ve sizinkinden ona mağaza ya da kendi IPA'nızı yükleyin
- **Dynamic Island'da:** yüklemenin ne kadar ilerlediği ve ne zaman sizi beklediği. Siz başka bir uygulama kullanırken de sürer
- **Neyin çalışmayacağını önceden söyler:** daha yeni bir iOS ya da daha fazla alan isteyen uygulama, imzalanmadan önce durur

</details>

<details>
<summary><img src="docs/assets/icons/customize.svg" width="20" align="top" alt=""> <b>Özelleştirme</b></summary>
<br>

- **Kendinize göre yapın:** bir IPA'nın adını, simgesini, paket kimliğini, sürümünü, Info.plist dosyasını ve yetkilerini değiştirin ya da Liquid Glass'ı zorla açıp kapatın
- **Tweak'ler:** `.dylib`, `.deb` ve `.zip` tweak'leri, çerçeveleri ve uzantıları ekleyin; ihtiyacınız olmayan parçaları çıkarın
- **URL şemaları:** iki kopya uygulamayı birbirinden ayırmak için kendi şemalarınızı ekleyin
- **İçine Bak:** bir IPA'nın dosyaları, Info.plist'i, yetkileri ve kitaplıkları
- **Dışa aktarma:** değiştirilen ya da imzalanan uygulamayı IPA olarak kaydedin
- **Mağazalar da:** SideStore, AltStore ve diğerleri değişikliklerinizi her güncellemede korur

</details>

<details>
<summary><img src="docs/assets/icons/refresh.svg" width="20" align="top" alt=""> <b>Yenileme</b></summary>
<br>

- **Yerinde yenileme:** yeniden yüklemeden, saniyeler içinde yeni profil
- **AltLoad da:** kendi Apple ID'nizle imzalandığında diğer uygulamalar gibi kendini yeniler ve günceller
- **Otomatik yenileme:** tünel açık ve parola kayıtlıyken uygulamaları süresi dolmadan yeniler, iptal edilmiş olanları yeniden imzalar
- **Notlar:** bir uygulama hakkında bir satır yazın, adının altında gösterilir
- **Her uygulamanın ilerlemesi**, yenilenirken doğrudan listede
- **İstemediğiniz bir güncellemeyi atlayın**, daha yenisi çıkana kadar
- **Tümünü Yenile, Tümünü Güncelle**, yenileme geçmişi ve bir uygulamanın süresi dolmadan önce ya da güncellemesi olduğunda bildirimler
- **Araç takımları:** uygulamalarınızın kalan gün sayısı Ana Ekran'da ve Kilit Ekranı'nda. Kendi Apple ID'nizle imzalanmış AltLoad için
- **iPhone'unuzda AltServer:** AltStore, AltLoad'u bir bilgisayarı bulduğu gibi bulur

</details>

<details>
<summary><img src="docs/assets/icons/data.svg" width="20" align="top" alt=""> <b>Uygulamalarınız ve verileri</b></summary>
<br>

- **Uygulama verisi yedekleri:** bir uygulamanın verilerini kaydedin, geri yükleyin ya da `.zip` olarak taşıyın
- **Devre dışı bırakma ve etkinleştirme:** ücretsiz bir Apple ID'nin 3 yerinden birini boşaltın, uygulamayı sonra verileriyle geri alın
- **Eşleştirme dosyaları:** bu iPhone'un eşleştirme dosyasını SideStore'a, StikDebug'a ve diğer uygulamalara yerleştirin

</details>

<details>
<summary><img src="docs/assets/icons/signing.svg" width="20" align="top" alt=""> <b>İmzalama ve Apple ID'niz</b></summary>
<br>

- **Geliştirici Portalı:** sertifikaları, App ID'leri, aygıtları, uygulama gruplarını ve profilleri görün ve yönetin
- **Birden fazla Apple ID ve ekip:** her uygulama kendisini imzalayanı hatırlar
- **Elinizdeki sertifikalar:** SideStore, AltStore veya bir bilgisayar aracının sertifikasını iptal etmek yerine onunla imzalayın
- **Dışa aktarma:** parolayla korunan bir `.p12` ve `.mobileprovision` dosyanız
- **Yetkiler:** uygulama başına yetenekler; emülatörler ve ağ araçları için hazır ayarlarla

</details>

<details>
<summary><img src="docs/assets/icons/jit.svg" width="20" align="top" alt=""> <b>JIT, konum ve Kestirmeler</b></summary>
<br>

- **JIT:** Araçlar'dan, Kestirmeler'den, Siri'den, Ana Ekran'dan ya da `stikjit://` dahil bir bağlantıdan. LiveContainer kendini yeniden açtığında onu izler. Uygulamalarınızı sabitleyin ve betik çalıştırın
- **Konum:** bir yeri simüle edin, favorileri kaydedin, birden çok duraklı bir rota planlayın, duraklatın, bitişini seçin ve GPX, KML, GeoJSON, CSV ile metin dosyalarındaki rotaları oynatın. Bir süre sonra kendiliğinden durabilir
- **Kestirmeler:** yenileme, yükleme, konum ayarlama, VPN'i kontrol etme, eşleştirme dosyalarını yerleştirme, SideStore girişini düzeltme ve daha fazlası
- **Bağlantılar:** `altload://install?url=…`, `altload://source?url=…`, `altload://refresh`, `altload://portal`, `altload://jit` ve daha fazlası

</details>

<details>
<summary><img src="docs/assets/icons/help.svg" width="20" align="top" alt=""> <b>Kurulum ve yardım</b></summary>
<br>

- **iPhone'da eşleştirme:** iOS 27'de Dynamic Island'ınızdaki bir kodu girin. Bilgisayar yok
- **Bağlantımı Düzelt:** interneti, VPN'i, eşleştirmeyi, Geliştirici Modu'nu, Apple ID'yi ve anisette sunucusunu kontrol eder, yanlış olanı düzeltmeye yardım eder
- **Canlı Günlükler:** bir uygulamanın çalışırken yazdıkları, tek bir uygulama ya da hepsi için
- **Bu iPhone:** pil sağlığı ve şarj döngüleri, boş alan ve yeniden başlatma
- **Evde VPN'siz:** 10.7.0.1 adresini iPhone'a geri gönderecek şekilde ayarlanmış yönlendiriciler için
- **Çökme Raporları:** hangi uygulamalarınızın çöktüğü, sade bir dille nedeni ve geliştiricisiyle paylaşabileceğiniz rapor
- **Hata yardımı ve bağlantı ayrıntıları:** bir hatanın ne anlama geldiği ve AltLoad'un ağınızda ne gördüğü
- **VPN olmadan (beta):** yalnızca bir bilgisayarda yapılmış eşleştirme dosyaları için, örneğin iloader ile. AltLoad bu durumda Wi-Fi ya da Kişisel Erişim Noktası üzerinden kendiliğinden bağlanır. AltLoad içinde kendiniz eşleştirdiyseniz VPN yine gerekir
- **Sunucu Durumu:** şu anda hangi anisette sunucularının yanıt verdiği ve ne kadar hızlı olduğu
- **Görünüm:** AltLoad'un rengi ve sesleri
- **Mobil veri (beta):** Wi-Fi olmadığında Uçak Modu ya da iki Kestirme ile bağlanın
- **Yedekleme ve geri yükleme:** ayarlarınız ve kaynaklarınız bir dosyada; Apple ID parolalarınız yalnızca bunu açarsanız eklenir ve dosya sizin seçtiğiniz bir parolayla kilitlenir. Ayrı, kilitli bir hesap dosyası Apple ID'lerinizi başka bir iPhone'a taşır
- **Günlükler:** bir raporu kopyalayın ya da doldurulmuş bir GitHub issue'su açın. E-postalar maskelenir ve parolalar asla günlüğe yazılmaz

</details>

## Sorun giderme

Bir şey başarısız olduğunda **Ayarlar › Günlükler** bölümünü açıp **Kopyala**'ya dokunun ya da hata ekranında **Günlüğü Kopyala**'ya dokunun. Bunu bir [issue](https://github.com/mirazbakis/AltLoad/issues) içine yapıştırın. En yaygın sorunlar aşağıda; tam liste [Sorun giderme](docs/TROUBLESHOOTING.md) sayfasında.

<details>
<summary><b>"Bu iPhone'a bağlanılamıyor" veya "Bağlantı reddedildi"</b></summary>
<br>

AltLoad tüneli WireGuard'da açık, Geliştirici Modu açık olmalı ve bu iPhone **Araçlar › Eşleştir** bölümünde eşleştirilmiş olmalı. AltLoad sorarsa Yerel Ağ erişimine izin verin. Diğer VPN veya proxy uygulamalarını kapatın. Yine de başarısız olursa WireGuard'da AltLoad'u kapatıp açın ya da yeniden eşleştirin.
</details>

<details>
<summary><b>"Bu aygıta tünel açılamadı"</b></summary>
<br>

Eşleştirme hizmeti yanıt verdi ama sonraki bağlantı takıldı. WireGuard'da AltLoad'u kapatıp açın, birkaç saniye bekleyin ve tekrar deneyin.
</details>

<details>
<summary><b>Giriş başarısız oluyor</b></summary>
<br>

**Ayarlar › Anisette** seçeneğini **Otomatik** olarak bırakın. Giriş yine başarısız olursa **Anisette Verilerini Sıfırla**'ya dokunun ve birkaç dakika sonra tekrar deneyin. AltLoad, Apple'ın giriş sunucusunun meşgul olduğunu (503) söylerse yaklaşık 10 dakika bekleyin.
</details>

<details>
<summary><b>"Yeterli kullanılabilir App ID yok"</b></summary>
<br>

Ücretsiz bir Apple ID haftada 10 App ID oluşturabilir ve her uygulama uzantısı normalde bir tane gerektirir. Yüklemeden önce **Uygulama Uzantıları**'nı **Tut, Ana Profili Kullan** veya **Uzantıları Kaldır** olarak ayarlayın.
</details>

<details>
<summary><b>"Sertifika sınırına ulaşıldı"</b></summary>
<br>

Ücretsiz Apple ID'ler yalnızca birkaç geliştirme sertifikası alır. SideStore'dan ya da başka bir araçtan bir sertifikanız varsa **Elimdeki Sertifikayı Kullan**'a dokunarak hiçbir şeyi iptal etmeden onunla imzalayın. Aksi halde AltLoad hangisinin iptal edileceğini sorar. Başka yerde onunla imzalanan uygulamalar yeniden imzalanana kadar açılmaz.
</details>

<details>
<summary><b>Bir mağaza inmiyor</b></summary>
<br>

Bir mağazanın tüm kaynakları çalışmıyorsa IPA'sını başka bir yoldan alın ve Yükle sekmesindeki **+** menüsünden **Dosyalar'dan IPA**'yı kullanın.
</details>

## Belgeler

| Kılavuz | İçeriği |
| :-- | :-- |
| [SSS](docs/FAQ.md) | Parolalar, sınırlar, iptal ve AltLoad'un AltStore ile SideStore'dan farkı |
| [Kaynaklar](docs/SOURCES.md) | Kaynak ekleme, güncellemeler ve AltLoad'un okuduğu kaynak alanları |
| [Sorun giderme](docs/TROUBLESHOOTING.md) | Hatalar ve ne yapılacağı |
| [Nasıl çalışır](docs/HOW-IT-WORKS.md) | Eşleştirme, tünel, imzalama ve yükleme, adım adım |
| [altpair](https://github.com/mirazbakis/AltPair) | AltLoad'u bilgisayarsız, Apple ID'nizle yüklemek |
| [Katkıda bulunma](CONTRIBUTING.md) | Derleme, proje yapısı ve pull request'ler |

## Derleme

Xcode, `aarch64-apple-ios` ve `aarch64-apple-ios-sim` hedefleriyle Rust ve XcodeGen gerekir.

```sh
make test   # Rust tests for the core and altpair
make ipa    # build/AltLoad.ipa, ad-hoc signed like the release builds
make sim    # a Simulator build
```

Pull request açmadan önce [Katkıda bulunma](CONTRIBUTING.md) sayfasına bakın.

| Yol | İçerik |
| :-- | :-- |
| `ios/` | SwiftUI uygulaması, Canlı Etkinlik uzantısı ve çeviriler |
| `core/` | Eşleştirme, aygıt tüneli, giriş, imzalama ve yükleme için Rust çekirdeği |
| `altpair/` | AltLoad'u Apple ID'nizle, bilgisayarsız yükleyen kendi araçları. [README](https://github.com/mirazbakis/AltPair) dosyasına bakın |
| `site/` | GitHub Pages üzerindeki yükleme sayfası |
| `signing/` | İmzalı yüklemeler için betikler ve sertifika paketleri |
| `docs/` | Kılavuzlar, [Nasıl çalışır](docs/HOW-IT-WORKS.md) ve sürüm notları |

## Lisans

AltLoad, kendi lisansı (sürüm 6.0) altında kaynak koduna açıktır. Okuyabilir, değiştirebilir, kendiniz için derleyebilir ve parçalarını ticari olmayan projelerde *"Based on AltLoad by mirazbakis"* kredisiyle yeniden kullanabilirsiniz. Derlemeler yalnızca bu depo ve resmî web sitesi üzerinden dağıtılabilir. Bkz. [LICENSE.md](LICENSE.md).

Güvenlik sorunlarını [SECURITY.md](SECURITY.md) içinde anlatıldığı gibi bildirin. AltLoad'u kullanmak [Hizmet Şartları](https://altload.org/terms.html)'nı kabul etmek anlamına gelir. AltLoad, Apple ile veya yüklediği herhangi bir uygulamayla bağlantılı değildir.

AltLoad'un dayandığı projeler için [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md), lisanslar için [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) dosyasına bakın.
