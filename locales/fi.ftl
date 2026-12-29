# Scanmanin käyttöliittymä suomeksi. Puuttuvat tekstit näytetään englanniksi.
# Sano "sovellus", ei koskaan "appi".

## Documents

sets-title = Asiakirjat
set-new = Uusi asiakirja
set-new-help = Luo uusi asiakirja
set-new-title = Uusi asiakirja
set-untitled = Nimetön asiakirja
set-name = Nimi
set-rename = Nimeä uudelleen…
set-more = Nimeä uudelleen tai poista
sets-selected = { $count } asiakirjaa valittu
set-rename-title = Nimeä asiakirja uudelleen
set-delete = Poista asiakirja…
set-delete-title = Siirretäänkö asiakirja { $name } roskakoriin?
set-delete-detail = Sen kansio skannauksineen ja teksteineen siirtyy roskakoriin, josta sen voi vielä palauttaa.
set-delete-many = Poista { $count } asiakirjaa…
set-delete-many-title = Siirretäänkö { $count } asiakirjaa roskakoriin?
set-delete-many-detail = Niiden kansiot skannauksineen ja teksteineen siirtyvät roskakoriin, josta ne voi vielä palauttaa.
set-menu-one-document = Toimii yhdellä asiakirjalla kerrallaan
set-export-many-help = Vie valitut asiakirjat yhdellä kertaa, kukin omaan kansioonsa
set-export-left-out = { $count ->
    [one] Yhdessä valituista asiakirjoista ei ole sivuja, joten se jätetään pois.
   *[other] { $count } valitussa asiakirjassa ei ole sivuja, joten ne jätetään pois.
}
set-export-many-none = Yhdessäkään valituista asiakirjoista ei ole vielä vietäviä sivuja
set-pages = { $count ->
    [one] 1 sivu
   *[other] { $count } sivua
}
no-sets = Ei asiakirjoja
no-sets-help = Jokainen asiakirja on oma kansionsa skannatuille sivuilleen.
no-set-selected = Valitse asiakirja
no-set-selected-help = Valitse asiakirja vasemmalta tai luo uusi.

## Languages

text-language = Tekstin kieli
text-language-help = Kieli, jolla sivut on kirjoitettu. Tekstintunnistus käyttää sitä.
language-detect = Tunnista automaattisesti
language-detect-among = Valitsee kielistä: { $languages }
language-detect-none = Automaattinen tunnistus tarvitsee vähintään kaksi ladattua kieltä.
download-failed = Lataus epäonnistui
retry = Yritä uudelleen
reading-downloading-language = Ladataan kieltä: { $language }… { $percent } %
reading-download-failed = Kielen lataus epäonnistui: { $language }. Tarkista internetyhteys.
manage-languages = Hallitse kieliä…
languages-title = Kielipaketit
languages-help = Kielipaketissa on kaikki, mitä Scanman tarvitsee kielen lukemiseen, tunnistamiseen ja oikolukuun. Asiakirjalle voi valita vain ladattuja kieliä, ja Tunnista automaattisesti valitsee niiden joukosta.
language-downloaded = Ladattu
language-spelling = Oikoluku: { $licence }
licence-and = ja
licence-or = tai
language-spelling-missing = Oikolukua ei ole ladattu
languages-spelling-help = Jokaisella oikoluvun sanakirjalla on oma lisenssinsä, joka näkyy kielen alla. Oikolukuapuri (GPL-2.0-or-later) ladataan ensimmäisen sanakirjan mukana.
languages-download = { $count ->
    [one] Lataa 1 kieli ({ $size })
   *[other] Lataa { $count } kieltä ({ $size })
}
languages-download-none = Lataa
language-missing = { $language } (ei ladattu)
language-pack-missing = Kielipakettia ei ole ladattu: { $language }. Sivuja ei lueta.
language-none = Lataa ensin kielipaketti.
reading-pack-missing = Sivut odottavat kielipakettia: { $language }.

## Pages

