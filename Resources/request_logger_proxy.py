from __future__ import annotations

import http.client
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOP_BY_HOP_HEADERS = {
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailers",
    "transfer-encoding",
    "upgrade",
    "host",
    "content-length",
}

LOGGED_ENDPOINT_PREFIXES = (
    "/v1/chat/completions",
    "/v1/messages",
    "/v1/responses",
)

MAX_STREAM_LOG_CHARS = 64_000
METRICS_PREFIX = "[MLXPad-METRICS] "

REASONING_REQUEST_KEYS = (
    "enable_thinking",
    "reasoning",
    "reasoning_effort",
    "reasoning_strength",
    "thinking",
    "thinking_budget",
)
CHAT_TEMPLATE_REASONING_KEYS = (
    "enable_thinking",
    "reasoning",
    "reasoning_effort",
    "reasoning_strength",
    "thinking",
    "thinking_budget",
)


def is_glimmer_model(model: str | None) -> bool:
    return isinstance(model, str) and "glimmer" in model.lower()


def has_explicit_reasoning_setting(data: dict) -> bool:
    for key in REASONING_REQUEST_KEYS:
        if data.get(key) is not None:
            return True
    template_kwargs = data.get("chat_template_kwargs")
    if isinstance(template_kwargs, dict):
        for key in CHAT_TEMPLATE_REASONING_KEYS:
            if template_kwargs.get(key) is not None:
                return True
    return False


def apply_default_reasoning_setting(raw_body: bytes, path: str = "") -> tuple[bytes, bool]:
    if not raw_body:
        return raw_body, False
    try:
        data = json.loads(raw_body.decode("utf-8"))
    except Exception:
        return raw_body, False
    if not isinstance(data, dict) or has_explicit_reasoning_setting(data):
        return raw_body, False

    template_kwargs = data.get("chat_template_kwargs")
    if is_glimmer_model(data.get("model")):
        if path.startswith("/v1/responses"):
            data["reasoning"] = {"effort": "low"}
        else:
            data["reasoning_effort"] = "low"
        if isinstance(template_kwargs, dict):
            template_kwargs["reasoning_effort"] = "low"
            template_kwargs["reasoning_strength"] = "low"
        elif template_kwargs is None:
            data["chat_template_kwargs"] = {
                "reasoning_effort": "low",
                "reasoning_strength": "low",
            }
    else:
        data["enable_thinking"] = False
        if isinstance(template_kwargs, dict):
            template_kwargs["enable_thinking"] = False
        elif template_kwargs is None:
            data["chat_template_kwargs"] = {"enable_thinking": False}

    return json.dumps(data, ensure_ascii=False).encode("utf-8"), True


def _to_int(value) -> int | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return int(value)


def _merge_usage(dst: dict, src: dict):
    if not isinstance(src, dict):
        return
    for key, val in src.items():
        if val is None:
            continue
        if isinstance(val, dict) and isinstance(dst.get(key), dict):
            _merge_usage(dst[key], val)
        elif isinstance(val, dict):
            dst[key] = {k: v for k, v in val.items() if v is not None}
        else:
            dst[key] = val


def extract_request_model(raw_body: bytes) -> str | None:
    if not raw_body:
        return None
    try:
        data = json.loads(raw_body.decode("utf-8", errors="replace"))
        if isinstance(data, dict) and isinstance(data.get("model"), str):
            name = data["model"].strip()
            return name or None
    except Exception:
        pass
    return None


def extract_usage_counts(usage: dict | None) -> dict[str, int | None]:
    if not isinstance(usage, dict) or not usage:
        return {"prompt": None, "completion": None, "total": None, "cached": None}

    prompt = None
    completion = None
    total = _to_int(usage.get("total_tokens"))
    cached = None

    if "prompt_tokens" in usage or "completion_tokens" in usage:
        prompt = _to_int(usage.get("prompt_tokens"))
        completion = _to_int(usage.get("completion_tokens"))
        details = usage.get("prompt_tokens_details")
        if isinstance(details, dict):
            cached = _to_int(details.get("cached_tokens"))
    elif "input_tokens" in usage or "output_tokens" in usage:
        prompt = _to_int(usage.get("input_tokens"))
        completion = _to_int(usage.get("output_tokens"))
        cached = _to_int(usage.get("cache_read_input_tokens"))
        if cached is None:
            details = usage.get("input_tokens_details")
            if isinstance(details, dict):
                cached = _to_int(details.get("cached_tokens"))

    if total is None and prompt is not None and completion is not None:
        total = prompt + completion

    return {"prompt": prompt, "completion": completion, "total": total, "cached": cached}


