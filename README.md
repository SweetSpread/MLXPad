# MLXPad

[English](README.md) | [한국어](README.ko.md) | [Changelog](CHANGELOG.md)

**MLXPad** is a lightweight, native macOS menu bar & desktop utility for managing local MLX LLM/VLM servers (`mlx_lm server` / `mlx_vlm.server`) via [`llama-swap`](https://github.com/mostlygeek/llama-swap) on Apple Silicon Macs.

---

## Features

- **On-Demand Model Swapping & Idle TTL:** Automatically loads the requested model via `llama-swap` and unloads it after a configurable idle timeout (`TTL`) to free unified memory.
- **Per-Model Backend Selection & VLM Detection (`mlx_lm` / `mlx_vlm`):** Inspects each model's `config.json` to display a `VLM` badge for vision-capable models and lets you choose `Auto`, `mlx_lm`, or `mlx_vlm` per model directly in the UI. Models paired with `mlx_vlm`-only drafters (such as `gemma4_assistant`, MTP, DFlash, or Eagle3) are automatically locked to `mlx_vlm.server` to prevent incompatible launches.
- **Drafter Model Pairing (`mlx_vlm` Auto-Detection):** Map lightweight drafter models to main LLMs directly from the UI to accelerate speculative decoding. `mlx_vlm.server` automatically detects `--draft-kind` (`mtp` / `dflash` / `eagle3`) and each drafter's default block size from `config.json`.
- **Custom CLI Engine Support:** Register external CLI inference engines (including a built-in `muse-inference` preset) directly in the UI with `${PORT}` placeholder binding, per-entry enable toggles, `config.yaml` registration, and menu bar loading (`(CLI)`).
- **Adaptive Memory Protection (`Auto` / `Manual`):** Automatically scales `--prefill-step-size`, `--prompt-cache-size` (`mlx_lm`), and `--kv-bits` based on model + drafter size relative to total RAM (skipping `--kv-bits` on `mlx_vlm` when paired with a drafter), with manual overrides in the UI popover.
- **Real-Time Memory & Pressure Monitor:** Live tracking of RAM usage, compressed memory, Swap, and macOS kernel memory pressure (`Normal` / `Warning` / `Critical`).
- **Built-In Streaming Request Logging Proxy (`:18080`):** Real-time chunked SSE passthrough (`stream: true`) with formatted head/tail previews for `/v1/chat/completions`, `/v1/messages` (Anthropic), and `/v1/responses` (OpenAI Responses), including reasoning/thinking blocks, tool calls, and cached token usage.
- **Default Reasoning Off (with `glimmer` Fallback):** Requests without explicit reasoning settings default to reasoning disabled (`enable_thinking: false`) for both `mlx_lm server` and the `:18080` proxy. For `glimmer` models (which cannot disable reasoning), the default effort level is set to `low` (`reasoning_effort` / `reasoning_strength`).
- **Token Usage & Decode Speed Monitor (`:18080`):** Displays last-request token usage (`In` / `Out`, cached tokens), streaming decode speed (`~tok/s` measured after first token), and cumulative session totals with a per-model breakdown popover, TTFT display, reset control, and menu bar summary for requests routed through the `:18080` proxy.
- **Native Bilingual UI:** Automatically adapts to macOS system language (`English` / `한국어`).

---

## Prerequisites

- **Hardware & OS:** Apple Silicon Mac (M1 / M2 / M3 / M4) running **macOS 14.0 (Sonoma)** or later.
- **`llama-swap`:**
  ```bash
  brew install mostlygeek/llama-swap/llama-swap
  ```
- **Python Environment with MLX:**
  MLXPad automatically detects `~/.mlxpad-venv/bin/python`, `~/.venv/bin/python`, `~/mlx-venv/bin/python`, `uv` tool environments, and system `python3`.
  ```bash
  uv venv ~/.mlxpad-venv --python 3.12
  uv pip install --python ~/.mlxpad-venv/bin/python mlx-lm mlx-vlm
  ```

---

## Build & Install

```bash
git clone https://github.com/SweetSpread/MLXPad.git
cd MLXPad
chmod +x scripts/build_app.sh
./scripts/build_app.sh
```

The build script generates the app icon, compiles the Swift release binary, bundles `MLXPad.app`, signs it locally (ad-hoc), and installs it into `/Applications/MLXPad.app`.

---

## Usage

1. Launch **MLXPad** from `/Applications` or Spotlight (`Cmd + Space`).
2. Click **Change Folder...** in the **My Models** section and select the root directory containing your MLX model folders (each model folder must contain `config.json` and `.safetensors` weights).
3. Click **Start Server** (default `llama-swap` endpoint: `http://127.0.0.1:8080/v1`).
4. *(Optional)* Pair a **Drafter** model using the dropdown next to any LLM row, or click the engine badge (`mlx_lm` / `mlx_vlm`) to switch the backend per model (click **Restart** to apply changes).
5. *(Optional)* Register external CLI servers under **Custom CLI** using the **+ muse-inference** preset or **+ Add Custom** (use `--port ${PORT}` instead of a fixed port, then click **Restart**).
6. Point your OpenAI- or Anthropic-compatible client to:
   - **Direct endpoint:** `http://127.0.0.1:8080/v1`
   - **With request/response payload logging & token usage tracking:** `http://127.0.0.1:18080/v1`

### Advanced Configuration (`config.json`)

You can customize the Python interpreter path or optional per-model drafter overrides in `~/Library/Application Support/MLXPad/config.json`:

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

## Notes & Security Considerations

- **Localhost Only (`127.0.0.1`):** Both `llama-swap` (`:8080`) and the logging proxy (`:18080`) bind strictly to `127.0.0.1` and are never exposed to external networks.
- **In-Memory Payload Preview:** When routing requests through `:18080`, the first and last 180 characters of `/v1/chat/completions`, `/v1/messages`, and `/v1/responses` payloads and responses (including streaming summaries) are shown in the UI log viewer (held in memory only, up to 40,000 characters, and not written to disk). Avoid screen sharing while sending sensitive prompts, or click **Clear** afterward.
- **Gatekeeper Warning on First Launch:** Because pre-built releases are not notarized with an Apple Developer ID certificate, macOS may block initial execution. Right-click `MLXPad.app` → **Open**, or run:
  ```bash
  xattr -cr /Applications/MLXPad.app
  ```

---

## License

Copyright (c) 2026 SweetSpread

This project is licensed under the [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0/). Personal and non-commercial use, modification, and redistribution are permitted; commercial use and paid distribution are prohibited without separate permission from the author.

The full license text is available on the [official website](https://polyformproject.org/licenses/noncommercial/1.0.0/) and in the [LICENSE](./LICENSE) file in this repository.

- **Permitted Use**: May be used and modified strictly for non-commercial purposes such as research, personal study, and non-profit or public-interest activities.
- **No Commercial Use**: May not be used to generate revenue or to promote, support, or operate any commercial or business purpose.
- **Notice Requirement**: Any redistribution of this software must include the full text of this license (or a link to it) along with the original copyright notice.
- **Disclaimer of Warranty**: This software is provided "as is", without warranty of any kind, and the author assumes no legal liability for any damages arising from its use.
