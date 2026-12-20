<div align="center">

<img src="docs/assets/logo.svg" width="120" height="120" alt="AltLoad">

# AltLoad

**AltStore, SideStore ve LiveContainer'ı iPhone'unuzdan, kendi Apple ID'nizle imzalanmış olarak yükleyin. Bilgisayar yok, ortak sertifika yok.**

**iOS 27 ve iOS 17.4'e kadar önceki sürümlerde çalışır.** iOS 27'de bilgisayar gerekmez. Önceki sürümlerde, bilgisayarda bir kez oluşturulan bir eşleştirme dosyası gerekir.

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

- **Hız için yapıldı.** Giriş, aygıt bağlantısı ve paket açma aynı anda çalışır. Uygulamalar aynı anda dört bağlantıyla yüklenir, yavaş sunucular atlanır
- **Saniyeler içinde yenileme.** AltLoad uygulamayı indirip yeniden yüklemek yerine profili yerinde yeniler
- **Başkasının sertifikası yok.** Kendi sertifikanız yeniden kullanılır; hakkınız bittiğinde SideStore'unkini iptal etmek yerine onunla imzalanabilir
- **Yalnızca mağazalar değil, her uygulama.** Dosyalar'dan, bağlantılardan ve kaynaklardan IPA'lar; Artırılmış Bellek Sınırı ve uygulama başına yetkilerle
- **JIT yerleşik.** Tek dokunuş, Siri veya Ana Ekran; betik desteğiyle
- **31 Kestirmeler eylemi.** Yenilemeleri, yüklemeleri, konumları, rotaları ve eşleştirme dosyalarını otomatikleştirin
- **Nerede olursanız olun çalışır.** Wi-Fi veya mobil veri (beta); bir arkadaşınızın iPhone'una da yükleyebilir
- **Başkalarının bozuk bıraktığını düzeltir.** SideStore'un girişteki 503 hatası, yüklerken ya da zaten yüklü olanda giderilir
- **Kendiniz de yükleyin.** [altpair](https://github.com/mirazbakis/AltPair) tek komutla ve kendi Apple ID'nizle AltLoad'u iPhone'unuza yükler, adım adım gösterir
- **25 dil**, ücretsiz ve reklamsız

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

**4. Daha fazla uygulama yükleyin (isteğe bağlı).** Yükle sekmesindeki **…** menüsünde, AltStore biçimli bir kaynak ekleyip uygulamalarını yüklemek için **Kaynaklar**'ı ya da elinizdeki bir IPA için **Dosyalar'dan IPA Yükle**'yi açın. Bkz. [Kaynaklar](docs/SOURCES.md).

## Özellikler

**Yükleme ve imzalama**
- **Mağazalar:** AltStore Classic ve Beta, SideStore ile SideStore + LiveContainer, kararlı veya nightly. Ayrıca Husk, UTM, MeloNX ve Madeira
- **Kendi uygulamalarınız:** Dosyalar'daki herhangi bir IPA'yı imzalayıp yükleyin
- **Kaynaklar:** AltStore biçimli kaynakları bir https, `altstore://` veya `sidestore://` bağlantısından ya da bir .json dosyasından ekleyin, uygulamalarına göz atın, sürüm notlarını okuyun, eski sürümleri yükleyin ve güncelleme çıktığında görün
- **Geliştirici ekibi:** Apple ID'niz birden fazla ekibe aitse hangisinin imzalayacağını seçin
- **Birden fazla Apple ID:** birden fazlasını kaydedin ve giriş yaparken değiştirin. Her uygulama kendisini imzalayan Apple ID'yi hatırlar
- **Sertifika adı:** AltLoad'un istediği geliştirme sertifikasına vereceği adı Ayarlar'dan seçin
- **Başka bir uygulamanın sertifikası:** iptal etmek yerine SideStore, AltStore veya bir bilgisayar aracının Apple ID'nizde zaten oluşturduğu sertifikayla imzalayın. SideStore kendisininkini devreder; aksi halde bir .p12 veya yalnızca özel anahtarı içe aktarın
- **Yetkiler:** eklediğiniz IPA'lar kendiliğinden Artırılmış Bellek Sınırı alır; ayrıca uygulama başına yetenekler, emülatörler ve ağ araçları için hazır ayarlar ve son profilin gerçekte neleri verdiği

**Eşleştirme ve yenileme**
- **Aygıt üzerinde eşleştirme:** iOS 27'de Dynamic Island'ınızdaki bir kodu girerek eşleştirin
- **Aygıt üzerinde AltServer:** AltStore, AltLoad'u bir bilgisayarı bulduğu gibi bulur ve AltLoad arka planda çalışmaya devam edebilir
- **AltServer'sız AltStore:** AltLoad, bu iPhone'un eşleştirme dosyasını AltStore 2.3.1 ve sonrasının aradığı yerde bırakır; böylece AltStore kendi kendine yenileyebilir
- **Otomatik yenileme:** tünel açık ve parola kayıtlıyken uygulamaları süresi dolmadan yeniler, iptal edilmiş olanları arka planda yeniden imzalar
- **Eşleştirme dosyaları:** bu iPhone'un eşleştirme dosyasını SideStore'a, StikDebug'a ve diğer yan yüklenmiş uygulamalara yerleştirin

**JIT ve araçlar**
- **JIT:** uygulamaları Araçlar'dan, Kestirmeler'den, Siri'den veya Ana Ekran'dan JIT ile açın. Kullandıklarınızı sabitleyin, betik çalıştırın ve bağlantılardan gelen istekleri kabul edin
- **Kestirmeler:** yenileme, yükleme, konum ayarlama veya rota oynatma, VPN'i kontrol etme, eşleştirme dosyalarını yerleştirme, SideStore girişini düzeltme ve daha fazlası için eylemler
- **Bağlantılar:** `altload://install?url=…`, `altload://source?url=…`, `altload://refresh`, `altload://pair`, `altload://jit`, `altload://location`, `altload://certificates` ve daha fazlası
- **Daha fazla araç:** konum simülasyonu, sertifikalar, App ID'ler ve uygulama uzantısı seçenekleri
- **Günlükler:** Ayarlar'da AltLoad'un neler yaptığını görün ve bir şey başarısız olduğunda rapor kopyalayın. E-postalar maskelenir ve parolalar asla günlüğe yazılmaz

**Diller:** İngilizce, Çince (Basitleştirilmiş ve Geleneksel), Fransızca, Almanca, Endonezce, İtalyanca, Japonca, Korece, Portekizce (Brezilya), Rusça, İspanyolca, Türkçe ve Vietnamca.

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

Eşleştirme hizmeti yanıt verdi ama sonraki bağlantı takıldı. WireGuard'da AltLoad'u kapatıp açın, birkaç saniye bekleyin ve tekrar deneyin. AltLoad 1.8.0 ve sonrası aynı anda tek bağlantı kurar; böylece bir yükleme ve JIT sekmesi artık birbirini takıltmaz.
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

Bir mağazanın tüm kaynakları çalışmıyorsa IPA'sını başka bir yoldan alın ve Yükle sekmesindeki **…** menüsünden **Dosyalar'dan IPA Yükle**'yi kullanın.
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