def emit_metrics(
    *,
    path: str,
    model: str | None,
    status: int,
    stream: bool,
    usage: dict | None,
    started_at: float,
    ended_at: float,
    first_token_at: float | None = None,
    aborted: bool = False,
):
    counts = extract_usage_counts(usage)
    total_ms = max(0.0, (ended_at - started_at) * 1000.0)
    ttft_ms = None
    decode_ms = None
    if stream and first_token_at is not None:
        ttft_ms = max(0.0, (first_token_at - started_at) * 1000.0)
        decode_ms = max(0.0, (ended_at - first_token_at) * 1000.0)

    payload = {
        "endpoint": path.split("?", 1)[0],
        "model": model,
        "status": status,
        "stream": stream,
        "prompt": counts["prompt"],
        "completion": counts["completion"],
        "total": counts["total"],
        "cached": counts["cached"],
        "ttft_ms": round(ttft_ms, 1) if ttft_ms is not None else None,
        "decode_ms": round(decode_ms, 1) if decode_ms is not None else None,
        "total_ms": round(total_ms, 1),
        "aborted": aborted,
    }
    print(f"{METRICS_PREFIX}{json.dumps(payload, ensure_ascii=False)}", flush=True)


def is_logged_endpoint(method: str, path: str) -> bool:
    if method != "POST":
        return False
    return any(path.startswith(prefix) for prefix in LOGGED_ENDPOINT_PREFIXES)


def cut_boundary(snippet: str, from_start: bool) -> str:
    delimiters = set(".!?。…\n")
    if from_start:
        for idx in range(len(snippet) - 1, -1, -1):
            if snippet[idx] in delimiters:
                end = idx + 1
                if end >= len(snippet) // 2:
                    return snippet[:end]
                break
        return snippet
    for idx, ch in enumerate(snippet):
        if ch in delimiters:
            start = idx + 1
            if (len(snippet) - start) >= len(snippet) // 2:
                return snippet[start:]
            break
    return snippet


def format_log_body(text: str, head_chars: int = 180, tail_chars: int = 180) -> str:
    raw = text.strip()
    if not raw:
        return ""

    pretty = raw
    try:
        parsed = json.loads(raw)
        pretty = json.dumps(parsed, ensure_ascii=False, indent=2, sort_keys=True)
    except Exception:
        pass

    trimmed = pretty.strip()
    total_count = len(trimmed)
    if total_count <= head_chars + tail_chars + 40:
        return trimmed

    head_part = cut_boundary(trimmed[: min(head_chars, total_count)], from_start=True).strip()
    tail_start_offset = max(len(head_part), total_count - tail_chars)
    tail_part = cut_boundary(trimmed[tail_start_offset:], from_start=False).strip()

    actual_tail_start = max(len(head_part), total_count - len(tail_part))
    omitted_count = max(0, actual_tail_start - len(head_part))
    if omitted_count <= 0:
        return trimmed

    omitted_lines = trimmed[len(head_part) : actual_tail_start].count("\n")
    return (
        f"{head_part}\n"
        f"  ... [중간 {omitted_count}자 / {omitted_lines}줄 생략] ...\n"
        f"{tail_part}"
    )


def _format_usage(usage: dict) -> str:
    if not isinstance(usage, dict) or not usage:
        return ""
    parts = []
    if "prompt_tokens" in usage or "completion_tokens" in usage:
        parts.append(f"prompt={usage.get('prompt_tokens')}")
        parts.append(f"completion={usage.get('completion_tokens')}")
        if usage.get("total_tokens") is not None:
            parts.append(f"total={usage.get('total_tokens')}")
        details = usage.get("prompt_tokens_details") or {}
        if isinstance(details, dict) and details.get("cached_tokens") is not None:
            parts.append(f"cached={details.get('cached_tokens')}")
    elif "input_tokens" in usage or "output_tokens" in usage:
        parts.append(f"input={usage.get('input_tokens')}")
        parts.append(f"output={usage.get('output_tokens')}")
        if usage.get("cache_read_input_tokens") is not None:
            parts.append(f"cache_read={usage.get('cache_read_input_tokens')}")
        details = usage.get("input_tokens_details") or {}
        if isinstance(details, dict) and details.get("cached_tokens") is not None:
            parts.append(f"cached={details.get('cached_tokens')}")
    return f"usage: {', '.join(parts)}" if parts else ""