page-number = Sivu { $number }
no-pages = Ei vielä sivuja
no-pages-help = Aseta sivu tekstipuoli alaspäin skannerin kulmaan, klikkaa Lisää sivu ja valitse Skannaa sivu, tai tuo kuvia tai PDF-tiedosto. Voit myös vetää tiedostoja tähän.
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
page-rotate = Käännä
page-rotate-many-help = Kääntää jokaista valittua sivua neljänneskierroksen
page-rescan-help = Skannaa tämä sivu uudelleen sen paikalle
page-rescan-no-scanner = Skanneri ei ole valmiina. Tarkista, että se on päällä ja yhdistetty.
page-menu-one-page = Toimii yhdellä sivulla kerrallaan
page-rescan = Skannaa uudelleen
page-remove = Poista sivu
page-move-first = Siirrä ensimmäiseksi
page-move-last = Siirrä viimeiseksi
page-remove-title = Poistetaanko sivu { $number }?
page-remove-detail = Sen kuva siirtyy roskakoriin, ja sen teksti poistetaan asiakirjasta.
page-remove-many = Poista { $count } sivua
page-remove-many-title = Poistetaanko { $count } sivua?
page-remove-many-detail = Niiden kuvat siirtyvät roskakoriin, ja niiden tekstit poistetaan asiakirjasta.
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
page-area-paper-size = Paperikoko
page-area-custom = Muu
page-area-width = Leveys
page-area-height = Korkeus
page-area-unit = Yksikkö
page-area-no-resolution = Kuva ei kerro tarkkuuttaan, joten sivun kokoa ei voi asettaa millimetreinä.
page-area-together = { $count } sivua päällekkäin
page-area-move-hint = Siirrä aluetta vetämällä
page-area-reset-help-many = Sovita kukin sivu uudelleen tunnistettuun sivuun
page-area-menu-help-many = Aseta kaikille valituille sivuille sama sivun alue, niiden skannaukset päällekkäin. Valmis antaa sen niille kaikille.
page-area-reset = Tunnista automaattisesti
page-area-done = Valmis
page-area-turn-hint = Käännä vetämällä kulmaa { $key }-näppäin painettuna
page-area-reset-help = Sovita uudelleen tunnistettuun sivuun
page-area-done-help = Tallenna sivun alue ja lopeta muokkaus
page-area-cancel-help = Lopeta muokkaus ja unohda muutokset
page-area-unsaved-title = Tallennetaanko sivun alueen muutokset?
page-area-unsaved-detail = Sivu luetaan uudelleen uudella alueella.
page-area-save = Tallenna
page-area-discard = Hylkää muutokset
page-area-keep-editing = Jatka muokkausta
page-image-alt = Sivun { $number } skannaus
image-missing-detail = Tämän sivun kuvatiedostoa ei ole asiakirjan pages-kansiossa. Sivu ja sen teksti säilyvät. Palauta tiedosto tai skannaa sivu uudelleen.

## Page check

check-not-read = Sivu tarkistetaan, kun se on luettu.
issue-dismiss = Kuittaa
issue-dismiss-help = Kuittaa: tarkistin tämän, ja se on kunnossa
issue-restore = Palauta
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


## Scanning

scan-page = Skannaa sivu
scan-page-help = Skannaa sivu ja lisää se loppuun
add-page = Lisää sivu
add-page-help = Skannaa sivu ({ $scan }) tai tuo kuvia tai PDF ({ $import }) loppuun
scan-cancel = Keskeytä
scan-cancel-help = Keskeytä käynnissä oleva skannaus
scanner = Skanneri
scanner-looking = Etsitään skannereita…
scanner-none = Skannereita ei löytynyt
scanner-none-help = Tarkista, että skanneri on päällä ja yhdistetty.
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
replace = Korvaa
rescan = Skannaa uudelleen
close = Sulje

## Errors

