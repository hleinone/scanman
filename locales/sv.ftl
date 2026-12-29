# Scanmans användargränssnitt på svenska. Texter som saknas visas på engelska.
# Skriv alltid "program", aldrig "app". Användaren tilltalas med du.

## Documents

sets-title = Dokument
set-new = Nytt dokument
set-new-help = Skapa ett nytt dokument
set-new-title = Nytt dokument
set-untitled = Namnlöst dokument
set-name = Namn
set-rename = Byt namn…
set-more = Byt namn eller radera
sets-selected = { $count } dokument markerade
set-rename-title = Byt namn på dokumentet
set-delete = Radera dokument…
set-delete-title = Flytta dokumentet { $name } till papperskorgen?
set-delete-detail = Dess mapp, med skanningarna och deras texter, flyttas till papperskorgen, där du fortfarande kan få tillbaka den.
set-delete-many = Radera { $count } dokument…
set-delete-many-title = Flytta { $count } dokument till papperskorgen?
set-delete-many-detail = Deras mappar, med skanningarna och deras texter, flyttas till papperskorgen, där du fortfarande kan få tillbaka dem.
set-menu-one-document = Fungerar på ett dokument i taget
set-export-many-help = Exportera de markerade dokumenten tillsammans, vart och ett till en egen mapp
set-export-left-out = { $count ->
    [one] Ett av de markerade dokumenten har inga sidor, så det utelämnas.
   *[other] { $count } av de markerade dokumenten har inga sidor, så de utelämnas.
}
set-export-many-none = Inget av de markerade dokumenten har sidor att exportera ännu
set-pages = { $count ->
    [one] 1 sida
   *[other] { $count } sidor
}
no-sets = Inga dokument
no-sets-help = Varje dokument är en egen mapp för dess skannade sidor.
no-set-selected = Välj ett dokument
no-set-selected-help = Välj ett dokument till vänster eller skapa ett nytt.

## Languages

text-language = Textens språk
text-language-help = Språket som sidorna är skrivna på. Textigenkänningen använder det.
language-detect = Identifiera automatiskt
language-detect-among = Väljer bland: { $languages }
language-detect-none = Identifiera automatiskt kräver minst två hämtade språk.
download-failed = Hämtningen misslyckades
retry = Försök igen
reading-downloading-language = Hämtar { $language }… { $percent } %
reading-download-failed = Det gick inte att hämta { $language }. Kontrollera internetanslutningen.
manage-languages = Hantera språk…
languages-title = Språkpaket
languages-help = Ett språkpaket innehåller det Scanman behöver för att läsa ett språk, känna igen det och kontrollera dess stavning. Bara hämtade språk kan väljas för ett dokument, och Identifiera automatiskt väljer bland dem.
language-downloaded = Hämtat
language-spelling = Stavning: { $licence }
licence-and = och
licence-or = eller
language-spelling-missing = Stavning inte hämtad
languages-spelling-help = Varje stavningsordlista har sin egen licens, som anges under språket. Stavningshjälpen (GPL-2.0-or-later) hämtas med den första.
languages-download = { $count ->
    [one] Hämta 1 språk ({ $size })
   *[other] Hämta { $count } språk ({ $size })
}
languages-download-none = Hämta
language-missing = { $language } (inte hämtat)
language-pack-missing = Språkpaketet för { $language } är inte hämtat, så sidorna läses inte.
language-none = Hämta ett språkpaket först.
reading-pack-missing = Sidorna väntar på språkpaketet för { $language }.

## Pages

page-number = Sida { $number }
no-pages = Inga sidor ännu
no-pages-help = Lägg en sida med texten nedåt i skannerns hörn, klicka sedan på Lägg till sida och välj Skanna sida, eller importera bilder eller en PDF-fil. Du kan också dra filer hit.
drag-help = Dra sidorna för att ändra ordningen.
no-page-selected = Ingen sida vald
no-page-selected-help = Välj en sida för att se skanningen, kontrollens resultat och texten.
status-not-read = Inte läst ännu
status-reading = Läser…
status-waiting = Väntar på språkpaketet för { $language }
status-ok = Inga problem hittades
status-warning = Kontrollera den här sidan
status-error = Sidan kan vara avskuren
status-image-missing = Bildfilen saknas