def _format_sections(
    reasoning: str = "",
    content: str = "",
    tool_names: list | None = None,
    usage: dict | None = None,
    head_chars: int = 180,
    tail_chars: int = 180,
) -> str:
    sections = []
    if reasoning and reasoning.strip():
        preview = format_log_body(reasoning, head_chars=head_chars, tail_chars=tail_chars)
        sections.append(f"[reasoning]\n{preview}")
    if content and content.strip():
        preview = format_log_body(content, head_chars=head_chars, tail_chars=tail_chars)
        sections.append(f"[content]\n{preview}")
    if tool_names:
        sections.append(f"[tool_calls] {', '.join(tool_names)}")
    usage_line = _format_usage(usage or {})
    if usage_line:
        sections.append(usage_line)
    return "\n".join(sections)


def format_chat_response_log(raw_text: str, head_chars: int = 180, tail_chars: int = 180) -> str:
    try:
        data = json.loads(raw_text)
        if not isinstance(data, dict):
            return format_log_body(raw_text, head_chars=head_chars, tail_chars=tail_chars)

        usage = data.get("usage") if isinstance(data.get("usage"), dict) else {}

        # 1. OpenAI /v1/chat/completions
        choices = data.get("choices")
        if isinstance(choices, list) and choices and isinstance(choices[0], dict):
            msg = choices[0].get("message") or {}
            reasoning = msg.get("reasoning") or msg.get("reasoning_content") or ""
            content = msg.get("content") or ""
            tool_names = []
            for tc in msg.get("tool_calls") or []:
                if isinstance(tc, dict):
                    fn = tc.get("function") or {}
                    name = fn.get("name") or tc.get("name")
                    if name:
                        tool_names.append(str(name))
            formatted = _format_sections(
                reasoning=reasoning if isinstance(reasoning, str) else "",
                content=content if isinstance(content, str) else "",
                tool_names=tool_names,
                usage=usage,
                head_chars=head_chars,
                tail_chars=tail_chars,
            )
            if formatted:
                return formatted

        # 2. Anthropic /v1/messages
        blocks = data.get("content")
        if isinstance(blocks, list) and data.get("type") == "message":
            reasoning_parts = []
            text_parts = []
            tool_names = []
            for block in blocks:
                if not isinstance(block, dict):
                    continue
                btype = block.get("type")
                if btype == "thinking" and isinstance(block.get("thinking"), str):
                    reasoning_parts.append(block["thinking"])
                elif btype == "text" and isinstance(block.get("text"), str):
                    text_parts.append(block["text"])
                elif btype == "tool_use" and block.get("name"):
                    tool_names.append(str(block["name"]))
            formatted = _format_sections(
                reasoning="".join(reasoning_parts),
                content="".join(text_parts),
                tool_names=tool_names,
                usage=usage,
                head_chars=head_chars,
                tail_chars=tail_chars,
            )
            if formatted:
                return formatted

        # 3. OpenAI /v1/responses
        output = data.get("output")
        if isinstance(output, list):
            reasoning_parts = []
            text_parts = []
            tool_names = []
            for item in output:
                if not isinstance(item, dict):
                    continue
                itype = item.get("type")
                if itype == "reasoning":
                    for s in item.get("summary") or []:
                        if isinstance(s, dict) and isinstance(s.get("text"), str):
                            reasoning_parts.append(s["text"])
                    for c in item.get("content") or []:
                        if isinstance(c, dict) and isinstance(c.get("text"), str):
                            reasoning_parts.append(c["text"])
                elif itype == "message":
                    for c in item.get("content") or []:
                        if isinstance(c, dict) and isinstance(c.get("text"), str):
                            text_parts.append(c["text"])
                elif itype == "function_call" and item.get("name"):
                    tool_names.append(str(item["name"]))
            formatted = _format_sections(
                reasoning="\n".join(reasoning_parts),
                content="".join(text_parts),
                tool_names=tool_names,
                usage=usage,
                head_chars=head_chars,
                tail_chars=tail_chars,
            )
            if formatted:
                return formatted
    except Exception:
        pass

    return format_log_body(raw_text, head_chars=head_chars, tail_chars=tail_chars)


