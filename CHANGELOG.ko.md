# 변경 이력 (Changelog)

[English](CHANGELOG.md) | [한국어](CHANGELOG.ko.md)

**MLXPad**의 주요 변경 사항을 기록합니다.

## [Unreleased]

### 추가됨 (Added)
- **토큰 사용량 및 생성 속도 모니터링 (`Resources/request_logger_proxy.py`, `Sources/MLXPad/MLXPadApp.swift`):**
  - `:18080` 프록시에서 `/v1/chat/completions`, `/v1/messages`, `/v1/responses`(스트리밍·비스트리밍 모두 지원) 응답 완료 시 구조화된 `[MLXPad-METRICS]` 이벤트(입력/출력/캐시 토큰, 모델명, TTFT, 첫 토큰 이후 디코드 시간)를 출력하도록 추가했습니다.
  - 대시보드에 마지막 요청 토큰(`In` / `Out`, 캐시 히트 포함), 스트리밍 디코드 속도(`~tok/s`) 또는 응답 시간(`s`), 세션 누적량, 초기화 버튼 및 클릭 가능한 세션·모델별 상세 팝오버를 표시하는 1줄 상태 바를 추가했습니다.
  - 집계된 요청이 있을 때 메뉴바 메뉴에도 한 줄 토큰 요약을 표시합니다.

### 변경됨 (Changed)
- **추론 설정 미지정 시 기본 추론 미사용 (`Resources/request_logger_proxy.py`, `Sources/MLXPad/MLXPadApp.swift`):**
  - 추론 사용 여부 및 관련 설정값이 들어오지 않은 요청의 기본값을 추론 미사용(`enable_thinking: false`, `chat_template_kwargs.enable_thinking: false`)으로 변경하고, `mlx_lm server` 실행 시 `--chat-template-args '{"enable_thinking":false}'`를 전달하도록 수정했습니다.
  - 추론 자체 종료를 지원하지 않는 `glimmer` 모델은 추론 설정값이 없을 때 기본 추론 레벨을 `low`(`reasoning_effort: "low"`, `/v1/responses`는 `reasoning: {"effort": "low"}`, 템플릿 인자 `reasoning_effort` / `reasoning_strength: "low"`)로 설정합니다.
  - `enable_thinking`, `reasoning`, `reasoning_effort`, `reasoning_strength`, `thinking`, `thinking_budget` 중 하나라도 명시된 요청은 원본 그대로 통과합니다.
- **프록시 연결 종료 로그 간소화 (`Resources/request_logger_proxy.py`):**
  - keep-alive 대기 중 클라이언트 연결 종료나 스트리밍/응답 전송 중단으로 발생하는 `ConnectionResetError` / `BrokenPipeError`의 긴 파이썬 트레이스백 대신 명확한 한 줄 `⚠️ [PROXY]` 경고로 출력하고, 끊어진 소켓에 대한 비스트리밍 응답 쓰기를 안전하게 보호했습니다.

## [1.2.0] - 2026-12-23

### 추가됨 (Added)
- **Custom CLI 엔진 지원 (`Sources/MLXPad/MLXPadApp.swift`):**
  - `config.yaml`에 외부 CLI 추론 엔진을 등록(`proxy: "http://127.0.0.1:${PORT}"`, 선택적 `ttl`)할 수 있도록 `CustomCLIModel` 및 `customModels` 설정을 추가했습니다.
  - 대시보드에 **Custom CLI** 섹션(`+ muse-inference` 프리셋 파일 선택, `+ 직접 추가`, 활성 토글, `model_id`/`cmd` 편집, 로드/전환/삭제, `${PORT}` 누락 경고)을 추가했습니다.
  - 메뉴바 **모델 로드** 메뉴에 활성 Custom CLI 모델을 `(CLI)` 접미사로 표시하며, 로컬 MLX 모델 없이 Custom CLI 모델만 있어도 서버를 시작할 수 있습니다.
- **메모리 보호 제어 (`Sources/MLXPad/MLXPadApp.swift`):**
  - 전체 RAM 대비 모델+Drafter(`.safetensors`) 크기 비율에 따라 `--prefill-step-size`, `--prompt-cache-size`(`mlx_lm` 전용), `--kv-bits`를 자동 조정(`>=55%`: `kv-bits 8` / cache `1` / prefill `512`, `>=35%`: cache `2` / prefill `512`, `<35%`: cache `4`)하거나 수동 지정할 수 있는 `Auto` / `Manual` 팝오버를 추가했습니다.
  - `mlx_vlm`에서 Drafter와 함께 사용할 때는 `--kv-bits`를 자동으로 생략합니다(`mlx-vlm #2093` 회피).
- **CI 릴리스 자동화 (`.github/workflows/bluesky-release.yml`):**
  - GitHub Release 발행 시 Bluesky에 자동 포스팅하는 워크플로를 추가했습니다.

