드디어 환경 설정의 큰 산을 다 넘으셨네요! SSAFY 프로젝트의 성공적인 시작을 위해, 팀원들과 공유하거나 본인이 나중에 참고하기 좋은 **`README.md`** 형식의 설치 가이드를 정리해 드립니다.

이 내용을 프로젝트 루트 폴더에 `README.md` 또는 `SETTING_GUIDE.md`로 저장해서 사용하세요.

---

# 🚀 AR Navigation Project Setup Guide

이 문서는 **Flutter(Frontend)**와 **Android(Samsung One UI)** 환경에서 프로젝트를 실행하기 위한 전체 세팅 과정을 담고 있습니다.

---

## 🛠 1. 개발 환경 필수 요구 사항

* **OS**: Windows 11
* **IDE**: Visual Studio Code (VS Code)
* **Framework**: Flutter (Stable Channel)
* **Language**: Dart

---

## ⚙️ 2. Flutter SDK 설치 및 경로 설정

1. **SDK 다운로드**: [Flutter 공식 사이트](https://docs.flutter.dev/get-started/install/windows)에서 최신 Stable 버전을 다운로드합니다.
2. **압축 해제**: `C:\flutter`와 같이 권한 문제가 없는 경로에 압축을 풉니다.
3. **환경 변수(Path) 등록**:
* `시스템 환경 변수 편집` > `환경 변수` > `사용자 변수 - Path` 선택 > `편집`
* `C:\flutter\bin` 경로 추가 (본인의 설치 경로에 맞게 수정)


4. **확인**: 터미널 재실행 후 `flutter --version` 입력

---

## 🤖 3. Android 툴체인 및 SDK 설정 (중요)

### 3.1 Android Studio & SDK 설치

1. [Android Studio](https://developer.android.com/studio) 설치 후 실행.
2. **SDK Manager** 진입 (Settings > Languages & Frameworks > Android SDK).
3. **SDK Tools** 탭에서 아래 항목 반드시 체크 후 설치:
* `Android SDK Command-line Tools (latest)` ✅ (이게 없으면 오류 발생)
* `Android SDK Platform-Tools` ✅



### 3.2 Flutter 라이선스 동의

터미널에서 아래 명령어를 실행하고, 모든 질문에 `y`를 입력하여 동의합니다.

```bash
flutter doctor --android-licenses

```

---

## 💻 4. VS Code 설정

1. **Extensions 설치**:
* `Flutter` (Dart는 자동으로 함께 설치됩니다.)
* `Material Icon Theme` (추천: 폴더 구조 가독성 향상)


2. **터미널 설정**: Git Bash 또는 PowerShell을 기본 터미널로 사용합니다.

---

## 🚀 5. 프로젝트 시작하기

```bash
# 1. 프로젝트 생성 - 생성되있어서 생략 가능
$ flutter create ar_navigation_app

# 2. 프로젝트 폴더로 이동 - 폴더 생성되있어서 생략 가능
$ cd ar_navigation_app

# 3. 환경 검사 (모든 항목이 [√] 인지 확인)
$ flutter doctor

# 4. 앱 실행 (크롬 또는 안드로이드 에뮬레이터/실기기)
$ flutter run

```

---

## ⚠️ 트러블슈팅 (Troubleshooting)

| 문제 상황 | 해결 방법 |
| --- | --- |
| `flutter: command not found` | 시스템 환경 변수 Path에 `.../flutter/bin`이 등록되었는지 확인하세요. |
| `cmdline-tools component is missing` | Android Studio의 SDK Manager에서 `Command-line Tools`를 설치하세요. |
| `Android license status unknown` | `flutter doctor --android-licenses` 명령을 실행하세요. |
| `Visual Studio not installed` | Windows 데스크톱 앱 개발용이므로, 모바일 전용 개발 시 무시해도 좋습니다. |

