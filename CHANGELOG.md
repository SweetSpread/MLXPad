# Changelog

[English](CHANGELOG.md) | [한국어](CHANGELOG.ko.md)

All notable changes to **MLXPad** will be documented in this file.

## [Unreleased]

### Added
- **Token Usage & Decode Speed Monitor (`Resources/request_logger_proxy.py`, `Sources/MLXPad/MLXPadApp.swift`):**
  - Emitted structured `[MLXPad-METRICS]` events from the `:18080` proxy for `/v1/chat/completions`, `/v1/messages`, and `/v1/responses` (both streaming and non-streaming), including prompt/completion/cached token counts, model name, TTFT, and post-first-token decode duration.
  - Added a compact telemetry row in the dashboard showing last-request tokens (`In` / `Out`, cached tokens), streaming decode speed (`~tok/s`) or duration (`s`), cumulative session total, reset button, and a clickable session/per-model breakdown popover.
  - Added a one-line token usage summary in the menu bar popover once requests are recorded.

### Changed
- **Default Reasoning Disabled When Omitted (`Resources/request_logger_proxy.py`, `Sources/MLXPad/MLXPadApp.swift`):**
  - Defaulted requests without explicit reasoning settings to reasoning disabled (`enable_thinking: false`, `chat_template_kwargs.enable_thinking: false`) via the `:18080` proxy and passed `--chat-template-args '{"enable_thinking":false}'` to `mlx_lm server`.
  - For `glimmer` models (which cannot disable reasoning), defaulted omitted reasoning settings to `low` (`reasoning_effort: "low"`, or `reasoning: {"effort": "low"}` for `/v1/responses`, plus `reasoning_effort` / `reasoning_strength: "low"` in `chat_template_kwargs` / `--chat-template-args`).
  - Left requests that explicitly provide reasoning parameters unchanged (`enable_thinking`, `reasoning`, `reasoning_effort`, `reasoning_strength`, `thinking`, `thinking_budget`).
- **Concise Proxy Disconnect Warnings (`Resources/request_logger_proxy.py`):**
  - Replaced noisy multi-line Python tracebacks on `ConnectionResetError` / `BrokenPipeError` (e.g., idle keep-alive client disconnects or aborted streams/responses) with clear single-line `⚠️ [PROXY]` warnings and guarded non-streaming response writes against dead sockets.

## [1.2.0] - 2026-12-23

### Added
- **Custom CLI Engine Support (`Sources/MLXPad/MLXPadApp.swift`):**
  - Added `CustomCLIModel` and `customModels` configuration to register external CLI inference engines directly in `config.yaml` (using `proxy: "http://127.0.0.1:${PORT}"` and optional `ttl`).
  - Added a **Custom CLI** section in the dashboard with a `+ muse-inference` preset (file picker), `+ Add Custom`, per-entry enable toggle, `model_id`/`cmd` editors, Load/Swap/Remove actions, and a warning when `${PORT}` is missing.
  - Listed active Custom CLI models with a `(CLI)` suffix in the menu bar **Load Model** menu, and allowed starting the server even when only Custom CLI models are configured.
- **Memory Protection Controls (`Sources/MLXPad/MLXPadApp.swift`):**
  - Added `Auto` / `Manual` memory protection popover configuring `--prefill-step-size`, `--prompt-cache-size` (`mlx_lm` only), and `--kv-bits` based on model + drafter `.safetensors` size relative to total RAM (`>=55%`: `kv-bits 8` / cache `1` / prefill `512`; `>=35%`: cache `2` / prefill `512`; `<35%`: cache `4`).
  - Automatically omits `--kv-bits` for `mlx_vlm` when paired with a drafter (workaround for `mlx-vlm #2093`).
- **CI Release Automation (`.github/workflows/bluesky-release.yml`):**
  - Added a GitHub Actions workflow to auto-post to Bluesky when a GitHub Release is published.