page-read-again = Läs igen
page-rotate-left = Rotera åt vänster
page-rotate-right = Rotera åt höger
page-rotate = Rotera
page-rotate-many-help = Vrider var och en av de markerade sidorna ett kvarts varv
page-rescan-help = Skanna om den här sidan på samma plats
page-rescan-no-scanner = Ingen skanner är redo. Kontrollera att den är påslagen och ansluten.
page-menu-one-page = Fungerar på en sida i taget
page-rescan = Skanna igen
page-remove = Ta bort sida
page-move-first = Flytta först
page-move-last = Flytta sist
page-remove-title = Ta bort sida { $number }?
page-remove-detail = Dess bild flyttas till papperskorgen och dess text tas bort från dokumentet.
page-remove-many = Ta bort { $count } sidor
page-remove-many-title = Ta bort { $count } sidor?
page-remove-many-detail = Deras bilder flyttas till papperskorgen och deras texter tas bort från dokumentet.
page-rescan-title = Du har ändrat texten på sida { $number }. Skanna om den?
page-rescan-detail = Den nya skanningen läses från början, så det du har skrivit på den här sidan ersätts.

## Scan view

fit-page = Hela sidan
fit-width = Anpassa bredd
scan-view-help = Dra eller rulla för att flytta skanningen. Håll ned { $key } och rulla, eller nyp, för att zooma.
page-area = Sidområde
page-area-paper = Anpassat till papperskanten.
page-area-text = Anpassat till texten; kontrollera kanterna.
page-area-hand = Inställt för hand.
page-area-whole = Inget hittades att anpassa till: hela skanningen.
page-area-not-yet = Anpassas när sidan har lästs.
page-area-angle = Vinkel
page-area-angle-help = Vrid området: dra ett hörn med { $key } nedtryckt, skriv in graderna eller tryck på { $key }-← och { $key }-→ (med Skift för hela grader).
page-area-paper-size = Pappersstorlek
page-area-custom = Anpassad
page-area-width = Bredd
page-area-height = Höjd
page-area-unit = Enhet
page-area-no-resolution = Bilden anger inte sin upplösning, så sidans storlek kan inte ställas in i millimeter.
page-area-together = { $count } sidor ovanpå varandra
page-area-move-hint = Dra för att flytta området
page-area-reset-help-many = Anpassa varje sida till dess identifierade sida igen
page-area-menu-help-many = Ställ in ett sidområde för alla markerade sidor, med deras skanningar visade ovanpå varandra. Klar ger det till alla.
page-area-reset = Identifiera automatiskt
page-area-done = Klar
page-area-turn-hint = Dra ett hörn med { $key } nedtryckt för att vrida
page-area-reset-help = Anpassa till den identifierade sidan igen
page-area-done-help = Spara sidområdet och sluta redigera det
page-area-cancel-help = Sluta redigera och förkasta ändringarna
page-area-unsaved-title = Spara ändringarna av sidområdet?
page-area-unsaved-detail = Sidan läses igen med det nya området.
page-area-save = Spara
page-area-discard = Förkasta ändringar
page-area-keep-editing = Fortsätt redigera
page-image-alt = Skanning av sida { $number }
image-missing-detail = Den här sidans bildfil finns inte i dokumentets sidmapp. Sidan och dess text behålls. Lägg tillbaka filen eller skanna om sidan.

## Page check

check-not-read = Sidan kontrolleras när den har lästs.
issue-dismiss = Avfärda
issue-dismiss-help = Avfärda: jag har kontrollerat det här och det är i sin ordning
issue-restore = Återställ
issue-text-at-edge = { $edge ->
    [top] Texten når ända ut till skannerns överkant, så en del av sidan är troligen avskuren. Flytta sidan och skanna igen.
    [bottom] Texten når ända ut till skannerns nederkant, så en del av sidan är troligen avskuren. Flytta sidan och skanna igen.
    [left] Texten når ända ut till skannerns vänsterkant, så en del av sidan är troligen avskuren. Flytta sidan och skanna igen.
   *[right] Texten når ända ut till skannerns högerkant, så en del av sidan är troligen avskuren. Flytta sidan och skanna igen.
}
issue-ink-at-edge = { $edge ->
    [top] Sidan kan fortsätta förbi skannerns överkant. Kontrollera att inget är avskuret och flytta sidan vid behov.
    [bottom] Sidan kan fortsätta förbi skannerns nederkant. Kontrollera att inget är avskuret och flytta sidan vid behov.
    [left] Sidan kan fortsätta förbi skannerns vänsterkant. Kontrollera att inget är avskuret och flytta sidan vid behov.
   *[right] Sidan kan fortsätta förbi skannerns högerkant. Kontrollera att inget är avskuret och flytta sidan vid behov.
}
issue-tilted = Texten lutar ungefär { $degrees }°. Vrid sidområdet så att det stämmer, eller räta upp sidan på glaset och skanna igen.
issue-blank = Sidan ser tom ut. Kontrollera att den låg med texten nedåt.
issue-no-text = Ingen text hittades på den här sidan.
issue-hard-to-read = Texten var svår att läsa, vilket är vanligt för handskrift. Kontrollera och rätta texten till höger.