error-title = Jokin meni vikaan
error-on-page = Sivu { $number }: { $message }
error-library = Kirjaston kansiota ei voitu lukea tai kirjoittaa.
error-no-set = Asiakirjaa ei enää ole.
error-no-page = Sivua ei enää ole.
error-set-exists = Tämänniminen asiakirja on jo olemassa.
error-save = Asiakirjaa ei voitu tallentaa.
error-scanner-busy = Skannaus on jo käynnissä.
error-no-scanner = Skanneria ei löytynyt. Tarkista, että skanneri on päällä ja yhdistetty.
error-scanner-disconnected = Skannerin yhteys katkesi.
error-scanner-no-answer = Skanneri ei vastannut. Sammuta ja käynnistä se uudelleen tai irrota ja kytke sen kaapeli, ja yritä sitten uudelleen.
error-scan-failed = Skannaus epäonnistui: { $detail }
error-read-failed = Sivua ei voitu lukea.
error-unsupported-language = Tätä kieltä ei voi lukea.
error-unsupported-script = Sivu on kirjoitettu kirjaimistolla, jota Scanman ei vielä osaa lukea.
error-no-detection-models = Kielen tunnistukseen tarvittavat mallit puuttuvat. Valitse asiakirjan tekstin kieli itse.
error-no-detection-languages = Automaattinen tunnistus tarvitsee ladattuja kieliä. Lataa ne kohdasta Tekstin kieli → Hallitse kieliä…
error-download-failed = Kielipakettia ei voitu ladata. Tarkista internetyhteys ja yritä uudelleen.
error-image-failed = Sivun kuvaa ei voitu muuttaa.
error-details = Tiedot: { $detail }
error-ai-no-key = Lisää ensin API-avaimesi: Asetukset ({ $settings }) → Tekoälyapu.
error-ai-invalid-key = API-avain hylättiin. Tarkista se kohdassa Asetukset → Tekoälyapu.
error-ai-forbidden = API-avaimella ei voi tehdä tätä. Tarkista sen työtila ja rajat Claude Consolessa.
error-ai-rate-limited = Claude rajoitti pyyntöjen määrää. Yritä pian uudelleen.
error-ai-spend-limit = Claude-rajapinnan kuluraja on täynnä tai saldo käytetty. Tarkista ne Claude Consolessa.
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
ai-assist-help = Paranna tekoälyllä lähettää sivun kuvan Anthropicin Claudelle, joka lukee sen uudelleen: paras käsialalle ja vaikeille sivuille. Asiakirjan tiedoissa Ehdota tekoälyllä lähettää asiakirjan tekstin Claudelle kuvausta ja avainsanoja varten. Molemmat tarvitsevat oman API-avaimesi.
ai-key-steps = API-avaimen hankkiminen:
ai-key-step-1 = Kirjaudu sisään tai luo tili Claude Consolessa.
ai-key-step-2 = Lisää saldoa kohdassa Billing. Rajapinnan käyttö maksetaan käytön mukaan, eikä se sisälly Claude.ai-tilaukseen.
ai-key-step-3 = Avaa API keys, klikkaa Create key ja anna avaimelle nimi, esimerkiksi Scanman.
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
ai-assist-footer = Anthropicin Claude-rajapinta saa sivun kuvan vain, kun painat Paranna tekoälyllä, ja asiakirjan tekstin vain, kun painat Ehdota tekoälyllä. Kumpikin maksaa pienen summan. Avaimen testaaminen ei maksa mitään.

# Paranna tekoälyllä
error-ai-page-changed = Sivu muuttui, kun Claude luki sitä. Paranna se tekoälyllä uudelleen.
ai-improve = Paranna tekoälyllä
ai-improve-help = Lähetä sivun kuva Claudelle luettavaksi uudelleen: paras käsialalle ja vaikeille sivuille. Clauden teksti korvaa sivun tekstin; Kumoa palauttaa sen.
ai-improving-start = Lähetetään Claudelle…
ai-improving = Claude lukee… { $chars } merkkiä
ai-improving-mark = Claude lukee tätä sivua
ai-mark = Claude on lukenut tämän sivun
ai-waiting = Odottaa vuoroaan Clauden luettavaksi
ai-run-progress = Parannetaan tekoälyllä: { $done }/{ $total } sivua valmiina.
ai-run-paused = { $why ->
    [aiRateLimited] Claude rajoittaa käyttöä. Loput jatkuvat itsestään tauon jälkeen.
    [aiConnection] Claude-rajapintaan ei saada yhteyttä. Yritetään pian uudelleen.
   *[other] Claude on ruuhkautunut. Yritetään pian uudelleen.
}
ai-run-stop = Lopeta
ai-run-stop-help = Lopeta jäljellä olevien sivujen lukeminen. Jo luetuilla sivuilla säilyy Clauden teksti.
ai-run-done = { $count ->
    [one] Claude luki yhden sivun.
   *[other] Claude luki { $count } sivua.
}
ai-run-failed = { $count ->
    [one] Yhtä sivua ei voitu lukea:
   *[other] { $count } sivua ei voitu lukea:
}
ai-run-retry = Yritä epäonnistuneita uudelleen
ai-cancel = Keskeytä
ai-cancel-help = Keskeytä Clauden lukeminen. Sivun teksti pysyy ennallaan.
ai-improve-title = Olet muuttanut sivun { $number } tekstiä. Korvataanko se Clauden tekstillä?
ai-improve-detail = Tälle sivulle kirjoittamasi teksti korvataan sillä, minkä Claude lukee kuvasta. Kumoa palauttaa sen.
ai-improve-many-help = Lähetä valittujen sivujen kuvat Claudelle luettavaksi uudelleen. Clauden teksti korvaa kunkin sivun tekstin; Kumoa palauttaa sen sivu kerrallaan.
ai-improve-many-title = Olet muuttanut sivujen { $pages } tekstiä. Korvataanko se Clauden tekstillä?
ai-improve-many-detail = Näille sivuille kirjoittamasi teksti korvataan sillä, minkä Claude lukee kuvista. Kumoa palauttaa sen.
ai-undo-improve = Kumoa tekoälyllä parantaminen
ai-redo-improve = Tee uudelleen tekoälyllä parantaminen
ai-suggest = Paranna tekoälyllä

