# Scanmanin käyttöliittymä suomeksi. Puuttuvat tekstit näytetään englanniksi.
# Sano "sovellus", ei koskaan "appi".

## Sets

sets-title = Asiakirjakokoelmat
set-new = Uusi kokoelma
set-new-help = Luo uusi asiakirjakokoelma
set-new-title = Uusi asiakirjakokoelma
set-untitled = Nimetön kokoelma
set-name = Nimi
set-rename = Nimeä uudelleen…
set-rename-title = Nimeä asiakirjakokoelma uudelleen
set-delete = Poista kokoelma…
set-delete-title = Siirretäänkö kokoelma { $name } roskakoriin?
set-delete-detail = Sen kansio skannauksineen ja teksteineen siirtyy roskakoriin, josta sen voi vielä palauttaa.
set-pages = { $count ->
    [one] 1 sivu
   *[other] { $count } sivua
}
no-sets = Ei asiakirjakokoelmia
no-sets-help = Jokainen kokoelma on oma kansionsa yhden asiakirjan skannatuille sivuille.
no-set-selected = Valitse asiakirjakokoelma
no-set-selected-help = Valitse kokoelma vasemmalta tai luo uusi.

## Languages

text-language = Tekstin kieli
text-language-help = Kieli, jolla sivut on kirjoitettu. Tekstintunnistus käyttää sitä.
language-detect = Tunnista automaattisesti
language-change-detail = Jo luetut sivut säilyttävät tekstinsä. Lue sivu uudelleen, niin se luetaan uudella kielellä.
language-detect-among = Valitsee kielistä: { $languages }
language-detect-none = Automaattinen tunnistus tarvitsee vähintään kaksi ladattua kieltä.
download-failed = Lataus epäonnistui
retry = Yritä uudelleen
reading-downloading-language = Ladataan kieltä: { $language }… { $percent } %
reading-download-failed = Kielen lataus epäonnistui: { $language }. Tarkista internetyhteys.
manage-languages = Hallitse kieliä…
languages-title = Kielipaketit
languages-help = Kielipaketissa on kaikki, mitä Scanman tarvitsee kielen lukemiseen, tunnistamiseen ja oikolukuun. Kokoelmalle voi valita vain ladattuja kieliä, ja Tunnista automaattisesti valitsee niiden joukosta.
language-downloaded = Ladattu
language-spelling = Oikoluku: { $licence }
licence-and = ja
licence-or = tai
language-spelling-missing = Oikolukua ei ole ladattu
languages-spelling-help = Jokaisella oikolukusanastolla on oma lisenssinsä, joka näkyy kielen alla. Oikolukuohjelma (GPL-2.0-or-later) ladataan ensimmäisen sanaston mukana.
languages-download = { $count ->
    [one] Lataa 1 kieli ({ $size })
   *[other] Lataa { $count } kieltä ({ $size })
}
languages-download-none = Lataa
language-missing = { $language } (ei ladattu)
language-pack-missing = Kielipakettia ei ole ladattu: { $language }. Sivuja ei lueta.
language-none = Lataa ensin kielipaketti.
reading-pack-missing = Sivut odottavat kielipakettia: { $language }.
detected-language = Tunnistettu: { $language }

## Pages

page-number = Sivu { $number }
no-pages = Ei vielä sivuja
no-pages-help = Aseta sivu tekstipuoli alaspäin skannerin kulmaan ja klikkaa Skannaa sivu. Voit myös vetää kuvatiedostoja tähän.
drag-help = Muuta sivujen järjestystä vetämällä.
no-page-selected = Ei valittua sivua
no-page-selected-help = Valitse sivu, niin näet skannauksen, tarkistuksen tuloksen ja tekstin.
status-not-read = Ei vielä luettu
status-reading = Luetaan…
status-waiting = Odottaa kielipakettia: { $language }
status-ok = Ongelmia ei löytynyt
status-warning = Tarkista tämä sivu
status-error = Sivu voi olla rajautunut
status-image-missing = Kuvatiedosto puuttuu

page-read-again = Lue uudelleen
page-rotate-left = Käännä vasemmalle
page-rotate-right = Käännä oikealle
page-rotate = Kierrä
page-rescan-help = Skannaa tämä sivu uudelleen sen paikalle
page-rescan-no-scanner = Skanneri ei ole valmiina. Tarkista, että se on päällä ja yhdistetty.
page-menu-one-page = Toimii yhdelle sivulle kerrallaan
page-rescan = Skannaa uudelleen
page-remove = Poista sivu
page-move-first = Siirrä ensimmäiseksi
page-move-last = Siirrä viimeiseksi
page-remove-title = Poistetaanko sivu { $number }?
page-remove-detail = Sen kuva siirtyy roskakoriin, ja sen teksti poistetaan kokoelmasta.
page-rescan-title = Olet muuttanut sivun { $number } tekstiä. Skannataanko se uudelleen?
page-rescan-detail = Uusi skannaus luetaan alusta, joten tälle sivulle kirjoittamasi teksti korvataan.

