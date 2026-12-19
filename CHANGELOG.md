# Changelog

[English](CHANGELOG.md) | [한국어](CHANGELOG.ko.md)

All notable changes to **MLXPad** will be documented in this file.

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
