
---

```markdown
# 🚀 Flutter 개발 환경 구축 가이드 (Windows)

이 문서는 SSAFY 프로젝트 진행을 위한 Flutter 프론트엔드 환경 설정 및 트러블슈팅 과정을 기록한 문서입니다.

## 1. Flutter SDK 설치 및 환경 변수 설정

### ❌ 발생 오류
- `bash: flutter: command not found`

### ✅ 해결 방법
1. [Flutter 공식 홈페이지](https://docs.flutter.dev/get-started/install/windows)에서 SDK 다운로드 후 압축 해제 (예: `C:\flutter`)
2. **시스템 환경 변수 편집** > **사용자 변수** 중 `Path` 선택 > **편집**
3. `C:\flutter\bin` 경로 추가 후 저장
4. 모든 터미널(VS Code, Git Bash 등)을 종료 후 재실행

---

## 2. Android 툴체인 설정 (Android Toolchain)

### ❌ 발생 오류
- `[X] Android toolchain - Unable to locate Android SDK.`

### ✅ 해결 방법
1. **Android Studio 설치:** [공식 사이트](https://developer.android.com/studio)에서 설치.
2. **SDK 설치:** Android Studio 실행 후 `Setup Wizard`를 통해 SDK, SDK Platform-Tools, SDK Build-Tools 설치.
3. **Flutter와 SDK 연결:** 터미널에 아래 명령 실행 (본인의 SDK 경로 확인)
   ```bash
   flutter config --android-sdk "C:\Users\<사용자명>\AppData\Local\Android\Sdk"

```

---

## 3. Android 라이선스 동의

### ❌ 발생 오류

* Android 라이선스 미동의로 인한 빌드 불가

### ✅ 해결 방법

터미널에서 아래 명령을 실행하고 모든 물음에 `y`를 입력하여 동의 완료.

```bash
flutter doctor --android-licenses

```

---

## 4. 설치 결과 확인 및 프로젝트 생성

### ✅ 최종 확인

터미널에서 아래 명령어를 입력하여 Android 항목에 `[√]`가 표시되는지 확인합니다.

```bash
flutter doctor

```

### 🆕 프로젝트 시작

```bash
# 프로젝트 생성
flutter create ar_navigation_app

# 프로젝트 폴더 이동
cd ar_navigation_app

# VS Code 실행
code .

```

---

## 🛠 필수 확장 프로그램 (VS Code)

* **Flutter**: Dart 지원 및 시뮬레이터 연동
* **Dart**: Flutter의 기본 언어 지원
* **Material Icon Theme**: 파일 구조 가독성 향상