## Text


## Scanning

scan-page = Skanna sida
scan-page-help = Skanna en sida och lägg till den sist
add-page = Lägg till sida
add-page-help = Skanna en sida ({ $scan }) eller importera bilder eller PDF ({ $import }), sist
scan-cancel = Avbryt
scan-cancel-help = Stoppa den pågående skanningen
scanner = Skanner
scanner-looking = Söker efter skannrar…
scanner-none = Inga skannrar hittades
scanner-none-help = Kontrollera att skannern är påslagen och ansluten.
scanner-connecting = Ansluter till skannern…
scanner-scanning = Skannar… { $percent } %
resolution = Upplösning
dpi-150 = 150 dpi (snabb)
dpi-300 = 300 dpi (rekommenderas)
dpi-600 = 600 dpi (liten eller blek skrift)
color-mode = Färg
color-gray = Gråskala
color-color = Färg

## Reading

reading-progress = Läser sidor… { $done } / { $total }
reading-waiting = { $pages ->
    [one] 1 sida väntar på det.
   *[other] { $pages } sidor väntar på det.
}
reading-download = Hämta ({ $size })
reading-downloading = Hämtar… { $percent } %

## Buttons

ok = OK
cancel = Avbryt
create = Skapa
rename = Byt namn
delete = Flytta till papperskorgen
remove = Ta bort
replace = Ersätt
rescan = Skanna igen
close = Stäng

## Errors

error-title = Något gick fel
error-on-page = Sida { $number }: { $message }
error-library = Det gick inte att läsa eller skriva biblioteksmappen.
error-no-set = Dokumentet finns inte längre.
error-no-page = Sidan finns inte längre.
error-set-exists = Det finns redan ett dokument med det här namnet.
error-save = Det gick inte att spara dokumentet.
error-scanner-busy = En skanning pågår redan.
error-no-scanner = Ingen skanner hittades. Kontrollera att skannern är påslagen och ansluten.
error-scanner-disconnected = Skannern kopplades från.
error-scanner-no-answer = Skannern svarade inte. Stäng av den och slå på den igen, eller anslut dess kabel på nytt, och försök igen.
error-scan-failed = Skanningen misslyckades: { $detail }
error-read-failed = Det gick inte att läsa sidan.
error-unsupported-language = Det här språket kan inte läsas.
error-unsupported-script = Sidan är skriven med ett skriftsystem som Scanman inte kan läsa ännu.
error-no-detection-models = Modellerna för att identifiera språket saknas. Välj i stället textens språk för dokumentet.
error-no-detection-languages = Identifiera automatiskt kräver hämtade språk. Hämta dem under Textens språk → Hantera språk…
error-download-failed = Det gick inte att hämta språkpaketet. Kontrollera internetanslutningen och försök igen.
error-image-failed = Det gick inte att ändra sidans bild.
error-details = Detaljer: { $detail }
error-ai-no-key = Lägg först till din API-nyckel: Inställningar ({ $settings }) → AI-hjälp.
error-ai-invalid-key = API-nyckeln avvisades. Kontrollera den under Inställningar → AI-hjälp.
error-ai-forbidden = API-nyckeln får inte göra det här. Kontrollera dess arbetsyta och gränser i Claude Console.
error-ai-rate-limited = Claude begränsade förfrågan på grund av för många förfrågningar. Försök igen om en stund.
error-ai-spend-limit = Utgiftsgränsen för Claude-API:et är nådd eller så är krediten slut. Kontrollera dem i Claude Console.
error-ai-overloaded = Claude är upptagen. Försök igen om ett ögonblick.
error-ai-api = Claude-API:et returnerade ett fel.
error-ai-connection = Det gick inte att nå Claude-API:et. Kontrollera internetanslutningen.
error-ai-refused = { $detail ->
    [cyber] Claude avböjde att läsa den här sidan: dess säkerhetskontroller bedömde att den handlar om cybersäkerhet.
    [bio] Claude avböjde att läsa den här sidan: dess säkerhetskontroller bedömde att den handlar om biologi.
   *[other] Claude avböjde att läsa den här sidan.
}
error-ai-too-long = Claudes svar klipptes av, eftersom sidan är för lång för att läsas på en gång.
error-ai-bad-response = Claudes svar kunde inte läsas.
error-ai-cancelled = Stoppad.
error-ai-keyring = Det gick inte att läsa nyckeln från systemets nyckelring eller spara den där.

