"""Local receiver behind Caddy. Python 3.11+. Never persist source URLs."""
import http.client as http
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import socket
import ssl
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit, urljoin

ROOT = Path(os.getenv("STREMIOX_OUTPUT", r"C:\Multimedia\Grabaciones"))
RESERVE = 5 * 1024**3
LOCK = threading.Lock()
jobs = {}
token = ""


class Source(http.HTTPSConnection):
    def __init__(self, host, **kwargs):
        if ':' in host:
            raise ValueError('IPv6 no compatible')
        super().__init__(host, **kwargs)

    def connect(self):
        for info in socket.getaddrinfo(self.host, 443, type=socket.SOCK_STREAM):
            addr = info[4][0]
            ip = ipaddress.ip_address(addr)
            if not ip.is_global or ip.is_multicast or ip.is_reserved or ip.version != 4:
                continue
            try:
                raw = socket.create_connection((addr, 443), timeout=20)
            except OSError:
                continue
            self.sock = ssl.create_default_context().wrap_socket(raw, server_hostname=self.host)
            return
        raise ValueError("Servidor no accesible por HTTPS público IPv4")


def parse(url):
    u = urlsplit(url)
    if (u.scheme != "https" or not u.hostname or u.username is not None
            or u.port not in (443, None) or "\\" in url):
        raise ValueError("Se necesita un enlace HTTPS directo en el puerto 443")
    return u


def fetch(url, headers):
    for _ in range(6):
        u = parse(url)
        conn = Source(u.hostname, timeout=20)
        try:
            conn.request("GET", (u.path or "/") + ("?" + u.query if u.query else ""), headers=headers)
            r = conn.getresponse()
            if r.status in (301, 302, 303, 307, 308) and r.getheader("Location"):
                url = urljoin(url, r.getheader("Location"))
                if parse(url).hostname != u.hostname:
                    headers = {k:v for k,v in headers.items() if k == "user-agent"}
                conn.close()
                continue
            if r.status != 200 or r.getheader("Content-Encoding","identity") != "identity":
                raise ValueError(f"Respuesta de origen no compatible (HTTP {r.status})")
            return conn, r
        except Exception:
            conn.close()
            raise
    raise ValueError("Demasiadas redirecciones")


def copy_video(r, title, job, update):
    size = r.getheader("Content-Length", "")
    if not size.isdecimal() or int(size) < 16 or r.getheader("Transfer-Encoding"):
        raise ValueError("Se necesita un archivo completo con tamaño conocido")
    total = int(size)
    if shutil.disk_usage(ROOT).free < total + RESERVE:
        raise ValueError("Espacio insuficiente para conservar 5 GB libres")
    block = r.read(min(65536, total))
    if block.startswith(b"\x1aE\xdf\xa3") and b"matroska" in block[:4096]:
        ext = ".mkv"
    elif block.startswith(b"\x1aE\xdf\xa3") and b"webm" in block[:4096]:
        ext = ".webm"
    elif block[4:8] == b"ftyp" and block[8:12] in (b"isom", b"iso2", b"iso5", b"iso6", b"mp41", b"mp42", b"avc1", b"M4V ", b"dash", b"qt  "):
        ext = ".mov" if block[8:12] == b"qt  " else ".mp4"
    else:
        raise ValueError("El origen no devolvió un vídeo MKV, WebM, MP4 o MOV compatible")
    name = re.sub(r'[^\w .()-]', '_', title)[:70].strip(" .") or "Video"
    path = ROOT / (time.strftime("%Y%m%d-") + name + "-" + job + ext)
    temp = path.with_suffix(".part")
    if path.exists() or temp.exists():
        raise ValueError("El destino ya existe")
    try:
        with temp.open("xb") as out:
            done = 0
            while block:
                out.write(block)
                done = out.tell()
                if done > total or shutil.disk_usage(ROOT).free < RESERVE:
                    raise ValueError("Descarga interrumpida por tamaño o espacio libre")
                update(f"Guardando, {min(99, done*100//total)} por ciento")
                block = r.read(1024**2)
            if done != total:
                raise ValueError("Archivo incompleto")
        temp.rename(path)
    finally:
        temp.unlink(missing_ok=True)
    return path.name


def run(job, url, title, headers):
    def update(msg, done=False):
        with LOCK:
            jobs[job] = dict(message=msg, done=done)
    try:
        conn, response = fetch(url, headers)
        try:
            name = copy_video(response, title, job, update)
        finally:
            conn.close()
        update("Guardado en el portátil. " + name, True)
    except ValueError as e:
        update(str(e) if type(e) is ValueError and str(e).startswith(("Servidor ", "Se necesita", "Respuesta ", "Demasiadas ", "Espacio ", "El origen ", "El destino ", "Descarga ", "Archivo ")) else "Fuente no válida", True)
    except Exception:
        update("Error de conexión o escritura. Comprueba el enlace y el disco.", True)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, **data):
        body = json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Type","application/json")
        self.send_header("Cache-Control","no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def authorized(self):
        self.connection.settimeout(8)
        return bool(token) and secrets.compare_digest(
            self.headers.get("Authorization","").encode(), ("Bearer "+token).encode())

    def do_GET(self):
        if not self.authorized():
            return self.reply(401)
        with LOCK:
            result = jobs.get(self.path.removeprefix("/sx-save/"))
        if result is None:
            return self.reply(404)
        self.reply(200, **result)

    def do_POST(self):
        if self.path != "/sx-save" or not self.authorized():
            return self.reply(401)
        try:
            length = int(self.headers["Content-Length"])
            if not 0 < length <= 65536:
                raise ValueError()
            data = json.loads(self.rfile.read(length))
            url, title = data["url"], data["title"]
            if not isinstance(title,str) or not isinstance(url,str):
                raise ValueError()
            parse(url)
            headers = {}
            for k,v in data.get("headers",{}).items():
                if k.lower() not in ("user-agent","referer","origin","accept","accept-language") or not isinstance(v,str) or "\n" in v or "\r" in v:
                    raise ValueError()
                headers[k.lower()] = v
        except (ValueError, KeyError, TypeError, AttributeError):
            return self.reply(400)
        with LOCK:
            if any(not j["done"] for j in jobs.values()):
                return self.reply(409)
            if len(jobs) >= 50:
                jobs.pop(next(iter(jobs)))
            job = secrets.token_hex(8)
            jobs[job] = dict(message="Conectando con el origen", done=False)
        threading.Thread(target=run,args=(job,url,title,headers),daemon=True).start()
        self.reply(202, id=job)


if __name__ == "__main__":
    folder = Path(os.environ.get("LOCALAPPDATA",Path.home())) / "StremioXReceiver"
    folder.mkdir(exist_ok=True)
    key = folder / "token.txt"
    if not key.exists():
        key.write_text(secrets.token_hex(16))
    token = key.read_text().strip()
    if not re.fullmatch("[0-9a-f]{32}", token):
        raise SystemExit("Clave inválida")
    ROOT.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer(("127.0.0.1",18763), Handler)
    print("Receptor activo. Clave de emparejamiento en",key,flush=True)
    server.serve_forever()