### Changed
- **Project Directory Layout (`Package.swift`, `scripts/build_app.sh`, `Sources/MLXPad/`, `Resources/`):**
  - Moved Swift sources into `Sources/MLXPad/`, the logging proxy into `Resources/request_logger_proxy.py`, and build/icon scripts into `scripts/`.
  - Updated `scripts/build_app.sh` to resolve `REPO_ROOT` automatically so builds work from any directory.
  - Updated process cleanup in `terminateSwapProcesses()` to also stop `muse_glimmer_batching_worker` and `muse[-_]inference` processes.
  - Ignored local docs/temp directories (`doc/`, `AGENTS.md`, `tmp/`) in `.gitignore`.
  - Avoided embedding local `#filePath` strings in release binaries.

### Fixed
- **Python 3.9 Compatibility & Unregistered Model Warning (`Resources/request_logger_proxy.py`, `Sources/MLXPad/MLXPadApp.swift`):**
  - Ensured Python 3.9 compatibility in the request logging proxy.
  - Added a warning when attempting to load a model that is not registered in `config.yaml`.

## [1.1.0] - 2026-12-19

### Added
- **Per-Model Backend Selection & VLM Detection (`Sources/MLXPadApp.swift`):**
  - Reads each model's `config.json` during scanning to detect `model_type`, vision capability (`VLM` badge), and `mlx_vlm`-only drafters (`gemma4_assistant`, MTP, DFlash, DSpark, Eagle3, etc.).
  - Added a per-model backend selector (`Auto` / `mlx_lm` / `mlx_vlm`) directly on LLM rows, while automatically locking models paired with `mlx_vlm`-only drafters to `mlx_vlm.server` with an explanatory tooltip (since `mlx-lm` does not support `gemma4_assistant`/MTP drafters).
  - Added optional `draftKindMap` and `draftBlockSizeMap` overrides in `config.json`.
- **Expanded Proxy Endpoint & Response Logging (`Sources/request_logger_proxy.py`):**
  - Added payload and response logging support for Anthropic `/v1/messages` and OpenAI Responses `/v1/responses` in addition to `/v1/chat/completions`.
  - Added structured log formatting for `reasoning` / `reasoning_content` / `thinking`, `tool_calls` / `tool_use`, and cached token usage (`cached_tokens`, `cache_read_input_tokens`).

### Changed
- **Modernized `mlx-lm` Server Invocation (`Sources/MLXPadApp.swift`):**
  - Switched from deprecated `python -m mlx_lm.server` to `python -m mlx_lm server`.
- **Removed Hardcoded `mlx_vlm` Drafter Flags (`Sources/MLXPadApp.swift`):**
  - Removed hardcoded `--draft-kind mtp` and `--draft-block-size 6` so `mlx_vlm.server` auto-detects `draft_kind` (`mtp` / `dflash` / `eagle3`) and uses each drafter checkpoint's default block size unless explicitly overridden.
- **Extended Preload Retry Window (`Sources/MLXPadApp.swift`):**
  - Increased HTTP `503` retry window in `loadModel()` from 15s to 90s to better accommodate large `mlx_vlm.server` background model preloads.
- **Auto Role Classification (`Sources/MLXPadApp.swift`):**
  - Uses `config.json` drafter metadata in addition to filename heuristics when automatically classifying Drafter models.

### Fixed
- **Real-Time SSE Streaming in Request Logging Proxy (`Sources/request_logger_proxy.py`):**
  - Replaced full-response buffering (`urllib.request.urlopen` + `resp.read()`) with `http.client.HTTPConnection` streaming and `Transfer-Encoding: chunked` forwarding so `stream: true` responses (including `mlx-vlm` SSE heartbeats) stream immediately without blocking.

## [1.0.0] - 2026-12-13

### Added
- Initial release of **MLXPad** for macOS 14+ (Apple Silicon).
- On-demand model swapping and idle TTL management via `llama-swap`.
- Automatic backend routing between `mlx_lm.server` and `mlx_vlm.server` with Drafter pairing.
- Real-time unified memory, compressed memory, Swap, and kernel memory pressure monitoring.
- Built-in request logging proxy (`:18080`) and native Korean/English UI.