# Täytä aukot
gaps-fill = Täytä aukot ({ $count })
gaps-fill-help = Täytä [?]-merkityt sanat; skannauksesta näytetään vastaava kohta
gaps-title = Täytä aukot
gaps-counter = Aukko { $number }/{ $count }
gaps-all-filled = Kaikki aukot täytetty
gaps-view-help = Siirrä sivua vetämällä tai vierittämällä. Zoomaa vierittämällä { $key }-näppäin painettuna tai nipistämällä. Kaksoisklikkaus vaihtaa koko sivun ja aukon välillä.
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
gaps-done-help = Tallenna täytetty teksti sivun tekstiksi ({ $keys }). Peruuta hylkää kaikki tässä tehdyt muutokset.

split-help = Vedä muuttaaksesi skannauksen ja tekstin leveyksiä. Kaksoisklikkaus tasaa leveydet.

# The document text: the pages' texts, with a marker and its break toggle before each page
document-title = Asiakirjan teksti
document-empty = Asiakirjan teksti on tyhjä.
document-page-marker = — Sivu { $number } —
document-markers-help = Nämä ”— Sivu —” -rivit merkitsevät, mistä kukin skannattu sivu alkaa; viennit jättävät ne pois. Kunkin painike kertoo, jatkuuko kappale sivulle.
break-continues = ↪ jatkuu
break-breaks = ¶ katko
break-continues-help = Kappale jatkuu edelliseltä sivulta tälle: Markdown, asiakirjan tekstistä tehty PDF ja verkkosivu yhdistävät sen yhdeksi kappaleeksi ja sivun yli tavutetun sanan yhdeksi sanaksi. Klikkaa, niin tästä alkaa uusi kappale.
break-breaks-help = Tällä sivulla alkaa uusi kappale: viennit pitävät sen erillään edellisestä sivusta. Klikkaa, niin kappale jatkuu sivun yli.
break-guessed-help = Arvattu siitä, miten edellinen sivu päättyy ja tämä alkaa, kunnes asetat sen itse.
break-set-help = Asetettu itse; Kumoa ({ $keys }) peruu sen.