## Scan view

fit-page = Sovita sivu
fit-width = Sovita leveys
scan-view-help = Siirrä skannausta vetämällä tai vierittämällä. Zoomaa vierittämällä { $key }-näppäin painettuna tai nipistämällä.
page-area = Sivun alue
page-area-paper = Sovitettu paperin reunaan.
page-area-text = Sovitettu tekstin mukaan; tarkista reunat.
page-area-hand = Asetettu käsin.
page-area-whole = Mitään sovitettavaa ei löytynyt: koko skannaus.
page-area-not-yet = Sovitetaan, kun sivu luetaan.
page-area-angle = Kulma
page-area-angle-help = Käännä aluetta: vedä kulmaa { $key }-näppäin painettuna, kirjoita asteet tai paina { $key }-← ja { $key }-→ (vaihtonäppäimen kanssa kokonaisin astein).
page-area-reset = Palauta
page-area-done = Valmis
page-area-turn-hint = Käännä vetämällä kulmaa { $key }-näppäin painettuna
page-area-reset-help = Sovita uudelleen tunnistettuun sivuun
page-area-done-help = Sivun alue valmis (Esc peruu muutokset)
page-image-alt = Sivun { $number } skannaus
image-missing-detail = Tämän sivun kuvatiedostoa ei ole kokoelman pages-kansiossa. Sivu ja sen teksti säilyvät. Palauta tiedosto tai skannaa sivu uudelleen.

## Page check

check-title = Tarkistus
check-not-read = Sivu tarkistetaan, kun se on luettu.
issue-dismiss = Kuittaa
issue-dismiss-help = Kuittaa: tarkistin tämän, ja se on kunnossa
issue-restore = Palauta
issue-dismissed = Kuitattu
issue-text-at-edge = { $edge ->
    [top] Teksti ulottuu skannerin yläreunaan asti, joten osa sivusta on luultavasti rajautunut pois. Siirrä sivua ja skannaa uudelleen.
    [bottom] Teksti ulottuu skannerin alareunaan asti, joten osa sivusta on luultavasti rajautunut pois. Siirrä sivua ja skannaa uudelleen.
    [left] Teksti ulottuu skannerin vasempaan reunaan asti, joten osa sivusta on luultavasti rajautunut pois. Siirrä sivua ja skannaa uudelleen.
   *[right] Teksti ulottuu skannerin oikeaan reunaan asti, joten osa sivusta on luultavasti rajautunut pois. Siirrä sivua ja skannaa uudelleen.
}
issue-ink-at-edge = { $edge ->
    [top] Sivu saattaa jatkua skannerin yläreunan yli. Tarkista, ettei mitään ole rajautunut pois, ja siirrä sivua tarvittaessa.
    [bottom] Sivu saattaa jatkua skannerin alareunan yli. Tarkista, ettei mitään ole rajautunut pois, ja siirrä sivua tarvittaessa.
    [left] Sivu saattaa jatkua skannerin vasemman reunan yli. Tarkista, ettei mitään ole rajautunut pois, ja siirrä sivua tarvittaessa.
   *[right] Sivu saattaa jatkua skannerin oikean reunan yli. Tarkista, ettei mitään ole rajautunut pois, ja siirrä sivua tarvittaessa.
}
issue-tilted = Teksti on noin { $degrees }° vinossa. Käännä sivun alue sen mukaiseksi, tai suorista sivu lasilla ja skannaa uudelleen.
issue-blank = Sivu näyttää tyhjältä. Tarkista, että se on asetettu tekstipuoli alaspäin.
issue-no-text = Sivulta ei löytynyt tekstiä.
issue-hard-to-read = Tekstiä oli vaikea lukea, mikä on tavallista käsialalle. Tarkista ja korjaa teksti oikealla.

## Text

text-title = Teksti
text-empty = Ei vielä tekstiä.

## Scanning

scan-page = Skannaa sivu
scan-page-help = Skannaa sivu ja lisää se loppuun
scan-cancel = Keskeytä
scan-cancel-help = Keskeytä käynnissä oleva skannaus
scan-more = Kuvien tuonti ja skannausasetukset
scanner = Skanneri
scanner-looking = Etsitään skannereita…
scanner-none = Skannereita ei löytynyt
scanner-none-help = Tarkista, että skanneri on päällä ja yhdistetty.
scanner-ready = Skanneri valmis
scanner-connecting = Yhdistetään skanneriin…
scanner-scanning = Skannataan… { $percent } %
resolution = Tarkkuus
dpi-150 = 150 dpi (nopea)
dpi-300 = 300 dpi (suositus)
dpi-600 = 600 dpi (pieni tai haalea teksti)
color-mode = Väri
color-gray = Harmaasävy
color-color = Väri

