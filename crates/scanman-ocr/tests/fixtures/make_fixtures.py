"""Makes the test pages: made-up text (no real documents) set in Georgia at 300 dpi.

    python3 make_fixtures.py             (needs Pillow and macOS's Georgia fonts)
    python3 make_fixtures.py emphasis    (only the emphasis page)

The emphasis page has bold, italic and underlined words; page-emphasis.md is its text marked
as Scanman marks it, page-emphasis.tsv its words' boxes in pixels (line, left, top, right,
bottom, word; top and bottom are the line's).
"""
import re
import sys

from PIL import Image, ImageDraw, ImageFont

FONT = "/System/Library/Fonts/Supplemental/Georgia.ttf"
TEXTS = {
    "fi": [
        "Kokous pidettiin kylätalolla tiistaina kello kuusi illalla.",
        "Paikalla oli yhdeksän jäsentä ja kaksi vierasta naapurikylästä.",
        "Puheenjohtaja avasi kokouksen ja toivotti kaikki tervetulleiksi.",
        "Edellisen kokouksen pöytäkirja luettiin ja hyväksyttiin.",
        "Keskusteltiin tien kunnostamisesta ja päätettiin pyytää tarjouksia.",
        "Syysjuhlan järjestäminen annettiin nuorisoseuran tehtäväksi.",
        "Kahvin keittämisestä huolehtivat vuorollaan kaikki jäsenet.",
        "Seuraava kokous pidetään joulukuun ensimmäisenä maanantaina.",
    ],
    "en": [
        "The meeting was held at the village hall on Tuesday evening.",
        "Nine members were present, and two guests from the next village.",
        "The chairman opened the meeting and welcomed everyone.",
        "The minutes of the previous meeting were read and approved.",
        "Repairs to the road were discussed and quotes will be asked for.",
        "The autumn fair was left to the youth club to organise.",
        "All members will take turns in making the coffee.",
        "The next meeting will be held on the first Monday of December.",
    ],
    "sv": [
        "Mötet hölls i byagården på tisdagskvällen klockan sex.",
        "Nio medlemmar var närvarande och två gäster från grannbyn.",
        "Ordföranden öppnade mötet och hälsade alla välkomna.",
        "Protokollet från föregående möte lästes upp och godkändes.",
        "Man diskuterade vägens reparation och beslöt att begära anbud.",
        "Höstfesten överläts åt ungdomsföreningen att ordna.",
        "Alla medlemmar turas om att koka kaffet.",
        "Nästa möte hålls den första måndagen i december.",
    ],
}

def plain_pages():
    for lang, lines in TEXTS.items():
        page = Image.new("L", (2480, 1500), 250)
        draw = ImageDraw.Draw(page)
        font = ImageFont.truetype(FONT, 46)  # 11 pt at 300 dpi
        for i, line in enumerate(lines):
            draw.text((240, 220 + i * 120), line, font=font, fill=25)
        page.save(f"page-{lang}.png", dpi=(300, 300), optimize=True)


GEORGIA = "/System/Library/Fonts/Supplemental/Georgia"
EMPHASIS = [
    "Kokouksessa päätettiin, että **syysjuhla** pidetään lokakuussa.",
    "Jäsenmaksu on *viisi markkaa* vuodessa ja se maksetaan keväällä.",
    "Kaikkien jäsenten on <u>ilmoittauduttava</u> sihteerille ajoissa.",
    "Tavallinen rivi ilman korostuksia kertoo kokouksen kulusta.",
    "Puheenjohtaja muistutti, että **kahvivuorot** ja *siivousvuorot* kiertävät.",
    "Toinen tavallinen rivi jatkaa pöytäkirjaa samaan tapaan kuin ennenkin.",
    "Lopuksi <u>kokous päätettiin</u> kello yhdeksän illalla.",
    "Pöytäkirjan vakuudeksi allekirjoittivat sihteeri ja puheenjohtaja.",
]


def emphasis_page():
    fonts = {style: ImageFont.truetype(f"{GEORGIA}{suffix}.ttf", 46)
             for style, suffix in [("", ""), ("b", " Bold"), ("i", " Italic")]}
    ascent, descent = fonts[""].getmetrics()
    page = Image.new("L", (2480, 1300), 250)
    draw = ImageDraw.Draw(page)
    space = draw.textlength(" ", font=fonts[""])
    boxes = []
    for i, line in enumerate(EMPHASIS):
        top = 160 + i * 130
        baseline = top + ascent
        x = 240.0
        # Spans: (text, style) with style "", "b", "i" or "u".
        for text, style in [(m.group(2) or m.group(3) or m.group(4) or m.group(5),
                             "b" if m.group(2) else "i" if m.group(3) else "u" if m.group(4) else "")
                            for m in re.finditer(r"(\*\*(.+?)\*\*|\*(.+?)\*|<u>(.+?)</u>|([^*<]+))", line)]:
            font = fonts[style if style in fonts else ""]
            start = x
            for k, word in enumerate(text.split(" ")):
                if k:
                    x += space
                if not word:
                    continue
                draw.text((x, baseline), word, font=font, fill=25, anchor="ls")
                left, _, right, _ = draw.textbbox((x, baseline), word, font=font, anchor="ls")
                boxes.append((i, left, top, right, baseline + descent, word))
                x += draw.textlength(word, font=font)
            if style == "u":
                draw.rectangle((start, baseline + 7, x, baseline + 9), fill=25)
    page.save("page-emphasis.png", dpi=(300, 300), optimize=True)
    with open("page-emphasis.md", "w") as f:
        f.write("\n".join(EMPHASIS) + "\n")
    with open("page-emphasis.tsv", "w") as f:
        for b in boxes:
            f.write("\t".join(str(round(v)) if isinstance(v, float) else str(v) for v in b) + "\n")


if __name__ == "__main__":
    if sys.argv[1:] != ["emphasis"]:
        plain_pages()
    emphasis_page()
