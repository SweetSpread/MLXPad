# MLXPad

[English](README.md) | [한국어](README.ko.md)

**MLXPad** is a lightweight, native macOS menu bar & desktop utility for managing local MLX LLM servers (`mlx_lm.server` / `mlx_vlm.server`) via [`llama-swap`](https://github.com/mostlygeek/llama-swap) on Apple Silicon Macs.

---

## Features

- **On-Demand Model Swapping & Idle TTL:** Automatically loads the requested model via `llama-swap` and unloads it after a configurable idle timeout (`TTL`) to free unified memory.
- **Automatic Backend Routing (`mlx_lm` / `mlx_vlm`):** Automatically launches `mlx_lm.server` for standalone LLMs, and switches to `mlx_vlm.server` (with MTP speculative decoding) when a Drafter model is paired.
- **Drafter Model Pairing (`mlx_vlm` MTP):** Map lightweight drafter models to main LLMs directly from the UI to accelerate speculative decoding.
- **Real-Time Memory & Pressure Monitor:** Live tracking of RAM usage, compressed memory, Swap, and macOS kernel memory pressure (`Normal` / `Warning` / `Critical`).
- **Built-In Request Logging Proxy (`:18080`):** Inspect formatted head/tail previews of `/v1/chat/completions` request payloads and responses without flooding logs.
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
chmod +x build_app.sh
./build_app.sh
```

The build script generates the app icon, compiles the Swift release binary, bundles `MLXPad.app`, signs it locally (ad-hoc), and installs it into `/Applications/MLXPad.app`.

---

## Usage

1. Launch **MLXPad** from `/Applications` or Spotlight (`Cmd + Space`).
2. Click **Change Folder...** in the **My Models** section and select the root directory containing your MLX model folders (each model folder must contain `config.json` and `.safetensors` weights).
3. Click **Start Server** (default `llama-swap` endpoint: `http://127.0.0.1:8080/v1`).
4. *(Optional)* Pair a **Drafter** model using the dropdown next to any LLM row.
5. Point your OpenAI-compatible client to:
   - **Direct endpoint:** `http://127.0.0.1:8080/v1`
   - **With request/response payload logging:** `http://127.0.0.1:18080/v1`

### Customizing the Python Interpreter Path

If your MLX virtual environment is located elsewhere, edit `~/Library/Application Support/MLXPad/config.json` and set `venvPythonPath`:

```json
{
  "venvPythonPath": "/path/to/your/.venv/bin/python"
}
```

---

## Notes & Security Considerations

- **Localhost Only (`127.0.0.1`):** Both `llama-swap` (`:8080`) and the logging proxy (`:18080`) bind strictly to `127.0.0.1` and are never exposed to external networks.
- **In-Memory Payload Preview:** When routing requests through `:18080`, the first and last 180 characters of `/v1/chat/completions` payloads and responses are shown in the UI log viewer (held in memory only, up to 40,000 characters, and not written to disk). Avoid screen sharing while sending sensitive prompts, or click **Clear** afterward.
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
