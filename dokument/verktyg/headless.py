"""Headless browser for the document tools: Microsoft Edge when it answers, otherwise
Firefox through its built-in remote control (Marionette). Edge 158 stopped answering
--dump-dom and --print-to-pdf on this machine, so the tools no longer depend on it.
Nothing is installed: both browsers are already on the computer.
"""
import base64
import json
import os
import re
import urllib.parse
import urllib.request
import shutil
import socket
import subprocess
import tempfile
import time

EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
FIREFOX = r"C:\Program Files\Mozilla Firefox\firefox.exe"


def dump_dom(uri: str, width_px: int | None = None, wait_ms: int = 6000) -> str:
    """The page's HTML after its scripts have run."""
    if os.path.exists(EDGE):
        args = [EDGE, "--headless", "--disable-gpu", "--dump-dom", f"--virtual-time-budget={wait_ms}"]
        if width_px:
            args.append(f"--window-size={width_px},900")
        out = subprocess.run(args + [uri], capture_output=True).stdout.decode("utf-8")
        if out.strip():
            return out
    with _Fox() as fox:
        fox.open(uri, width_px, wait_ms)
        return fox.script("return document.documentElement.outerHTML;")


def print_pdf(uri: str, out: str) -> None:
    """The page printed to [out], with the page size from its CSS @page rules."""
    if os.path.exists(out):
        os.remove(out)
    if os.path.exists(EDGE):
        # A profile of its own: with the owner's Edge open, a shared one returns at once and
        # writes the file later, half done or while the fallback below is writing it.
        with tempfile.TemporaryDirectory(prefix="quee-edge-", ignore_cleanup_errors=True) as prof:
            subprocess.run([EDGE, "--headless", "--disable-gpu", "--no-pdf-header-footer", "--virtual-time-budget=5000",
                            f"--user-data-dir={prof}", f"--print-to-pdf={out}", uri], capture_output=True)
        if os.path.exists(out) and os.path.getsize(out) > 0:
            return
    # Firefox uses one paper size for the whole print, so a page per chapter of its own
    # height (@page cN, the phone guide) is printed chapter by chapter and joined.
    html = urllib.request.urlopen(uri).read().decode("utf-8")
    named = re.findall(r"@page c(\d+) \{ size: ([\d.]+)mm ([\d.]+)mm", html)
    nomargin = {"top": 0, "bottom": 0, "left": 0, "right": 0}
    with _Fox() as fox:
        fox.open(uri, None, 5000)
        if not named:
            data = [fox.cmd("WebDriver:Print", {"background": True, "shrinkToFit": False, "margin": nomargin})["value"]]
        else:
            data = []
            for i, w, h in named:
                fox.script("let s = document.getElementById('quee-one') || document.head.appendChild(document.createElement('style'));"
                           f"s.id = 'quee-one'; s.textContent = 'section.page:not(:nth-of-type({int(i) + 1})) {{ display: none !important; }}';")
                data.append(fox.cmd("WebDriver:Print", {
                    "background": True, "shrinkToFit": False, "margin": nomargin, "pageRanges": ["1"],
                    "page": {"width": float(w) / 10, "height": float(h) / 10}})["value"])
    import pymupdf  # only for joining; already used by make_guide_bilder
    doc = pymupdf.open()
    for d in data:
        doc.insert_pdf(pymupdf.open(stream=base64.b64decode(d), filetype="pdf"))
    doc.save(out)


class _Fox:
    """A headless Firefox with its own throwaway profile, driven over Marionette."""

    def __enter__(self):
        if not os.path.exists(FIREFOX):
            raise SystemExit("Varken Edge eller Firefox svarar.")
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        self.prof = tempfile.mkdtemp(prefix="quee-fox-")
        with open(os.path.join(self.prof, "user.js"), "w") as f:
            f.write(f'user_pref("marionette.port", {port});\n'
                    'user_pref("print.save_as_pdf.use_page_rule_size_as_paper_size.enabled", true);\n'
                    'user_pref("browser.shell.checkDefaultBrowser", false);\n'
                    'user_pref("datareporting.policy.dataSubmissionEnabled", false);\n')
        self.p = subprocess.Popen([FIREFOX, "-headless", "-marionette", "-no-remote", "-profile", self.prof],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(200):
            try:
                self.s = socket.create_connection(("127.0.0.1", port), timeout=180)
                break
            except OSError:
                time.sleep(0.2)
        else:
            self.__exit__()
            raise SystemExit("Firefox startade inte.")
        self.buf, self.id = b"", 0
        self._read()
        self.cmd("WebDriver:NewSession", {"capabilities": {}})
        return self

    def __exit__(self, *_):
        try:
            self.cmd("Marionette:Quit", {"flags": ["eForceQuit"]})
        except Exception:
            pass
        try:
            self.p.wait(15)
        except Exception:
            self.p.kill()
        shutil.rmtree(self.prof, ignore_errors=True)

    def _read(self):
        while b":" not in self.buf:
            self.buf += self.s.recv(65536)
        n, rest = self.buf.split(b":", 1)
        while len(rest) < int(n):
            rest += self.s.recv(1 << 20)
        self.buf = rest[int(n):]
        return json.loads(rest[:int(n)])

    def cmd(self, name, params=None):
        self.id += 1
        msg = json.dumps([0, self.id, name, params or {}]).encode()
        self.s.sendall(str(len(msg)).encode() + b":" + msg)
        r = self._read()
        if r[2]:
            raise RuntimeError(f"{name}: {r[2]}")
        return r[3]

    def script(self, js):
        return self.cmd("WebDriver:ExecuteScript", {"script": js, "args": []})["value"]

    def open(self, uri, width_px, wait_ms):
        # The window's inner width is what the page lays out to, as Edge's --window-size.
        self.cmd("WebDriver:SetWindowRect", {"width": width_px or 1280, "height": 900})
        if width_px:
            inner = self.script("return window.innerWidth;")
            self.cmd("WebDriver:SetWindowRect", {"width": 2 * width_px - inner, "height": 900})
        self.cmd("WebDriver:Navigate", {"url": uri})
        self.cmd("WebDriver:ExecuteAsyncScript",
                 {"script": "const done = arguments[arguments.length - 1]; document.fonts.ready.then(() => done(1));", "args": []})
        time.sleep(wait_ms / 4000)