settings-title = Inställningar
ai-assist = AI-hjälp
ai-assist-help = Förbättra med AI skickar en sidbild till Anthropics Claude, som läser den igen: bäst för handskrift och svåra sidor. Föreslå med AI i Dokumentets uppgifter skickar dokumenttexten till Claude för en beskrivning och nyckelord. Båda kräver en egen API-nyckel.
ai-key-steps = Så skaffar du en API-nyckel:
ai-key-step-1 = Logga in eller skapa ett konto i Claude Console.
ai-key-step-2 = Fyll på saldo under Billing. API:et betalas efter användning och ingår inte i ett Claude.ai-abonnemang.
ai-key-step-3 = Öppna API keys, klicka på Create key och ge nyckeln ett namn, till exempel Scanman.
ai-key-step-4 = Kopiera nyckeln (den börjar med sk-ant- och visas bara en gång), klistra in den nedan och klicka på Spara.
ai-link-console = Claude Console
ai-link-billing = Billing
ai-link-keys = API keys
ai-key = API-nyckel
ai-key-saved = Nyckeln är sparad i systemets nyckelring
ai-key-none = Ingen nyckel sparad
ai-key-save = Spara
ai-key-test = Testa nyckel
ai-key-test-help = Kontrollerar nyckeln hos Anthropic. Inget genereras, så det kostar ingenting.
ai-key-testing = Testar…
ai-key-works = Nyckeln fungerar
ai-assist-footer = Anthropics Claude-API får en sidbild bara när du klickar på Förbättra med AI, och dokumenttexten bara när du klickar på Föreslå med AI. Varje gång kostar en liten summa. Att testa nyckeln kostar ingenting.

# Improve with AI
error-ai-page-changed = Sidan ändrades medan Claude läste den. Förbättra den med AI igen.
ai-improve = Förbättra med AI
ai-improve-help = Skicka sidans bild till Claude för att läsas igen: bäst för handskrift och svåra sidor. Claudes text ersätter sidans; Ångra tar tillbaka den.
ai-improving-start = Skickar till Claude…
ai-improving = Claude läser… { $chars } tecken
ai-improving-mark = Claude läser den här sidan
ai-mark = Claude har läst den här sidan
ai-waiting = Väntar på sin tur att läsas av Claude
ai-run-progress = Förbättrar med AI: { $done } av { $total } sidor klara.
ai-run-paused = { $why ->
    [aiRateLimited] Claude begränsar användningen. Resten fortsätter av sig själv efter en paus.
    [aiConnection] Det går inte att nå Claude-API:et. Försöker snart igen.
   *[other] Claude är upptagen. Försöker snart igen.
}
ai-run-stop = Stoppa
ai-run-stop-help = Sluta läsa sidorna som är kvar. Sidor som redan har lästs behåller Claudes text.
ai-run-done = { $count ->
    [one] Claude läste en sida.
   *[other] Claude läste { $count } sidor.
}
ai-run-failed = { $count ->
    [one] En sida kunde inte läsas:
   *[other] { $count } sidor kunde inte läsas:
}
ai-run-retry = Försök igen med misslyckade
ai-cancel = Avbryt
ai-cancel-help = Stoppa Claudes läsning av den här sidan. Sidans text förblir som den är.
ai-improve-title = Du har ändrat texten på sida { $number }. Ersätta den med Claudes text?
ai-improve-detail = Det du har skrivit på den här sidan ersätts med det Claude läser från bilden. Ångra tar tillbaka det.
ai-improve-many-help = Skicka de markerade sidornas bilder till Claude för att läsas igen. Claudes text ersätter varje sidas; Ångra tar tillbaka den en sida i taget.
ai-improve-many-title = Du har ändrat texten på sidorna { $pages }. Ersätta den med Claudes text?
ai-improve-many-detail = Det du har skrivit på de här sidorna ersätts med det Claude läser från deras bilder. Ångra tar tillbaka det.
ai-undo-improve = Ångra Förbättra med AI
ai-redo-improve = Gör om Förbättra med AI
ai-suggest = Förbättra med AI