### 변경됨 (Changed)
- **프로젝트 디렉터리 구조 정리 (`Package.swift`, `scripts/build_app.sh`, `Sources/MLXPad/`, `Resources/`):**
  - Swift 소스를 `Sources/MLXPad/`, 로깅 프록시를 `Resources/request_logger_proxy.py`, 빌드/아이콘 스크립트를 `scripts/`로 이동했습니다.
  - `scripts/build_app.sh`가 어느 위치에서 실행해도 `REPO_ROOT` 기준으로 동작하도록 개선했습니다.
  - `terminateSwapProcesses()` 정리 대상에 `muse_glimmer_batching_worker` 및 `muse[-_]inference` 프로세스를 추가했습니다.
  - `.gitignore`에 `doc/`, `AGENTS.md`, `tmp/`를 추가했습니다.
  - 릴리스 바이너리에 로컬 `#filePath`가 포함되지 않도록 수정했습니다.

### 수정됨 (Fixed)
- **Python 3.9 호환성 및 미등록 모델 경고 (`Resources/request_logger_proxy.py`, `Sources/MLXPad/MLXPadApp.swift`):**
  - 요청 로깅 프록시의 Python 3.9 호환성을 확보했습니다.
  - 등록되지 않은 모델 로드 시 경고 로그가 표시되도록 수정했습니다.

## [1.1.0] - 2026-12-19

### 추가됨 (Added)
- **모델별 백엔드 선택 및 VLM 자동 감지 (`Sources/MLXPadApp.swift`):**
  - 모델 스캔 시 각 모델 폴더의 `config.json`을 읽어 `model_type`, 비전 지원 여부(`VLM` 배지), `mlx_vlm` 전용 Drafter 여부(`gemma4_assistant`, MTP, DFlash, DSpark, Eagle3 등)를 자동 감지합니다.
  - LLM 행의 엔진 배지 클릭으로 모델별 백엔드(`Auto` / `mlx_lm` / `mlx_vlm`)를 직접 선택할 수 있습니다. 단, `mlx-lm`이 지원하지 않는 `gemma4_assistant` 등 MTP/DFlash/Eagle3 Drafter가 연결된 모델은 호환성 보호를 위해 자동으로 `mlx_vlm.server`로 고정(🔒)됩니다.
  - `config.json`에서 필요 시 모델별 수동 오버라이드를 지정할 수 있도록 `draftKindMap`, `draftBlockSizeMap` 필드를 추가했습니다.
- **로깅 프록시 엔드포인트 및 응답 요약 확장 (`Sources/request_logger_proxy.py`):**
  - 기존 `/v1/chat/completions`에 더해 Anthropic `/v1/messages` 및 OpenAI Responses `/v1/responses` 요청·응답 로깅을 지원합니다.
  - 응답 로그에서 `reasoning` / `reasoning_content` / `thinking`, `tool_calls` / `tool_use`, 캐시 토큰 사용량(`cached_tokens`, `cache_read_input_tokens`)을 구조화해 표시합니다.

### 변경됨 (Changed)
- **`mlx-lm` 서버 실행 명령 최신화 (`Sources/MLXPadApp.swift`):**
  - Deprecated 처리된 `python -m mlx_lm.server` 호출을 `python -m mlx_lm server`로 교체했습니다.
- **`mlx_vlm` Drafter 플래그 하드코딩 제거 (`Sources/MLXPadApp.swift`):**
  - 고정 주입되던 `--draft-kind mtp`, `--draft-block-size 6`을 제거해 `mlx_vlm.server`가 `config.json` 기반으로 `draft_kind`(`mtp` / `dflash` / `eagle3`)와 드래프터 기본 블록 크기를 자동 감지하도록 개선했습니다.
- **대형 모델 프리로드 대기 시간 확장 (`Sources/MLXPadApp.swift`):**
  - `mlx_vlm.server` 백그라운드 프리로드 중 발생하는 HTTP `503` 재시도 대기 시간을 15초에서 90초로 확장했습니다.
- **Drafter 역할 자동 분류 개선 (`Sources/MLXPadApp.swift`):**
  - 파일명 휴리스틱 외에 `config.json`의 Drafter 메타데이터(`isVLMOnlyDrafter`)를 우선 반영하도록 개선했습니다.

### 수정됨 (Fixed)
- **요청 로깅 프록시 실시간 SSE 스트리밍 지원 (`Sources/request_logger_proxy.py`):**
  - 전체 응답을 메모리에 버퍼링하던 `urllib.request.urlopen` + `resp.read()` 방식을 `http.client.HTTPConnection` + `Transfer-Encoding: chunked` 기반 실시간 스트리밍 중계로 교체해 `stream: true` 응답(`mlx-vlm` SSE heartbeat 포함)이 지연 없이 즉시 전달되도록 수정했습니다.

## [1.0.0] - 2026-12-13

### 추가됨 (Added)
- macOS 14+ (Apple Silicon)용 **MLXPad** 최초 릴리스.
- `llama-swap` 기반 요청 시 모델 자동 스왑 및 유휴 자동 언로드(TTL) 지원.
- `mlx_lm.server` / `mlx_vlm.server` 자동 백엔드 라우팅 및 Drafter 페어링 지원.
- 통합 메모리(RAM), 압축 메모리, Swap 및 커널 메모리 압박도 실시간 모니터링.
- 내장 요청 로깅 프록시(`:18080`) 및 한국어/영어 자동 UI 전환 지원.
