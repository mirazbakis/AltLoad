<div align="center">

<img src="docs/assets/logo.svg" width="120" height="120" alt="AltLoad">

# AltLoad

**iPhone에서 자신의 Apple ID로 서명한 AltStore, SideStore, LiveContainer를 설치합니다. 컴퓨터도, 공유 인증서도 필요하지 않습니다.**

**iOS 27을 포함해 iOS 17.4 이상에서 작동합니다.** iOS 27에서는 컴퓨터가 필요 없습니다. 이전 버전에서는 컴퓨터에서 한 번 만든 페어링 파일이 필요합니다.

[![Latest release](https://img.shields.io/github/v/release/mirazbakis/AltLoad?label=release&style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/mirazbakis/AltLoad/total?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/releases)
[![iOS](https://img.shields.io/badge/iOS-17.4%2B-blue?style=for-the-badge)](#요구-사항)
[![Stars](https://img.shields.io/github/stars/mirazbakis/AltLoad?style=for-the-badge)](https://github.com/mirazbakis/AltLoad/stargazers)
[![Discord](https://img.shields.io/badge/JOIN-5865F2?logo=discord&logoColor=white&style=for-the-badge)](https://discord.gg/KZQFCpcrss)

[설치](https://altload.org/) · [IPA 다운로드](https://github.com/mirazbakis/AltLoad/releases/latest/download/AltLoad.ipa) · [소스 추가](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json) · [릴리스](https://github.com/mirazbakis/AltLoad/releases) · [Discord](https://discord.gg/KZQFCpcrss)

[English](README.md) · [简体中文](README.zh-Hans.md) · [Русский](README.ru.md) · [Français](README.fr.md) · 한국어 · [Türkçe](README.tr.md)

</div>

> [!CAUTION]
> **altload.org**와 이 저장소만 공식 출처입니다. AltLoad는 무료이며 Apple ID 암호와 페어링 데이터를 다루므로, 다른 곳에서 받은 사본은 이를 탈취하도록 변조되었을 수 있습니다. 이미 사용했다면 삭제하고 [account.apple.com](https://account.apple.com)에서 Apple ID 암호를 변경하십시오.

## AltLoad를 선택하는 이유

**모든 작업을 iPhone이 합니다.** 페어링, 서명, 설치, 새로 고침, JIT까지 하나의 앱에서, 자신의 인증서로 처리합니다.

- **남의 인증서가 아닌 나의 인증서.** 앱은 무료든 유료든 자신의 Apple ID로 서명되므로, 누구도 모두의 앱을 한꺼번에 폐기할 수 없습니다
- **몇 초 만에 새로 고침.** 앱을 다시 다운로드하고 설치하는 대신 프로파일을 그 자리에서 갱신하며, AltLoad 자신도 새로 고칠 수 있습니다
- **스토어만이 아닌 모든 앱.** 파일, 링크, 소스에서 IPA를 설치하고, 그 전에 이름, 아이콘, 트윅 등을 바꿀 수 있습니다
- **설치할 것을 미리 확인.** AltLoad는 앱을 소스의 설명과 비교하고, 앱이 사용할 수 있는 항목을 보여 주며, 내부를 살펴볼 수 있게 합니다
- **JIT 내장.** 탭 한 번, Siri 또는 홈 화면에서 실행하며 스크립트도 지원합니다
- **데이터는 계속 내 것.** 앱 데이터를 백업하거나, 앱을 iPhone에서 내렸다가 그 상태 그대로 다시 가져올 수 있습니다
- **온전한 개발자 포털.** 인증서, App ID, 기기, 앱 그룹, 프로파일을 iPhone에서 관리합니다
- **자동화.** 단축어 동작 31개, 자동 새로 고침, 알림, 위젯
- **문제가 생기면 도와줌.** 버튼 하나로 전체 설정을 점검하고, 오류에는 그 의미와 해결 방법이 함께 나옵니다
- **직접 설치도 가능.** [altpair](https://github.com/mirazbakis/AltPair)는 명령 한 번과 자신의 Apple ID로 AltLoad를 iPhone에 설치하며 단계별로 안내합니다
- **45개 언어**, 무료, 광고 없음

## 기능 소개

사이드로딩에는 보통 앱에 서명하고 7일마다 새로 고치는 컴퓨터가 필요하거나, Apple이 언제든 폐기할 수 있는 공유 인증서가 필요합니다. AltLoad는 컴퓨터의 역할을 iPhone에서 수행합니다. iPhone을 자기 자신과 페어링하고, 자신의 Apple ID로 스토어에 서명하여 설치한 뒤, 같은 기기에서 AltServer 역할을 하여 AltStore가 새로 고칠 수 있게 합니다. 무료 Apple ID로도 동작하며, 암호는 Apple에만 전송됩니다.

| | 컴퓨터 사용 | 공유 인증서 사용 | AltLoad 사용 |
| :-- | :-- | :-- | :-- |
| 컴퓨터 필요 여부 | 설치와 매번의 새로 고침에 필요 | 보통 설정할 때만 필요 | iOS 27에서는 불필요. iOS 17.4~26에서는 페어링 파일 1개 필요 |
| 예고 없이 폐기될 수 있는지 | 아니요 | 예. Apple 또는 인증서 소유자가 폐기 가능 | 아니요. 인증서는 사용자 본인의 것입니다 |
| 주간 새로 고침 | 같은 네트워크의 컴퓨터 | Apple ID와 무관 | iPhone에서 수행 |
| JIT | 컴퓨터 쪽 도구 필요 | 인증서에 포함되지 않음 | 내장 |
| 비용 | 무료 Apple ID로 가능 | 인증서 운영자가 정함 | 무료 |

## 요구 사항

컴퓨터 없이 사용하려면 iOS 27 이상이 필요합니다. iOS 17.4~26에서도 페어링 파일을 가져오면 작동합니다.

| iOS | 설치 및 서명 | 페어링 |
| :-- | :-- | :-- |
| **27 이상** | 지원 | iPhone에서 컴퓨터 없이 수행 |
| **26.4~26.x** | 지원 | 컴퓨터에서 [iloader](https://github.com/nab138/iloader) 또는 [idevice_pair](https://github.com/jkcoxson/idevice_pair)로 한 번 만든 원격 페어링 파일을 가져오기 |
| **17.4~26.3** | 지원 | 두 도구 중 하나로 컴퓨터에서 한 번 만든 페어링 파일을 가져오기 |
| **17.3 이하** | 미지원 | 미지원 |

추가로 필요한 것:

- [개발자 모드](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) 켜기
- App Store의 [WireGuard](https://apps.apple.com/app/wireguard/id1441195209). AltLoad가 "AltLoad" 터널을 대신 추가합니다
- 모든 설치 방법에 필요한 구성 프로파일 **AltLoad DNS**
- Apple ID. 무료 Apple ID를 사용하면 앱이 7일간 유지됩니다

## 설치

**1. AltLoad 받기.** 방법 중 하나를 선택하십시오.

| 방법 | 적합한 경우 | 방법 설명 |
| :-- | :-- | :-- |
| **Apple ID 설치** (권장) | 컴퓨터와 DNS 프로파일 없이 자신의 Apple ID로 서명하려는 경우 | App Store의 무료 앱 3개를 설치하고 [altload.org](https://altload.org/)의 단계를 따르십시오. [AltPair](https://github.com/mirazbakis/AltPair)를 참고하십시오 |
| **직접 설치** | 가장 빠른 방법. 공유 인증서를 사용하므로 폐기될 수 있습니다 | Safari에서 [altload.org](https://altload.org/)를 열고 약관에 동의한 뒤 DNS 프로파일을 추가하고 서명된 설치를 탭하십시오 |
| **AltStore 또는 SideStore** | 이미 사용 중인 경우 | [소스를 추가](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json)하고 거기서 업데이트를 받으십시오 |
| **직접 서명** | IPA에 직접 서명하는 경우 | [릴리스](https://github.com/mirazbakis/AltLoad/releases)에서 `AltLoad.ipa`를 다운로드하십시오 |

**2. iPhone 페어링.** AltLoad에서 **도구 › 페어링**을 열고, **설정 › 개인정보 보호 및 보안 › 개발자 모드 › AltLoad와 페어링**으로 이동하여 코드를 입력하십시오.

**3. 스토어 설치.** WireGuard에서 AltLoad 터널을 켜고(AltLoad가 **설정 › VPN** 또는 설치 탭의 VPN 단계에서 추가합니다), **설치** 탭에서 스토어를 선택한 뒤 로그인하십시오.

**4. 앱 추가 설치(선택 사항).** 설치 탭의 **+** 메뉴에서 **소스**를 열어 소스를 추가하고 그 앱을 설치하거나, 가지고 있는 IPA는 **파일의 IPA**를 선택해 설치하십시오. [Sources](docs/SOURCES.md)(영어)를 참고하십시오.

## 기능

### 설치
- **스토어:** AltStore Classic 및 Beta, SideStore 및 SideStore + LiveContainer(안정 버전 또는 나이틀리). 그리고 Husk, UTM, MeloNX, Madeira
- **내 IPA:** 파일 앱, 링크, 다른 앱의 공유 시트에서 가져오기. 메모리 한도 증가가 자동으로 적용됨
- **소스:** AltStore, ESign, Scarlet 및 일반 앱 목록 추가. 앱 페이지에는 스크린샷, 권한, 릴리스 노트, 이전 버전이 있음
- **뉴스:** 소스의 게시물을 한 페이지에서 보기
- **설치 전 확인:** 크기, 버전, 번들 ID, SHA-256을 소스와 비교하고, 앱이 요청할 수 있는 항목 확인
- **대기열:** 여러 앱을 골라 차례로 설치
- **친구의 iPhone:** iOS 27의 다른 iPhone과 페어링하고 내 iPhone에서 설치

### 사용자화
- **내 마음대로:** IPA의 이름, 아이콘, 번들 ID, 버전, Info.plist, 권한을 바꾸거나 Liquid Glass를 강제로 켜고 끄기
- **트윅:** `.dylib`, `.deb`, `.zip` 트윅을 추가하고, 필요 없는 부분은 제거
- **내부 보기:** IPA의 파일, Info.plist, 권한, 라이브러리
- **내보내기:** 수정한 앱 또는 서명한 앱을 IPA로 저장

### 새로 고침
- **그 자리에서 갱신:** 재설치 없이 몇 초 만에 새 프로파일
- **AltLoad도:** 자신의 Apple ID로 서명했다면 다른 앱처럼 스스로 새로 고치고 업데이트함
- **자동 새로 고침:** 터널이 켜져 있고 암호가 저장된 경우, 만료 전에 앱을 갱신하고 폐기된 앱은 다시 서명
- **모두 새로 고침**, 새로 고침 기록, 앱 만료 전 알림
- **위젯:** 앱의 남은 일수를 홈 화면과 잠금 화면에 표시. 자신의 Apple ID로 서명한 AltLoad에서 사용 가능
- **iPhone의 AltServer:** AltStore가 컴퓨터를 찾는 방식 그대로 AltLoad를 찾음

### 앱과 데이터
- **앱 데이터 백업:** 앱 데이터를 저장하고, 복원하거나, `.zip`으로 옮기기
- **비활성화와 활성화:** 무료 Apple ID의 3개 자리 중 하나를 비우고, 나중에 데이터와 함께 앱을 되찾기
- **페어링 파일:** 이 iPhone의 페어링 파일을 SideStore, StikDebug 및 기타 앱에 넣기

### 서명과 Apple ID
- **개발자 포털:** 인증서, App ID, 기기, 앱 그룹, 프로파일 확인 및 관리
- **여러 Apple ID와 팀:** 각 앱은 자신을 서명한 것을 기억함
- **이미 가진 인증서:** 폐기하는 대신 SideStore, AltStore 또는 컴퓨터 도구의 인증서로 서명
- **내보내기:** 암호로 보호된 `.p12`와 `.mobileprovision`
- **권한(Entitlements):** 앱별 기능, 에뮬레이터 및 네트워크 도구용 프리셋 포함

### JIT, 위치, 단축어
- **JIT:** 도구, 단축어, Siri, 홈 화면 또는 `stikjit://`를 포함한 링크에서 실행. 앱을 고정하고 스크립트 실행
- **위치:** 장소를 시뮬레이션하고, 즐겨찾기를 저장하고, 핀까지의 경로를 만들며, GPX, KML, GeoJSON, CSV, 텍스트 파일의 경로를 재생
- **단축어:** 새로 고침, 설치, 위치 설정, VPN 확인, 페어링 파일 넣기, SideStore 로그인 수정 등
- **링크:** `altload://install?url=…`, `altload://source?url=…`, `altload://refresh`, `altload://portal`, `altload://jit` 등

### 설정과 도움말
- **iPhone에서 페어링:** iOS 27에서는 Dynamic Island의 코드를 입력. 컴퓨터 불필요
- **연결 수정:** 인터넷, VPN, 페어링, 개발자 모드, Apple ID, anisette 서버를 점검하고 문제 해결을 도움
- **오류 도움말과 연결 세부사항:** 오류의 의미와, AltLoad가 네트워크에서 무엇을 보고 있는지 확인
- **모바일 데이터(베타):** Wi-Fi가 없을 때 비행기 모드 또는 단축어 두 개로 연결
- **백업 및 복원:** 암호와 키를 제외한 설정과 소스를 파일로 저장. 잠긴 별도의 계정 파일로 Apple ID를 다른 iPhone으로 옮기기
- **로그:** 보고서를 복사하거나 내용이 채워진 GitHub 이슈 열기. 이메일은 가려지며 암호는 절대 기록되지 않음

**언어:** 아랍어, 벵골어, 중국어(간체 및 번체), 네덜란드어, 영어, 프랑스어, 독일어, 그리스어, 힌디어, 인도네시아어, 이탈리아어, 일본어, 한국어, 폴란드어, 포르투갈어(브라질), 루마니아어, 러시아어, 스페인어, 스웨덴어, 타밀어, 태국어, 튀르키예어, 우크라이나어, 베트남어, 말레이어, 페르시아어, 히브리어, 우르두어, 필리핀어, 아제르바이잔어, 카자흐어, 텔루구어, 마라티어, 우즈베크어, 구자라트어, 덴마크어, 노르웨이어, 핀란드어, 아이슬란드어, 체코어, 헝가리어, 칸나다어, 말라얄람어, 스와힐리어

## 문제 해결

문제가 생기면 **설정 › 로그**를 열고 **복사**를 탭하거나, 오류 화면에서 **로그 복사**를 탭하십시오. 이를 [이슈](https://github.com/mirazbakis/AltLoad/issues)에 붙여넣으십시오. 가장 흔한 문제는 아래와 같으며, 전체 목록은 [Troubleshooting](docs/TROUBLESHOOTING.md)(영어)에 있습니다.

<details>
<summary><b>"이 iPhone에 연결할 수 없음" 또는 "Connection refused"</b></summary>
<br>

WireGuard에서 AltLoad 터널이 켜져 있고, 개발자 모드가 켜져 있으며, 이 iPhone이 **도구 › 페어링**에서 페어링되어 있어야 합니다. AltLoad가 요청하면 로컬 네트워크 접근을 허용하십시오. 다른 VPN이나 프록시 앱은 끄십시오. 그래도 실패하면 WireGuard에서 AltLoad를 껐다 켜거나 다시 페어링하십시오.
</details>

<details>
<summary><b>"Couldn't open a tunnel to this device"</b></summary>
<br>

페어링 서비스는 응답했지만 다음 연결이 멈췄습니다. WireGuard에서 AltLoad를 껐다 켜고, 몇 초 기다린 뒤 다시 시도하십시오.
</details>

<details>
<summary><b>로그인 실패</b></summary>
<br>

**설정 › Anisette**를 **자동**으로 두십시오. 그래도 로그인이 실패하면 **Anisette 데이터 재설정**을 탭하고 몇 분 뒤 다시 시도하십시오. Apple의 로그인 서버가 바쁘다(503)고 표시되면 약 10분 기다리십시오. AltLoad가 그 시간 동안 로그인을 일시 중지합니다. AltLoad에 로그인이 일시 중지되었다고 표시되면 표시된 시간만큼 기다리십시오.
</details>

<details>
<summary><b>"사용 가능한 App ID가 부족함"</b></summary>
<br>

무료 Apple ID는 일주일에 App ID를 10개까지 만들 수 있으며, 앱 확장마다 보통 하나가 필요합니다. 설치 전에 **앱 확장**을 **유지, 기본 프로파일 사용** 또는 **확장 제거**로 설정하십시오.
</details>

<details>
<summary><b>"인증서 한도에 도달함"</b></summary>
<br>

무료 Apple ID는 개발용 인증서를 몇 개만 받을 수 있습니다. SideStore나 다른 도구의 인증서가 있다면 **가지고 있는 인증서 사용**을 탭해 아무것도 폐기하지 않고 그 인증서로 서명할 수 있습니다. 그렇지 않으면 AltLoad가 폐기할 인증서를 묻습니다. 그 인증서로 다른 곳에서 서명한 앱은 다시 서명되기 전까지 열리지 않습니다.
</details>

<details>
<summary><b>스토어가 다운로드되지 않음</b></summary>
<br>

스토어의 소스가 모두 다운된 경우, 다른 방법으로 해당 IPA를 구한 뒤 설치 탭의 **+** 메뉴에서 **파일의 IPA**를 사용하십시오.
</details>

## 문서

가이드는 영어로 작성되어 있습니다.

| 가이드 | 내용 |
| :-- | :-- |
| [FAQ](docs/FAQ.md) | 암호, 한도, 폐기, AltLoad가 AltStore 및 SideStore와 다른 점 |
| [Sources](docs/SOURCES.md) | 소스 추가, 업데이트, AltLoad가 읽는 소스 필드 |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | 오류와 해결 방법 |
| [How it works](docs/HOW-IT-WORKS.md) | 페어링, 터널, 서명 및 설치를 단계별로 설명 |
| [altpair](https://github.com/mirazbakis/AltPair) | 컴퓨터 없이 자신의 Apple ID로 AltLoad 설치 |
| [Contributing](CONTRIBUTING.md) | 빌드, 프로젝트 구조, pull request |

## 빌드

Xcode, `aarch64-apple-ios` 및 `aarch64-apple-ios-sim` 타깃이 포함된 Rust, XcodeGen이 필요합니다.

```sh
make test   # 코어와 altpair용 Rust 테스트
make ipa    # build/AltLoad.ipa, 릴리스 빌드와 같이 ad-hoc 서명됨
make sim    # 시뮬레이터 빌드
```

pull request를 열기 전에 [Contributing](CONTRIBUTING.md)을 읽어 주십시오.

| 경로 | 내용 |
| :-- | :-- |
| `ios/` | SwiftUI 앱, 실시간 현황 확장 및 번역 |
| `core/` | 페어링, 기기 터널, 로그인, 서명 및 설치를 담당하는 Rust 코어 |
| `altpair/` | 컴퓨터 없이 Apple ID로 AltLoad를 설치하는 AltLoad 자체 도구. [README](https://github.com/mirazbakis/AltPair)를 참고하십시오 |
| `site/` | GitHub Pages의 설치 페이지 |
| `signing/` | 서명된 설치용 스크립트 및 인증서 팩 |
| `docs/` | 가이드, [How it works](docs/HOW-IT-WORKS.md) 및 릴리스 노트 |

## 라이선스

AltLoad는 MIT 기반의 자체 라이선스로 공개된 오픈 소스입니다. 코드를 읽고, 수정하고, 직접 빌드하고, *"Based on AltLoad by mirazbakis"* 표기와 함께 비상업적 프로젝트에서 일부를 재사용할 수 있습니다. 빌드는 이 저장소와 공식 웹사이트를 통해서만 배포할 수 있습니다. [LICENSE.md](LICENSE.md)를 참고하십시오.

보안 문제는 [SECURITY.md](SECURITY.md)에 설명된 방법으로 신고하십시오. AltLoad를 사용하면 [서비스 약관](https://altload.org/terms.html)에 동의하는 것입니다. AltLoad는 Apple 및 AltLoad가 설치하는 어떤 앱과도 관련이 없습니다.

AltLoad가 사용하는 프로젝트는 [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md)를, 라이선스는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 참고하십시오.