# Fill Gaps
gaps-fill = Fyll i luckor ({ $count })
gaps-fill-help = Fyll i orden som är markerade med [?], med motsvarande del av skanningen visad
gaps-title = Fyll i luckor
gaps-counter = Lucka { $number } av { $count }
gaps-all-filled = Alla luckor ifyllda
gaps-view-help = Dra eller rulla för att flytta sidan. Håll ned { $key } och rulla, eller nyp, för att zooma. Dubbelklicka för att växla mellan hela sidan och luckan.
gaps-zoom-in = Zooma in
gaps-zoom-out = Zooma ut
gaps-back = Tillbaka till luckan
gaps-whole = Hela sidan
gaps-approximate = Ungefärligt ställe
gaps-approximate-help = Stället är uppskattat utifrån skriftraderna på skanningen. Flytta och zooma för att hitta den exakta platsen.
gaps-editor-help = Texten runt luckan. [?] är markerad: skriv för att ersätta den, och rätta även andra ord vid behov.
gaps-return-help = Retur går till nästa lucka. Skift-Retur börjar en ny rad.
gaps-previous = Föregående
gaps-next = Nästa
gaps-leave = Lämna som [?]
gaps-leave-help = Behåll [?]-markeringen för den här luckan och gå till nästa
gaps-done = Klar
gaps-done-help = Spara den ifyllda texten som sidans text ({ $keys }). Avbryt förkastar alla ändringar som gjorts här.

split-help = Dra för att ändra bredden på skanningen och texten. Dubbelklicka för lika breda.

# The document text: the pages' texts, with a marker and its break toggle before each page
document-title = Dokumenttext
document-empty = Dokumenttexten är tom.
document-page-marker = — Sida { $number } —
document-markers-help = De här ”— Sida —”-raderna markerar var varje skannad sida börjar; exporterna utelämnar dem. Knappen på varje rad visar om stycket fortsätter på sidan.
break-continues = ↪ fortsätter
break-breaks = ¶ brytning
break-continues-help = Stycket fortsätter från sidan före till den här: Markdown, PDF:en av dokumenttexten och webbsidan sammanfogar det till ett stycke, och ett ord avstavat över sidan till ett ord. Klicka för att låta ett nytt stycke börja här i stället.
break-breaks-help = Ett nytt stycke börjar på den här sidan: exporterna håller det åtskilt från sidan före. Klicka för att låta stycket fortsätta över sidan i stället.
break-guessed-help = Gissat utifrån hur sidan före slutar och den här börjar, tills du ställer in det.
break-set-help = Inställt av dig; Ångra ({ $keys }) tar tillbaka det.