## Reading

reading-progress = Luetaan sivuja… { $done } / { $total }
reading-waiting = { $pages ->
    [one] 1 sivu odottaa sitä.
   *[other] { $pages } sivua odottaa sitä.
}
reading-download = Lataa ({ $size })
reading-downloading = Ladataan… { $percent } %

## Buttons

ok = OK
cancel = Peruuta
create = Luo
rename = Nimeä uudelleen
delete = Siirrä roskakoriin
remove = Poista
rescan = Skannaa uudelleen
close = Sulje

## Errors

error-title = Jokin meni vikaan
error-on-page = Sivu { $number }: { $message }
error-library = Kirjaston kansiota ei voitu lukea tai kirjoittaa.
error-no-set = Kokoelmaa ei enää ole.
error-no-page = Sivua ei enää ole.
error-set-exists = Tämänniminen kokoelma on jo olemassa.
error-save = Kokoelmaa ei voitu tallentaa.
error-scanner-busy = Skannaus on jo käynnissä.
error-no-scanner = Skanneria ei löytynyt. Tarkista, että skanneri on päällä ja yhdistetty.
error-scanner-disconnected = Skannerin yhteys katkesi.
error-scan-failed = Skannaus epäonnistui.
error-read-failed = Sivua ei voitu lukea.
error-unsupported-language = Tätä kieltä ei voi lukea.
error-unsupported-script = Sivu on kirjoitettu kirjaimistolla, jota Scanman ei vielä osaa lukea.
error-no-detection-models = Kielen tunnistukseen tarvittavat mallit puuttuvat. Valitse kokoelman tekstin kieli itse.
error-no-detection-languages = Automaattinen tunnistus tarvitsee ladattuja kieliä. Lataa ne kohdasta Tekstin kieli → Hallitse kieliä…
error-download-failed = Kielimallia ei voitu ladata. Tarkista internetyhteys ja yritä uudelleen.
error-image-failed = Sivun kuvaa ei voitu muuttaa.
error-details = Tiedot: { $detail }
error-ai-no-key = Lisää ensin API-avaimesi: Asetukset (⌘,) → Tekoälyapu.
error-ai-invalid-key = API-avain hylättiin. Tarkista se kohdassa Asetukset → Tekoälyapu.
error-ai-forbidden = API-avaimella ei voi tehdä tätä. Tarkista sen työtila ja rajat Claude Consolessa.
error-ai-rate-limited = Claude rajoitti pyyntöjen määrää. Yritä pian uudelleen.
error-ai-overloaded = Claude on ruuhkautunut. Yritä hetken kuluttua uudelleen.
error-ai-api = Claude-rajapinta palautti virheen.
error-ai-connection = Claude-rajapintaan ei saatu yhteyttä. Tarkista internetyhteys.
error-ai-refused = { $detail ->
    [cyber] Claude kieltäytyi lukemasta tätä sivua: sen turvatarkistukset pitivät sitä kyberturvallisuutta koskevana.
    [bio] Claude kieltäytyi lukemasta tätä sivua: sen turvatarkistukset pitivät sitä biologiaa koskevana.
   *[other] Claude kieltäytyi lukemasta tätä sivua.
}
error-ai-too-long = Clauden vastaus katkesi, koska sivu on liian pitkä luettavaksi kerralla.
error-ai-bad-response = Clauden vastausta ei voitu lukea.
error-ai-cancelled = Keskeytetty.
error-ai-keyring = Avainta ei voitu lukea järjestelmän avainnipusta tai tallentaa sinne.

settings-title = Asetukset
ai-assist = Tekoälyapu
ai-assist-help = Paranna tekoälyllä lähettää sivun kuvan Anthropicin Claudelle, joka lukee sen uudelleen: paras käsialalle ja vaikeille sivuille. Se tarvitsee oman API-avaimesi.
ai-key-steps = API-avaimen hankkiminen:
ai-key-step-1 = Kirjaudu sisään tai luo tili Claude Consolessa.
ai-key-step-2 = Lisää saldoa kohdassa Billing. Rajapinnan käyttö maksetaan käytön mukaan, eikä se sisälly Claude.ai-tilaukseen.
ai-key-step-3 = Avaa API keys, klikkaa Create key ja anna avaimelle nimi, esimerkiksi Scanman 2.
ai-key-step-4 = Kopioi avain (se alkaa sk-ant- ja näytetään vain kerran), liitä se alle ja klikkaa Tallenna.
ai-link-console = Claude Console
ai-link-billing = Billing
ai-link-keys = API keys
ai-key = API-avain
ai-key-saved = Avain on tallennettu järjestelmän avainnippuun
ai-key-none = Avainta ei ole tallennettu
ai-key-save = Tallenna
ai-key-test = Testaa avain
ai-key-test-help = Tarkistaa avaimen Anthropicilta. Mitään ei tuoteta, joten se ei maksa mitään.
ai-key-testing = Testataan…
ai-key-works = Avain toimii
ai-assist-footer = Sivujen kuvat lähetetään Anthropicin Claude-rajapintaan vain, kun painat Paranna tekoälyllä, ja jokainen sivu maksaa pienen summan. Avaimen testaaminen ei maksa mitään.

