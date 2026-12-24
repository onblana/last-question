# Last Question

Codex, Claude Code, OpenCode의 대화와 사용량을 한 창에서 확인하는 macOS 14 이상용 SwiftUI 앱입니다. 배포 ZIP의 앱은 Apple Silicon과 Intel을 모두 지원합니다. 실행과 개발을 시작하려면 [시작 안내](START.txt)를 참고하세요.

사용할 CLI를 각 Mac에 설치하고 개인 계정으로 로그인하세요. 앱이 현재 사용자의 홈 폴더에서 기록을 읽습니다. ZIP에는 CLI, 로그인 정보, 대화 기록, 사용량 기록, 개인 설정이 들어 있지 않습니다. 두 Mac은 Git으로 프로젝트 파일을 공유합니다. 대화 기록과 로그인 정보는 각 Mac에 따로 보관합니다.

## 사용법

- 왼쪽 아이콘에서 전체, Codex, Claude Code, OpenCode 중 하나를 선택합니다. ⌘K로 세션 제목, 폴더, 모델을 검색합니다.
- 사용량 옆의 에이전트 이름을 누르면 한도를 표시할 대상을 따로 고를 수 있습니다. 막대에 포인터를 올리면 수치가 표시됩니다.
- 전체 토큰과 출력 토큰, 7일과 30일을 전환할 수 있습니다. 아래 탭에서 컨텍스트 추정치와 폴더별·모델별 집계를 확인합니다.
- 오른쪽 위에서 1개, 2개, 4개 창을 선택합니다. 분할한 후에는 원하는 창을 클릭하고 ⌘B로 세션 목록을 열어 대화를 선택합니다.
- 집 버튼으로 대화 아래의 마을을 접거나 펼칩니다. 열린 대화와 작업 중이거나 대기 중인 세션을 작업 폴더별로 모읍니다. 주민이 많으면 좌우로 스크롤하세요.
- 작업 중인 주민만 각자 걷습니다. 뱁새는 편지를 나르고 수달은 길 끝에서 망치질합니다. 일이 끝나면 그 자리에서 쉽니다. 대기 중에는 모래시계, 확인이 필요할 때는 물음표를 표시합니다. 포인터를 올린 주민만 잠시 멈춥니다. macOS의 동작 줄이기를 켜면 움직이지 않습니다.
- Codex는 뱁새, Claude Code는 수달, OpenCode는 별빛입니다. 메인 주민의 가로·세로를 각각 절반으로 줄여 하위 작업과 분기를 표시합니다. 기록에 연결 정보가 있는 경우만 묶습니다. 주민을 클릭하면 해당 대화로 이동합니다. 목록에 없는 보조 작업은 연결된 상위 대화로 이동합니다.
- 앱에서 실행한 작업은 실행 상태를 사용합니다. 외부 Codex와 Claude Code 작업은 기록을 바탕으로 추정합니다. 5분간 기록이 없으면 작업 중 표시를 해제합니다.
- 연필 버튼에서 CLI와 작업 폴더를 선택합니다. 기존 세션은 목록에서 열면 됩니다. ⌘Return 또는 화살표 버튼으로 보냅니다. 다른 창에서 사용 중인 Codex 세션은 원래 대기열에 넣거나 복사본에서 이어갈 수 있습니다. 대기열 등록 후에는 기존 Codex 창에서 처리가 시작되어야 합니다. 복사본도 같은 작업 폴더를 사용합니다.
- 해·달 버튼으로 바꾼 테마는 다음 실행에도 유지됩니다. 메뉴 막대에서 사용량을 확인하거나 앱을 종료할 수 있습니다.
- 채팅에서 로컬 Markdown 이미지와 Codex·Claude Code 기록의 첨부 이미지를 볼 수 있습니다. 클릭하면 확대되고 Esc로 닫힙니다. 상대 경로는 세션 작업 폴더를 기준으로 읽습니다. 외부 URL은 자동으로 열지 않습니다.
- AI 답변에는 제목, 강조, 목록, 인용, 표와 코드 블록이 표시됩니다. 파일 링크를 클릭하면 Finder에서 위치를 보여 줍니다. 메시지 복사는 Markdown 원문을 복사하며, 코드 블록에서는 코드만 복사할 수 있습니다.
- Codex, Claude Code, OpenCode 채팅 입력창에서 ⌘V 또는 사진 버튼으로 클립보드 이미지를 붙여넣습니다. 여러 장을 첨부할 수 있고 미리보기의 ×로 제거합니다. ⌘Return으로 보냅니다. 글이 없으면 “첨부한 이미지를 확인해 주세요.”를 함께 보냅니다.
- 긴 변이 2,000픽셀을 넘으면 축소하고 큰 PNG는 JPEG로 변환합니다. Codex와 OpenCode의 전송용 임시 파일은 CLI가 끝나면 삭제합니다. Claude Code와 Codex 대기열에는 이미지 데이터를 전달합니다. CLI 대화 기록에는 이미지가 남을 수 있습니다. 이미지 입력이 가능한 모델이 필요합니다.

## 집계 기준과 제약