# The editor: Find & Replace, Markdown
find-and-replace = Etsi ja korvaa
text-reading = Lukeminen
text-correcting = Korjaaminen
find-help = { $next } etsii seuraavan, { $previous } edellisen.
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
find-replace-read-only = Tämä teksti on vain luettava.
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
page-read-again-many-help = Lue valittujen sivujen tekstit skannauksista uudelleen. Clauden tai sinun niille kirjoittama teksti korvataan luetulla.
page-read-again-many-title = Olet muuttanut sivujen { $pages } tekstiä. Korvataanko se uudelleen luetulla tekstillä?
page-read-again-many-detail = Näille sivuille kirjoittamasi teksti korvataan skannauksista luetulla.
error-no-area = Kuva-aluetta ei voitu muuttaa näin (liian pieni, sivun ulkopuolella tai taittunut itsensä päälle), joten se pysyy ennallaan.
error-spelling = Oikolukua ei voitu tehdä: { $detail }
image-area-caption = Kuva
image-area-add = Lisää kuva-alue
image-area-add-help = Merkitse kuva sivulla vetämällä sen yli. Sen kuvamerkintä tulee tekstiin siihen kohtaan, jossa kuva on sivulla.
image-area-draw-hint = Merkitse kuvan alue vetämällä sen yli. Esc peruu.
image-area-selected-hint = Sovita alue kuvaan vetämällä kulmia tai reunoja: reuna liikkuu suoraan sisään tai ulos. { $key } kääntää aluetta kulmasta ja vinouttaa sitä reunasta vetäen, ja Vaihto tarttuu kulmasta vetäen suoraan kulmaan tai naapurikulmien kanssa samaan vaaka- tai pystylinjaan ({ $key }-näppäimen kanssa käännetään puolen asteen välein). Delete poistaa alueen, Esc päästää siitä irti.
image-area-fit = Sovita kulmat
image-area-fit-help = Siirrä alueen kulmat siinä olevan valokuvan tai kortin reunoille
image-area-fit-none = Siinä ei löytynyt valokuvaa tai korttia. Alue jää ennalleen.
image-area-remove = Poista
image-area-remove-help = Poista kuva-alue ja sen kuvamerkinnät teksteistä (Delete)
image-area-undo-add = Kumoa kuva-alueen lisäys
breaks-undo-join = Kumoa kappaleiden yhdistäminen sivujen yli
breaks-redo-join = Tee uudelleen kappaleiden yhdistäminen sivujen yli
breaks-undo-keep = Kumoa sivukatkojen säilyttäminen
breaks-redo-keep = Tee uudelleen sivukatkojen säilyttäminen
image-area-undo-change = Kumoa kuva-alueen muutos
image-area-undo-fit = Kumoa kulmien sovitus
image-area-undo-remove = Kumoa kuva-alueen poisto
details = Tiedot
details-help = Asiakirjan tiedot (otsikko, tekijä, päivämäärä…), jotka kirjoitetaan vientien metatietoihin
details-title = Asiakirjan tiedot
details-caption = Kirjoitetaan vientien metatietoihin (tiedoston ominaisuuksiin), ei niiden tekstiin.
details-suggest = Ehdota tekoälyllä
details-suggest-help = Ehdota tekoälyllä (Claude) kuvaus ja avainsanat sekä tekijä ja päivämäärä, jos asiakirja kertoo ne itse. Kieli tunnistetaan tekstistä.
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
details-date-none = Ei päivämäärää
details-date-pick = Valitse päivämäärä kalenterista
details-date-calendar = Kalenteri
details-date-placeholder = 1.1.1950
details-date-typed-help = Kirjoita päivämäärä, esimerkiksi 14.3.1987, tai valitse se kalenterista.
calendar-previous-month = Edellinen kuukausi
calendar-next-month = Seuraava kuukausi
calendar-year-help = Valitse vuosi: vieritä tai kirjoita se
details-date-invalid = ”{ $typed }” ei ole päivämäärä: kirjoita se muodossa päivä.kuukausi.vuosi, esimerkiksi 14.3.1987.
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
image-area-redo-add = Tee uudelleen kuva-alueen lisäys
image-area-redo-change = Tee uudelleen kuva-alueen muutos
image-area-redo-fit = Tee uudelleen kulmien sovitus
image-area-redo-remove = Tee uudelleen kuva-alueen poisto

## Export
export = Vie…
export-help = Vie asiakirja PDF:inä, Markdownina, verkkosivuna tai Scanman-asiakirjana yhteen kansioon
export-title = Vie ”{ $title }”
export-location = Sijainti:
export-choose = Valitse…
export-choose-prompt = Valitse, minne viennin kansio tulee
export-folder-note = Kaikki tulee yhteen kansioon, joka nimetään asiakirjan otsikon mukaan.
export-many-title = Vie { $count } asiakirjaa
export-many-note = Kukin asiakirja tulee omaan kansioonsa, joka nimetään sen otsikon mukaan.
export-many-update = korvaa aiemman viennin
export-warning-of = { $title }: { $warning }
export-folder-update = Kansio ”{ $name }” on jo olemassa, ja se on tyhjä tai siinä on aiempi vienti: tämän viennin tiedostot korvaavat samannimiset.
export-folder-numbered = Kansiossa ”{ $taken }” on jo muita tiedostoja, joten vienti tehdään uuteen kansioon ”{ $name }”.
export-scans-pdf = Haettava PDF skannauksista
export-scans-pdf-help = Skannatut sivut PDF:nä, ja niiden teksti näkymättömänä kerroksena, jotta PDF:stä voi hakea ja tekstiä kopioida.
export-text-pdf = PDF asiakirjan tekstistä
export-text-pdf-help = Asiakirjan teksti ladottuna uudelleen A4-sivuille otsikoineen, kuvineen ja taulukoineen, ilman skannauksia.
export-markdown = Markdown
export-markdown-help = Asiakirjan teksti Markdown-tiedostona, ja sen kuvat images-kansiossa sen vieressä.
export-website = Verkkosivu (index.html)
export-website-help = Asiakirjan teksti verkkosivuna, joka aukeaa missä tahansa selaimessa, ja sen kuvat images-kansiossa sen vieressä.
export-scanman-document = Scanman-asiakirja
export-scanman-document-help = Koko asiakirja yhdessä tiedostossa skannauksineen, teksteineen ja kuva-alueineen, jotta toinen voi jatkaa sen muokkaamista. Hän lisää sen omaan Scanmaniinsa komennolla Tuo asiakirja…
export-attention = Jotkin sivut vaativat huomiota
export-warning-image-missing = Sivun { $page } kuva puuttuu, joten skannausten PDF jättää sen pois.
export-warning-reading = Sivua { $page } luetaan vielä.
export-warning-cut-off = Sivu { $page } voi olla rajautunut vajaaksi.
export-confirm = Vie
export-exporting = Viedään…
export-untitled = Nimetön
export-original-file = { $name } (alkuperäinen)
export-date = Päivämäärä: { $date }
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
menu-exit = Lopeta
menu-file = Arkisto
menu-new-set = Uusi asiakirja…
menu-import-document = Tuo asiakirja…
menu-scan-page = Skannaa sivu
menu-import-files = Tuo kuvia tai PDF…
menu-export = Vie…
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
menu-full-screen = Koko näyttö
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
about-license-texts = Näytä kaikki lisenssitekstit

