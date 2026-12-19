# 변경 이력 (Changelog)

[English](CHANGELOG.md) | [한국어](CHANGELOG.ko.md)

**MLXPad**의 주요 변경 사항을 기록합니다.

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