# Paranna tekoälyllä
error-ai-page-changed = Sivu muuttui, kun Claude luki sitä. Paranna se tekoälyllä uudelleen.
ai-improve = Paranna tekoälyllä
ai-improve-help = Lähetä sivun kuva Claudelle luettavaksi uudelleen, esimerkiksi käsin kirjoitettu teksti. Sivun oma teksti pysyy ennallaan, kunnes valitset Käytä tekoälyn tekstiä.
ai-improving-start = Lähetetään Claudelle…
ai-improving = Claude lukee… { $chars } merkkiä
ai-improving-mark = Claude lukee tätä sivua
ai-mark = Claude on lukenut tämän sivun
ai-compare = Vertaa tekoälyyn
ai-compare-help = Näytä Clauden teksti sivun tekstin vieressä
ai-more = Lisää tekoälyllä
ai-improve-again = Paranna tekoälyllä uudelleen
ai-page-text = Sivun teksti
ai-text = Tekoälyn teksti
ai-use = Käytä tekoälyn tekstiä
ai-use-help = Korvaa sivun teksti tekoälyn tekstillä. Voit muokata sitä vielä jälkikäteen.
ai-use-title = Olet muuttanut sivun { $number } tekstiä. Korvataanko se Clauden tekstillä?
ai-use-detail = Tälle sivulle kirjoittamasi teksti korvataan. Tekoälyn teksti jää vertailtavaksi.
ai-replace = Korvaa
ai-suggest = Paranna tekoälyllä
ai-improve-all = Paranna kaikki tekoälyllä
ai-improve-all-help = Lähetä Claudelle sivut, joilla ei vielä ole tekoälyn tekstiä
ai-improve-all-title = { $count ->
    [one] Lähetetäänkö yksi sivun kuva Clauden luettavaksi?
   *[other] Lähetetäänkö { $count } sivun kuvaa Clauden luettavaksi?
}
ai-improve-all-detail = Kuvat lähetetään Anthropicin Claude-rajapintaan, ja jokainen sivu maksaa pienen summan. Claude lukee kaksi sivua kerrallaan; sivujen oma teksti pysyy ennallaan.
ai-improve-all-again = { $count ->
    [one] Lue uudelleen myös sivu, jolla on jo tekoälyn teksti
   *[other] Lue uudelleen myös { $count } sivua, joilla on jo tekoälyn teksti
}
ai-send = Lähetä
ai-queue = { $count ->
    [one] Claude: yksi sivu jäljellä
   *[other] Claude: { $count } sivua jäljellä
}
ai-stop = Pysäytä
ai-stop-help = Lopeta sivujen lähettäminen Claudelle. Jo luetut sivut säilyttävät tekoälyn tekstinsä.
ai-waiting = Odottaa Claudea…

# Täytä aukot
gaps-fill = Täytä aukot ({ $count })
gaps-fill-help = Täytä [?]-merkityt sanat; skannauksesta näytetään vastaava kohta
gaps-title = Täytä aukot
gaps-counter = Aukko { $number }/{ $count }
gaps-all-filled = Kaikki aukot täytetty
gaps-view-help = Siirrä sivua vetämällä tai vierittämällä. Zoomaa pitämällä { $key } pohjassa ja vierittämällä tai nipistämällä. Kaksoisosoitus vaihtaa koko sivun ja aukon välillä.
gaps-zoom-in = Lähennä
gaps-zoom-out = Loitonna
gaps-back = Takaisin aukkoon
gaps-whole = Koko sivu
gaps-approximate = Likimääräinen sijainti
gaps-approximate-help = Paikka on arvioitu skannauksen tekstirivien perusteella. Siirrä ja zoomaa löytääksesi tarkan kohdan.
gaps-editor-help = Teksti aukon ympäriltä. [?] on valittuna: kirjoita sen tilalle, ja korjaa tarvittaessa muitakin sanoja.
gaps-return-help = Return siirtyy seuraavaan aukkoon. Vaihto-Return aloittaa uuden rivin.
gaps-previous = Edellinen
gaps-next = Seuraava
gaps-leave = Jätä [?]-merkiksi
gaps-leave-help = Säilytä tämän aukon [?]-merkki ja siirry seuraavaan
gaps-done = Valmis
gaps-done-help = Tallenna täytetty teksti sivun tekstiksi (⌘S). Peruuta hylkää kaikki tässä tehdyt muutokset.
ai-fill-gaps = Käytä ja täytä aukot ({ $count })
ai-fill-gaps-help = Käytä tekoälyn tekstiä sivun tekstinä ja täytä sanat, jotka Claude merkitsi [?]