## Importing files as pages

import-files = Tuo kuvia tai PDF…
import-files-help = Lisää kuvatiedostoja tai PDF-tiedostojen sivuja sivuiksi asiakirjan loppuun ({ $keys }). Voit myös vetää niitä sivuluetteloon.
import-files-prompt = Valitse sivuiksi lisättävät kuvat tai PDF-tiedostot
import-files-kind = Kuvat ja PDF-tiedostot
import-progress = Tuodaan sivuja… { $done } / { $total }
error-import-unsupported = Näitä tiedostoja ei voi lisätä sivuiksi: { $detail }. PNG-, JPEG-, TIFF- ja HEIC-kuvia voi, samoin ehjiä PDF-tiedostoja, joissa ei ole salasanaa.

## Next Unknown Word

menu-spelling = Oikoluku
menu-next-unknown-word = Seuraava tuntematon sana

## Updates

menu-check-updates = Tarkista päivitykset…
settings-updates = Etsi uusia versioita automaattisesti
settings-updates-help = { $app } kysyy GitHubista uusimman version numeron enintään kerran päivässä. Mitään ei ladata, ennen kuin päätät päivittää.
update-checking = Etsitään uutta versiota…
update-none-title = { $app } on ajan tasalla
update-none = Versio { $version } on uusin.
update-found-title = { $app } { $version } on saatavilla
update-found = Sinulla on versio { $current }. { $app } lataa uuden version, asentaa sen ja käynnistyy uudelleen. Asiakirjasi pysyvät ennallaan.
update-install = Päivitä
update-later = Myöhemmin
update-installing = Asennetaan uutta versiota. { $app } käynnistyy hetken kuluttua uudelleen.
update-open = Päivitä…
update-releases = Julkaisusivu
error-update-check = Uutta versiota ei voitu kysyä GitHubista. Tarkista internetyhteys ja yritä uudelleen.
error-update-failed = Uutta versiota ei voitu asentaa, joten mikään ei muuttunut. Yritä uudelleen tai lataa se julkaisusivulta.
error-update-busy = Scanman skannaa, tuo sivuja tai luettaa niitä Claudella. Päivitä, kun se on valmis.

## Asiakirjojen jakaminen

document-file-kind = Scanman-asiakirjat
import-document = Tuo asiakirja
import-document-help = Lisää Scanman-asiakirja, jonka joku toinen on vienyt tai joka on viety toisella tietokoneella
import-document-prompt = Valitse tuotava Scanman-asiakirja
import-document-working = Tuodaan asiakirjaa…
document-there-title = ”{ $name }” on jo kirjastossasi
document-there-detail = Tiedostossa on siitä toinen versio. Korvaa siirtää kirjastossasi olevan version roskakoriin ja tuo tiedostossa olevan sen tilalle. Säilytä molemmat lisää tiedostossa olevan omaksi asiakirjakseen.
document-there-here = Kirjastossasi: muutettu { $date }
document-there-file = Tiedostossa: muutettu { $date }
keep-both = Säilytä molemmat
error-document-file = Tätä tiedostoa ei voi tuoda: se ei ole Scanman-asiakirja tai se on vioittunut. Pyydä viemään se uudelleen.
error-document-newer = Tämä asiakirja on viety uudemmasta Scanmanin versiosta. Päivitä Scanman ja tuo se uudelleen.
