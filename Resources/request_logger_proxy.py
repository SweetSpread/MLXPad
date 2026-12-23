from __future__ import annotations

import http.client
import json
import sys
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
        self.raw_fallback: list[str] = []
        self._collected_chars = 0
        self._event_count = 0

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

        if isinstance(data.get("usage"), dict):
            self.usage.update(data["usage"])

        # OpenAI /v1/chat/completions stream chunk
        choices = data.get("choices")
        if isinstance(choices, list) and choices and isinstance(choices[0], dict):
            delta = choices[0].get("delta") or {}
            if isinstance(delta, dict):
                r = delta.get("reasoning") or delta.get("reasoning_content")
                if isinstance(r, str):
                    self._append_bounded(self.reasoning_chunks, r)
                c = delta.get("content")
                if isinstance(c, str):
                    self._append_bounded(self.content_chunks, c)
                for tc in delta.get("tool_calls") or []:
                    if isinstance(tc, dict):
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
            if dtype == "thinking_delta" and isinstance(delta.get("thinking"), str):
                self._append_bounded(self.reasoning_chunks, delta["thinking"])
            elif dtype == "text_delta" and isinstance(delta.get("text"), str):
                self._append_bounded(self.content_chunks, delta["text"])
            return
        if etype == "content_block_start":
            block = data.get("content_block") or {}
            if block.get("type") == "tool_use" and block.get("name"):
                self.tool_names.append(str(block["name"]))
            return
        if etype == "message_start":
            msg = data.get("message") or {}
            if isinstance(msg.get("usage"), dict):
                self.usage.update(msg["usage"])
            return
        if etype == "message_delta":
            if isinstance(data.get("usage"), dict):
                self.usage.update(data["usage"])
            return

        # OpenAI /v1/responses SSE events
        if etype == "response.output_text.delta" and isinstance(data.get("delta"), str):
            self._append_bounded(self.content_chunks, data["delta"])
            return
        if etype in ("response.reasoning_text.delta", "response.reasoning_summary_text.delta"):
            if isinstance(data.get("delta"), str):
                self._append_bounded(self.reasoning_chunks, data["delta"])
            return
        if etype == "response.output_item.added":
            item = data.get("item") or {}
            if item.get("type") == "function_call" and item.get("name"):
                self.tool_names.append(str(item["name"]))
            return
        if etype == "response.completed":
            resp_obj = data.get("response") or {}
            if isinstance(resp_obj.get("usage"), dict):
                self.usage.update(resp_obj["usage"])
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
                decoded = body.decode("utf-8", errors="replace")
                formatted = format_log_body(decoded, head_chars=180, tail_chars=180)
                print(f"\n[PAYLOAD] {method} {self.path}\n{formatted}", flush=True)

            req_headers = {
                k: v for k, v in self.headers.items() if k.lower() not in HOP_BY_HOP_HEADERS
            }
            if method in ("POST", "PUT", "PATCH"):
                req_headers["Content-Length"] = str(len(body))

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
                    except (BrokenPipeError, ConnectionResetError):
                        pass
                    finally:
                        if collector is not None:
                            if line_buf:
                                collector.feed_sse_line(line_buf)
                            summary = collector.render(head_chars=180, tail_chars=180)
                            print(
                                f"\n[RESPONSE] {method} {self.path} ({status}, stream)\n{summary}",
                                flush=True,
                            )
                    return

                resp_body = resp.read()
                if should_log:
                    resp_decoded = resp_body.decode("utf-8", errors="replace")
                    resp_formatted = format_chat_response_log(resp_decoded, head_chars=180, tail_chars=180)
                    print(f"\n[RESPONSE] {method} {self.path} ({status})\n{resp_formatted}", flush=True)

                self.send_response(status)
                for k, v in resp_headers:
                    if k.lower() not in HOP_BY_HOP_HEADERS:
                        self.send_header(k, v)
                self.send_header("Content-Length", str(len(resp_body)))
                self.end_headers()
                if resp_body:
                    self.wfile.write(resp_body)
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
