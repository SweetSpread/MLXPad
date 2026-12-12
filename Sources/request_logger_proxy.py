import json
import sys
import urllib.error
import urllib.request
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

def format_chat_response_log(raw_text: str, head_chars: int = 260, tail_chars: int = 260) -> str:
    try:
        data = json.loads(raw_text)
        choices = data.get("choices") or []
        if choices and isinstance(choices[0], dict):
            msg = choices[0].get("message") or {}
            content = msg.get("content")
            if isinstance(content, str) and content.strip():
                content_preview = format_log_body(
                    content, head_chars=head_chars, tail_chars=tail_chars
                )
                usage = data.get("usage") or {}
                usage_line = (
                    f"usage: prompt={usage.get('prompt_tokens')}, "
                    f"completion={usage.get('completion_tokens')}, "
                    f"total={usage.get('total_tokens')}"
                    if usage
                    else ""
                )
                return (
                    f"[message.content]\n{content_preview}"
                    + (f"\n{usage_line}" if usage_line else "")
                )
    except Exception:
        pass

    return format_log_body(raw_text, head_chars=head_chars, tail_chars=tail_chars)


def make_handler(upstream_port: int):
    upstream_base = f"http://127.0.0.1:{upstream_port}"

    class ProxyHandler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, format, *args):
            # 기본 http.server 콘솔 로그 억제 (필요한 페이로드만 명시적으로 출력)
            return

        def _handle_any(self, method: str):
            length = int(self.headers.get("Content-Length", "0") or "0")
            is_chat_completion = method == "POST" and self.path.startswith("/v1/chat/completions")

            body = self.rfile.read(length) if length > 0 else b""

            if is_chat_completion:
                decoded = body.decode("utf-8", errors="replace")
                formatted = format_log_body(decoded, head_chars=180, tail_chars=180)
                print(f"\n[PAYLOAD] {method} {self.path}\n{formatted}", flush=True)

            target_url = f"{upstream_base}{self.path}"
            req_headers = {
                k: v for k, v in self.headers.items() if k.lower() not in HOP_BY_HOP_HEADERS
            }
            req = urllib.request.Request(
                target_url,
                data=body if method in ("POST", "PUT", "PATCH") else None,
                headers=req_headers,
                method=method,
            )

            try:
                with urllib.request.urlopen(req, timeout=300) as resp:
                    status = resp.status
                    resp_headers = resp.headers
                    resp_body = resp.read()

                    if is_chat_completion:
                        resp_decoded = resp_body.decode("utf-8", errors="replace")
                        resp_formatted = format_chat_response_log(resp_decoded, head_chars=180, tail_chars=180)
                        print(f"\n[RESPONSE] {method} {self.path} ({status})\n{resp_formatted}", flush=True)
            except urllib.error.HTTPError as err:
                status = err.code
                resp_headers = err.headers
                resp_body = err.read() if err.fp else b""
            except Exception as exc:
                msg = json.dumps({"error": str(exc)}, ensure_ascii=False).encode("utf-8")
                self.send_response(502)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(msg)))
                self.end_headers()
                self.wfile.write(msg)
                return

            self.send_response(status)
            for k, v in resp_headers.items():
                if k.lower() not in HOP_BY_HOP_HEADERS:
                    self.send_header(k, v)
            self.send_header("Content-Length", str(len(resp_body)))
            self.end_headers()
            if resp_body:
                self.wfile.write(resp_body)

        def do_GET(self):
            self._handle_any("GET")

        def do_POST(self):
            self._handle_any("POST")

        def do_PUT(self):
            self._handle_any("PUT")

        def do_DELETE(self):
            self._handle_any("DELETE")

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
