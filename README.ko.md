# MLXPad

[English](README.md) | [한국어](README.ko.md) | [변경 이력](CHANGELOG.ko.md)


<img width="1599" height="1348" alt="image" src="https://github.com/user-attachments/assets/39aa8929-26af-4057-927e-1db957eab1cb" />

**MLXPad**는 Apple Silicon Mac에서 [`llama-swap`](https://github.com/mostlygeek/llama-swap)을 통해 로컬 MLX LLM/VLM 서버(`mlx_lm server` / `mlx_vlm.server`)를 간편하게 제어하고 모니터링할 수 있는 네이티브 macOS 메뉴바 및 데스크톱 유틸리티입니다.

---

## 주요 기능

- **요청 기반 모델 자동 스왑 및 유휴 언로드(TTL):** API 요청 시 필요한 모델을 `llama-swap`이 자동으로 로드하고, 설정한 유휴 시간(`TTL`)이 지나면 메모리에서 자동 언로드합니다.
- **모델별 백엔드 선택 및 VLM 자동 감지 (`mlx_lm` / `mlx_vlm`):** 각 모델의 `config.json`을 분석해 비전 지원 모델에 `VLM` 배지를 표시하며, UI에서 모델별로 `Auto` / `mlx_lm` / `mlx_vlm`을 직접 선택할 수 있습니다. `gemma4_assistant` 등 `mlx_lm`이 지원하지 않는 MTP/DFlash/Eagle3 Drafter가 연결된 경우 자동으로 `mlx_vlm.server`로 안전하게 고정됩니다.
- **Drafter 모델 매핑 (`mlx_vlm` 자동 감지):** UI 드롭다운에서 메인 LLM에 경량 Drafter 모델을 연결해 추론 속도를 높일 수 있습니다. `mlx_vlm.server`가 `config.json` 기반으로 `--draft-kind`(`mtp` / `dflash` / `eagle3`)와 드래프터 기본 블록 크기를 자동 감지합니다.
- **Custom CLI 엔진 지원:** UI에서 외부 CLI 추론 엔진(`muse-inference` 프리셋 포함)을 등록·토글·삭제하고 `${PORT}` 기반으로 `config.yaml`에 연동할 수 있습니다. 메뉴바의 **모델 로드** 메뉴에서도 `(CLI)` 항목으로 바로 전환할 수 있습니다.
- **메모리 보호 (`Auto` / `Manual`):** 전체 RAM 대비 모델+Drafter 크기 비율에 따라 `--prefill-step-size`, `--prompt-cache-size`(`mlx_lm`), `--kv-bits`를 자동 조정하며(`mlx_vlm` + Drafter 조합에서는 `--kv-bits` 제외), 설정 팝오버에서 수동으로 지정할 수 있습니다.
- **실시간 메모리 및 압력 모니터링:** 통합 메모리(RAM) 사용량, 압축 메모리, Swap 용량 및 macOS 커널 메모리 압박도(`정상` / `주의` / `위험`)를 실시간으로 표시합니다.
- **내장 스트리밍 요청 로깅 프록시 (`:18080`):** SSE 스트리밍(`stream: true`)을 실시간으로 중계하면서 `/v1/chat/completions`, `/v1/messages`(Anthropic), `/v1/responses`(OpenAI Responses)의 요청 본문과 응답(추론/thinking, tool calls, cached tokens 포함)을 요약해 실시간 로그 뷰어에서 확인할 수 있습니다.
- **기본 추론 미사용 (`glimmer` 예외):** 추론 사용 여부나 강도 설정값이 들어오지 않은 요청은 기본적으로 추론 미사용(`enable_thinking: false`)으로 처리됩니다(`mlx_lm server` 및 `:18080` 프록시). 추론 자체 종료를 지원하지 않는 `glimmer` 모델은 기본 추론 레벨을 `low`(`reasoning_effort` / `reasoning_strength`)로 설정합니다.
- **토큰 사용량 및 생성 속도 모니터링 (`:18080`):** `:18080` 프록시 경유 요청을 대상으로 마지막 요청 토큰(`In` / `Out`, 캐시 히트 포함), 스트리밍 디코드 속도(`~tok/s`, 첫 토큰 이후 기준), 세션 누적량 및 모델별 상세 팝오버(TTFT·초기화 포함)와 메뉴바 요약을 실시간으로 표시합니다.
- **한/영 자동 UI 전환:** macOS 시스템 언어 설정에 따라 한국어와 영어를 자동으로 지원합니다.

---

## 사전 요구사항

- **하드웨어 및 OS:** Apple Silicon Mac (M1 / M2 / M3 / M4) 및 **macOS 14.0 (Sonoma)** 이상
- **`llama-swap` 설치:**
  ```bash
  brew install mostlygeek/llama-swap/llama-swap
  ```
- **MLX가 설치된 Python 환경:**
  MLXPad는 실행 시 `~/.mlxpad-venv/bin/python`, `~/.venv/bin/python`, `~/mlx-venv/bin/python`, `uv` 도구 환경 및 시스템 `python3` 경로를 자동으로 탐색합니다.
  ```bash
  uv venv ~/.mlxpad-venv --python 3.12
  uv pip install --python ~/.mlxpad-venv/bin/python mlx-lm mlx-vlm
  ```

---

## 빌드 및 설치

```bash
git clone https://github.com/SweetSpread/MLXPad.git
cd MLXPad
chmod +x scripts/build_app.sh
./scripts/build_app.sh
```

빌드 스크립트를 실행하면 앱 아이콘 생성, Release 바이너리 컴파일, `MLXPad.app` 번들 패키징 및 로컬 서명 후 `/Applications/MLXPad.app`에 자동으로 설치됩니다.

---

## 사용 방법

1. `/Applications` 또는 Spotlight(`Cmd + Space`)에서 **MLXPad**를 실행합니다.
2. **My Models** 섹션의 **폴더 변경...** 버튼을 눌러 MLX 모델 폴더들이 모여 있는 상위 디렉터리를 지정합니다. *(각 모델 폴더 내부에 `config.json`과 `.safetensors` 파일이 있어야 인식됩니다.)*
3. **서버 시작**을 클릭합니다. (기본 `llama-swap` 엔드포인트: `http://127.0.0.1:8080/v1`)
4. *(선택)* 각 LLM 모델 우측 드롭다운에서 함께 사용할 **Drafter** 모델을 지정하거나, 엔진 배지(`mlx_lm` / `mlx_vlm`)를 클릭해 모델별 백엔드를 선택할 수 있습니다. *(변경 후 **설정 반영 재시작** 클릭 시 적용)*
5. *(선택)* **Custom CLI** 섹션에서 **+ muse-inference** 프리셋 또는 **+ 직접 추가**로 외부 CLI 서버를 등록할 수 있습니다. *(고정 포트 대신 `--port ${PORT}` 사용, 변경 후 **설정 반영 재시작** 클릭 시 적용)*
6. 사용하는 OpenAI 또는 Anthropic 호환 클라이언트의 Base URL을 아래 중 하나로 연결합니다.
   - **직접 연결:** `http://127.0.0.1:8080/v1`
   - **요청/응답 로그 요약 및 토큰 사용량 집계용 프록시 연결:** `http://127.0.0.1:18080/v1`

### 고급 설정 (`config.json`)

다른 경로의 Python 가상환경을 사용하거나 모델별 Drafter 옵션을 수동으로 오버라이드하려면 `~/Library/Application Support/MLXPad/config.json` 파일을 편집할 수 있습니다.

```json
{
  "venvPythonPath": "/path/to/your/.venv/bin/python",
  "draftKindMap": {
    "my-model": "mtp"
  },
  "draftBlockSizeMap": {
    "my-model": 6
  }
}
```

---

## 주의사항 및 보안 안내

- **로컬 전용 바인딩 (`127.0.0.1`):** `llama-swap`(`:8080`)과 로깅 프록시(`:18080`) 모두 `127.0.0.1` 루프백 인터페이스에만 바인딩되므로 외부 네트워크에서는 접근할 수 없습니다.
- **메모리 내 페이로드 미리보기:** `:18080` 프록시를 통해 요청을 보낼 경우 `/v1/chat/completions`, `/v1/messages`, `/v1/responses` 요청과 응답(스트리밍 요약 포함)의 앞뒤 180자가 앱 내 로그 뷰어에 표시됩니다. 디스크 파일로 저장되지는 않으나(메모리 버퍼 최대 40,000자 유지), 민감한 내용을 다룰 때는 화면 공유에 주의하시고 사용 후 **지우기** 버튼을 눌러주세요.
- **최초 실행 시 macOS 보안(Gatekeeper) 경고:** Apple Developer 유료 공증을 거치지 않은 배포본이므로, 다른 Mac에서 다운로드해 처음 실행할 때 보안 경고가 뜰 수 있습니다. `MLXPad.app` 우클릭 → **열기**를 선택하거나 터미널에서 아래 명령을 실행하세요.
  ```bash
  xattr -cr /Applications/MLXPad.app
  ```

---

## 라이선스

Copyright (c) 2026 SweetSpread

본 프로젝트는 [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0/)에 따라 배포됩니다. 개인 및 비상업적 목적의 사용, 수정, 재배포는 자유롭게 허용되나, 저작자의 별도 허가 없는 상업적 이용 및 유료 배포는 금지됩니다.

전체 라이선스 전문은 [공식 웹사이트](https://polyformproject.org/licenses/noncommercial/1.0.0/) 및 프로젝트의 [LICENSE](./LICENSE) 파일에서 확인할 수 있습니다.

- **허용 범위**: 연구, 개인 학습, 비영리/공공 목적 등의 '비상업적 용도'로만 사용 및 수정이 가능합니다.
- **상업적 사용 금지**: 수익을 창출하거나 비즈니스/상업적 목적을 홍보·지원하는 용도로는 사용할 수 없습니다.
- **고지 의무**: 이 소프트웨어를 재배포할 경우, 본 라이선스 전문(또는 링크)과 원저작자 고지 문구를 함께 포함해야 합니다.
- **면책 조항**: 소프트웨어는 있는 그대로 제공되며, 사용으로 인해 발생하는 손해에 대해 어떠한 법적 책임도 지지 않습니다.
