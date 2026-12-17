# MLXPad

[English](README.md) | [한국어](README.ko.md)


<img width="1599" height="1348" alt="image" src="https://github.com/user-attachments/assets/39aa8929-26af-4057-927e-1db957eab1cb" />

**MLXPad**는 Apple Silicon Mac에서 [`llama-swap`](https://github.com/mostlygeek/llama-swap)을 통해 로컬 MLX LLM 서버(`mlx_lm.server` / `mlx_vlm.server`)를 간편하게 제어하고 모니터링할 수 있는 네이티브 macOS 메뉴바 및 데스크톱 유틸리티입니다.

---

## 주요 기능

- **요청 기반 모델 자동 스왑 및 유휴 언로드(TTL):** API 요청 시 필요한 모델을 `llama-swap`이 자동으로 로드하고, 설정한 유휴 시간(`TTL`)이 지나면 메모리에서 자동 언로드합니다.
- **자동 백엔드 라우팅 (`mlx_lm` / `mlx_vlm`):** 단독 LLM 실행 시 `mlx_lm.server`로 자동 연결되며, Drafter 모델이 매핑된 경우 MTP 추론 가속을 위해 `mlx_vlm.server`로 자동 전환됩니다.
- **Drafter 모델 매핑 (`mlx_vlm` MTP):** UI 드롭다운에서 메인 LLM에 경량 Drafter 모델을 연결해 추론 속도를 높일 수 있습니다.
- **실시간 메모리 및 압력 모니터링:** 통합 메모리(RAM) 사용량, 압축 메모리, Swap 용량 및 macOS 커널 메모리 압박도(`정상` / `주의` / `위험`)를 실시간으로 표시합니다.
- **내장 요청 로깅 프록시 (`:18080`):** `/v1/chat/completions` 요청 본문과 응답의 앞뒤 핵심 구간만 요약해 실시간 로그 뷰어에서 확인할 수 있습니다.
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
chmod +x build_app.sh
./build_app.sh
```

빌드 스크립트를 실행하면 앱 아이콘 생성, Release 바이너리 컴파일, `MLXPad.app` 번들 패키징 및 로컬 서명 후 `/Applications/MLXPad.app`에 자동으로 설치됩니다.

---

## 사용 방법

1. `/Applications` 또는 Spotlight(`Cmd + Space`)에서 **MLXPad**를 실행합니다.
2. **My Models** 섹션의 **폴더 변경...** 버튼을 눌러 MLX 모델 폴더들이 모여 있는 상위 디렉터리를 지정합니다. *(각 모델 폴더 내부에 `config.json`과 `.safetensors` 파일이 있어야 인식됩니다.)*
3. **서버 시작**을 클릭합니다. (기본 `llama-swap` 엔드포인트: `http://127.0.0.1:8080/v1`)
4. *(선택)* 각 LLM 모델 우측 드롭다운에서 함께 사용할 **Drafter** 모델을 지정할 수 있습니다.
5. 사용하는 OpenAI 호환 클라이언트의 Base URL을 아래 중 하나로 연결합니다.
   - **직접 연결:** `http://127.0.0.1:8080/v1`
   - **요청/응답 로그 요약 확인용 프록시 연결:** `http://127.0.0.1:18080/v1`

### 사용자 지정 Python 가상환경 경로 연결

다른 경로에 있는 가상환경을 사용하려면 `~/Library/Application Support/MLXPad/config.json` 파일에서 `venvPythonPath` 값을 직접 지정할 수 있습니다.

```json
{
  "venvPythonPath": "/path/to/your/.venv/bin/python"
}
```

---

## 주의사항 및 보안 안내

- **로컬 전용 바인딩 (`127.0.0.1`):** `llama-swap`(`:8080`)과 로깅 프록시(`:18080`) 모두 `127.0.0.1` 루프백 인터페이스에만 바인딩되므로 외부 네트워크에서는 접근할 수 없습니다.
- **메모리 내 페이로드 미리보기:** `:18080` 프록시를 통해 요청을 보낼 경우 `/v1/chat/completions` 요청과 응답의 앞뒤 180자가 앱 내 로그 뷰어에 표시됩니다. 디스크 파일로 저장되지는 않으나(메모리 버퍼 최대 40,000자 유지), 민감한 내용을 다룰 때는 화면 공유에 주의하시고 사용 후 **지우기** 버튼을 눌러주세요.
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