split-help = Vedä muuttaaksesi skannauksen ja tekstin leveyksiä. Kaksoisosoitus tasaa leveydet.

# Stages and the document text (Finishing)
stage-label = Vaihe
stage-pages = Sivut
stage-finishing = Viimeistely
stage-pages-help = Skannaa, tarkista ja lue sivut.
stage-finishing-help = Sivut yhdistettynä yhdeksi asiakirjan tekstiksi, jossa rakenne laitetaan kohdalleen, kirjoitusvirheet korjataan ja asiakirja viedään.
stage-continue-help = Kaikki sivut on luettu ja tarkistettu: yhdistä ne yhdeksi asiakirjan tekstiksi
combine-title = Siirrytäänkö viimeistelyyn?
combine-detail = Sivut yhdistetään yhdeksi asiakirjan tekstiksi. Tästä eteenpäin tekstiä muokataan Viimeistelyssä, ja sivujen tekstit Sivut-vaiheessa ovat vain luettavia. Uudelleen lukeminen, uudelleen skannaus ja tekoälyllä parantaminen korvaavat edelleen sivun oman osuuden asiakirjan tekstissä, kysyttyään ensin.
combine-confirm = Yhdistä ja jatka
combine-again-title = Yhdistetäänkö sivut uudelleen?
combine-again-detail = Asiakirjan teksti tehdään uudelleen sivuista. Kaikki asiakirjan tekstiin tekemäsi muutokset (otsikot, kappaleet, kuvat, korjaukset) korvataan. Kumoa (⌘Z) tuo ne takaisin.
document-title = Asiakirjan teksti
document-empty = Asiakirjan teksti on tyhjä.
document-page-marker = — Sivu { $number } —
document-markers-help = Nämä ”— Sivu —” -rivit merkitsevät, mistä kukin skannattu sivu alkaa. Tekstistä tehdyistä vienneistä ne jätetään pois.
document-page-not-in = ei vielä asiakirjan tekstissä
document-combine = Yhdistä
document-combine-help = Yhdistä sivujen tekstit yhdeksi asiakirjan tekstiksi ja siirry viimeistelyyn. Kaikkia sivuja ei ole vielä tarkistettu.
document-combine-none = Skannaa tai tuo ensin sivuja
ai-improve-all-none = Ei lähetettäviä sivuja: Claude lukee niitä jo, tai niiden kuvat puuttuvat
document-combine-again = Yhdistä uudelleen
document-combine-again-help = Tee asiakirjan teksti uudelleen sivujen teksteistä. Kysyy ensin; Kumoa palauttaa entisen tekstin.
document-undo-combine-again = Kumoa uudelleen yhdistäminen
document-undo-add = Kumoa asiakirjaan lisääminen
document-undo-remove = Kumoa asiakirjasta poistaminen
document-undo-reorder = Kumoa asiakirjan järjestäminen
document-undo-fill-gaps = Kumoa aukkojen täyttö
document-new-pages = { $count ->
    [one] 1 uusi sivu ei ole vielä asiakirjassa
   *[other] { $count } uutta sivua ei ole vielä asiakirjassa
}
document-add = Lisää asiakirjaan
document-add-help = Lisää uusien sivujen tekstit asiakirjan tekstiin, kukin edeltävän sivunsa jälkeen sivumerkintöineen. Kumoa (⌘Z) poistaa ne taas.
document-removed-pages = { $count ->
    [one] 1 poistetun sivun teksti on yhä asiakirjassa
   *[other] { $count } poistetun sivun teksti on yhä asiakirjassa
}
document-remove = Poista asiakirjasta
document-remove-help = Poista poistettujen sivujen osuudet sivumerkintöineen asiakirjan tekstistä. Kumoa (⌘Z) palauttaa ne.
document-order-changed = Sivujen järjestys on muuttunut yhdistämisen jälkeen
document-reorder = Järjestä asiakirja
document-reorder-help = Järjestä sivujen osuudet asiakirjan tekstissä sivujen uuteen järjestykseen ja numeroi sivumerkinnät uudelleen. Kumoa (⌘Z) palauttaa entisen järjestyksen.
section-caption = vain luettava: muokataan asiakirjan tekstissä
section-help = Tekstiä muokataan nyt asiakirjan tekstissä. Tämä on tämän sivun osuus siitä.
section-empty = Tällä sivulla ei ole omaa osuutta asiakirjan tekstissä: sen sivumerkintä on poistettu, joten sen teksti on edeltävän sivun osuudessa.
section-fill-gaps-help = Täytä [?]-merkityt sanat tämän sivun osuudessa asiakirjan tekstiä; skannauksesta näytetään vastaava kohta
error-not-combined = Sivuja ei ole vielä yhdistetty asiakirjan tekstiksi.