class StreamLogCollector:
    """SSE 스트림을 실시간으로 통과시키면서 최종 로그용 요약 텍스트/사용량만 경량 수집합니다."""

    def __init__(self):
        self.reasoning_chunks: list[str] = []
        self.content_chunks: list[str] = []
        self.tool_names: list[str] = []
        self.usage: dict = {}
        self.model: str | None = None
        self.first_token_at: float | None = None
        self.raw_fallback: list[str] = []
        self._collected_chars = 0
        self._event_count = 0

    def _mark_first_token(self):
        if self.first_token_at is None:
            self.first_token_at = time.monotonic()

    def _append_bounded(self, bucket: list[str], text: str):
        if not text or self._collected_chars >= MAX_STREAM_LOG_CHARS:
            return
        remaining = MAX_STREAM_LOG_CHARS - self._collected_chars
        clipped = text[:remaining]
        bucket.append(clipped)
        self._collected_chars += len(clipped)

    def feed_sse_line(self, line: str):
        stripped = line.strip()
        if not stripped or stripped.startswith(":") or not stripped.startswith("data:"):
            return
        payload = stripped[5:].strip()
        if not payload or payload == "[DONE]":
            return

        self._event_count += 1
        try:
            data = json.loads(payload)
        except Exception:
            self._append_bounded(self.raw_fallback, payload + "\n")
            return

        if not isinstance(data, dict):
            return

        if not self.model and isinstance(data.get("model"), str) and data["model"].strip():
            self.model = data["model"].strip()

        if isinstance(data.get("usage"), dict):
            _merge_usage(self.usage, data["usage"])

        # OpenAI /v1/chat/completions stream chunk
        choices = data.get("choices")
        if isinstance(choices, list) and choices and isinstance(choices[0], dict):
            delta = choices[0].get("delta") or {}
            if isinstance(delta, dict):
                r = delta.get("reasoning") or delta.get("reasoning_content")
                if isinstance(r, str) and r:
                    self._mark_first_token()
                    self._append_bounded(self.reasoning_chunks, r)
                c = delta.get("content")
                if isinstance(c, str) and c:
                    self._mark_first_token()
                    self._append_bounded(self.content_chunks, c)
                for tc in delta.get("tool_calls") or []:
                    if isinstance(tc, dict):
                        self._mark_first_token()
                        fn = tc.get("function") or {}
                        name = fn.get("name")
                        if name and str(name) not in self.tool_names:
                            self.tool_names.append(str(name))
            return

        # Anthropic /v1/messages SSE events
        etype = data.get("type")
        if etype == "content_block_delta":
            delta = data.get("delta") or {}
            dtype = delta.get("type")
            if dtype == "thinking_delta" and isinstance(delta.get("thinking"), str) and delta["thinking"]:
                self._mark_first_token()
                self._append_bounded(self.reasoning_chunks, delta["thinking"])
            elif dtype == "text_delta" and isinstance(delta.get("text"), str) and delta["text"]:
                self._mark_first_token()
                self._append_bounded(self.content_chunks, delta["text"])
            elif dtype == "input_json_delta" and delta.get("partial_json"):
                self._mark_first_token()
            return
        if etype == "content_block_start":
            block = data.get("content_block") or {}
            if block.get("type") == "tool_use" and block.get("name"):
                self._mark_first_token()
                self.tool_names.append(str(block["name"]))
            return
        if etype == "message_start":
            msg = data.get("message") or {}
            if not self.model and isinstance(msg.get("model"), str) and msg["model"].strip():
                self.model = msg["model"].strip()
            if isinstance(msg.get("usage"), dict):
                _merge_usage(self.usage, msg["usage"])
            return
        if etype == "message_delta":
            if isinstance(data.get("usage"), dict):
                _merge_usage(self.usage, data["usage"])
            return

        # OpenAI /v1/responses SSE events
        if etype == "response.output_text.delta" and isinstance(data.get("delta"), str) and data["delta"]:
            self._mark_first_token()
            self._append_bounded(self.content_chunks, data["delta"])
            return
        if etype in ("response.reasoning_text.delta", "response.reasoning_summary_text.delta"):
            if isinstance(data.get("delta"), str) and data["delta"]:
                self._mark_first_token()
                self._append_bounded(self.reasoning_chunks, data["delta"])
            return
        if etype == "response.output_item.added":
            item = data.get("item") or {}
            if item.get("type") == "function_call" and item.get("name"):
                self._mark_first_token()
                self.tool_names.append(str(item["name"]))
            return
        if etype == "response.completed":
            resp_obj = data.get("response") or {}
            if not self.model and isinstance(resp_obj.get("model"), str) and resp_obj["model"].strip():
                self.model = resp_obj["model"].strip()
            if isinstance(resp_obj.get("usage"), dict):
                _merge_usage(self.usage, resp_obj["usage"])
            return

    def render(self, head_chars: int = 180, tail_chars: int = 180) -> str:
        formatted = _format_sections(
            reasoning="".join(self.reasoning_chunks),
            content="".join(self.content_chunks),
            tool_names=self.tool_names,
            usage=self.usage,
            head_chars=head_chars,
            tail_chars=tail_chars,
        )
        if formatted:
            return formatted
        if self.raw_fallback:
            return format_log_body("".join(self.raw_fallback), head_chars=head_chars, tail_chars=tail_chars)
        return f"(stream completed, {self._event_count} events)"


