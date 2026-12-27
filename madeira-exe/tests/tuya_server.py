#!/usr/bin/env python3
"""A stand-in for Tuya's cloud: checks every request's signature as Tuya documents it, and keeps what it is told.
usage: tuya_server.py <port> <journal>"""
import hashlib, hmac, json, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from socketserver import TCPServer
from urllib.parse import parse_qsl, urlsplit

KEY, SECRET = "testkey", "testsecret"
journal = open(sys.argv[2], "w", buffering=1)
tokens = {"count": 0, "good": None}
light = [("switch_led", False), ("work_mode", "white"), ("bright_value_v2", 505), ("temp_value_v2", 0), ("colour_data_v2", '{"h":0,"s":1000,"v":1000}')]
devices = [
    {"id": "lamp1", "name": "Lampe chambre", "category": "dj", "online": True, "status": light},
    {"id": "strip1", "name": "Ruban LED", "category": "dd", "online": False, "status": light},
    {"id": "plug1", "name": "Multiprise", "category": "pc", "online": True,
     "status": [("switch_1", True), ("switch_2", False), ("switch_usb1", False), ("countdown_1", 0), ("switch_backlight", True)]},
]
functions = {"lamp1": [{"code": "bright_value_v2", "type": "Integer", "values": '{"min":10,"max":1010,"scale":0,"step":1}'}]}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_): pass

    def reply(self, result=None, code=None, msg=None):
        body = json.dumps({"success": code is None, "t": 1, **({"result": result} if code is None else {"code": code, "msg": msg})}).encode()
        self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(body))); self.end_headers()
        self.wfile.write(body)

    def handle_any(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path == "/ready": return self.reply(True)
        url = urlsplit(self.path); query = sorted(parse_qsl(url.query, keep_blank_values=True))
        path = url.path + ("?" + "&".join(f"{k}={v}" for k, v in query) if query else "")
        token = self.headers.get("access_token") or ""
        text = KEY + token + self.headers["t"] + self.headers["nonce"] + f"{self.command}\n{hashlib.sha256(body).hexdigest()}\n\n{path}"
        if self.headers["client_id"] != KEY: return self.reply(code=1005, msg="clientId is invalid")
        if hmac.new(SECRET.encode(), text.encode(), hashlib.sha256).hexdigest().upper() != self.headers["sign"]:
            print("BAD SIGNATURE", self.command, self.path, file=journal); return self.reply(code=1004, msg="sign invalid")
        if url.path == "/v1.0/token":
            tokens["count"] += 1; tokens["good"] = f"token{tokens['count']}"
            print("token", tokens["count"], file=journal)
            return self.reply({"access_token": tokens["good"], "refresh_token": "r", "expire_time": 7200, "uid": "u"})
        if token != tokens["good"] or tokens["count"] == 1:      # the first token has run out: it must be renewed
            return self.reply(code=1010, msg="token invalid")
        if url.path == "/v1.0/iot-01/associated-users/devices":
            second = dict(query).get("last_row_key") == "a b+/="
            page = devices[2:] if second else devices[:2]
            return self.reply({"devices": [{**d, "status": [{"code": c, "value": v} for c, v in d["status"]]} for d in page], "has_more": not second, "last_row_key": "a b+/=", "total": 3})
        parts = url.path.split("/")
        if parts[-1] == "functions": return self.reply({"category": "x", "functions": functions.get(parts[-2], [])})
        if parts[-1] == "commands":
            print("command", parts[-2], json.dumps(json.loads(body)["commands"], sort_keys=True), file=journal)
            if parts[-2] == "plug1" and any(c["code"] == "switch_usb1" and c["value"] for c in json.loads(body)["commands"]): return self.reply(code=2008, msg="command or value not support")
            return self.reply(True)
        self.reply(code=1108, msg="uri path invalid")

    do_GET = do_POST = handle_any


class Server(ThreadingHTTPServer):
    def server_bind(self):   # HTTPServer's own looks this address up by name, which can take a minute on a Mac
        TCPServer.server_bind(self); self.server_name, self.server_port = self.server_address


Server(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