# The editor: Find & Replace, Markdown
find-and-replace = Etsi ja korvaa
text-reading = Lukeminen
text-correcting = Korjaaminen
find-help = Etsi (⌘F). ⌘G etsii seuraavan, ⇧⌘G edellisen.
find-find = Etsi
find-replace-field = Korvaa
find-next = Seuraava
find-previous = Edellinen
find-no-results = Ei osumia
find-invalid = Virheellinen säännöllinen lauseke
find-match-case = Sama kirjainkoko
find-regexp = Säännöllinen lauseke
find-by-word = Kokonaiset sanat
find-replace = Korvaa
find-replace-all = Korvaa kaikki
find-replace-read-only = Sivujen tekstit ovat yhdistämisen jälkeen vain luettavia: korvaa Viimeistelyssä, asiakirjan tekstissä.
find-current = nykyinen osuma
find-on-line = rivillä
find-replaced-count = Korvattiin { $n } osumaa
find-replaced-on-line = Korvattiin osuma rivillä { $n }
find-go-to-line = Siirry riville
find-go = Siirry
image-no-area-help = Tällä kuvalla ei ole vielä kuva-aluetta. Kun kohdistin on tässä, merkitse kuva vetämällä skannauksen päällä.
image-no-caption-help = Lisää kuvateksti: korvaa ”{ $caption }” lyhyellä kuvauksella kuvasta.
preview = Esikatselu
preview-help = Näytä asiakirjan teksti sellaisena kuin se viedään: otsikot, luettelot, taulukot ja kuvat. Se avautuu siitä kohdasta, jossa teksti oli.
preview-failed = Esikatselua ei voitu tehdä.
preview-missing-figure = Tällä kuvalla ei ole vielä kuva-aluetta: merkitse se skannaukseen tekstinäkymässä.
page-read-again-help = Lue sivun teksti skannauksesta uudelleen. Clauden tai sinun tälle sivulle kirjoittama teksti korvataan luetulla.
page-read-again-title = Olet muuttanut sivun { $number } tekstiä. Korvataanko se uudelleen luetulla tekstillä?
page-read-again-detail = Tälle sivulle kirjoittamasi teksti korvataan skannauksesta luetulla.
document-undo-read-again = Kumoa uudelleen lukeminen
document-undo-rescan = Kumoa uudelleen skannaus
document-undo-improve = Kumoa tekoälyllä parantaminen
section-read-again-help = Lue sivu skannauksesta uudelleen ja korvaa sen osuus asiakirjan tekstissä uudella tekstillä
section-improve-help = Lähetä sivu Claudelle ja korvaa sen osuus asiakirjan tekstissä Clauden tekstillä
into-document-read-title = Luetaanko sivu { $number } uudelleen?
into-document-read-detail = Sivu { $number } luetaan uudelleen, ja sen osuus asiakirjan tekstissä (sivumerkintöjen välissä) korvataan uudella tekstillä. Muut muutoksesi säilyvät. Kumoa (⌘Z) palauttaa entisen tekstin.
into-document-ai-title = Parannetaanko sivu { $number } tekoälyllä?
into-document-ai-detail = Sivu { $number } lähetetään Claudelle, ja sen osuus asiakirjan tekstissä (sivumerkintöjen välissä) korvataan Clauden tekstillä. Muut muutoksesi säilyvät. Kumoa (⌘Z) palauttaa entisen tekstin.
into-document-rescan-title = Skannataanko sivu { $number } uudelleen?
into-document-rescan-detail = Sivun { $number } uusi skannaus luetaan, ja sen osuus asiakirjan tekstissä (sivumerkintöjen välissä) korvataan uudella tekstillä. Muut muutoksesi säilyvät. Kumoa (⌘Z) palauttaa entisen tekstin.
error-no-area = Kuva-aluetta ei voitu muuttaa näin (liian pieni, sivun ulkopuolella tai taittunut itsensä päälle), joten se pysyy ennallaan.
error-spelling = Oikeinkirjoitusta ei voitu tarkistaa: { $detail }
image-area-caption = Kuva
image-area-add = Lisää kuva-alue
image-area-add-help = Merkitse kuva sivulla vetämällä sen yli. Sen kuvamerkintä tulee tekstiin siihen kohtaan, jossa kuva on sivulla.
image-area-draw-hint = Merkitse kuvan alue vetämällä sen yli. Esc peruuttaa.
image-area-selected-hint = Sovita alue kuvaan vetämällä kulmia tai reunoja: reuna liikkuu suoraan sisään tai ulos. { $key } kääntää aluetta kulmasta ja vinouttaa sitä reunasta vetäen, ja Vaihto tarttuu kulmasta vetäen suoraan kulmaan tai naapurikulmien kanssa samaan vaaka- tai pystylinjaan ({ $key }-näppäimen kanssa käännetään puolen asteen välein). Delete poistaa alueen, Esc päästää siitä irti.
image-area-fit = Sovita kulmat
image-area-fit-help = Siirrä alueen kulmat siinä olevan valokuvan tai kortin reunoille
image-area-fit-none = Siinä ei löytynyt valokuvaa tai korttia. Alue jää ennalleen.
image-area-remove = Poista
image-area-remove-help = Poista kuva-alue ja sen kuvamerkinnät teksteistä (Delete)
image-area-undo-add = Kumoa kuva-alueen lisäys
image-area-undo-change = Kumoa kuva-alueen muutos
image-area-undo-fit = Kumoa kulmien sovitus
image-area-undo-remove = Kumoa kuva-alueen poisto
details = Tiedot
details-help = Asiakirjan tiedot (otsikko, tekijä, päivämäärä…), jotka kirjoitetaan vientien metatietoihin
details-title = Asiakirjan tiedot
details-caption = Kirjoitetaan vientien metatietoihin (tiedoston ominaisuuksiin), ei niiden tekstiin.
details-suggest = Ehdota tekoälyllä
details-suggest-help = Ehdota tekoälyllä kuvaus ja avainsanat sekä tekijä, päivämäärä ja kieli, jos asiakirja kertoo ne itse
details-suggesting = Kysytään Claudelta…
details-suggestion = Tekoälyn ehdotus
details-use = Käytä
details-dismiss = Hylkää
details-done = Valmis
details-title-field = Otsikko
details-author = Tekijä
details-author-placeholder = Etunimi Sukunimi
details-date = Päivämäärä
details-date-day = Päivä
details-date-month = Kuukausi
details-date-year = Vuosi
details-date-none = Ei päivää
details-date-pick = Valitse päivämäärä kalenterista
details-date-calendar = Kalenteri
details-date-placeholder = 1.1.1950
details-date-typed-help = Kirjoita päivämäärä, esimerkiksi 14.3.1987, tai valitse se kalenterista.
calendar-previous-month = Edellinen kuukausi
calendar-next-month = Seuraava kuukausi
calendar-year-help = Valitse vuosi: vieritä tai kirjoita se
details-date-invalid = ”{ $typed }” ei ole päivämäärä: kirjoita se muodossa päivä.kuukausi.vuosi, esimerkiksi 1.1.1950.
details-year-invalid = ”{ $typed }” ei ole vuosi.
details-language = Kieli
details-language-other = Muu…
details-language-code-help = Kielikoodi (BCP 47), esimerkiksi ”smn” inarinsaamelle
details-description = Kuvaus
details-description-placeholder = Lyhyt kuvaus asiakirjasta
details-keywords = Avainsanat
details-keywords-placeholder = aihe, paikka, vuosi
details-source = Lähde
details-source-placeholder = Esim. arkisto tai kokoelma

