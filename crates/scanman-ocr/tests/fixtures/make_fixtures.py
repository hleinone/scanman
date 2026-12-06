"""Makes the test pages: made-up text (no real documents) set in Georgia at 300 dpi.

    python3 make_fixtures.py   (needs Pillow and macOS's Georgia font)
"""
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

for lang, lines in TEXTS.items():
    page = Image.new("L", (2480, 1500), 250)
    draw = ImageDraw.Draw(page)
    font = ImageFont.truetype(FONT, 46)  # 11 pt at 300 dpi
    for i, line in enumerate(lines):
        draw.text((240, 220 + i * 120), line, font=font, fill=25)
    page.save(f"page-{lang}.png", dpi=(300, 300), optimize=True)
