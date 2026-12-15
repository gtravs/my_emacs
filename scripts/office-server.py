#!/usr/bin/env python3
"""Serve local Office and capability-scoped access to selected documents."""
import fcntl, functools, hashlib, http.server, json, mimetypes, os, re, shutil, subprocess, sys, tempfile, threading, zipfile
from urllib.parse import unquote, urlsplit
mimetypes.add_type('application/wasm', '.wasm')
mimetypes.add_type('text/javascript', '.mjs')
TOKEN = re.compile(r'^[0-9a-f]{32}$')
LIMIT = 100 * 1024 * 1024

def digest(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''): h.update(chunk)
    return h.hexdigest()

class OfficeHandler(http.server.SimpleHTTPRequestHandler):
    def manifest(self, token):
        if not TOKEN.fullmatch(token): raise ValueError('invalid token')
        with open(os.path.join(self.server.staging_dir, token, 'manifest.json'), encoding='utf-8') as f: return json.load(f)
    def response(self, status, data, kind='text/plain; charset=utf-8'):
        self.send_response(status); self.send_header('Content-Type', kind); self.send_header('Content-Length', str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        path = unquote(urlsplit(self.path).path)
        home = re.fullmatch(r'/_office-home/([0-9a-f]{32})', path)
        if home:
            try:
                if self.manifest(home.group(1)).get('kind') != 'home': raise ValueError('not a home token')
                with open(os.path.join(self.directory, 'zh-CN', 'index.html'), 'rb') as f: data = f.read()
                injection = b'<base href="/zh-CN/"><script src="/_office-home.js" defer></script>'
                return self.response(200, data.replace(b'</head>', injection + b'</head>', 1), 'text/html; charset=utf-8')
            except (OSError, ValueError, KeyError, json.JSONDecodeError): return self.send_error(404)
        if path == '/_office-home.js':
            with open(os.path.join(os.path.dirname(__file__), 'office-home.js'), 'rb') as f: return self.response(200, f.read(), 'text/javascript; charset=utf-8')
        match = re.fullmatch(r'/_office-(bridge|open)/([0-9a-f]{32})(?:/([^/]+))?', path)
        if match:
            try:
                manifest = self.manifest(match.group(2))
                if match.group(1) == 'bridge':
                    with open(os.path.join(os.path.dirname(__file__), 'office-bridge.html'), 'rb') as f: data = f.read()
                    return self.response(200, data, 'text/html; charset=utf-8')
                if match.group(3) != os.path.basename(manifest['path']): raise ValueError('filename')
                with open(manifest['path'], 'rb') as f: data = f.read(LIMIT + 1)
                if len(data) > LIMIT: raise ValueError('file too large')
                return self.response(200, data, 'application/octet-stream')
            except (OSError, ValueError, KeyError, json.JSONDecodeError): return self.send_error(404)
        return super().do_GET()
    def do_POST(self):
        home = re.fullmatch(r'/_office-choose/([0-9a-f]{32})', urlsplit(self.path).path)
        if home:
            origin = 'http://127.0.0.1:%d' % self.server.server_port
            if self.headers.get('Origin') != origin or self.headers.get('Host') != origin[7:]: return self.send_error(403)
            try:
                if self.manifest(home.group(1)).get('kind') != 'home': raise ValueError('invalid token')
                client = shutil.which('emacsclient')
                if not client: raise OSError('emacsclient unavailable')
                result = subprocess.run([client, '-n', '-e', "(run-at-time 0 nil (lambda () (call-interactively (function my/office-home-open-file))))"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
                if result.returncode: raise OSError('Emacs server unavailable')
                return self.response(200, '请在 Emacs 中选择文件'.encode())
            except (OSError, ValueError, json.JSONDecodeError, subprocess.TimeoutExpired):
                return self.response(503, '无法打开 Emacs 文件选择器，请使用 C-c x 打开文件。'.encode())
        match = re.fullmatch(r'/_office-save/([0-9a-f]{32})', urlsplit(self.path).path)
        origin = 'http://127.0.0.1:%d' % self.server.server_port
        if not match: return self.send_error(404)
        if self.headers.get('Origin') != origin or self.headers.get('Host') != origin[7:]: return self.send_error(403)
        try:
            length = int(self.headers.get('Content-Length', '-1'))
            if length < 1 or length > LIMIT: return self.send_error(413)
            with self.server.save_lock, open(os.path.join(self.server.staging_dir, '.save.lock'), 'a') as lock_file:
                os.chmod(lock_file.name, 0o600)
                fcntl.flock(lock_file, fcntl.LOCK_EX)
                m = self.manifest(match.group(1)); path = m['path']; ext = os.path.splitext(path)[1].lower()
                expected = {'.docx': 'word/document.xml', '.xlsx': 'xl/workbook.xml', '.pptx': 'ppt/presentation.xml'}.get(ext)
                if not expected: return self.send_error(403, 'legacy format requires Save As')
                if not os.access(path, os.W_OK): return self.send_error(403, 'file is read-only')
                if digest(path) != m['sha256']: return self.response(409, '原文件已被其他程序修改，请另存为并重新打开。'.encode())
                fd, temp = tempfile.mkstemp(prefix='.office-save-', dir=os.path.dirname(path))
                try:
                    with os.fdopen(fd, 'wb') as f:
                        remaining = length
                        while remaining:
                            chunk = self.rfile.read(min(remaining, 1024*1024))
                            if not chunk: raise ValueError('incomplete upload')
                            f.write(chunk); remaining -= len(chunk)
                        f.flush(); os.fsync(f.fileno())
                    with zipfile.ZipFile(temp) as z:
                        if expected not in z.namelist() or '[Content_Types].xml' not in z.namelist() or z.testzip() is not None: raise ValueError('invalid office document')
                    if digest(path) != m['sha256']: return self.response(409, '原文件已被其他程序修改，请另存为并重新打开。'.encode())
                    shutil.copystat(path, temp); new_hash = digest(temp); os.replace(temp, path)
                    m['sha256'] = new_hash
                    manifest_path = os.path.join(self.server.staging_dir, match.group(1), 'manifest.json')
                    with open(manifest_path, 'w', encoding='utf-8') as f: json.dump(m, f, ensure_ascii=False)
                    return self.response(200, '已保存到原文件'.encode())
                finally:
                    if os.path.exists(temp): os.unlink(temp)
        except (OSError, ValueError, KeyError, zipfile.BadZipFile, json.JSONDecodeError): return self.response(400, '保存失败，请检查原文件及权限。'.encode())
    def translate_path(self, path):
        resolved = super().translate_path(path)
        if not os.path.exists(resolved) and os.path.isfile(resolved + '.html'): return resolved + '.html'
        return resolved
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Cross-Origin-Opener-Policy', 'same-origin')
        self.send_header('Cross-Origin-Embedder-Policy', 'require-corp')
        if urlsplit(self.path).path == '/sdkjs/common/wasm/x2t/x2t.wasm.br': self.send_header('Content-Encoding', 'gzip')
        super().end_headers()
    def log_message(self, _format, *_args): pass

if len(sys.argv) not in (3, 4) or not os.path.isfile(os.path.join(sys.argv[1], 'editor.html')) or not os.path.isdir(sys.argv[2]):
    sys.exit('Usage: office-server.py <built-office-directory> <staging-directory>')
handler = functools.partial(OfficeHandler, directory=os.path.abspath(sys.argv[1]))
class OfficeServer(http.server.ThreadingHTTPServer):
    request_queue_size = 128

try:
    preferred_port = int(sys.argv[3]) if len(sys.argv) == 4 else 0
    if not 0 <= preferred_port <= 65535: raise ValueError('invalid port')
except ValueError:
    sys.exit('Invalid preferred port')
try:
    server = OfficeServer(('127.0.0.1', preferred_port), handler)
except OSError:
    if not preferred_port: raise
    server = OfficeServer(('127.0.0.1', 0), handler)
with server:
    server.staging_dir = os.path.abspath(sys.argv[2]); server.save_lock = threading.Lock()
    print('OFFICE_PORT=' + str(server.server_port), flush=True); server.serve_forever()