## Spelling
spelling-no-suggestions = Ei ehdotuksia
spelling-learn = Opeta sana
spelling-ignore = Ohita

## Edit > Undo and Redo: the typing in a text, or the application's last change
edit-undo = Kumoa
edit-redo = Tee uudelleen
document-redo-combine-again = Toista uudelleen yhdistäminen
document-redo-add = Tee uudelleen asiakirjaan lisääminen
document-redo-remove = Tee uudelleen asiakirjasta poistaminen
document-redo-reorder = Tee uudelleen asiakirjan järjestäminen
document-redo-fill-gaps = Tee uudelleen aukkojen täyttö
document-redo-read-again = Toista uudelleen lukeminen
document-redo-rescan = Toista uudelleen skannaus
document-redo-improve = Tee uudelleen tekoälyllä parantaminen
image-area-redo-add = Tee uudelleen kuva-alueen lisäys
image-area-redo-change = Tee uudelleen kuva-alueen muutos
image-area-redo-fit = Tee uudelleen kulmien sovitus
image-area-redo-remove = Tee uudelleen kuva-alueen poisto

## Export (Finishing)
export = Vie…
export-help = Vie dokumentti PDF:inä, Markdownina tai verkkosivuna yhteen kansioon
export-title = Vie ”{ $title }”
export-location = Sijainti:
export-choose = Valitse…
export-choose-prompt = Valitse, minne viennin kansio tulee
export-folder-note = Kaikki tulee yhteen kansioon, joka nimetään dokumentin otsikon mukaan.
export-folder-update = Kansio ”{ $name }” on jo olemassa, tyhjänä tai aiemman viennin kanssa: tämän viennin tiedostot korvaavat samannimiset.
export-folder-numbered = Kansiossa ”{ $taken }” on jo muita tiedostoja, joten vienti tehdään uuteen kansioon ”{ $name }”.
export-scans-pdf = Haettava PDF skannauksista
export-scans-pdf-help = Skannatut sivut PDF:nä, ja niiden teksti näkymättömänä kerroksena, jotta PDF:stä voi hakea ja tekstiä kopioida.
export-text-pdf = PDF dokumentin tekstistä
export-text-pdf-help = Dokumentin teksti ladottuna uudelleen A4-sivuille otsikoineen, kuvineen ja taulukoineen, ilman skannauksia.
export-markdown = Markdown
export-markdown-help = Dokumentin teksti Markdown-tiedostona, ja sen kuvat images-kansiossa sen vieressä.
export-website = Verkkosivu (index.html)
export-website-help = Dokumentin teksti verkkosivuna, joka aukeaa missä tahansa selaimessa, ja sen kuvat images-kansiossa sen vieressä.
export-attention = Jotkin sivut vaativat huomiota
export-warning-image-missing = Sivun { $page } kuva puuttuu, joten skannausten PDF jättää sen pois.
export-warning-reading = Sivua { $page } luetaan vielä.
export-warning-cut-off = Sivu { $page } voi olla rajautunut vajaaksi.
export-confirm = Vie
export-exporting = Viedään…
export-untitled = Nimetön
export-original-file = { $name } (alkuperäinen)
export-date = Päiväys: { $date }
export-source = Lähde: { $source }
error-export-failed = Vientiä ei voitu kirjoittaa: { $detail }

