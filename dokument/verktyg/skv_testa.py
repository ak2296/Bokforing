"""Tests a file on Skatteverket's public test service for file transfer (no login, no
e-legitimation; nothing is submitted). Firefox does the clicking.

  python dokument/verktyg/skv_testa.py PS  fil.csv      periodisk sammanställning
  python dokument/verktyg/skv_testa.py SRU INFO.SRU BLANKETTER.SRU   inkomstdeklaration

Prints what the service answers. Use made-up data only.
"""
import base64
import pathlib
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import headless  # noqa: E402

BASE = "https://www1.skatteverket.se/fv/fv_web/"
PRODUCT = {"PS": "EKVR2008", "SRU": "SRU"}


def upload(fox, path: pathlib.Path) -> str:
    b64 = base64.b64encode(path.read_bytes()).decode()
    fox.cmd("WebDriver:Navigate", {"url": BASE + "filval.do"})
    time.sleep(1.5)
    fox.script(
        "const b = Uint8Array.from(atob(arguments[0]), c => c.charCodeAt(0));"
        "const dt = new DataTransfer(); dt.items.add(new File([b], arguments[1]));"
        "const i = document.querySelector('input[type=file]'); i.files = dt.files;"
        "document.querySelector('input[type=submit]').click();".replace("arguments[0]", repr(b64)).replace("arguments[1]", repr(path.name)))
    time.sleep(2)
    return fox.script("return document.body.innerText;")


def main():
    kind, files = sys.argv[1].upper(), [pathlib.Path(p) for p in sys.argv[2:]]
    with headless._Fox() as fox:
        fox.open(BASE + "login.do", None, 3000)
        fox.cmd("WebDriver:Navigate", {"url": BASE + "systemval.do?produkt=" + PRODUCT[kind]})
        time.sleep(1.5)
        for f in files:
            text = upload(fox, f)
        # "Överför" sends the chosen files to the test check.
        fox.script("const b = document.querySelector('input[type=submit][value^=\"Överför\"]'); if (b) b.click();")
        time.sleep(4)
        print(fox.script("return document.body.innerText;"))


if __name__ == "__main__":
    main()
