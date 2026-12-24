# Last Question 개발 인수인계

Last Question은 Codex, Claude Code, OpenCode의 대화와 사용량을 한 창에서 관리하는 macOS 앱입니다. **대화 중에도 사용량을 한눈에 볼 수 있어야 합니다.** 하단 마을은 여러 작업의 진행 상태를 보여 줍니다.

이 문서는 첫 앱 커밋 `f9d1625`를 기준으로 작성했습니다. 이후 변경은 현재 `dev`의 코드와 테스트에서 확인하세요.

## 새 Mac에서 Codex가 처음 할 일

사용자가 이 문서를 읽고 개발을 이어 달라고 하면 아래 점검부터 진행하세요. 별도 요청이 없으면 점검 결과만 짧게 보고하고 다음 요청을 기다리세요.

1. [README.md](README.md)를 읽고 `git status --short --branch`, `git remote -v`, `git log -1 --oneline`으로 저장소와 변경 사항을 확인하세요. 대상은 [onblana/last-question의 dev](https://github.com/onblana/last-question/tree/dev)입니다. 다른 브랜치이거나 미완료 변경이 있으면 그대로 두고 알려 주세요.
2. macOS 버전과 CPU, `xcode-select -p`, `swiftc --version`을 확인하세요. macOS 14 이상과 Apple 개발 도구가 필요합니다. SwiftUI, AppKit, 시스템 SQLite를 사용하며 외부 패키지는 없습니다.
3. `codex`, `claude`, `opencode`의 설치 경로와 버전을 확인하세요. 각 Mac에서 사용할 CLI에 따로 로그인해야 합니다. 설치 여부만으로 로그인 상태를 판단하거나 실제 메시지를 보내지 마세요.
4. 프로젝트 루트에서 `zsh test.sh`를 실행하세요. 타입 검사와 모의 CLI 테스트를 합니다. `swift-format`이 없어 린트를 건너뛰면 결과에 표시하세요.
5. 처음 빌드할 때는 `zsh build.sh`를 실행하세요. 기존 `../Last Question.app`을 보존하려면 비어 있는 별도 경로를 지정하세요. 예를 들어 `zsh build.sh "../Last Question Dev.app"`을 사용합니다. 실행 중인 앱은 초안이 사라질 수 있으니 임의로 종료하지 마세요.

테스트와 빌드 결과, 실제 앱에서 확인한 동작을 구분하세요. 기본 경로에 빌드한 앱은 `open "../Last Question.app"`으로 엽니다. 처음 실행할 때는 세션 목록, 사용량 패널, 마을을 확인하세요. 이 Mac에 대화 기록이 없으면 목록이 비어 있을 수 있습니다.

## 두 Mac에서 이어서 작업하는 법

Git으로 프로젝트 파일을 공유합니다. **대화 기록, 사용량 기록, 로그인 정보, 앱 설정은 각 Mac에 남습니다.**

- 처음에는 사용자가 `git clone --branch dev https://github.com/onblana/last-question.git`을 실행하고 `last-question` 폴더를 엽니다.
- 다음부터는 작업 전 `dev`에 미완료 변경이 없는지 확인한 뒤 사용자가 `git pull --ff-only origin dev`를 실행합니다. 실패하면 강제로 덮어쓰지 말고 양쪽 변경을 확인합니다.
- 작업을 마치면 테스트와 변경 내용을 확인하고 사용자가 필요한 파일만 커밋한 뒤 `git push origin dev`를 실행합니다. 푸시한 변경부터 다른 Mac에서 받을 수 있습니다.
- 공개 저장소입니다. 실사용 대화, 개인 경로, 인증 정보, 회사 자료를 예시나 테스트에 넣지 마세요.

## 유지할 기능과 설계

### 사용량과 채팅

- 에이전트별로 세션을 검색하고 새 대화를 시작하거나 이어갑니다. 1·2·4분할과 라이트·다크 모드를 지원합니다. 검은 바탕에 금빛이 퍼지는 앱 아이콘과 왼쪽 위의 밝은 별 모양을 유지하세요.
- 사용량 그래프는 7일·30일, 전체·출력 토큰을 전환합니다. 입력과 출력, 폴더별·모델별 집계, 세션별 컨텍스트 추정치를 구분합니다. 이 Mac의 캐시와 하위 작업도 집계하므로 실제 청구액과 다를 수 있습니다.
- 로컬 기록은 5초마다 확인합니다. 5시간·주간 한도는 Codex의 마지막 기록과 Claude Code의 `get_usage` 결과를 사용합니다. Claude Code는 1분마다 조회하고 새 한도 이벤트는 즉시 반영합니다. OpenCode의 계정 한도는 표시하지 않습니다.
- 답변의 Markdown 표, 코드 블록, 링크, 이미지 미리보기와 확대를 유지하세요. 세 CLI 모두 ⌘V로 이미지를 붙여넣어 전송할 수 있습니다. 이미지 입력을 지원하는 모델이 필요합니다.
- Claude Code의 작업 알림을 사용자 발언이나 세션 제목으로 표시하지 마세요. 다른 창에서 사용 중인 Codex 세션은 대기열이나 복사본으로 이어갑니다.

### 작업 폴더별 마을

| 에이전트 | 주민과 작업 | 배경 |
| --- | --- | --- |
| Codex | 빨간 베레모를 쓴 뱁새가 편지를 배달합니다. | 우편함이 있는 들판 |
| Claude Code | 수달이 망치로 새집을 짓습니다. | 물레방아가 있는 강가 |
| OpenCode | 금빛 별 모양의 주민 | 천문대 |

- 같은 폴더에서도 에이전트별로 배경을 나눕니다. 메인 주민은 기본 크기, 연결 관계가 확인된 하위 작업과 분기 주민은 가로·세로 각각 절반입니다.
- **작업 중에만** 각자 다른 속도와 방향으로 천천히 걷습니다. 끝나면 그 자리에서 쉽니다. 대기 중에는 모래시계, 확인이 필요할 때는 물음표를 표시합니다.
- 포인터를 올린 주민만 멈춥니다. 클릭하면 연결된 대화로 이동합니다. macOS의 ‘동작 줄이기’를 따릅니다. 외부 CLI의 작업 상태는 기록으로 추정합니다.

## 수정할 때 먼저 볼 파일

| 작업 | 시작점 |
| --- | --- |
| 앱과 창 배치 | [LastQuestion.swift](Sources/LastQuestion.swift), [Workspace.swift](Sources/Workspace.swift) |
| 세션 상태와 CLI 실행 | [Store.swift](Sources/Store.swift), [Command.swift](Sources/Command.swift) |
| 기록 해석과 사용량 | [Transcript.swift](Sources/Transcript.swift), [ClaudeUsage.swift](Sources/ClaudeUsage.swift), [Usage.swift](Sources/Usage.swift) |
| 대화, Markdown, 이미지 | [Conversations.swift](Sources/Conversations.swift), [MarkdownView.swift](Sources/MarkdownView.swift), [ChatImage.swift](Sources/ChatImage.swift), [Attachment.swift](Sources/Attachment.swift) |
| 마을의 상태, 움직임, 그림 | [Village.swift](Sources/Village.swift), [VillageView.swift](Sources/VillageView.swift), [Resources](Resources/) |
| 회귀 테스트와 배포 | [Tests/main.swift](Tests/main.swift), [test.sh](test.sh), [build.sh](build.sh), [package.sh](package.sh) |

## 협업 원칙

- 한국어 존댓말로 결론부터 짧게 설명하세요. 코드 주석도 한국어로 작성하세요.
- 기존 구현과 호출부를 먼저 확인하고 요청 범위만 수정하세요. 새 라이브러리는 먼저 동의를 받으세요. 별도 요청 없이 캐릭터나 디자인을 바꾸지 마세요.
- 수정 후 diff와 관련 테스트를 확인하세요. 브라우저 기반 검증은 하지 마세요. 확인하지 못한 동작은 구분해서 보고하세요.
- Git 상태와 이력은 읽기 전용으로 확인하세요. 브랜치 변경, 커밋, 푸시 등은 사용자가 직접 합니다. 이전에 받은 일회성 허용은 다음 작업에 적용하지 마세요.
