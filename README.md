# 약손케어

Android와 iOS에서 같은 Flutter 코드로 실행하는 약손케어 체험판입니다. 각 GitHub 저장소에는 해당 플랫폼의 앱 프로젝트가 들어 있습니다.

## 실행

Flutter 3.41.9에서 작업했습니다. 저장소를 받은 다음 아래 명령으로 실행할 수 있습니다.

    flutter pub get
    flutter analyze
    flutter test
    flutter run

Android 빌드에는 JDK 17과 Android SDK가 필요합니다. iOS 빌드에는 macOS와 Xcode가 필요합니다. GitHub Actions에서도 플랫폼별 빌드를 확인합니다.

## NFC 복약 확인 체험

1. **내 약통 → 약통 태그 읽기 → 예시 태그로 체험**을 선택합니다.
2. **약 먹었어요**를 누르면 가상 아침 복약 기록이 이 기기에 저장됩니다.
3. 다시 같은 태그를 읽으면 먼저 남긴 기록 시각이 표시됩니다.
4. **가족 화면**에서 같은 기기의 기록을 확인할 수 있습니다. 내 약통의 **체험 설정**으로 가상 시간을 바꿔 복약 시간 창과 보호자 호칭을 확인할 수 있습니다.

인앱 NFC를 실물 스티커로 확인하려면 NDEF URI 레코드로 `https://yakson.example/tag/demo-pillbox`를 기록합니다. Android NFC 지원 기기나 Core NFC를 지원하는 서명된 iPhone 빌드가 필요합니다. 앱에서 처리하는 것은 이 체험용 URL이고, 계정에 실제 약통 UID를 등록하는 기능은 서버 연동 단계입니다.

앱 밖에서 열려면 운영 HTTPS 도메인에서 Android App Links와 iOS Universal Links를 검증해야 합니다. Android는 `ORG_GRADLE_PROJECT_yaksonTagHost`, iOS는 Runner 설정의 `YAKSON_TAG_HOST`, Flutter는 `--dart-define=YAKSON_TAG_HOST=...`에 같은 호스트를 둡니다. 도메인에 Android 앱 ID와 서명 인증서 지문이 들어간 `/.well-known/assetlinks.json`, iOS Team ID와 번들 ID가 들어간 `/.well-known/apple-app-site-association`을 배포하고 연결 경로를 `/tag/*`로 제한합니다. iPhone에서는 백그라운드 태그를 읽으면 iOS 알림이 뜨며, 알림을 탭해 앱을 엽니다.

## 구현 범위

- 어르신 홈, 복약 확인 화면, NFC 대기 화면, 미등록·시간 외·중복 상태, 내 약통, 가족 복약 요약
- 가상 복약 슬롯 및 30일 범위의 기기 내 체험 기록, 3초 길게 누르기와 취소 가능한 5초 긴급 요청 연습
- Figma 어르신 홈 및 NFC 프레임의 디자인 토큰과 아이콘을 사용했습니다. 체험 안내와 태그 모의 실행 버튼을 추가했습니다.
- 가상 일정과 데이터만 사용합니다. 실사용에는 인증 및 동의, 보호자 연결, 서버 복약 동기화와 푸시, 응급 연락, 확인된 약 정보, 포탈, 의료데이터 보호와 감사 기록이 필요합니다. 자동 복약 알림, AI 통화, 음성 명령, OCR도 후속 범위입니다.

## 공통 코드

두 저장소의 `lib/`, `test/`, `assets/`, `pubspec.yaml`, `pubspec.lock`은 같은 버전으로 유지합니다. 네이티브 설정과 빌드 워크플로는 각 저장소에서 관리합니다.
