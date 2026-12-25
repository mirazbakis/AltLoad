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

## Neden AltLoad

**Her şeyi iPhone'unuz yapar.** Tek uygulamada, kendi sertifikanızla eşleştirin, imzalayın, yükleyin, yenileyin ve JIT'i açın.

- **Sertifika sizin, başkasının değil.** Uygulamalar ücretsiz ya da ücretli kendi Apple ID'nizle imzalanır; kimse onları herkes için bir anda iptal edemez
- **Saniyeler içinde yenileme.** AltLoad uygulamayı indirip yeniden yüklemek yerine profilini yerinde yeniler, kendisini de yenileyebilir
- **Yalnızca mağazalar değil, her uygulama.** Dosyalar'dan, bağlantılardan ve kaynaklardan IPA yükleyin; önce adını, simgesini, tweak'lerini ve daha fazlasını değiştirin
- **Ne yüklediğinizi görün.** AltLoad uygulamayı kaynağının söyledikleriyle karşılaştırır, neleri kullanabileceğini gösterir ve içine bakmanızı sağlar
- **JIT yerleşik.** Tek dokunuş, Siri veya Ana Ekran; betik desteğiyle
- **Verileriniz sizde kalır.** Bir uygulamanın verilerini yedekleyin ya da uygulamayı iPhone'dan kaldırıp bıraktığınız haliyle geri getirin
- **Eksiksiz bir geliştirici portalı.** Sertifikalar, App ID'ler, aygıtlar, uygulama grupları ve profiller iPhone'unuzdan yönetilir
- **Otomatikleştirin.** 31 Kestirmeler eylemi, otomatik yenileme, anımsatıcılar ve araç takımları
- **Bir sorun çıktığında yardım eder.** Tek düğme tüm kurulumunuzu kontrol eder; hatalar ne anlama geldikleri ve ne yapılacağıyla birlikte gelir
- **Kendiniz de yükleyin.** [altpair](https://github.com/mirazbakis/AltPair) tek komutla ve kendi Apple ID'nizle AltLoad'u iPhone'unuza yükler, adım adım gösterir
- **45 dil**, ücretsiz ve reklamsız

## Ne yapar

Yan yükleme genellikle ya uygulamalarınızı imzalayıp her 7 günde bir yenileyen bir bilgisayar ya da Apple'ın istediği zaman iptal edebileceği ortak bir sertifika gerektirir. AltLoad bilgisayarın işini iPhone'da yapar: telefonu kendisiyle eşleştirir, mağazayı kendi Apple ID'nizle imzalar, yükler ve ardından aynı aygıtta AltServer görevi görür; böylece AltStore yenileme yapabilir. Ücretsiz bir Apple ID ile çalışır ve parolanız yalnızca Apple'a gider.

| | Bilgisayarla | Ortak sertifikayla | AltLoad ile |
| :-- | :-- | :-- | :-- |
| Bilgisayar gerekir mi | Evet, yükleme ve her yenileme için | Genellikle yalnızca kurulum için | iOS 27'de hayır. iOS 17.4 ile 26'da tek bir eşleştirme dosyası |
| Haber verilmeden iptal edilebilir mi | Hayır | Evet, Apple veya sertifikanın sahibi tarafından | Hayır. Sertifika sizin |
| Haftalık yenileme | Aynı ağdaki bilgisayar | Apple ID'nize bağlı değil | iPhone'da |
| JIT | Bilgisayar tarafında bir araç gerekir | Sertifikanın parçası değil | Yerleşik |
| Maliyet | Ücretsiz Apple ID yeterli | Sertifikayı işleten kişi belirler | Ücretsiz |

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

## Özellikler

### Yükleme
- **Mağazalar:** AltStore Classic ve Beta, SideStore ile SideStore + LiveContainer, kararlı veya nightly. Ayrıca Husk, UTM, MeloNX ve Madeira
- **Kendi IPA'larınız:** Dosyalar'dan, bir bağlantıdan ya da başka bir uygulamanın paylaşma menüsünden. Artırılmış Bellek Sınırı'nı kendiliğinden alırlar
- **Kaynaklar:** AltStore, ESign, Scarlet ve düz uygulama listeleri ekleyin. Uygulama sayfalarında ekran görüntüleri, izinler, sürüm notları ve eski sürümler bulunur
- **Haberler:** kaynaklarınızın gönderileri tek sayfada
- **Yüklemeden önce kontroller:** boyut, sürüm, paket kimliği ve SHA-256 kaynakla karşılaştırılır; uygulamanın neler isteyebileceği de gösterilir
- **Kuyruk:** birkaç uygulama seçip arka arkaya yükleyin
- **Arkadaşınızın iPhone'u:** iOS 27'deki başka bir iPhone'u eşleştirin ve sizinkinden ona yükleyin

### Özelleştirme
- **Kendinize göre yapın:** bir IPA'nın adını, simgesini, paket kimliğini, sürümünü, Info.plist dosyasını ve yetkilerini değiştirin ya da Liquid Glass'ı zorla açıp kapatın
- **Tweak'ler:** `.dylib`, `.deb` ve `.zip` tweak'leri ekleyin, ihtiyacınız olmayan parçaları çıkarın
- **İçine Bak:** bir IPA'nın dosyaları, Info.plist'i, yetkileri ve kitaplıkları
- **Dışa aktarma:** değiştirilen ya da imzalanan uygulamayı IPA olarak kaydedin

### Yenileme
- **Yerinde yenileme:** yeniden yüklemeden, saniyeler içinde yeni profil
- **AltLoad da:** kendi Apple ID'nizle imzalandığında diğer uygulamalar gibi kendini yeniler ve günceller
- **Otomatik yenileme:** tünel açık ve parola kayıtlıyken uygulamaları süresi dolmadan yeniler, iptal edilmiş olanları yeniden imzalar
- **Tümünü Yenile**, yenileme geçmişi ve bir uygulamanın süresi dolmadan önce anımsatıcılar
- **Araç takımları:** uygulamalarınızın kalan gün sayısı Ana Ekran'da ve Kilit Ekranı'nda. Kendi Apple ID'nizle imzalanmış AltLoad için
- **iPhone'unuzda AltServer:** AltStore, AltLoad'u bir bilgisayarı bulduğu gibi bulur

### Uygulamalarınız ve verileri
- **Uygulama verisi yedekleri:** bir uygulamanın verilerini kaydedin, geri yükleyin ya da `.zip` olarak taşıyın
- **Devre dışı bırakma ve etkinleştirme:** ücretsiz bir Apple ID'nin 3 yerinden birini boşaltın, uygulamayı sonra verileriyle geri alın
- **Eşleştirme dosyaları:** bu iPhone'un eşleştirme dosyasını SideStore'a, StikDebug'a ve diğer uygulamalara yerleştirin

### İmzalama ve Apple ID'niz
- **Geliştirici Portalı:** sertifikaları, App ID'leri, aygıtları, uygulama gruplarını ve profilleri görün ve yönetin
- **Birden fazla Apple ID ve ekip:** her uygulama kendisini imzalayanı hatırlar
- **Elinizdeki sertifikalar:** SideStore, AltStore veya bir bilgisayar aracının sertifikasını iptal etmek yerine onunla imzalayın
- **Dışa aktarma:** parolayla korunan bir `.p12` ve `.mobileprovision` dosyanız
- **Yetkiler:** uygulama başına yetenekler; emülatörler ve ağ araçları için hazır ayarlarla

### JIT, konum ve Kestirmeler
- **JIT:** Araçlar'dan, Kestirmeler'den, Siri'den, Ana Ekran'dan ya da `stikjit://` dahil bir bağlantıdan. Uygulamalarınızı sabitleyin ve betik çalıştırın
- **Konum:** bir yeri simüle edin, favorileri kaydedin, bir iğneye rota çizin ve GPX, KML, GeoJSON, CSV ile metin dosyalarındaki rotaları oynatın
- **Kestirmeler:** yenileme, yükleme, konum ayarlama, VPN'i kontrol etme, eşleştirme dosyalarını yerleştirme, SideStore girişini düzeltme ve daha fazlası
- **Bağlantılar:** `altload://install?url=…`, `altload://source?url=…`, `altload://refresh`, `altload://portal`, `altload://jit` ve daha fazlası

### Kurulum ve yardım
- **iPhone'da eşleştirme:** iOS 27'de Dynamic Island'ınızdaki bir kodu girin. Bilgisayar yok
- **Bağlantımı Düzelt:** interneti, VPN'i, eşleştirmeyi, Geliştirici Modu'nu, Apple ID'yi ve anisette sunucusunu kontrol eder, yanlış olanı düzeltmeye yardım eder
- **Hata Yardımı ve Bağlantı Ayrıntıları:** bir hatanın ne anlama geldiği ve AltLoad'un ağınızda ne gördüğü
- **Mobil veri (beta):** Wi-Fi yokken Uçak Modu veya iki Kestirme ile bağlanın
- **Yedekleme ve Geri Yükleme:** ayarlarınız ve kaynaklarınız bir dosyada, parola ve anahtar olmadan. Ayrı, kilitli bir hesap dosyası Apple ID'lerinizi başka bir iPhone'a taşır
- **Günlükler:** bir rapor kopyalayın ya da doldurulmuş bir GitHub issue'su açın. E-postalar maskelenir ve parolalar asla günlüğe yazılmaz

**Diller:** Arapça, Bengalce, Çince (Basitleştirilmiş ve Geleneksel), Felemenkçe, İngilizce, Fransızca, Almanca, Yunanca, Hintçe, Endonezce, İtalyanca, Japonca, Korece, Lehçe, Portekizce (Brezilya), Rumence, Rusça, İspanyolca, İsveççe, Tamilce, Tayca, Türkçe, Ukraynaca, Vietnamca, Malayca, Farsça, İbranice, Urduca, Filipince, Azerbaycanca, Kazakça, Telugu dili, Marathi, Özbekçe, Gucaratça, Danca, Norveççe, Fince, İzlandaca, Çekçe, Macarca, Kannada dili, Malayalam dili ve Svahili.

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

**Ayarlar › Anisette** seçeneğini **Otomatik** olarak bırakın. Giriş yine başarısız olursa **Anisette Verilerini Sıfırla**'ya dokunun ve birkaç dakika sonra tekrar deneyin. AltLoad, Apple'ın giriş sunucusunun meşgul olduğunu (503) söylerse yaklaşık 10 dakika bekleyin: AltLoad girişleri o süre boyunca duraklatır. AltLoad girişlerin duraklatıldığını söylerse gösterdiği süreyi bekleyin.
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
