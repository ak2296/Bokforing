"""Makes the print file of the user guide for a printing company: an A6 booklet,
one page after the other in reading order (the printer imposes and staples it):

    front cover, a note page, the guide's pages, back cover with the quick guide

Each page is A6 (105 x 148.5 mm) plus 3 mm bleed on every side (111 x 154.5 mm);
only the front cover has colour out to the edge. The number of pages is a
multiple of four. The pages are cut by paginera_a6.py.

    python dokument/verktyg/make_booklet.py

Writes dokument/anvandarguide/anvandarguide-A6-tryckfil.html; make_docs.py turns
it into the PDF.
"""
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import paginera_a6  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "dokument/anvandarguide/anvandarguide.html"
OUT = ROOT / "dokument/anvandarguide/anvandarguide-A6-tryckfil.html"
OLD = ["anvandarguide-tryck", "anvandarguide-tryck-omslag", "anvandarguide-tryck-inlaga"]

BLANK = '<section class="page"></section>'

# The page inside the front cover: the paper guide stays as printed, the guide
# in the app follows the app.
NOTE_PAGE = """<section class="page note">
  <div class="kicker">Läs det här först</div>
  <h1>Om den här guiden</h1>
  <p class="lead">Den här pappersguiden hör till version 1.4 av Quee (november 2026).</p>
  <p>Appen uppdateras då och då med nya funktioner och förbättringar. När den gör det uppdateras också <b>användarguiden i appen</b>. Pappersguiden ändras inte.</p>
  <p>Ser något i appen annorlunda ut än här, eller letar du efter något som inte står i den här guiden? Öppna guiden i appen. Den följer alltid den version av appen du har.</p>
  <div class="tip"><b>Så öppnar du guiden i appen:</b> tryck på kugghjulet uppe till höger, välj <b>Mer</b> och sedan <b>Användarguide</b>.</div>
  <p style="font-size:7.6pt;color:var(--muted);margin-top:6mm">Nya versioner av appen hämtar du på Översikt, eller under Inställningar → Mer → Sök efter uppdatering nu. Dina uppgifter finns kvar.</p>
</section>"""

MARK = ('<div class="mark"><img src="../bilder/app-ikon.png" alt=""><div><b>Quee</b>'
        '<span>Enklare bokföring i mobilen.</span></div></div>')


def back_cover(src: str) -> str:
    """The back cover: the quick guide (chapter 14) above the logo."""
    quick = re.search(r'<section class="page" id="s16">(.*?)</section>', src, flags=re.S).group(1)
    quick = re.sub(r'<div class="folio">.*?</div>', "", quick, flags=re.S)
    quick = re.sub(r'<div class="kicker">.*?</div>', "", quick, flags=re.S)
    quick = quick.replace("Snabbguide: dag, vecka, redovisning", "Snabbguide")
    return f'<section class="page backcover quick"><div class="qg">{quick}</div>{MARK}</section>'

STYLE = """
<style>
@page { size: 111mm 154.5mm; margin: 0; }
.bl { width: 111mm; height: 154.5mm; position: relative; overflow: hidden; page-break-after: always; }
.bl:last-child { page-break-after: auto; }
.bl .in { position: absolute; left: 3mm; top: 3mm; }
.bl .page { page-break-after: auto; }
.bl:first-child .page { overflow: visible; }  /* the cover's phone runs on into the bleed */
/* The back cover: green like the front, the quick guide on a white card, the logo below.
   A column, so the logo never sits on the text, also when the HTML is opened in a browser. */
.backcover { background: #0B6B4E; color: #fff; display: flex; flex-direction: column; padding: 8mm 7mm 7mm; }
.backcover .qg { background: #fff; color: var(--ink); border-radius: 3.5mm; padding: 4mm 4.5mm 3mm; zoom: 0.72; }
.backcover .qg h1 { font-size: 14pt; color: #0B6B4E; margin: 0 0 1mm; }
.backcover .qg h2 { margin: 3.2mm 0 1.6mm; padding: 1mm 2.4mm; background: #E4F2EC; color: #0B6B4E; font-weight: 600; border-radius: 1.6mm; }
.backcover .qg ul, .backcover .qg ol { margin-bottom: 0; }
.backcover .mark { margin-top: auto; padding-top: 4mm; display: flex; align-items: center; justify-content: center; gap: 2.5mm; }
.backcover .mark img { width: 10mm; height: 10mm; border-radius: 2.4mm; box-shadow: 0 0 0 0.5mm rgba(255,255,255,.35); }
.backcover .mark b { display: block; font-family: Poppins, Inter, sans-serif; font-size: 11pt; font-weight: 600; letter-spacing: 0.3pt; }
.backcover .mark span { display: block; font-size: 7pt; opacity: 0.85; }
</style>
"""


def main() -> None:
    html = SRC.read_text(encoding="utf-8")
    head = html[: html.index("<body>")]
    pages = paginera_a6.build(quick=True)
    cover, inner = pages[0], pages[1:]
    book = [cover, NOTE_PAGE, *inner, back_cover(html)]
    while len(book) % 4:  # blanks before the back cover
        book.insert(-1, BLANK)

    h = head.replace("@page { size: 148mm 210mm; margin: 0; }", "").replace(
        "</head>", paginera_a6.STYLE.replace("@page { size: 105mm 148.5mm; margin: 0; }", "") + STYLE + "</head>", 1)
    h = re.sub(r"<title>.*?</title>", "<title>TRYCKFIL – Quee användarguide A6 med 3 mm utfall</title>", h, count=1)
    body = []
    for i, pg in enumerate(book):
        bg = "#0B6B4E" if i in (0, len(book) - 1) else "#fff"
        body.append(f'<div class="bl" style="background:{bg}"><div class="in">{pg}</div></div>')
    OUT.write_text(h + "<body>\n" + "\n".join(body) + "\n</body>\n</html>\n", encoding="utf-8")
    for name in OLD:  # the four-pages-per-sheet version is gone
        for ext in (".html", ".pdf"):
            f = OUT.parent / f"{name}{ext}"
            if f.exists():
                f.unlink()
    print(f"Häfte A6: {len(book)} sidor, en per PDF-sida, 3 mm utfall.")


if __name__ == "__main__":
    main()