## Settings

settings-general = Yleiset
settings-ui-language = Sovelluksen kieli
settings-ui-language-system = Järjestelmän kieli
settings-appearance = Ulkoasu
settings-appearance-system = Järjestelmä
settings-appearance-light = Vaalea
settings-appearance-dark = Tumma
settings-language-packs-help = Lataa kielet, joilla asiakirjasi on kirjoitettu, tai poista ne, joita et enää tarvitse.

## Menu bar ({ $app } is the application's name)

menu-about = Tietoja: { $app }
menu-settings = Asetukset…
menu-services = Palvelut
menu-hide = Kätke { $app }
menu-hide-others = Kätke muut
menu-show-all = Näytä kaikki
menu-quit = Lopeta { $app }
menu-file = Arkisto
menu-new-set = Uusi kokoelma…
menu-close-window = Sulje ikkuna
menu-edit = Muokkaa
menu-undo = Kumoa
menu-redo = Tee uudelleen
menu-cut = Leikkaa
menu-copy = Kopioi
menu-paste = Sijoita
menu-select-all = Valitse kaikki
menu-find = Etsi…
menu-view = Näytä
menu-fullscreen = Siirry koko näytön tilaan
menu-window = Ikkuna
menu-minimize = Pienennä
menu-zoom = Zoomaa
menu-bring-all-to-front = Tuo kaikki eteen
menu-help = Ohje
menu-website = { $app } verkossa

## About

about-title = Tietoja: { $app }
about-version = Versio { $version }
about-license = { $app } on vapaa ohjelmisto MIT-lisenssillä.
about-license-link = MIT-lisenssi
about-website = Verkkosivusto
about-built-with = Käytetyt osat
about-role-ocr = lukee tekstin
about-role-images = käsittelee kuvat Tesseractille
about-role-models = Tesseractin kielimallit
about-role-detect = tunnistaa tekstin kielen
about-role-typeset = taittaa tekstin PDF:n
about-role-pdf = kirjoittaa skannausten PDF:n
about-role-markdown = lukee Markdownia
about-role-font = PDF-tiedostojen fontti
about-role-window = sovelluksen ikkuna
about-role-editor = tekstieditori
about-role-ui = käyttöliittymä
about-role-icons = osa painikkeiden kuvakkeista
about-role-translations = käännökset
about-spelling = Oikoluku
about-spelling-help = Oikoluvun tekee erillinen ohjelma, oikolukuapuri, joka ladataan ensimmäisen oikoluvun sisältävän kielipaketin mukana. Se ja suomen sanakirja (Voikko) ovat GNU General Public License -lisenssin version 2 tai uudemman alaisia; muiden sanakirjojen lisenssit näkyvät kohdassa Hallitse kieliä. { $app } itse ei sisällä mitään GPL-lisenssin alaista.
about-all = Kaikki kolmannen osapuolen osat ({ $count })

## Importing image files as pages

import-images = Tuo kuvia…
import-images-help = Lisää kuvatiedostoja sivuiksi kokoelman loppuun (⇧⌘I). Voit myös vetää niitä sivuluetteloon.
import-images-prompt = Valitse sivuiksi lisättävät kuvat
import-images-kind = Kuvat
error-import-unsupported = Näitä tiedostoja ei voi lisätä sivuiksi: { $detail }. PNG-, JPEG-, TIFF- ja HEIC-kuvia voi.

## Next Unknown Word

menu-spelling = Oikoluku
menu-next-unknown-word = Seuraava tuntematon sana