# The editor: Find & Replace, Markdown
find-and-replace = Sök och ersätt
text-reading = Läsning
text-correcting = Rättning
find-help = { $next } söker nästa, { $previous } föregående.
find-find = Sök
find-replace-field = Ersätt
find-next = Nästa
find-previous = Föregående
find-no-results = Inga träffar
find-invalid = Inte ett giltigt reguljärt uttryck
find-match-case = Matcha skiftläge
find-regexp = Reguljärt uttryck
find-by-word = Hela ord
find-replace = Ersätt
find-replace-all = Ersätt alla
find-replace-read-only = Den här texten är skrivskyddad.
find-current = aktuell träff
find-on-line = på rad
find-replaced-count = Ersatte { $n } träffar
find-replaced-on-line = Ersatte träffen på rad { $n }
find-go-to-line = Gå till rad
find-go = Gå
image-no-area-help = Bilden har inget område ännu. Med markören här drar du på skanningen för att markera det.
image-no-caption-help = Lägg till en bildtext: ersätt ”{ $caption }” med en kort beskrivning av bilden.
preview = Förhandsvisning
preview-help = Visa dokumenttexten så som den kommer att exporteras: rubriker, listor, tabeller och bilder. Den öppnas där texten var.
preview-failed = Det gick inte att skapa förhandsvisningen.
preview-missing-figure = Bilden har inget område ännu: markera det på skanningen i texten.
page-read-again-help = Läs sidans text från skanningen igen. Text från Claude eller som skrivits på den här sidan ersätts med det som läses.
page-read-again-title = Du har ändrat texten på sida { $number }. Ersätta den med den omlästa texten?
page-read-again-detail = Det du har skrivit på den här sidan ersätts med det som läses från skanningen.
page-read-again-many-help = Läs de markerade sidornas text från deras skanningar igen. Text från Claude eller som skrivits på dem ersätts med det som läses.
page-read-again-many-title = Du har ändrat texten på sidorna { $pages }. Ersätta den med den omlästa texten?
page-read-again-many-detail = Det du har skrivit på de här sidorna ersätts med det som läses från deras skanningar.
error-no-area = Bildområdet kunde inte ändras så (för litet, utanför sidan eller vikt över sig självt), så det förblir som det var.
error-spelling = Det gick inte att kontrollera stavningen: { $detail }
image-area-caption = Bild
image-area-add = Lägg till bildområde
image-area-add-help = Markera en bild på sidan: dra över den. Dess bildtagg hamnar i texten där bilden finns på sidan.
image-area-draw-hint = Dra över bilden för att markera dess område. Esc avbryter.
image-area-selected-hint = Dra i hörnen eller kanterna för att passa in bilden: en kant flyttas rakt in eller ut. Håll ned { $key } för att vrida området i ett hörn eller snedställa det i en kant, och Skift för att ett hörn ska fastna i rät vinkel eller i våg eller lod med sina grannar (med { $key }: vrid i halva grader). Backsteg tar bort det, Esc släpper det.
image-area-fit = Anpassa hörn
image-area-fit-help = Flytta områdets hörn till kanterna på fotot eller kortet som hittades där
image-area-fit-none = Inget foto eller kort hittades där. Området förblir som det var.
image-area-remove = Ta bort
image-area-remove-help = Ta bort bildområdet och dess bildtaggar från texterna (Backsteg)
image-area-undo-add = Ångra Lägg till bildområde
breaks-undo-join = Ångra Sammanfoga stycken över sidor
breaks-redo-join = Gör om Sammanfoga stycken över sidor
breaks-undo-keep = Ångra Behåll sidbrytningar
breaks-redo-keep = Gör om Behåll sidbrytningar
image-area-undo-change = Ångra Ändra bildområde
image-area-undo-fit = Ångra Anpassa hörn
image-area-undo-remove = Ångra Ta bort bildområde
details = Uppgifter
details-help = Dokumentets uppgifter (titel, upphovsperson, datum…), som skrivs in i exporternas metadata
details-title = Dokumentets uppgifter
details-caption = Skrivs in i exporternas metadata (filens egenskaper), inte i deras text.
details-suggest = Föreslå med AI
details-suggest-help = Be AI (Claude) föreslå en beskrivning och nyckelord, samt upphovsperson och datum där dokumentet anger dem. Språket identifieras från texten.
details-suggesting = Frågar Claude…
details-suggestion = Föreslaget av AI
details-use = Använd
details-dismiss = Avfärda
details-done = Klar
details-title-field = Titel
details-author = Upphovsperson
details-author-placeholder = Förnamn Efternamn
details-date = Datum
details-date-day = Dag
details-date-month = Månad
details-date-year = År
details-date-none = Inget datum
details-date-pick = Välj datumet i en kalender
details-date-calendar = Kalender
details-date-placeholder = 1 jan. 1950
details-date-typed-help = Skriv datumet, till exempel 14 mars 1987 eller 1987-03-14, eller välj det i kalendern.
calendar-previous-month = Föregående månad
calendar-next-month = Nästa månad
calendar-year-help = Välj året: rulla eller skriv in det
details-date-invalid = ”{ $typed }” är inget datum: skriv det till exempel som 14 mars 1987 eller 1987-03-14.
details-year-invalid = ”{ $typed }” är inget år.
details-language = Språk
details-language-other = Annat…
details-language-code-help = En språkkod (BCP 47), till exempel ”smn” för enaresamiska
details-description = Beskrivning
details-description-placeholder = En kort beskrivning av dokumentet
details-keywords = Nyckelord
details-keywords-placeholder = ämne, plats, år
details-source = Källa
details-source-placeholder = T.ex. ett arkiv eller en samling

