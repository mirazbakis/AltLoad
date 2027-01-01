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

**[AltLoad이 하는 일](#altload이-하는-일) · [요구 사항](#요구-사항) · [AltLoad 받기](#altload-받기) · [첫 단계](#첫-단계) · [AltLoad 사용하기](#altload-사용하기) · [개인정보 보호](#apple-id와-개인정보) · [도움말](#문제가-생겼을-때) · [빌드](#개발자를-위한-정보)**

[English](README.md) · [简体中文](README.zh-Hans.md) · [Русский](README.ru.md) · [Français](README.fr.md) · 한국어 · [Türkçe](README.tr.md)

</div>

> [!CAUTION]
> **altload.org**와 이 저장소만 공식 출처입니다. AltLoad는 무료이며 Apple ID 암호와 페어링 데이터를 다루므로, 다른 곳에서 받은 사본은 이를 탈취하도록 변조되었을 수 있습니다. 이미 사용했다면 삭제하고 [account.apple.com](https://account.apple.com)에서 Apple ID 암호를 변경하십시오.

## iPhone만 있으면 됩니다

**한 번 페어링하고 한 번 로그인하면, 이후는 AltLoad가 처리합니다.** 내 Apple ID로 앱에 서명하고 설치하며, 만료되기 전에 스스로 새로 고칠 수 있습니다. 케이블도, 컴퓨터를 기다릴 필요도, 하룻밤 사이에 작동을 멈추는 인증서도 없습니다.

<table>
<tr>
<td width="25%" align="center"><b>0</b><br><sub>iOS 27에서 필요한 컴퓨터</sub></td>
<td width="25%" align="center"><b>몇 초</b><br><sub>재설치 없이 앱을 새로 고치는 시간</sub></td>
<td width="25%" align="center"><b>31</b><br><sub>자동화를 위한 단축어 동작</sub></td>
<td width="25%" align="center"><b>80</b><br><sub>지원 언어</sub></td>
</tr>
</table>

- **친구를 위해서도.** 내 iPhone에서 친구의 iPhone에 앱을 설치하세요. 친구도 컴퓨터가 필요 없습니다
- **무료 Apple ID로 작동합니다.** 유료 Apple ID도 작동하며, 앱이 훨씬 오래 유지됩니다
- **AltStore와 함께 작동합니다.** AltLoad도 AltServer 역할을 하므로, AltStore가 컴퓨터 없이 새로 고칠 수 있습니다
- **무료, 광고 없음.** 비밀번호는 Apple에만 전송됩니다

## AltLoad이 하는 일

<table>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/install.svg" width="56" alt=""><br><b>무엇이든 설치</b><br><sub>스토어, 에뮬레이터, 소스, 링크, 내 IPA를 하나씩 또는 대기열로</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/friend.svg" width="56" alt=""><br><b>친구의 iPhone도</b><br><sub>iOS 27에서 친구의 iPhone을 페어링하고, 내 iPhone에서 바로 스토어나 IPA를 설치하세요</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/refresh.svg" width="56" alt=""><br><b>몇 초 만에 새로 고침</b><br><sub>재설치 없이 그 자리에서 새 프로파일. 앱이 만료되기 전에 자동으로</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/signing.svg" width="56" alt=""><br><b>나만의 인증서</b><br><sub>무료든 유료든 내 Apple ID로 서명됩니다. 다른 누구도 모두를 대상으로 폐기할 수 없습니다</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/customize.svg" width="56" alt=""><br><b>나만의 앱으로</b><br><sub>이름, 아이콘, 트윅, 번들 ID, 권한 등을 설정하고, 업데이트해도 유지됩니다</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/jit.svg" width="56" alt=""><br><b>JIT 내장</b><br><sub>탭 한 번, Siri 또는 홈 화면에서, 스크립트와 LiveContainer 지원 포함</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/data.svg" width="56" alt=""><br><b>데이터 보존</b><br><sub>앱을 백업하거나 iPhone에서 제거했다가 그대로 되돌릴 수 있습니다</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/location.svg" width="56" alt=""><br><b>위치 설정</b><br><sub>장소, 여러 경유지가 있는 경로, GPX, KML 또는 GeoJSON 파일</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/history.svg" width="56" alt=""><br><b>이전 버전으로 되돌리기</b><br><sub>AltLoad나 소스에 남아 있는 동안, 설치했던 모든 버전을 탭 한 번으로</sub></td>
</tr>
<tr>
<td width="33%" valign="top"><img src="docs/assets/icons/shortcuts.svg" width="56" alt=""><br><b>자동화</b><br><sub>31개의 단축어 동작, Siri, 링크, 위젯과 알림</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/help.svg" width="56" alt=""><br><b>무엇이 잘못됐는지 확인</b><br><sub>버튼 하나로 설정을 점검하고, 충돌 보고서가 앱이 닫힌 이유를 쉬운 말로 알려 줍니다</sub></td>
<td width="33%" valign="top"><img src="docs/assets/icons/logs.svg" width="56" alt=""><br><b>앱을 실시간으로 보기</b><br><sub>사용하는 동안 앱이 로그에 기록하는 내용을 보고, 필터링하고 공유하세요</sub></td>
</tr>
</table>

모든 기능은 [모든 기능](#모든-기능)에 나와 있습니다.

## 요구 사항

| iOS | 작동 | 페어링 |
| :-- | :-- | :-- |
| **27 이상** | 예 | iPhone에서, 컴퓨터 없이 |
| **26.4 ~ 26.x** | 예 | 컴퓨터에서 한 번 만든 원격 페어링 파일을 가져옵니다. [iloader](https://github.com/nab138/iloader) 또는 [idevice_pair](https://github.com/jkcoxson/idevice_pair) 사용 |
| **17.4 ~ 26.3** | 예 | 두 도구 중 하나로 컴퓨터에서 한 번 만든 페어링 파일을 가져옵니다 |
| **17.3 이하** | 아니요 | 지원되지 않음 |

추가로 필요한 것:

- **Apple ID.** 무료 Apple ID를 쓰면 앱이 7일간 유지되고, 동시에 3개까지 둘 수 있습니다. 유료 개발자 계정이면 1년간 유지됩니다
- **개발자 모드,** **설정 › 개인정보 보호 및 보안 › 개발자 모드**에서 켜기
- App Store의 **[WireGuard](https://apps.apple.com/app/wireguard/id1441195209)**. iPhone이 스스로 연결할 수 있게 해 주는 "AltLoad" 터널을 실행합니다. [필요한 이유](docs/FAQ.md#why-does-it-need-wireguard)
- **AltLoad DNS 프로필.** 모든 설치 방식에 필요합니다. [altload.org](https://altload.org/)에서 받을 수 있습니다

## AltLoad 받기

방식을 하나 고르십시오. 어떤 방식을 고르든 이후 AltLoad가 설치하는 앱은 내 Apple ID로 서명됩니다.

| 방법 | 적합한 경우 | 방법 설명 |
| :-- | :-- | :-- |
| **[Apple ID로 설치](https://altload.org/altpair/)** | iOS 27 이상에서 처음부터 내 인증서 사용 | [altpair](https://github.com/mirazbakis/AltPair)가 무료 a-Shell mini 앱에서 실행되어 iPhone에서 AltLoad를 서명합니다 |
| **[직접 설치](https://altload.org/direct)** | 가장 빠른 시작 | Safari에서 페이지를 열고 DNS 프로필을 추가한 뒤 설치를 누르십시오. 공유 인증서를 쓰므로 폐기될 수 있습니다 |
| **[AltStore 또는 SideStore](https://altdirect.app/?url=https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json)** | 이미 하나를 쓰고 있음 | 소스를 추가하고 거기서 업데이트를 받으십시오 |
| **[직접 서명 도구](https://github.com/mirazbakis/AltLoad/releases/latest)** | IPA를 직접 서명함 | 최신 릴리스에서 `AltLoad.ipa`를 내려받으십시오 |

AltLoad가 열리지 않으면 **설정 › 일반 › VPN 및 기기 관리**에서 개발자를 신뢰하십시오.

## 첫 단계

**1. iPhone을 페어링하십시오.** 한 번만 하면 됩니다. Apple ID로 설치를 사용했다면 이미 끝난 것입니다.

- **iOS 27 이상:** AltLoad에서 **도구 › 페어링**을 연 다음, **설정 › 개인정보 보호 및 보안 › 개발자 모드 › AltLoad와 페어링**으로 가서 코드를 입력하십시오
- **iOS 17.4 ~ 26:** **도구 › 페어링**에서 **페어링 파일 가져오기**를 누르고 컴퓨터에서 만든 파일을 고르십시오

**2. 터널을 켜십시오.** AltLoad는 **설정 › VPN**에서, 또는 설치 탭의 VPN 단계에서 이 터널을 WireGuard에 추가합니다. WireGuard에서 **AltLoad**를 켜십시오.

**3. 스토어를 설치하십시오.** **설치** 탭에서 하나를 고르고 Apple ID로 로그인하십시오.

**4. 앱을 더 설치하십시오.** 설치 탭의 **+** 메뉴에는 **파일의 IPA**, **링크의 IPA**, **소스**가 있습니다.

## AltLoad 사용하기

### 앱 만료 막기

자동 새로 고침을 켜 두면 AltLoad가 앱이 만료되기 전에 갱신합니다. 터널이 켜져 있고 암호가 저장되어 있어야 합니다. 새로 고침은 보통 프로필만 바꾸므로 몇 초밖에 걸리지 않고 데이터도 그대로 남습니다. **모두 새로 고침**, 단축어, 또는 컴퓨터를 찾는 방식으로 AltLoad를 찾는 AltStore를 쓸 수도 있습니다.

### 친구의 iPhone에 설치하기

친구의 iPhone은 개발자 모드가 켜진 iOS 27이어야 하며, 내 것과 같은 Wi-Fi 또는 개인용 핫스팟에 연결되어 있어야 합니다.

1. **도구 › 다른 iPhone**을 열고 **다른 iPhone 페어링**을 누르십시오.
2. 다른 iPhone에서 **설정 › 개인정보 보호 및 보안 › 개발자 모드**를 열고 **AltLoad와 페어링**을 누르십시오. 내 iPhone에 표시된 코드를 입력하십시오.
3. Apple ID로 로그인하고, 스토어 또는 IPA를 고른 뒤 설치하십시오.

### JIT 켜기

**도구 › JIT**를 열고 앱을 고르십시오. Siri, 단축어, 홈 화면 바로 가기, 링크로도 할 수 있습니다. LiveContainer 안의 앱도 작동합니다.

### 단축어로 자동화하기

AltLoad에는 31개의 동작이 있습니다. 주요 동작은 다음과 같습니다:

| 대상 | 동작 |
| :-- | :-- |
| **앱** | 모든 앱 새로 고침, 앱 새로 고침, 앱 가져오기, 남은 일수 가져오기 |
| **설치** | 스토어 설치, IPA 설치, 링크에서 IPA 설치, 소스 추가 |
| **JIT** | JIT 활성화, JIT로 앱 열기 |
| **위치** | 위치 설정, 저장된 장소로 이동, 장소로 이동, 경로 재생, 위치 재설정 |
| **설정** | AltLoad VPN 켜기, AltLoad VPN이 켜져 있나요, 페어링 파일 넣기, SideStore 로그인 수정 |

Siri는 *"Refresh my apps with AltLoad"*, *"Reset my location with AltLoad"*처럼 몇 가지를 음성으로 알아들습니다.

### 링크로 AltLoad 열기

| 링크 | 동작 |
| :-- | :-- |
| `altload://install?url=…` | 다운로드 전에 IPA를 검토할 수 있도록 보여 줍니다 |
| `altload://source?url=…` | 소스 추가를 제안합니다 |
| `altload://enable-jit?bundle-id=…` | 앱의 JIT 활성화를 요청합니다. `stikjit://enable-jit` 링크도 작동합니다 |
| `altload://refresh` | 바로 새로 고침을 시작합니다 |
| `altload://pair`, `jit`, `location`, `certificates`, `portal`, `app-ids`, `apps` | 해당 도구를 엽니다 |

`url=` 뒤에 넣는 주소는 퍼센트 인코딩하십시오.

## 모든 기능

<details>
<summary><img src="docs/assets/icons/install.svg" width="20" align="top" alt=""> <b>설치</b></summary>
<br>

- **스토어:** AltStore Classic과 Beta, SideStore와 SideStore + LiveContainer(안정 또는 나이틀리). 그리고 Husk, UTM, MeloNX, Madeira
- **내 IPA:** 파일, 링크 또는 다른 앱의 공유 시트에서. 메모리 한도 증가가 자동으로 적용됩니다
- **소스:** AltStore, ESign, Scarlet 및 일반 앱 목록을 추가하세요. 앱 페이지에는 스크린샷, 권한, 릴리스 노트, 이전 버전이 있습니다
- **뉴스:** 소스의 게시물을 한 페이지에서
- **설치 전 확인:** 크기, 버전, 번들 ID, SHA-256을 소스와 비교하고, 앱이 요청할 수 있는 항목을 보여 줍니다
- **기록:** 설치한 모든 버전과 그 버전으로 돌아가는 방법
- **대기열:** 여러 앱을 고르고 차례로 설치하세요
- **친구의 iPhone:** iOS 27의 다른 iPhone을 페어링하고 내 iPhone에서 스토어나 내 IPA를 설치하세요
- **Dynamic Island에서:** 설치가 얼마나 진행됐는지, 언제 사용자가 필요한지 보여 줍니다. 다른 앱을 쓰는 동안에도 계속됩니다
- **실행할 수 없는 항목을 미리 알려 줍니다:** 더 새로운 iOS나 더 많은 공간이 필요한 앱은 서명되기 전에 멈춥니다

</details>

<details>
<summary><img src="docs/assets/icons/customize.svg" width="20" align="top" alt=""> <b>사용자화</b></summary>
<br>

- **내 방식으로:** IPA의 이름, 아이콘, 번들 ID, 버전, Info.plist, 권한을 바꾸거나 Liquid Glass를 강제로 켜고 끌 수 있습니다
- **트윅:** `.dylib`, `.deb`, `.zip` 트윅, 프레임워크, 확장을 추가하고 필요 없는 부분은 제거하세요
- **URL 스킴:** 직접 추가해서 같은 앱의 두 사본을 구분하세요
- **내부 보기:** IPA의 파일, Info.plist, 권한, 라이브러리
- **내보내기:** 수정한 앱이나 서명된 앱을 IPA로 저장하세요
- **스토어도 마찬가지:** SideStore, AltStore 등은 업데이트할 때도 변경 사항을 유지합니다

</details>

<details>
<summary><img src="docs/assets/icons/refresh.svg" width="20" align="top" alt=""> <b>새로 고침</b></summary>
<br>

- **그 자리에서 갱신:** 재설치 없이 몇 초 만에 새 프로파일
- **AltLoad도:** 내 Apple ID로 서명하면 다른 앱처럼 스스로 새로 고치고 업데이트합니다
- **자동 새로 고침:** 터널이 켜져 있고 비밀번호가 저장되어 있으면 앱이 만료되기 전에 갱신하고, 폐기된 앱은 다시 서명합니다
- **메모:** 앱에 대한 한 줄 메모를 작성하면 앱 이름 아래에 표시됩니다
- **앱별 진행 상황:** 새로 고침 중에는 목록에서 바로 확인할 수 있습니다
- **원하지 않는 업데이트 건너뛰기:** 더 새로운 업데이트가 나올 때까지
- **모두 새로 고침, 모두 업데이트**, 새로 고침 기록, 앱이 만료되기 전이나 업데이트가 있을 때 알림
- **위젯:** 홈 화면과 잠금 화면에서 앱의 남은 일수를 보여 줍니다. 내 Apple ID로 서명한 AltLoad용
- **iPhone의 AltServer:** AltStore가 컴퓨터를 찾는 것처럼 AltLoad를 찾습니다

</details>

<details>
<summary><img src="docs/assets/icons/data.svg" width="20" align="top" alt=""> <b>앱과 앱 데이터</b></summary>
<br>

- **앱 데이터 백업:** 앱 데이터를 저장하고 복원하거나 `.zip`으로 옮기세요
- **비활성화와 활성화:** 무료 Apple ID의 3개 자리 중 하나를 비우고, 나중에 데이터와 함께 앱을 되돌리세요
- **페어링 파일:** 이 iPhone의 페어링 파일을 SideStore, StikDebug 등 다른 앱에 넣으세요

</details>

<details>
<summary><img src="docs/assets/icons/signing.svg" width="20" align="top" alt=""> <b>서명과 Apple ID</b></summary>
<br>

- **개발자 포털:** 인증서, App ID, 기기, 앱 그룹, 프로파일을 보고 관리하세요
- **여러 Apple ID와 팀:** 각 앱이 자신을 서명한 계정을 기억합니다
- **이미 가진 인증서:** 폐기하는 대신 SideStore, AltStore 또는 컴퓨터 도구의 인증서로 서명하세요
- **내보내기:** 비밀번호로 보호된 `.p12`와 `.mobileprovision`
- **권한:** 앱별 기능 설정, 에뮬레이터와 네트워크 도구용 프리셋 포함

</details>

<details>
<summary><img src="docs/assets/icons/jit.svg" width="20" align="top" alt=""> <b>JIT, 위치, 단축어</b></summary>
<br>

- **JIT:** 도구, 단축어, Siri, 홈 화면이나 `stikjit://`를 포함한 링크에서 실행하세요. LiveContainer가 스스로 다시 열려도 따라갑니다. 앱을 고정하고 스크립트를 실행하세요
- **위치:** 장소를 시뮬레이션하고, 즐겨찾기를 저장하고, 여러 경유지가 있는 경로를 계획하고, 일시 정지하고, 끝나는 방식을 고르고, GPX, KML, GeoJSON, CSV, 텍스트 파일의 경로를 재생하세요. 잠시 후 자동으로 멈출 수 있습니다
- **단축어:** 새로 고침, 설치, 위치 설정, VPN 확인, 페어링 파일 넣기, SideStore 로그인 수정 등
- **링크:** `altload://install?url=…`, `altload://source?url=…`, `altload://refresh`, `altload://portal`, `altload://jit` 등

</details>

<details>
<summary><img src="docs/assets/icons/help.svg" width="20" align="top" alt=""> <b>설정과 도움말</b></summary>
<br>

- **iPhone에서 페어링:** iOS 27에서는 Dynamic Island에 나오는 코드를 입력하세요. 컴퓨터는 필요 없습니다
- **연결 수정:** 인터넷, VPN, 페어링, 개발자 모드, Apple ID, anisette 서버를 확인하고 문제를 고치는 데 도움을 줍니다
- **실시간 로그:** 앱이 실행되는 동안 기록하는 내용을 한 앱 또는 모든 앱에 대해 보여 줍니다
- **이 iPhone:** 배터리 상태와 충전 횟수, 여유 공간, 재시동
- **집에서는 VPN 없이:** 10.7.0.1을 iPhone으로 되돌려 보내도록 설정된 라우터용
- **충돌 보고서:** 어떤 앱이 충돌했는지와 그 이유를 쉬운 말로 알려 주고, 개발자에게 보낼 보고서를 제공합니다
- **오류 도움말과 연결 정보:** 오류의 의미와 AltLoad가 네트워크에서 보는 정보
- **VPN 없이(베타):** 예를 들어 iloader로 컴퓨터에서 만든 페어링 파일에만 해당합니다. 그러면 AltLoad가 Wi-Fi나 개인용 핫스팟으로 스스로 연결합니다. AltLoad 안에서 직접 페어링했다면 여전히 VPN이 필요합니다
- **서버 상태:** 지금 응답하는 anisette 서버와 그 속도
- **모양:** AltLoad의 색과 소리
- **모바일 데이터(베타):** Wi-Fi가 없을 때 비행기 모드나 단축어 두 개로 연결하세요
- **백업과 복원:** 설정과 소스를 파일로 저장합니다. Apple ID 비밀번호는 옵션을 켠 경우에만 포함되며, 직접 고른 비밀번호로 잠급니다. 별도로 잠긴 계정 파일로 Apple ID를 다른 iPhone으로 옮길 수 있습니다
- **로그:** 보고서를 복사하거나 채워진 GitHub 이슈를 엽니다. 이메일은 가려지고 비밀번호는 절대 기록되지 않습니다

</details>

## Apple ID와 개인정보

- **암호는 Apple에만 전송됩니다.** 저장하면 이 iPhone의 키체인에 남습니다
- **anisette 서버는 암호를 보지 않습니다.** 이 서버는 Apple 로그인이 요구하는 데이터만 제공합니다
- **AltStore와 SideStore는 iPhone에서 대신 로그인될 수 있습니다.** 직접 하고 싶다면 설치할 때 이 옵션을 끄십시오
- **분석 기능도 AltLoad 계정도 없습니다.** 로그는 공유하기 전까지 iPhone에만 머무르며, 이메일은 가려지고 암호는 기록되지 않습니다
- **코드는 공개되어 있으므로** 누구나 이 모든 것을 확인할 수 있습니다

이는 **altload.org**와 이 저장소의 빌드에 해당합니다. 다른 곳에서 받은 사본은 누구도 보장할 수 없습니다.

## 문제가 생겼을 때

1. **설정 › 연결 수정**을 실행하십시오. 설치에 필요한 것을 모두 확인하고 잘못된 부분을 고치는 방법을 보여 줍니다.
2. 아래에서 오류를 찾거나, 전체 [문제 해결](docs/TROUBLESHOOTING.md) 안내서를 보십시오.
3. 여전히 막혔나요? **설정 › 로그**에서 **복사**를 누르거나 오류 화면의 **로그 복사**를 누른 뒤, [이슈](https://github.com/mirazbakis/AltLoad/issues)에 붙여 넣으십시오. [Discord](https://discord.gg/KZQFCpcrss)에서 물어볼 수도 있습니다.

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

**설정 › Anisette**를 **자동**으로 두십시오. 그래도 로그인이 실패하면 **Anisette 데이터 재설정**을 탭하고 몇 분 뒤 다시 시도하십시오. Apple의 로그인 서버가 바쁘다(503)고 표시되면 약 10분 기다리십시오.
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

## 개발자를 위한 정보

Xcode, `aarch64-apple-ios` 및 `aarch64-apple-ios-sim` 타깃이 포함된 Rust, XcodeGen이 필요합니다.

```sh
make test   # 코어와 altpair용 Rust 테스트
make ipa    # build/AltLoad.ipa, 릴리스 빌드와 같이 ad-hoc 서명됨
make sim    # 시뮬레이터 빌드
```

| 경로 | 내용 |
| :-- | :-- |
| `ios/` | SwiftUI 앱, 실시간 현황 확장 및 번역 |
| `core/` | 페어링, 기기 터널, 로그인, 서명 및 설치를 담당하는 Rust 코어 |
| `altpair/` | 컴퓨터 없이 Apple ID로 AltLoad를 설치하는 AltLoad 자체 도구. [README](https://github.com/mirazbakis/AltPair)를 참고하십시오 |
| `site/` | GitHub Pages의 설치 페이지 |
| `signing/` | 서명된 설치용 스크립트 및 인증서 팩 |
| `docs/` | 가이드, [How it works](docs/HOW-IT-WORKS.md) 및 릴리스 노트 |

이슈와 풀 리퀘스트를 환영합니다. 풀 리퀘스트를 열기 전에 [기여 안내](CONTRIBUTING.md)를 읽고, 보안 문제는 [SECURITY.md](SECURITY.md)에 설명된 대로 신고하십시오.

## 라이선스

AltLoad는 MIT 기반의 자체 라이선스로 공개된 오픈 소스입니다. 코드를 읽고, 수정하고, 직접 빌드하고, *"Based on AltLoad by mirazbakis"* 표기와 함께 비상업적 프로젝트에서 일부를 재사용할 수 있습니다. 빌드는 이 저장소와 공식 웹사이트를 통해서만 배포할 수 있습니다. [LICENSE.md](LICENSE.md)를 참고하십시오.

AltLoad를 사용하면 [서비스 약관](https://altload.org/terms.html)에 동의하는 것입니다. AltLoad는 Apple이나 AltLoad가 설치하는 어떤 앱과도 관련이 없습니다.

AltLoad가 사용하는 프로젝트는 [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md)를, 라이선스는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 참고하십시오.
