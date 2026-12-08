<a id="top"></a>

# Android Accessibility Focus Probe
[한국어로 보기](#ko) · [Read in English](#en)

<a id="ko"></a>

## 한국어

<a id="ko-ai"></a>

### 이 프로젝트는 무엇인가 — AI가 TalkBack으로 접근성을 진단하게 하는 도구

AI 에이전트는 앱 코드를 읽을 수 있지만, 폰에서 TalkBack이 무엇을 읽어 주는지는 듣지 못합니다. 이 도구는 AI에게 귀(TalkBack이 읽으라고 요청한 문장을 텍스트로 남기는 기록기)와 손(TalkBack 사용자처럼 스와이프·터치 탐색·두 번 탭을 보내고 초점을 조회하는 도우미 앱)을 주어, 사람의 감독 아래 AI가 Android 앱의 TalkBack 접근성을 진단하게 합니다.
개발자·QA 담당자·접근성 컨설턴트를 위한 도구입니다.

AI 모델이나 AI 서비스 API는 포함하지 않습니다. Claude Code나 Codex처럼 터미널 명령을 실행할 수 있는 도구에서 `adb`, `curl`, 로컬 파일 읽기로 사용할 수 있습니다. 사람도 AI 없이 폰을 직접 탐색하며 발화 요청을 기록할 수 있습니다.

#### 소스 코드가 있을 때와 없을 때

- **소스 코드가 있을 때:** 어느 요소에 어떤 순서로 초점이 갔고 TalkBack이 무엇을 읽으려 했는지 살펴봅니다. 그런 다음 앱 코드에서 접근성 이름(라벨), `contentDescription`, 역할, 상태를 어떻게 정했는지 확인해 비교합니다. 예를 들어 화면에 안내 문구가 보이는데 입력창에 초점을 뒀을 때 ‘수정 창’ 같은 역할 이름만 읽힌다면, 코드에서 안내 문구가 그 입력창과 어떻게 연결되는지 확인합니다. 실제 문구는 기기 언어와 버전마다 다를 수 있습니다.
- **소스 코드가 없을 때:** 테스트 허가를 받은 출시 앱처럼 코드를 볼 수 없다면, 스크린샷에 보이는 내용과 실제로 관찰한 초점 순서·발화 요청을 비교합니다. 어떤 화면의 어느 요소에서 무엇이 빠지거나 건너뛰어졌는지 보고하되, 보지 못한 코드에서 원인을 단정하지 않습니다.

#### 이 진단에는 Google TalkBack만 사용

발화 기록을 사용하는 이 절차에서는 **Google TalkBack(`com.google.android.marvin.talkback`)만 사용하세요.** Galaxy S23(Android 16)의 Samsung TalkBack 16.2는 VERBOSE에서도 `logcat`에 발화 문장이 남지 않았습니다. 다른 기기·버전은 확인하지 않았습니다. 다른 스크린리더에서도 초점 조회나 제스처는 동작할 수 있지만, 이 절차에 필요한 발화 기록은 확인되지 않았습니다.

#### AI에게 요청하기 전 준비 체크리스트

- [ ] 허가된 테스트 기기·계정과 합성 데이터만 사용합니다. 앱 패키지·버전과 탐색 범위, 허용할 화면 이동(예: 목록 → 상세 → 뒤로)을 정합니다. 소스가 있다면 에이전트의 열람 권한도 확인합니다.
- [ ] 신뢰할 수 있는 PC에 저장소, Python 3.9 이상, `adb`, `curl`을 준비합니다. 폰에서 USB 디버깅을 켜고 이 PC의 연결을 허용합니다. `adb devices`로 기기를 확인하고 여러 대라면 `ANDROID_SERIAL`로 지정합니다.
- [ ] 삼성폰이면 Google TalkBack을 설치해 테스트 스크린리더로 사용합니다. [빠른 시작](#ko-quick-start)에 따라 VERBOSE 설정과 재시작, 기록기의 새 줄 확인, 도우미 설치·활성화 및 로컬 연결·인증 확인을 마칩니다.
- [ ] 기록기는 별도 터미널에서 계속 실행합니다. 빠른 시작에서 만든 `TOKEN`을 Bash에서 `export ARTEMIS_TOKEN="$TOKEN"`으로 전달하고 그 셸에서 에이전트를 시작합니다. 에이전트가 `curl` 요청의 `X-Artemis-Token` 헤더에 값을 넣기 위한 변수입니다. 도우미 앱은 이 변수를 직접 읽지 않지만 `sweep_report.py`는 읽습니다. 값은 프롬프트에 붙여 넣거나 출력하지 않습니다.
- [ ] 점검 대상 앱만 띄운 테스트 환경에서는 AI가 점검에 필요한 기록과 화면 캡처를 읽는 것이 정상 사용입니다. 클라우드 AI라면 자료가 서비스로 전송됩니다. 개인 계정·금융·인증 화면을 띄우지 말고 회사 정책을 먼저 확인하세요. 전달 전 다른 앱의 알림과 출처가 불분명한 발화를 걸러 내세요. [보안·개인정보](#ko-privacy)를 참고하세요.

#### AI에게 요청하는 공통 프롬프트

대괄호를 채우고, 끝에 코드 유무에 맞는 문장을 하나 붙이세요.

```text
[도구 저장소 경로]/README.md를 읽으세요. 열 수 없으면 멈추고 알려 주세요.
내가 지켜보는 동안 [허가된 기기]의 [테스트 앱 패키지/버전]에서 [허용한 화면 이동]만 점검하세요.
도우미 주소는 http://127.0.0.1:18889입니다. curl 요청의 X-Artemis-Token 헤더에
환경 변수 ARTEMIS_TOKEN을 쓰되 값을 출력하지 마세요.
허용한 범위에서 /focus/swipe, /focus/next, /focus/prev, 범위를 제한한 /sweep,
/focus/current를 사용하세요. 미리 승인한 화면 이동은 /act/at-text, /focus/double-tap 등으로
실행해도 됩니다. 실행 전 /focus/current로 대상 이름을 확인하고 실행 후 도착 화면을 확인하세요.
대상이 불분명하거나 민감한 화면이면 멈추고 물으세요. 어떤 명령으로도 결제·삭제·전송·인증·설정 변경은 하지 마세요.

도구 저장소의 tools/talkback-logger/logs/YYYY-MM-DD.txt(날짜는 폰 시각 기준)에서
각 제스처 직전의 파일 크기를 기록하고 이후 추가된 줄만 초점과 비교하세요.
새 줄이 없으면 읽기를 두 번 더 시도한 뒤 ‘미확인’으로 표시하세요. 동작을 반복 실행하지 마세요.
합성 테스트 화면은 adb exec-out screencap -p로 비교할 수 있습니다. uiautomator dump는 쓰지 마세요.
다른 앱의 알림이 보이는 캡처나 출처가 불분명한 발화는 AI 서비스에 넘기기 전에 제외하세요.
개인 계정·금융·인증 화면은 열거나 수집하지 말고, 점검이 끝난 로그는 공유·동기화하지 마세요.

[보고서 경로]에 화면 및 재현 단계, 보이는 내용, 관찰한 초점 순서, 발화 요청, 사용자 영향,
개선 제안과 사람이 다시 확인할 점을 구분해 적으세요. 불명확한 증거는 ‘미확인’으로 남기세요.
```

- **앱 코드 있음:** “[앱 소스 경로]에서 접근성 이름·역할·상태를 설정하는 코드와 관찰 결과를 비교하고, 관련 파일·줄과 원인 후보를 적으세요.”
- **앱 코드 없음:** “스크린샷과 초점 순서·발화 요청을 비교해 불일치를 보고하세요. 보지 못한 코드에서 원인을 단정하지 마세요.”

한 번 이동한 뒤 새 발화 줄과 현재 초점을 비교하고, 불명확하면 ‘미확인’으로 남깁니다. [증거를 모으는 순서](#ko-ai-evidence)를 참고하세요.

### 왜 만들었나

UIAutomator로 화면 구조를 덤프하면 TalkBack을 방해할 수 있습니다. 또 화면 요소의 이름만으로는 사용자가 해당 요소에 도달했는지, 그때 어떤 안내를 받았는지 알 수 없습니다. 두 근거를 분리해 살펴볼 수 있도록 만들었습니다.

### 구성

- **폰 도우미 앱:** Android 접근성 서비스입니다. 화면 요소의 속성과 현재 접근성 초점을 조회하고, 초점을 옮기거나 범위를 정해 여러 요소를 차례로 탐색합니다(스윕). 한 손가락 상하좌우 스와이프, 세 손가락 좌우 스와이프, 손가락을 떼지 않는 드래그, 탭과 두 번 탭을 보낼 수 있습니다. `UiAutomation`이나 UIAutomator를 쓰지 않아 TalkBack과 함께 쓰도록 설계됐습니다.
- **[TalkBack 기록기](tools/talkback-logger/README.md):** TalkBack이 음성 엔진에 넘긴 문장을 `adb logcat`에서 읽어 PC에 날짜별 텍스트 파일로 저장합니다. Python 표준 라이브러리만 쓰며 Windows용 PowerShell 스크립트도 포함합니다.
- **[스윕 보고서 도구](tools/README.md):** `tools/sweep_report.py`가 스윕 이벤트와 TalkBack 발화 요청을 기록된 시간을 기준으로 짝지어, 요소별 Markdown·JSON 보고서를 만듭니다.

### 무엇이 필요한가

- **기록만 할 때:** PC의 Python 3.9 이상과 Android Platform Tools(`adb`), USB 디버깅을 켜고 이 PC의 연결을 허용한 폰이 필요합니다. 폰에서 TalkBack을 사용하고, TalkBack 개발자 설정의 로그 출력 수준을 **VERBOSE**로 설정합니다. 노드 트리 디버깅은 사용하지 않습니다. **폰 도우미 앱이나 Google Artemis는 필요 없습니다.** Windows 보조 스크립트에는 PowerShell 7 또는 Windows PowerShell 5.1이 필요합니다.
- **PC에서 폰의 초점 이동이나 제스처까지 테스트할 때:** **Google Artemis를 설치할 필요는 없습니다. 이 저장소의 도우미 앱을 직접 빌드해 설치합니다.** Android 7.0 이상(API 24, 대상 SDK 35), Bash(Windows는 Git Bash), `javac`와 `keytool`이 있는 JDK, Python 3, Android SDK Platform 35 이상, Build Tools(`aapt2`, `d8`, `zipalign`, `apksigner`), Platform Tools가 필요합니다. 필요하면 `ANDROID_HOME`을 지정합니다. Gradle은 필요 없습니다. PC에서는 `adb`와 `curl` 또는 다른 HTTP 클라이언트를 사용합니다.

<a id="ko-quick-start"></a>

### 빠른 시작

#### 기록만 하기

1. PC에서 `adb devices`를 실행해 테스트할 폰이 `device` 상태인지 확인합니다. 여러 기기가 연결돼 있다면 실행 전에 `ANDROID_SERIAL`로 테스트 기기를 지정하세요. 지정하지 않으면 기록하지 않습니다.
2. 폰에서 **Google TalkBack 설정 → 고급 설정 → 개발자 설정 → 로그 출력 수준**을 **VERBOSE**로 지정한 뒤 Google TalkBack을 껐다 다시 켭니다. 메뉴 이름은 버전마다 다를 수 있습니다. Galaxy S23에서 초점 이동 10회를 기록한 시험도 이 조건에서 진행했습니다.
3. 저장소 루트에서 아래 명령을 실행합니다. 시작하기 전에 [보안·개인정보 안내](#ko-privacy)를 읽어 주세요.

**첫 실행 때 다른 앱에서 이전에 읽은 문장도 저장될 수 있습니다. 별도 테스트 프로필을 권장합니다.**

```sh
python -X utf8 tools/talkback-logger/talkback_logger.py --console
```

폰에서 테스트 화면을 직접 탐색한 뒤, `tools/talkback-logger/logs/YYYY-MM-DD.txt`에 `HH:MM:SS 문장` 형식의 줄이 추가되는지 확인합니다. 중지하려면 `Ctrl+C`를 누릅니다.

백그라운드 실행과 상태 확인 방법은 [TalkBack 기록기 사용 안내](tools/talkback-logger/README.md#usage)를 참고하세요.

#### 폰 도우미 앱으로 합성 시연 화면 테스트하기

본인이 소유하거나 테스트 허가를 받은 기기와 앱에서만 진행하세요. 저장소 루트에서 아래 두 명령으로 빌드하고 설치합니다. 빌드는 로컬 디버그 서명 키가 없으면 만듭니다. 키를 공유하거나 커밋하지 말고, 배포용 서명에 쓰지 마세요. 기존 테스트 앱과 서명 키가 다르면 업데이트를 위해 기존 앱을 삭제해야 할 수 있으며, 이때 앱의 로컬 데이터도 지워집니다.

```sh
bash build_apk.sh
adb install ArtemisHelperMin.apk
```

Android 설정 → 접근성에서 **Android Accessibility Focus Probe** 서비스를 직접 활성화합니다. TalkBack 동작을 볼 때는 Google TalkBack도 활성화 상태로 둡니다. 세션마다 Bash에서 새 토큰을 만들고, 이후 명령도 같은 셸에서 실행합니다. `/health`는 연결 확인용이며 토큰 인증을 확인하지는 않습니다. 토큰은 메모리에만 저장되므로 앱 프로세스를 다시 시작하면 다시 설정해야 합니다.

```sh
TOKEN=$(python -c "import secrets; print(secrets.token_hex(32))")
adb shell am broadcast -n com.artemis.helpermin/.TokenReceiver \
  -a com.artemis.helpermin.SET_TOKEN --es token "$TOKEN"
adb forward tcp:18889 tcp:18889
curl --fail http://127.0.0.1:18889/health
adb shell am start -n com.artemis.helpermin/.DemoDefectsActivity
```

시연 화면은 실행 아이콘이 없으며, 이름이 없는 요소와 상태를 바꾸지만 그 변화를 접근성 안내로 알리지 않는 맞춤 동작 등 의도적인 결함을 포함합니다. 시연 화면에서 Google TalkBack으로 요소 하나에 초점을 옮긴 뒤, 같은 셸에서 앞서 만든 토큰으로 `/focus/current`를 호출합니다. 요청이 성공하면 토큰 인증을 확인한 것입니다. 조회 결과와 직접 들은 TalkBack 안내를 비교해 보세요.

```sh
curl --fail -H "X-Artemis-Token: $TOKEN" http://127.0.0.1:18889/focus/current
```

PowerShell에서 조회한다면, 도우미에 설정한 토큰이 현재 PowerShell의 `$TOKEN`에 들어 있는 상태에서 `curl.exe --fail -H "X-Artemis-Token: $TOKEN" http://127.0.0.1:18889/focus/current`를 한 줄로 실행합니다. Bash의 `$TOKEN`이 PowerShell로 자동 전달되지는 않습니다.

#### 자주 쓰는 API

상태 확인 이외의 요청에는 `X-Artemis-Token` 헤더가 필요합니다.

- `GET /health`: 도우미 연결 확인. 토큰은 필요 없습니다.
- `GET /focus/current`: 현재 접근성 초점 조회.
- `POST /focus/next`, `POST /focus/prev`: 다음 또는 이전 요소로 초점 이동.
- `POST /focus/swipe`: 스와이프 제스처 보내기.
- `POST /sweep`, `GET /sweep/last`: 범위를 정해 탐색을 시작하고 최근 결과를 조회.
- `GET` 또는 `POST /inspect`: 화면에 표시된 창과 요소 속성 조회.

[API 엔드포인트 (영어 전체 표)](#en-api-table) · [영어 제스처 안내](#en-local-api)

사용이 끝나면 아래 명령으로 포트 연결을 제거하고 Android 접근성 설정에서 도우미 서비스를 해제합니다.

```sh
adb forward --remove tcp:18889
```

#### 폰 없이 예제 실행하기

[오프라인 합성 재생](tools/README.md#offline-synthetic-test)은 폰, ADB, 토큰, 네트워크 없이 보고서 생성과 기록기의 텍스트 처리를 시험하는 예제입니다. 실제 기기에서 TalkBack이 어떻게 동작하는지 검증하는 테스트는 아닙니다.

<a id="ko-ai-evidence"></a>

### AI가 증거를 모으는 순서

1. 기록기가 실행 중인지 확인하고, 제스처 직전 현재 날짜 로그 파일의 바이트 크기를 기록합니다.
2. 허용된 제스처를 한 번 보낸 뒤 약 1~2초 기다립니다. 저자 팀의 경험값이며, 기록 완료를 보장하지 않습니다.
3. 저장한 위치 뒤에 추가된 줄만 `/focus/current`로 확인한 초점과 대조합니다. `focus_text`는 요소 정보이지 발화 기록이 아닙니다. 새 줄이 없으면 읽기만 두 번 더 시도하고, 여전히 없거나 출처가 불분명하면 ‘미확인’으로 남깁니다.
4. 승인된 합성 화면은 `adb exec-out screencap -p > screen.png`로 캡처해 비교할 수 있습니다(Bash 예시). TalkBack을 방해하는 `adb shell uiautomator dump`는 쓰지 않습니다. 결과는 사람이, 가능하면 스크린리더 사용자가 다시 확인합니다.

### 기대할 수 있는 것과 없는 것

- 초점이 어느 요소로 이동했는지 살피고, 반복 탐색에서 얻은 이벤트와 발화 요청을 비교할 수 있습니다. 화면 요소를 따라가는 순서는 TalkBack 탐색을 비슷하게 따라갈 뿐 같지는 않습니다.
- 화면 요소의 이름이나 제스처 완료 응답만으로는 의도한 곳에 초점이 갔는지, TalkBack이 무엇을 말했는지 알 수 없습니다. 기록된 문장도 음성 엔진에 전달된 요청일 뿐, 소리가 실제로 재생됐거나 들렸다는 증거는 아닙니다. 기록이 없다고 해서 침묵을 뜻하지도 않습니다. 필요한 경우 TalkBack 안내를 직접 듣고 확인하세요.
- 이 도구에는 AI 모델이 없으며, AI 에이전트가 점검에 사용하는 도구입니다. 스크린리더나 접근성 기준 적합성 검사기를 대신하지 않습니다. 내장 가드는 오작동을 줄이는 장치일 뿐, 보안 경계는 아닙니다. TalkBack이 꺼져 있으면 한 손가락 좌우 스와이프가 앱에 직접 전달될 수 있습니다.

### 호환성

- **도우미 앱:** 이 문서는 기본 브랜치의 `v0.1.21` API를 설명합니다. 일부 요소 속성과 제스처는 더 새로운 Android 버전이 필요합니다. [변경 이력](CHANGELOG.md)을 참고하세요.
- **기록기, 2026년 12월 8일 Galaxy S23(Android 16) 실기기:** Google TalkBack `17.2.0.1032531236`은 VERBOSE 설정 후 TalkBack을 다시 시작한 상태에서 초점 이동 **10회 중 10회**가 기록됐습니다. 총 12줄이 저장됐고 중복이나 부분 기록은 없었습니다. 여러 줄로 나뉘는 발화는 이 실기기 시험에서 확인되지 않았습니다.
- **같은 기기의 Samsung TalkBack `16.2.00.12`:** VERBOSE 설정 후 다시 시작해도 발화 문장이 logcat에 나오지 않아 이 조합에서는 기록기로 수집할 수 없었습니다. 같은 삼성폰에 Google TalkBack을 설치해 기록하거나, TalkBack의 음성 출력을 화면에 표시하는 기능으로 문장을 따로 확인할 수 있습니다. 메뉴 이름은 버전마다 다를 수 있습니다. 화면에 표시된 문장은 logcat 기록이 아닙니다. 자세한 실기기 결과는 [기록기 호환성 안내](tools/talkback-logger/README.md#compatibility)를 참고하세요.
- **도우미 앱의 과거 합성 시연:** `tb` 탐색이 실제 TalkBack 스와이프 순서와 일치한 지점은 `v0.1.9`에서 11/11, 시연 링크를 포함한 `v0.1.10`에서 12/12였습니다. 합성 시연 화면과 해당 버전에 한정된 비교이며, 일반적인 정확도나 최신 기기 재검증 결과가 아닙니다.

<a id="ko-privacy"></a>

### 보안·개인정보

- 접근성 서비스는 화면 정보를 읽고 동작을 수행할 수 있습니다. 허가된 기기·앱에 한해 별도 테스트 프로필과 합성 데이터를 사용하세요. 비밀번호, 결제 정보 등 민감한 화면은 수집하거나 조작하지 마세요. 조회 결과에도 민감한 정보가 들어갈 수 있습니다.
- 도우미 서버는 폰의 `127.0.0.1:18889`에서만 수신합니다. 신뢰할 수 있는 PC의 로컬 ADB 포트포워딩만 쓰고 LAN, 공개 프록시, 터널에 노출하지 마세요. 세션마다 새 토큰을 사용하고, 사용 후 포트 연결과 서비스를 해제하세요.
- 기록기는 테스트 앱뿐 아니라 다른 앱의 발화와 알림도 담을 수 있습니다. 첫 실행 때는 폰의 로그 버퍼에 남은 이전 발화도 저장될 수 있습니다. 점검이 끝난 로그는 공유하거나 동기화하지 말고, 식별 가능한 자료가 들어 있는 상태 파일이나 보고서도 공개하지 마세요. [비공개 보안 신고 방법](SECURITY.md)을 참고하세요.
- **AI 서비스로 전송:** 점검 대상 앱만 띄운 허가된 테스트 기기에서 테스트 계정과 합성 데이터를 사용한다면 관련 발화 기록과 캡처를 AI가 읽을 수 있습니다. 클라우드 AI라면 내용이 AI 서비스로 전송되므로 회사 정책을 확인하고, 개인 계정·금융·인증 화면은 띄우거나 수집하지 마세요. 제스처 직전 로그 위치 이후의 줄만 사용하고, 출처가 불분명한 줄이나 다른 앱의 알림이 보이는 캡처는 전달 전에 제외하세요. 토큰은 `ARTEMIS_TOKEN`으로 전달하고 프롬프트에 넣지 않습니다.

### Artemis와의 관계

**Google Artemis는 설치 요건이 아니라 코드의 출처입니다.** 이 저장소만으로 도우미 앱을 빌드할 수 있고, 함께 제공하는 Python 도구도 Artemis를 가져다 쓰지 않습니다. [Google Artemis 원본 저장소](https://github.com/google/artemis)의 `packages/artemis-accessibility-helper`에서 가져와 수정한 파일 4개와 Apache 2.0 조건은 [NOTICE](NOTICE)에 명시되어 있습니다. 이 프로젝트의 초기 이름은 `artemis-helper-min`이었으며, `com.artemis.helpermin`, `X-Artemis-Token`, `ARTEMIS_TOKEN`은 호환성을 위해 남겨 두었습니다. 원본을 공개한 Google Artemis 프로젝트에 감사드립니다.

### 저자·라이선스

김형섭(Hyongsop Kim). 자체 작성 부분은 [MIT 라이선스](LICENSE)를 따르며, [NOTICE](NOTICE)에 표시된 일부 파일에는 [Apache License 2.0](LICENSES/Apache-2.0.txt)이 적용됩니다. Google, TalkBack 또는 Apache의 공식 프로젝트가 아닙니다.

[맨 위로](#top)

<a id="en"></a>

## English

[한국어로 보기](#ko)

<a id="en-ai"></a>

### What is this project? A tool for AI-assisted TalkBack accessibility diagnosis

An AI agent can read app code, but cannot tell what TalkBack speaks on the phone from code alone. This tool gives AI ears (a logger that logs the text TalkBack asks its speech engine to say) and hands (a helper that sends swipes, touch exploration, and double taps like a TalkBack user and checks focus), so it can diagnose TalkBack accessibility in Android apps under human supervision.
It is for developers, QA testers, and accessibility consultants.

The tools include neither an AI model nor an AI service API. A terminal-capable tool, such as Claude Code or Codex, can use them through `adb`, `curl`, and local file reads. You can also navigate the phone and log speech requests yourself without AI.

#### Testing with or without app source code

- **With source code:** Compare the observed focus order and speech requests with the code that sets accessible names (labels), `contentDescription`, roles, and states. For example, if helper text is visible but TalkBack only requests a role name such as “Edit box” when the field receives focus (wording varies by device language and version), check how the code associates the helper text with the field and identify the likely cause and relevant location.
- **Without source code:** If you cannot inspect the code, as with a released app you have permission to test, compare what the screenshot shows with the observed focus order and speech requests. Report what was missing or skipped and where; do not claim a root cause in code you have not seen.

#### Use Google TalkBack only for this workflow

For this speech-log-based workflow, **use only Google TalkBack (`com.google.android.marvin.talkback`)**. Samsung TalkBack 16.2 on a Galaxy S23 (Android 16) did not expose speech text in `logcat` even with VERBOSE logging. Other devices or versions were not checked. Focus inspection and gestures may work with other screen readers, but the speech evidence needed for this workflow has not been verified with them.

#### Checklist before asking an AI agent

- [ ] Use only an authorized test device and account with synthetic data. Specify the app package and version, test scope, and permitted screen transitions (for example, list → details → back). If app source code is available, check whether the agent is authorized to read it.
- [ ] On a trusted computer, prepare this repository, Python 3.9+, `adb`, and `curl`. Enable USB debugging on the phone and authorize this computer. Check `adb devices` and set `ANDROID_SERIAL` if multiple devices are attached.
- [ ] On a Samsung phone, install Google TalkBack and use it as the test screen reader. Follow the [quick start](#en-quick-start) to set VERBOSE logging, restart the screen reader, verify that the logger writes new lines, and install, enable, connect, and authenticate to the local helper.
- [ ] Keep the logger running in a separate terminal. In the Bash shell where you set `TOKEN` in the quick start, run `export ARTEMIS_TOKEN="$TOKEN"` and launch the agent from that shell. The agent uses the variable for the `X-Artemis-Token` header in `curl` requests. The helper does not read the environment variable directly; `sweep_report.py` does. Do not paste the value into a prompt or print it.
- [ ] On a test device and account with only the target app open, reading relevant logs and screenshots is part of the workflow. With a cloud AI agent, that material is sent to the service. Keep personal account, financial, and authentication screens out of the test, and check your company policy first. Filter out unrelated notifications and unattributed speech before sending anything. See [Security and privacy](#en-privacy).

#### Common prompt for an AI-assisted review

Fill in the brackets and append the instruction below that matches your source access.

```text
Read [tool repository path]/README.md. If you cannot open it, stop and tell me.
While I supervise, use [authorized device] to test only [permitted screen transitions]
in [test app package/version]. The helper is at http://127.0.0.1:18889.
Use ARTEMIS_TOKEN in the X-Artemis-Token curl request header without printing its value.
Within scope, use /focus/swipe, /focus/next, /focus/prev, bounded /sweep, and /focus/current.
For preapproved screen transitions, you may use actions such as /act/at-text or /focus/double-tap.
Check the target name with /focus/current before activation, and verify the destination afterward.
Stop and ask if the target is unclear or the screen is sensitive. Do not pay, delete, send,
authenticate, or change settings using any command.

In the tool repository, use tools/talkback-logger/logs/YYYY-MM-DD.txt (date by phone time).
Before each gesture, note the file size, then compare only the appended lines with focus.
If no line appears, retry the read twice before marking it unverified. Do not repeat the action.
For synthetic test screens use adb exec-out screencap -p for comparison. Do not use uiautomator dump.
Filter screenshots with unrelated notifications and speech of unclear origin before sending any material
to an AI service. Do not open or capture personal account, financial, or authentication screens.
Do not share or sync the logs after the test.

Save [report path] with the screen and steps, visible content, observed focus order, speech requests,
user impact, suggested improvements, and human rechecks. Mark unclear evidence as unverified.
```

- **With app source:** “In [app source path], compare the code for accessible names, roles, and states with the observations. Report relevant files and lines and the likely cause.”
- **Without app source:** “Compare screenshots with the focus order and speech requests and report discrepancies. Do not claim a cause in code you have not seen.”

Navigate once, compare fresh speech lines with current focus, and mark unclear evidence as unverified. See [How the agent gathers evidence](#en-ai-evidence).

### Why was it built?

A UIAutomator dump can interfere with TalkBack, and a node label alone does not show whether a user reached the element or what was announced. We built this tool to keep those two kinds of evidence separate.

### Components

- **On-device helper:** An Android accessibility service that reads accessibility nodes, moves focus, and runs bounded focus sweeps. It is designed to coexist with TalkBack without acquiring `UiAutomation` or using UIAutomator. It can also inject TalkBack-style gestures.
- **[TalkBack speech logger](tools/talkback-logger/README.md):** Reads TalkBack speech requests from `adb logcat` and keeps the text in daily files on the computer. It uses only the Python standard library and includes Windows PowerShell scripts.
- **[Sweep report tool](tools/README.md):** `tools/sweep_report.py` aligns focus-sweep events with timestamped TalkBack speech requests and writes per-element Markdown and JSON reports.

### Requirements

#### Logging only

Use Python 3.9 or later, Android Platform Tools (`adb`), and a USB-connected Android phone with USB debugging enabled and this computer authorized. Set TalkBack's log output level to **VERBOSE** in its Developer settings and keep node-tree debugging off. The Windows helper scripts require PowerShell 7 or Windows PowerShell 5.1. Neither the on-device helper nor Google Artemis is required.

#### Controlling focus or gestures from the computer

Build the helper from this repository; **you do not need to install Google Artemis**. Requirements: Android 7.0+ (API 24; target SDK 35), Bash (Git Bash on Windows), JDK with `javac` and `keytool`, Python 3, Android SDK Platform 35 or newer, Build Tools (`aapt2`, `d8`, `zipalign`, `apksigner`), and Platform Tools (`adb`). Some node properties require newer Android versions. Set `ANDROID_HOME` if needed. No Gradle is required. Use `curl` or another HTTP client for local API calls.

<a id="en-quick-start"></a>

### Quick start

#### Logging only

1. On the computer, run `adb devices` and check that the test phone is listed as `device`. If several devices are attached, set `ANDROID_SERIAL` to select the test device before starting; otherwise the logger will not record.
2. On the phone, go to **Google TalkBack settings → Advanced settings → Developer settings → Log output level**, select **VERBOSE**, then turn Google TalkBack off and back on. Menu names may vary by version. The Galaxy S23 test that logged all 10 focus moves used this setup.
3. Run the command below from the repository root. Read the [security and privacy notes](#en-privacy) before starting.

**The first run can also save older speech from other apps. Use a separate test profile if possible.**

```sh
python -X utf8 tools/talkback-logger/talkback_logger.py --console
```

Navigate the test screen manually, then check that `tools/talkback-logger/logs/YYYY-MM-DD.txt` gains a line in the form `HH:MM:SS spoken text`. Press `Ctrl+C` to stop.

See the [logger usage guide](tools/talkback-logger/README.md#usage) for background start, status, and stop commands.

#### Build and install the helper

Build the helper from this repository; do not use a shared signing key. The build creates a local debug key if none is present; never commit it or use it for production signing. Android requires the same signer for updates; a different signing key may require uninstalling an earlier test build, which removes its local data.

```sh
bash build_apk.sh
adb install ArtemisHelperMin.apk
```

Use only devices and apps you own or are authorized to test. In Android Settings → Accessibility, manually enable **Android Accessibility Focus Probe**. Keep Google TalkBack enabled for tests that require it. The accessibility service can read on-screen information and perform actions; use a separate test profile with synthetic data.

<a id="en-local-api"></a>

#### Local API

The device server binds to `127.0.0.1:18889`. Use only a local ADB forward on a trusted workstation, never a LAN listener, public proxy or tunnel. Generate a fresh high-entropy token locally in Bash for each session, and run the remaining commands in the same shell. `/health` checks the connection, not token authentication. The token is kept in memory and must be configured again after a process restart. Keep your actual token out of shared files and logs.

```sh
TOKEN=$(python -c "import secrets; print(secrets.token_hex(32))")
adb shell am broadcast -n com.artemis.helpermin/.TokenReceiver \
  -a com.artemis.helpermin.SET_TOKEN --es token "$TOKEN"
adb forward tcp:18889 tcp:18889
curl --fail http://127.0.0.1:18889/health
```

The table describes v0.1.21. Supply the `X-Artemis-Token` header except for status probes. Use JSON for structured inputs. Treat even read-only output as potentially sensitive; never send credentials or run state-changing calls on sensitive screens.

<a id="en-api-table"></a>

| Method | Endpoint | Purpose |
| --- | --- | --- |
| GET | `/`, `/ping`, `/health` | Local status; no token required |
| GET | `/focus/current`, `/popup` | Current accessibility focus or dialog summary |
| GET or POST | `/inspect` | Inspect visible window and node properties |
| POST | `/focus/first`, `/focus/last`, `/focus/next`, `/focus/prev` | Traverse focus; next/previous can filter by category |
| POST | `/focus/to` | Focus a matching target |
| POST | `/focus/swipe`, `/focus/drag`, `/focus/tap`, `/focus/double-tap` | Inject TalkBack-style touch gestures (see below) |
| POST | `/sweep`, `/sweep/stop` | Start or stop bounded traversal (scrolling is opt-in) |
| GET | `/sweep/last` | Read the most recent sweep result |
| POST | `/scroll` | Scroll a container |
| GET | `/actions` | List custom accessibility actions |
| POST | `/actions/run`, `/activate`, `/activate/read`, `/act/at-text` | Run an action or activate a control; these can change app state |
| POST | `/type`, `/global` | Test text input in the built-in demo only, or run supported system navigation |
| GET | `/guard/status`, `/fix/ghost-pointers/info` | Guard status or experimental diagnostic information |
| POST | `/guard/reset`, `/fix/ghost-pointers` | Guard reset or experimental gesture diagnostic, not needed for ordinary audits |

##### Touch gestures (v0.1.21)

All gesture endpoints require POST and the token. `/focus/drag`, `/focus/tap` and `/focus/double-tap` need touch exploration to be on; the one-finger left/right swipe works without it, so with TalkBack off the swipe can reach the app itself. The danger-phrase guard scans before and after every gesture and refuses requests while the lock is set. Coordinates are integer pixels of the default display.

- `/focus/swipe?dir=right|left|up|down&fingers=1|3`: default `right`, one finger. Three-finger left/right swipes (Android 11+) change the reading control; what each gesture does depends on the user's TalkBack gesture settings.
- `/focus/drag`: Android 8+. Holds at the start point for 550 ms, moves without lifting, dwells 300 ms at the end, then lifts. Use `{"x1","y1","x2","y2","duration_ms"}` or `{"points":"x,y;x,y;...","duration_ms"}` with 2 to 5 points visited by the same finger (not both forms). `duration_ms` is 1500-3000 (default 2250), applied per segment for `points`. Allow 25 s or more for the HTTP response on the longest path.
- `/focus/tap {"x","y"}`: a single touch at the point.
- `/focus/double-tap {"x","y","expect"}`: touches the same point twice, 120 ms apart, only if the current focus name exactly equals `expect`. It can change app state; confirm the item is safe first.
- Responses report the accessibility focus after the action (`node`, `focus_text`, which is not a recording of TalkBack speech) plus `performed` and `gesture_status` (`completed`, `rejected`, `cancelled`, `timeout`, `continuation_rejected`). These describe input injection and do not guarantee the destination was reached.

#### Try the synthetic demo and disconnect

`DemoDefectsActivity` is a synthetic in-app screen with good controls and deliberately flawed examples, including an unnamed control and a custom action that changes status without an accessibility announcement. It has no launcher icon. Start it on the test device and compare node evidence with direct TalkBack listening:

```sh
adb shell am start -n com.artemis.helpermin/.DemoDefectsActivity
```

Move Google TalkBack focus to an element on the demo screen. Call `/focus/current` in the same shell using the token you configured. A successful response confirms token authentication. Compare the returned focus with what you heard:

```sh
curl --fail -H "X-Artemis-Token: $TOKEN" http://127.0.0.1:18889/focus/current
```

In PowerShell, ensure `$TOKEN` in the current session contains the token configured on the helper, then run `curl.exe --fail -H "X-Artemis-Token: $TOKEN" http://127.0.0.1:18889/focus/current` as one line. Bash variables do not carry over to PowerShell automatically.

When finished, remove the ADB forward and disable the helper in Accessibility Settings.

```sh
adb forward --remove tcp:18889
```

#### Try the tools without a phone

Run the [offline synthetic replay](tools/README.md#offline-synthetic-test) without a phone, ADB, a token, or network access. It exercises report generation and the logger's parser, not live TalkBack behavior.

<a id="en-ai-evidence"></a>

### How the agent gathers evidence

1. Check that the logger is running and note the byte size of the current daily log immediately before the gesture.
2. Send one approved gesture and wait about 1–2 seconds. This is a starting point from the project team's experience, not a guarantee that logging has finished.
3. Compare only the lines appended after the saved offset with the focus returned by `/focus/current`. `focus_text` is node information, not a speech log. If no line appears, retry only the read twice. If there is still no line or its origin is unclear, mark it unverified.
4. On approved synthetic screens, capture a comparison image with `adb exec-out screencap -p > screen.png` (Bash example). Do not use `adb shell uiautomator dump`; it interferes with TalkBack. Have a human, preferably a screen reader user, verify the findings.

### What to expect and what not to expect

- You can inspect where focus landed and compare repeatable focus-sweep events with logged speech requests. The helper's tree traversal approximates TalkBack; it does not reproduce every TalkBack decision.
- Node labels and gesture callbacks do not establish what TalkBack said. Logged text shows what TalkBack asked the speech engine to say, not that audio was played or heard. Missing log evidence does not show that TalkBack was silent. Listen directly when verifying the actual announcement.
- The tools contain no AI model; an AI agent can use them to support a review. They are not a substitute for a screen reader or a conformance checker. Built-in guards help reduce unintended actions; they are not a security boundary.

### Compatibility

- **Helper:** This document covers the `v0.1.21` API on the default branch, not later experiments. See the [changelog](CHANGELOG.md) for development history.
- **Logger, Galaxy S23 on Android 16, December 8, 2026:** with Google TalkBack `17.2.0.1032531236`, the PC logger saved 12 lines covering **10/10 focus moves**, with no duplicates or partial lines, after VERBOSE logging was enabled and TalkBack restarted. Multi-line utterances were not observed in this device test.
- **Samsung TalkBack `16.2.00.12` on the same phone:** It did not expose spoken text in logcat after enabling VERBOSE logging and restarting TalkBack, so the logger could not record speech requests on this combination. You can install and use Google TalkBack on the same phone to log speech requests, or separately use the feature that displays TalkBack speech output on screen. The menu name may vary by version. On-screen speech text is not logcat evidence. See the [logger compatibility notes](tools/talkback-logger/README.md#compatibility) for the documented device test.
- **Historical helper demo checks:** `tb` traversal matched direct TalkBack swipe order at 11/11 compared positions in v0.1.9 and 12/12 in v0.1.10 (with the demo link). These were small, version-specific checks, not general accuracy results or a new device retest.

<a id="en-privacy"></a>

### Security and privacy

- Test only authorized devices and apps. Use a separate test profile and synthetic data. Do not capture credentials, payment details, or other sensitive screens. Even read-only results can contain sensitive text.
- Use a local ADB forward on a trusted workstation with a fresh token for each session. Do not expose it to a LAN, public proxy, or tunnel. Remove the forward and disable the helper after use. Do not share tokens, device IDs, APK signing keys, or real user data.
- The logger can capture announcements and notifications from other apps, including older entries in the phone's log buffer on first start. Do not share or sync the logs after the test, or publish state files or reports with identifiable data. See [Security](SECURITY.md) for private reporting instructions.
- **Data sent to an AI service:** On an authorized test device with only the target app open, a test account, and synthetic data, the agent may read relevant speech traces and screenshots. With a cloud AI agent, that material is sent to the service: check company policy and do not open or capture personal account, financial, or authentication screens. Use only lines appended after the pre-gesture offset. Filter out lines of unclear origin and captures showing unrelated notifications before transmission. Supply the token via `ARTEMIS_TOKEN`, not in the prompt.

### Relationship to Artemis

[Google Artemis](https://github.com/google/artemis) is an upstream source, not an installation requirement. The helper builds directly from this repository, and the Python tools do not import Artemis. Four files were adapted from the upstream `packages/artemis-accessibility-helper` under Apache License 2.0; see [NOTICE](NOTICE) for the revision and file list. The helper was formerly named `artemis-helper-min`. The package ID `com.artemis.helpermin`, header `X-Artemis-Token`, and environment variable `ARTEMIS_TOKEN` are kept for compatibility. Thanks to the Google Artemis project for making the upstream code available.

### Author and license

Hyongsop Kim (김형섭). The [MIT License](LICENSE) covers original material. Portions identified in [NOTICE](NOTICE) are under the [Apache License 2.0](LICENSES/Apache-2.0.txt). This is not an official Google, TalkBack, or Apache project.

[Back to top](#top)