## Spelling
spelling-no-suggestions = Inga förslag
spelling-learn = Lär in ord
spelling-ignore = Ignorera

## Edit > Undo and Redo: the typing in a text, or the application's last change
edit-undo = Ångra
edit-redo = Gör om
image-area-redo-add = Gör om Lägg till bildområde
image-area-redo-change = Gör om Ändra bildområde
image-area-redo-fit = Gör om Anpassa hörn
image-area-redo-remove = Gör om Ta bort bildområde

## Export
export = Exportera…
export-help = Exportera dokumentet: som PDF:er, Markdown, en webbsida eller ett Scanman-dokument, till en mapp
export-title = Exportera ”{ $title }”
export-location = Plats:
export-choose = Välj…
export-choose-prompt = Välj var exportens mapp ska hamna
export-folder-note = Allt hamnar i en mapp som namnges efter dokumentets titel.
export-many-title = Exportera { $count } dokument
export-many-note = Varje dokument hamnar i en egen mapp, som namnges efter dess titel.
export-many-update = ersätter en tidigare export
export-warning-of = { $title }: { $warning }
export-folder-update = Mappen ”{ $name }” finns redan, tom eller med en tidigare export: filerna i den här exporten ersätter dem med samma namn.
export-folder-numbered = En mapp som heter ”{ $taken }” finns redan med andra filer i, så exporten hamnar i en ny mapp, ”{ $name }”.
export-scans-pdf = Sökbar PDF av skanningarna
export-scans-pdf-help = De skannade sidorna som en PDF, med deras text som ett osynligt lager så att det går att söka i PDF:en och kopiera dess text.
export-text-pdf = PDF av dokumenttexten
export-text-pdf-help = Dokumenttexten satt på nytt på A4-sidor, med rubriker, bilder och tabeller, utan skanningarna.
export-markdown = Markdown
export-markdown-help = Dokumenttexten som en Markdown-fil, med bilderna i images-mappen bredvid den.
export-website = Webbsida (index.html)
export-website-help = Dokumenttexten som en webbsida som öppnas i vilken webbläsare som helst, med bilderna i images-mappen bredvid den.
export-scanman-document = Scanman-dokument
export-scanman-document-help = Hela dokumentet i en fil, med dess skanningar, texter och bildområden, så att någon annan kan fortsätta redigera det. De lägger till det i sitt Scanman med Importera dokument…
export-attention = Vissa sidor behöver åtgärdas
export-warning-image-missing = Bilden av sida { $page } saknas, så PDF:en av skanningarna utelämnar den.
export-warning-reading = Sida { $page } läses fortfarande.
export-warning-cut-off = Sida { $page } kan vara avskuren.
export-confirm = Exportera
export-exporting = Exporterar…
export-untitled = Namnlös
export-original-file = { $name } (original)
export-date = Datum: { $date }
export-source = Källa: { $source }
error-export-failed = Det gick inte att skriva exporten: { $detail }

## Settings

settings-general = Allmänt
settings-ui-language = Programmets språk
settings-ui-language-system = Systemets förval
settings-appearance = Utseende
settings-appearance-system = System
settings-appearance-light = Ljust
settings-appearance-dark = Mörkt
settings-language-packs-help = Hämta de språk som dina dokument är skrivna på, eller ta bort dem du inte längre behöver.

## Menu bar ({ $app } is the application's name)

menu-about = Om { $app }
menu-settings = Inställningar…
menu-services = Tjänster
menu-hide = Göm { $app }
menu-hide-others = Göm övriga
menu-show-all = Visa alla
menu-quit = Avsluta { $app }
menu-exit = Avsluta
menu-file = Arkiv
menu-new-set = Nytt dokument…
menu-import-document = Importera dokument…
menu-scan-page = Skanna sida
menu-import-files = Importera bilder eller PDF…
menu-export = Exportera…
menu-close-window = Stäng fönster
menu-edit = Redigera
menu-undo = Ångra
menu-redo = Gör om
menu-cut = Klipp ut
menu-copy = Kopiera
menu-paste = Klistra in
menu-select-all = Markera alla
menu-find = Sök…
menu-view = Innehåll
menu-fullscreen = Använd helskärm
menu-full-screen = Helskärm
menu-window = Fönster
menu-minimize = Minimera
menu-zoom = Zooma
menu-bring-all-to-front = Lägg alla överst
menu-help = Hjälp
menu-website = Webbplatsen för { $app }