- 5초마다 변경된 로컬 기록을 확인합니다. ⌘R로 즉시 확인할 수도 있습니다. 오늘을 포함한 Mac의 현지 날짜 기준입니다. 세션 목록과 오른쪽 창의 토큰은 세션 전체 누적값입니다.
- 입력에는 캐시 읽기와 쓰기를 포함합니다. 하위 에이전트의 사용량도 집계합니다. 일부 기록이 누락되거나 CLI 형식이 바뀌면 합계가 달라질 수 있습니다. 다른 기기의 토큰과 실제 요금은 표시하지 않습니다.
- Codex는 마지막 한도 기록을 표시합니다. Claude Code는 CLI의 get_usage로 5시간·주간 한도를 1분마다 조회합니다. 대화 도중 새 한도 이벤트가 오면 즉시 반영합니다. 조회에 실패하면 마지막 값을 표시하고 2~5분 간격으로 재시도합니다. 해당 기간의 수치가 없으면 ‘정보 없음’, 초기화 후에는 ‘갱신 대기’로 표시합니다. OpenCode의 로컬 DB에서는 계정 한도를 읽지 않습니다.
- 컨텍스트는 마지막 요청의 토큰 수를 해당 모델의 컨텍스트 크기로 나눈 값입니다. 두 값이 기록된 경우에만 표시합니다.
- Claude Code의 백그라운드 알림은 ‘작업 완료’ 등으로 구분합니다. 알림을 펼치면 요약이 보입니다.
- 세션 원본은 `~/.codex/sessions`, `~/.claude/projects`, `~/.local/share/opencode/opencode.db`입니다. Codex 제목은 세션 색인과 상태 DB도 참조합니다. 압축 기록은 기존 `zstd` 명령으로 읽습니다.
- 조회할 때 대화 내용을 서버로 보내지 않습니다. 입력 중인 초안은 메모리에만 남습니다. 보내기를 누르면 각 CLI가 작업 폴더의 설정과 계정 권한을 사용합니다. 대화형 권한 요청이 필요한 작업은 CLI에서 직접 처리해야 할 수 있습니다.
- 왼쪽 아래 연결 정보에서 각 CLI의 실행 경로와 버전을 확인할 수 있습니다.

## 개발 및 검증

`build.sh`가 있는 폴더가 프로젝트 루트입니다. Apple Command Line Tools와 시스템 SQLite를 사용합니다. 외부 패키지는 없습니다. 이 배포본은 Swift 6.4.4에서 Swift 5 언어 모드로 빌드했습니다.

### 두 Mac에서 번갈아 작업하기

앱 소스는 `dev` 브랜치에 있습니다. 다른 Mac에서는 처음 한 번만 원하는 상위 폴더에서 다음 명령을 실행합니다.

```sh
git clone --branch dev https://github.com/onblana/last-question.git
cd last-question
zsh build.sh && open "../Last Question.app"
```

푸시할 Mac에서는 저장소에 쓰기 권한이 있는 GitHub 계정으로 인증하고 커밋에 사용할 이름과 이메일을 확인하세요.

1. 작업을 시작할 때 `git status`로 현재 브랜치와 미완료 변경을 확인합니다. `dev`에서 `git pull --ff-only origin dev`로 최신 변경을 받습니다.
2. 수정 후 `zsh test.sh`를 실행합니다. 공개할 변경만 확인해 커밋하고 `git push origin dev`로 올립니다.
3. 다른 Mac으로 옮기기 전에 푸시가 성공했는지 확인합니다. 두 Mac의 이력이 갈라졌다면 강제 푸시를 피하고 양쪽 변경을 먼저 비교합니다.

### 수정한 앱 실행

실행 중인 앱에서 작업을 마치고 ⌘Q로 종료하세요. 프로젝트 루트에서 다음 명령을 실행하면 상위 폴더의 앱을 이 Mac용으로 교체합니다. 최초 실행 시에도 같은 명령을 쓸 수 있습니다.

```sh
zsh build.sh && open "../Last Question.app"
```

기존 앱을 따로 보관하려면 `zsh build.sh "../Last Question Dev.app"`처럼 출력 경로를 지정합니다. 빌드한 앱은 로컬 서명만 사용합니다. [Apple의 Mac 앱 실행 안내](https://support.apple.com/ko-kr/102445)를 참고하세요.

### 테스트 및 다른 Mac으로 옮기기

- `zsh test.sh`로 타입 검사, 코드 스타일 검사, 로컬 테스트를 실행합니다. 테스트는 임시 기록과 모의 CLI를 사용합니다. swift-format이 없는 경우 스타일 검사를 건너뜁니다.
- `zsh package.sh`로 Apple Silicon과 Intel을 위한 앱을 다시 빌드하고 상위 폴더의 `LastQuestion-Mac.zip`을 갱신합니다. 이 명령은 실행 중인 앱을 바꾸지 않습니다.
- ZIP은 별도 배포용입니다. 개발 중인 저장소에 압축을 덮어 풀면 아직 올리지 않은 수정이 사라질 수 있습니다.

### 코드 위치

| 작업 | 파일 |
| --- | --- |
| 앱 시작, 메뉴 막대, 창 배치 | Sources/LastQuestion.swift, Sources/Workspace.swift |
| 세션 상태와 CLI 호출 | Sources/Store.swift, Sources/Command.swift, Sources/Model.swift |
| 대화 목록과 이미지 및 Markdown | Sources/Conversations.swift, Sources/Attachment.swift, Sources/ChatImage.swift, Sources/Markdown*.swift |
| 기록 읽기와 사용량 | Sources/Library.swift, Sources/Transcript.swift, Sources/ClaudeUsage.swift, Sources/Usage.swift |
| 마을과 캐릭터 | Sources/Village.swift, Sources/VillageView.swift, Resources/ |
| 앱 아이콘과 버전 | AppIcon.png, Icon.swift, Info.plist |
| 테스트와 빌드 | Tests/main.swift, test.sh, build.sh, package.sh |

현재 마을은 작업하는 주민만 각자 걷고 완료 시 제자리에서 쉽니다. Codex는 우편함 들판, Claude Code는 물레방아 강가, OpenCode는 천문대를 사용합니다. 같은 폴더에서는 에이전트별로 배경을 나눕니다.