def make_handler(upstream_port: int):
    class ProxyHandler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, format, *args):
            # 기본 http.server 콘솔 로그 억제 (필요한 페이로드만 명시적으로 출력)
            return

        def handle(self):
            try:
                super().handle()
            except (ConnectionResetError, BrokenPipeError) as exc:
                self.close_connection = True
                print(
                    f"⚠️ [PROXY] Client disconnected ({exc.__class__.__name__}: {exc})",
                    flush=True,
                )

        def _write_chunk(self, data: bytes):
            if not data:
                return
            self.wfile.write(f"{len(data):x}\r\n".encode("ascii"))
            self.wfile.write(data)
            self.wfile.write(b"\r\n")
            self.wfile.flush()

        def _handle_any(self, method: str):
            length = int(self.headers.get("Content-Length", "0") or "0")
            should_log = is_logged_endpoint(method, self.path)

            body = self.rfile.read(length) if length > 0 else b""
            if should_log:
                body, _ = apply_default_reasoning_setting(body, self.path)
            request_model = extract_request_model(body) if should_log else None

            if should_log:
                decoded = body.decode("utf-8", errors="replace")
                formatted = format_log_body(decoded, head_chars=180, tail_chars=180)
                print(f"\n[PAYLOAD] {method} {self.path}\n{formatted}", flush=True)

            req_headers = {
                k: v for k, v in self.headers.items() if k.lower() not in HOP_BY_HOP_HEADERS
            }
            if method in ("POST", "PUT", "PATCH"):
                req_headers["Content-Length"] = str(len(body))

            started_at = time.monotonic()
            conn = http.client.HTTPConnection("127.0.0.1", upstream_port, timeout=600)
            try:
                conn.request(
                    method,
                    self.path,
                    body=body if method in ("POST", "PUT", "PATCH") else None,
                    headers=req_headers,
                )
                resp = conn.getresponse()
                status = resp.status
                resp_headers = resp.getheaders()

                content_type = (resp.getheader("Content-Type") or "").lower()
                transfer_encoding = (resp.getheader("Transfer-Encoding") or "").lower()
                is_sse = "text/event-stream" in content_type
                is_streaming = is_sse or ("chunked" in transfer_encoding) or (
                    resp.getheader("Content-Length") is None and status not in (204, 304)
                )

                if is_streaming:
                    self.send_response(status)
                    for k, v in resp_headers:
                        if k.lower() not in HOP_BY_HOP_HEADERS:
                            self.send_header(k, v)
                    self.send_header("Transfer-Encoding", "chunked")
                    self.send_header("Connection", "close")
                    self.end_headers()
                    self.close_connection = True

                    collector = StreamLogCollector() if should_log else None
                    line_buf = ""
                    aborted = False

                    try:
                        if is_sse:
                            while True:
                                chunk = resp.readline()
                                if not chunk:
                                    break
                                self._write_chunk(chunk)
                                if collector is not None:
                                    line_buf += chunk.decode("utf-8", errors="replace")
                                    while "\n" in line_buf:
                                        line, line_buf = line_buf.split("\n", 1)
                                        collector.feed_sse_line(line)
                        else:
                            while True:
                                chunk = resp.read1(4096) if hasattr(resp, "read1") else resp.read(4096)
                                if not chunk:
                                    break
                                self._write_chunk(chunk)
                                if collector is not None:
                                    collector._append_bounded(
                                        collector.raw_fallback,
                                        chunk.decode("utf-8", errors="replace"),
                                    )
                        self.wfile.write(b"0\r\n\r\n")
                        self.wfile.flush()
                    except (BrokenPipeError, ConnectionResetError) as exc:
                        aborted = True
                        print(
                            f"⚠️ [PROXY] Stream aborted by client ({method} {self.path}: {exc.__class__.__name__}: {exc})",
                            flush=True,
                        )
                    finally:
                        ended_at = time.monotonic()
                        if collector is not None:
                            if line_buf:
                                collector.feed_sse_line(line_buf)
                            summary = collector.render(head_chars=180, tail_chars=180)
                            print(
                                f"\n[RESPONSE] {method} {self.path} ({status}, stream)\n{summary}",
                                flush=True,
                            )
                            emit_metrics(
                                path=self.path,
                                model=request_model or collector.model,
                                status=status,
                                stream=True,
                                usage=collector.usage,
                                started_at=started_at,
                                ended_at=ended_at,
                                first_token_at=collector.first_token_at,
                                aborted=aborted,
                            )
                    return

                resp_body = resp.read()
                ended_at = time.monotonic()
                if should_log:
                    resp_decoded = resp_body.decode("utf-8", errors="replace")
                    resp_formatted = format_chat_response_log(resp_decoded, head_chars=180, tail_chars=180)
                    print(f"\n[RESPONSE] {method} {self.path} ({status})\n{resp_formatted}", flush=True)
                    resp_usage = None
                    resp_model = None
                    try:
                        parsed_resp = json.loads(resp_decoded)
                        if isinstance(parsed_resp, dict):
                            if isinstance(parsed_resp.get("usage"), dict):
                                resp_usage = parsed_resp["usage"]
                            if isinstance(parsed_resp.get("model"), str) and parsed_resp["model"].strip():
                                resp_model = parsed_resp["model"].strip()
                    except Exception:
                        pass
                    emit_metrics(
                        path=self.path,
                        model=request_model or resp_model,
                        status=status,
                        stream=False,
                        usage=resp_usage,
                        started_at=started_at,
                        ended_at=ended_at,
                    )

                try:
                    self.send_response(status)
                    for k, v in resp_headers:
                        if k.lower() not in HOP_BY_HOP_HEADERS:
                            self.send_header(k, v)
                    self.send_header("Content-Length", str(len(resp_body)))
                    self.end_headers()
                    if resp_body:
                        self.wfile.write(resp_body)
                except (BrokenPipeError, ConnectionResetError) as exc:
                    self.close_connection = True
                    print(
                        f"⚠️ [PROXY] Client disconnected during response ({method} {self.path}: {exc.__class__.__name__}: {exc})",
                        flush=True,
                    )
            except Exception as exc:
                msg = json.dumps({"error": str(exc)}, ensure_ascii=False).encode("utf-8")
                try:
                    self.send_response(502)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(msg)))
                    self.end_headers()
                    self.wfile.write(msg)
                except (BrokenPipeError, ConnectionResetError):
                    pass
            finally:
                conn.close()

        def do_GET(self):
            self._handle_any("GET")

        def do_POST(self):
            self._handle_any("POST")

        def do_PUT(self):
            self._handle_any("PUT")

        def do_DELETE(self):
            self._handle_any("DELETE")

        def do_PATCH(self):
            self._handle_any("PATCH")

        def do_OPTIONS(self):
            self._handle_any("OPTIONS")

    return ProxyHandler


def main():
    if len(sys.argv) < 3:
        sys.exit(2)
    listen_port = int(sys.argv[1])
    upstream_port = int(sys.argv[2])
    server = ThreadingHTTPServer(("127.0.0.1", listen_port), make_handler(upstream_port))
    try:
        server.serve_forever()
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