## About

about-title = Om { $app }
about-version = Version { $version }
about-license = { $app } är fri programvara under MIT-licensen.
about-license-link = MIT-licensen
about-website = Webbplats
about-built-with = Byggt med
about-role-ocr = läser texten
about-role-images = hanterar bilder åt Tesseract
about-role-models = Tesseracts språkmodeller
about-role-detect = identifierar textens språk
about-role-typeset = sätter PDF:en av texten
about-role-pdf = skriver PDF:en av skanningarna
about-role-markdown = läser Markdown
about-role-font = typsnitt i PDF:erna
about-role-window = programmets fönster
about-role-editor = textredigeraren
about-role-ui = användargränssnittet
about-role-icons = några av knapparnas symboler
about-role-translations = översättningar
about-spelling = Stavning
about-spelling-help = Stavningen kontrolleras av ett separat program, stavningshjälpen, som hämtas med det första språkpaketet som har stavning. Den och den finska ordlistan (Voikko) är licensierade under GNU General Public License, version 2 eller senare; de andra ordlistornas licenser visas i Hantera språk. { $app } självt innehåller inget under GPL.
about-all = Alla tredjepartskomponenter ({ $count })
about-license-texts = Visa alla licenstexter

## Importing files as pages

import-files = Importera bilder eller PDF…
import-files-help = Lägg till bildfiler eller sidorna i PDF-filer som sidor i slutet av dokumentet ({ $keys }). Du kan också dra dem till sidlistan.
import-files-prompt = Välj bilder eller PDF-filer att lägga till som sidor
import-files-kind = Bilder och PDF-filer
import-progress = Importerar sidor… { $done } / { $total }
error-import-unsupported = De här filerna kan inte läggas till som sidor: { $detail }. PNG-, JPEG-, TIFF- och HEIC-bilder kan det, liksom oskadade PDF-filer utan lösenord.

## Next Unknown Word

menu-spelling = Stavning
menu-next-unknown-word = Nästa okända ord

## Updates

menu-check-updates = Sök efter uppdateringar…
settings-updates = Sök efter nya versioner automatiskt
settings-updates-help = Högst en gång om dagen frågar { $app } GitHub efter den senaste versionens nummer. Inget hämtas förrän du väljer att uppdatera.
update-checking = Söker efter en ny version…
update-none-title = { $app } är uppdaterat
update-none = Version { $version } är den senaste.
update-found-title = { $app } { $version } är tillgängligt
update-found = Du har version { $current }. { $app } hämtar den nya versionen, installerar den och startar om. Dina dokument förblir som de är.
update-install = Uppdatera
update-later = Senare
update-installing = Installerar den nya versionen. { $app } startar om alldeles strax.
update-open = Uppdatera…
update-releases = Versionens sida
error-update-check = Det gick inte att fråga GitHub om en ny version. Kontrollera internetanslutningen och försök igen.
error-update-failed = Det gick inte att installera den nya versionen, så inget har ändrats. Försök igen eller hämta den från versionens sida.
error-update-busy = Scanman skannar, importerar eller låter Claude läsa sidor. Uppdatera när det är klart.

## Dela dokument

document-file-kind = Scanman-dokument
import-document = Importera dokument
import-document-help = Lägg till ett Scanman-dokument som exporterats av någon annan eller på en annan dator
import-document-prompt = Välj ett Scanman-dokument att importera
import-document-working = Importerar dokumentet…
document-there-title = ”{ $name }” finns redan i ditt bibliotek
document-there-detail = Filen innehåller en annan version av det. Ersätt flyttar versionen i ditt bibliotek till papperskorgen och sätter den i filen på dess plats. Behåll båda lägger till den i filen som ett eget dokument.
document-there-here = I ditt bibliotek: ändrat { $date }
document-there-file = I filen: ändrat { $date }
keep-both = Behåll båda
error-document-file = Den här filen kan inte importeras: den är inte ett Scanman-dokument, eller så är den skadad. Be om att få det exporterat igen.
error-document-newer = Det här dokumentet har exporterats från en nyare version av Scanman. Uppdatera Scanman och importera det igen.
