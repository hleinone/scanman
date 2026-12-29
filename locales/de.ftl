# Die Benutzeroberfläche von Scanman auf Deutsch. Fehlende Texte werden auf Englisch gezeigt.
# Immer "Anwendung", nie "App". Die Nutzer werden gesiezt.

## Documents

sets-title = Dokumente
set-new = Neues Dokument
set-new-help = Ein neues Dokument erstellen
set-new-title = Neues Dokument
set-untitled = Unbenanntes Dokument
set-name = Name
set-rename = Umbenennen …
set-more = Umbenennen oder löschen
sets-selected = { $count } Dokumente ausgewählt
set-rename-title = Dokument umbenennen
set-delete = Dokument löschen …
set-delete-title = Das Dokument { $name } in den Papierkorb legen?
set-delete-detail = Sein Ordner mit den Scans und ihren Texten kommt in den Papierkorb, wo Sie ihn noch zurückholen können.
set-delete-many = { $count } Dokumente löschen …
set-delete-many-title = { $count } Dokumente in den Papierkorb legen?
set-delete-many-detail = Ihre Ordner mit den Scans und ihren Texten kommen in den Papierkorb, wo Sie sie noch zurückholen können.
set-menu-one-document = Wirkt jeweils auf ein Dokument
set-export-many-help = Die ausgewählten Dokumente zusammen exportieren, jedes in einen eigenen Ordner
set-export-left-out = { $count ->
    [one] Eines der ausgewählten Dokumente hat keine Seiten und wird daher ausgelassen.
   *[other] { $count } der ausgewählten Dokumente haben keine Seiten und werden daher ausgelassen.
}
set-export-many-none = Keines der ausgewählten Dokumente hat schon Seiten zum Exportieren
set-pages = { $count ->
    [one] 1 Seite
   *[other] { $count } Seiten
}
no-sets = Keine Dokumente
no-sets-help = Jedes Dokument ist ein eigener Ordner für seine gescannten Seiten.
no-set-selected = Wählen Sie ein Dokument aus
no-set-selected-help = Wählen Sie links ein Dokument aus oder erstellen Sie ein neues.

## Languages

text-language = Textsprache
text-language-help = Die Sprache, in der die Seiten geschrieben sind. Die Texterkennung verwendet sie.
language-detect = Automatisch erkennen
language-detect-among = Wählt aus: { $languages }
language-detect-none = Automatisch erkennen braucht mindestens zwei geladene Sprachen.
download-failed = Laden fehlgeschlagen
retry = Erneut versuchen
reading-downloading-language = { $language } wird geladen … { $percent } %
reading-download-failed = Das Laden von { $language } ist fehlgeschlagen. Prüfen Sie die Internetverbindung.
manage-languages = Sprachen verwalten …
languages-title = Sprachpakete
languages-help = Ein Sprachpaket enthält, was Scanman braucht, um eine Sprache zu lesen, zu erkennen und ihre Rechtschreibung zu prüfen. Nur geladene Sprachen können für ein Dokument gewählt werden, und Automatisch erkennen wählt unter ihnen aus.
language-downloaded = Geladen
language-spelling = Rechtschreibung: { $licence }
licence-and = und
licence-or = oder
language-spelling-missing = Rechtschreibung nicht geladen
languages-spelling-help = Jedes Rechtschreibwörterbuch hat seine eigene Lizenz, die unter der Sprache genannt ist. Der Rechtschreibhelfer (GPL-2.0-or-later) wird mit dem ersten geladen.
languages-download = { $count ->
    [one] 1 Sprache laden ({ $size })
   *[other] { $count } Sprachen laden ({ $size })
}
languages-download-none = Laden
language-missing = { $language } (nicht geladen)
language-pack-missing = Das Sprachpaket { $language } ist nicht geladen, daher werden die Seiten nicht gelesen.
language-none = Laden Sie zuerst ein Sprachpaket.
reading-pack-missing = Die Seiten warten auf das Sprachpaket { $language }.

## Pages

page-number = Seite { $number }
no-pages = Noch keine Seiten
no-pages-help = Legen Sie eine Seite mit der Schrift nach unten in die Ecke des Scanners, klicken Sie dann auf Seite hinzufügen und wählen Sie Seite scannen, oder importieren Sie Bilder oder eine PDF-Datei. Sie können Dateien auch hierher ziehen.
drag-help = Ziehen Sie die Seiten, um ihre Reihenfolge zu ändern.
no-page-selected = Keine Seite ausgewählt
no-page-selected-help = Wählen Sie eine Seite aus, um den Scan, das Prüfergebnis und den Text zu sehen.
status-not-read = Noch nicht gelesen
status-reading = Wird gelesen …
status-waiting = Wartet auf das Sprachpaket { $language }
status-ok = Keine Probleme gefunden
status-warning = Diese Seite prüfen
status-error = Die Seite ist möglicherweise abgeschnitten
status-image-missing = Die Bilddatei fehlt

page-read-again = Erneut lesen
page-rotate-left = Nach links drehen
page-rotate-right = Nach rechts drehen
page-rotate = Drehen
page-rotate-many-help = Dreht jede der ausgewählten Seiten um eine Vierteldrehung
page-rescan-help = Diese Seite an ihrer Stelle erneut scannen
page-rescan-no-scanner = Kein Scanner ist bereit. Prüfen Sie, ob er eingeschaltet und verbunden ist.
page-menu-one-page = Wirkt jeweils auf eine Seite
page-rescan = Erneut scannen
page-remove = Seite entfernen
page-move-first = An den Anfang
page-move-last = An das Ende
page-remove-title = Seite { $number } entfernen?
page-remove-detail = Ihr Bild kommt in den Papierkorb, und ihr Text wird aus dem Dokument entfernt.
page-remove-many = { $count } Seiten entfernen
page-remove-many-title = { $count } Seiten entfernen?
page-remove-many-detail = Ihre Bilder kommen in den Papierkorb, und ihre Texte werden aus dem Dokument entfernt.
page-rescan-title = Sie haben den Text von Seite { $number } geändert. Trotzdem erneut scannen?
page-rescan-detail = Der neue Scan wird von Grund auf gelesen, daher wird ersetzt, was Sie auf dieser Seite geschrieben haben.

## Scan view

fit-page = Ganze Seite
fit-width = Breite anpassen
scan-view-help = Ziehen oder scrollen Sie, um den Scan zu bewegen. Halten Sie { $key } gedrückt und scrollen Sie, oder ziehen Sie mit zwei Fingern auf und zu, um zu zoomen.
page-area = Seitenbereich
page-area-paper = An den Papierrand angepasst.
page-area-text = An den Text angepasst; prüfen Sie die Ränder.
page-area-hand = Von Hand festgelegt.
page-area-whole = Nichts zum Anpassen gefunden: der ganze Scan.
page-area-not-yet = Wird angepasst, wenn die Seite gelesen ist.
page-area-angle = Winkel
page-area-angle-help = Den Bereich drehen: Ziehen Sie eine Ecke bei gedrückter Taste { $key }, geben Sie die Grad ein oder drücken Sie { $key }-← und { $key }-→ (mit Umschalt für ganze Grad).
page-area-paper-size = Papierformat
page-area-custom = Eigenes
page-area-width = Breite
page-area-height = Höhe
page-area-unit = Einheit
page-area-no-resolution = Das Bild gibt seine Auflösung nicht an, daher kann die Größe der Seite nicht in Millimetern festgelegt werden.
page-area-together = { $count } Seiten übereinander
page-area-move-hint = Ziehen, um den Bereich zu bewegen
page-area-reset-help-many = Jede Seite wieder an ihre erkannte Seite anpassen
page-area-menu-help-many = Einen Seitenbereich für alle ausgewählten Seiten festlegen, ihre Scans übereinander gezeigt. Fertig gibt ihn allen.
page-area-reset = Automatisch erkennen
page-area-done = Fertig
page-area-turn-hint = Eine Ecke bei gedrückter Taste { $key } ziehen, um zu drehen
page-area-reset-help = Wieder an die erkannte Seite anpassen
page-area-done-help = Seitenbereich sichern und Bearbeiten beenden
page-area-cancel-help = Bearbeiten beenden und die Änderungen verwerfen
page-area-unsaved-title = Änderungen am Seitenbereich sichern?
page-area-unsaved-detail = Die Seite wird mit dem neuen Bereich erneut gelesen.
page-area-save = Sichern
page-area-discard = Änderungen verwerfen
page-area-keep-editing = Weiter bearbeiten
page-image-alt = Scan von Seite { $number }
image-missing-detail = Die Bilddatei dieser Seite ist nicht im Seitenordner des Dokuments. Die Seite und ihr Text bleiben erhalten. Legen Sie die Datei zurück oder scannen Sie die Seite erneut.

## Page check

check-not-read = Die Seite wird geprüft, sobald sie gelesen ist.
issue-dismiss = Verwerfen
issue-dismiss-help = Verwerfen: Ich habe das geprüft, es ist in Ordnung
issue-restore = Wiederherstellen
issue-text-at-edge = { $edge ->
    [top] Der Text reicht bis an den oberen Rand des Scanners, daher ist ein Teil der Seite wahrscheinlich abgeschnitten. Verschieben Sie die Seite und scannen Sie erneut.
    [bottom] Der Text reicht bis an den unteren Rand des Scanners, daher ist ein Teil der Seite wahrscheinlich abgeschnitten. Verschieben Sie die Seite und scannen Sie erneut.
    [left] Der Text reicht bis an den linken Rand des Scanners, daher ist ein Teil der Seite wahrscheinlich abgeschnitten. Verschieben Sie die Seite und scannen Sie erneut.
   *[right] Der Text reicht bis an den rechten Rand des Scanners, daher ist ein Teil der Seite wahrscheinlich abgeschnitten. Verschieben Sie die Seite und scannen Sie erneut.
}
issue-ink-at-edge = { $edge ->
    [top] Die Seite geht möglicherweise über den oberen Rand des Scanners hinaus. Prüfen Sie, ob nichts abgeschnitten ist, und verschieben Sie die Seite bei Bedarf.
    [bottom] Die Seite geht möglicherweise über den unteren Rand des Scanners hinaus. Prüfen Sie, ob nichts abgeschnitten ist, und verschieben Sie die Seite bei Bedarf.
    [left] Die Seite geht möglicherweise über den linken Rand des Scanners hinaus. Prüfen Sie, ob nichts abgeschnitten ist, und verschieben Sie die Seite bei Bedarf.
   *[right] Die Seite geht möglicherweise über den rechten Rand des Scanners hinaus. Prüfen Sie, ob nichts abgeschnitten ist, und verschieben Sie die Seite bei Bedarf.
}
issue-tilted = Der Text ist um etwa { $degrees }° geneigt. Drehen Sie den Seitenbereich passend dazu, oder richten Sie die Seite auf dem Glas gerade aus und scannen Sie erneut.
issue-blank = Die Seite scheint leer zu sein. Prüfen Sie, ob sie mit der Schrift nach unten aufgelegt wurde.
issue-no-text = Auf dieser Seite wurde kein Text gefunden.
issue-hard-to-read = Der Text war schwer zu lesen, was bei Handschrift häufig ist. Prüfen und korrigieren Sie den Text rechts.

## Text


## Scanning

scan-page = Seite scannen
scan-page-help = Eine Seite scannen und am Ende hinzufügen
add-page = Seite hinzufügen
add-page-help = Eine Seite scannen ({ $scan }) oder Bilder oder PDF importieren ({ $import }), am Ende
scan-cancel = Abbrechen
scan-cancel-help = Den laufenden Scan anhalten
scanner = Scanner
scanner-looking = Scanner werden gesucht …
scanner-none = Keine Scanner gefunden
scanner-none-help = Prüfen Sie, ob der Scanner eingeschaltet und verbunden ist.
scanner-connecting = Verbindung zum Scanner wird hergestellt …
scanner-scanning = Wird gescannt … { $percent } %
resolution = Auflösung
dpi-150 = 150 dpi (schnell)
dpi-300 = 300 dpi (empfohlen)
dpi-600 = 600 dpi (kleine oder blasse Schrift)
color-mode = Farbe
color-gray = Graustufen
color-color = Farbe

## Reading

reading-progress = Seiten werden gelesen … { $done } / { $total }
reading-waiting = { $pages ->
    [one] 1 Seite wartet darauf.
   *[other] { $pages } Seiten warten darauf.
}
reading-download = Laden ({ $size })
reading-downloading = Wird geladen … { $percent } %

## Buttons

ok = OK
cancel = Abbrechen
create = Erstellen
rename = Umbenennen
delete = In den Papierkorb legen
remove = Entfernen
replace = Ersetzen
rescan = Erneut scannen
close = Schließen

## Errors

error-title = Etwas ist schiefgegangen
error-on-page = Seite { $number }: { $message }
error-library = Der Bibliotheksordner konnte nicht gelesen oder beschrieben werden.
error-no-set = Das Dokument ist nicht mehr da.
error-no-page = Die Seite ist nicht mehr da.
error-set-exists = Ein Dokument mit diesem Namen existiert bereits.
error-save = Das Dokument konnte nicht gesichert werden.
error-scanner-busy = Es läuft bereits ein Scanvorgang.
error-no-scanner = Kein Scanner gefunden. Prüfen Sie, ob der Scanner eingeschaltet und verbunden ist.
error-scanner-disconnected = Die Verbindung zum Scanner wurde getrennt.
error-scanner-no-answer = Der Scanner hat nicht geantwortet. Schalten Sie ihn aus und wieder ein oder schließen Sie sein Kabel neu an, und versuchen Sie es erneut.
error-scan-failed = Der Scan ist fehlgeschlagen: { $detail }
error-read-failed = Die Seite konnte nicht gelesen werden.
error-unsupported-language = Diese Sprache kann nicht gelesen werden.
error-unsupported-script = Die Seite ist in einer Schrift, die Scanman noch nicht lesen kann.
error-no-detection-models = Die Modelle zum Erkennen der Sprache fehlen. Wählen Sie stattdessen die Textsprache für das Dokument.
error-no-detection-languages = Automatisch erkennen braucht geladene Sprachen. Laden Sie sie unter Textsprache → Sprachen verwalten …
error-download-failed = Das Sprachpaket konnte nicht geladen werden. Prüfen Sie die Internetverbindung und versuchen Sie es erneut.
error-image-failed = Das Seitenbild konnte nicht geändert werden.
error-details = Details: { $detail }
error-ai-no-key = Fügen Sie zuerst Ihren API-Schlüssel hinzu: Einstellungen ({ $settings }) → KI-Hilfe.
error-ai-invalid-key = Der API-Schlüssel wurde abgelehnt. Prüfen Sie ihn unter Einstellungen → KI-Hilfe.
error-ai-forbidden = Der API-Schlüssel darf das nicht. Prüfen Sie seinen Workspace und seine Limits in der Claude Console.
error-ai-rate-limited = Claude hat die Anfrage wegen zu vieler Anfragen begrenzt. Versuchen Sie es gleich noch einmal.
error-ai-spend-limit = Das Ausgabenlimit der Claude-API ist erreicht oder das Guthaben aufgebraucht. Prüfen Sie beides in der Claude Console.
error-ai-overloaded = Claude ist ausgelastet. Versuchen Sie es gleich noch einmal.
error-ai-api = Die Claude-API hat einen Fehler gemeldet.
error-ai-connection = Die Claude-API war nicht erreichbar. Prüfen Sie die Internetverbindung.
error-ai-refused = { $detail ->
    [cyber] Claude hat das Lesen dieser Seite abgelehnt: Seine Sicherheitsprüfung hielt sie für ein Thema der Cybersicherheit.
    [bio] Claude hat das Lesen dieser Seite abgelehnt: Seine Sicherheitsprüfung hielt sie für ein Thema der Biologie.
   *[other] Claude hat das Lesen dieser Seite abgelehnt.
}
error-ai-too-long = Die Antwort von Claude wurde abgeschnitten, da die Seite zu lang ist, um sie in einem Zug zu lesen.
error-ai-bad-response = Die Antwort von Claude konnte nicht gelesen werden.
error-ai-cancelled = Angehalten.
error-ai-keyring = Der Schlüssel konnte nicht aus dem Schlüsselbund des Systems gelesen oder darin gesichert werden.

settings-title = Einstellungen
ai-assist = KI-Hilfe
ai-assist-help = Mit KI verbessern sendet ein Seitenbild an Claude von Anthropic, das die Seite erneut liest: am besten für Handschrift und schwierige Seiten. Mit KI vorschlagen in den Angaben zum Dokument sendet den Dokumenttext an Claude, um eine Beschreibung und Schlagwörter zu erhalten. Für beides brauchen Sie Ihren eigenen API-Schlüssel.
ai-key-steps = So erhalten Sie einen API-Schlüssel:
ai-key-step-1 = Melden Sie sich in der Claude Console an oder erstellen Sie dort ein Konto.
ai-key-step-2 = Laden Sie unter Billing Guthaben auf. Die API wird nach Nutzung abgerechnet und ist nicht in einem Claude.ai-Abonnement enthalten.
ai-key-step-3 = Öffnen Sie API keys, klicken Sie auf Create key und geben Sie dem Schlüssel einen Namen, zum Beispiel Scanman.
ai-key-step-4 = Kopieren Sie den Schlüssel (er beginnt mit sk-ant- und wird nur einmal angezeigt), fügen Sie ihn unten ein und klicken Sie auf Sichern.
ai-link-console = Claude Console
ai-link-billing = Billing
ai-link-keys = API keys
ai-key = API-Schlüssel
ai-key-saved = Schlüssel im Schlüsselbund des Systems gesichert
ai-key-none = Kein Schlüssel gesichert
ai-key-save = Sichern
ai-key-test = Schlüssel testen
ai-key-test-help = Prüft den Schlüssel bei Anthropic. Es wird nichts erzeugt, daher kostet es nichts.
ai-key-testing = Wird getestet …
ai-key-works = Schlüssel funktioniert
ai-assist-footer = Die Claude-API von Anthropic erhält ein Seitenbild nur, wenn Sie auf Mit KI verbessern klicken, und den Dokumenttext nur, wenn Sie auf Mit KI vorschlagen klicken. Beides kostet einen kleinen Betrag. Das Testen des Schlüssels kostet nichts.

# Improve with AI
error-ai-page-changed = Die Seite hat sich geändert, während Claude sie gelesen hat. Verbessern Sie sie erneut mit KI.
ai-improve = Mit KI verbessern
ai-improve-help = Das Bild der Seite an Claude senden, um sie erneut zu lesen: am besten für Handschrift und schwierige Seiten. Der Text von Claude ersetzt den der Seite; Widerrufen holt ihn zurück.
ai-improving-start = Wird an Claude gesendet …
ai-improving = Claude liest … { $chars } Zeichen
ai-improving-mark = Claude liest diese Seite
ai-mark = Claude hat diese Seite gelesen
ai-waiting = Wartet darauf, von Claude gelesen zu werden
ai-run-progress = Mit KI verbessern: { $done } von { $total } Seiten fertig.
ai-run-paused = { $why ->
    [aiRateLimited] Claude begrenzt die Nutzung. Der Rest geht nach einer Pause von selbst weiter.
    [aiConnection] Die Claude-API ist nicht erreichbar. Gleich wird es erneut versucht.
   *[other] Claude ist ausgelastet. Gleich wird es erneut versucht.
}
ai-run-stop = Stoppen
ai-run-stop-help = Das Lesen der übrigen Seiten stoppen. Bereits gelesene Seiten behalten den Text von Claude.
ai-run-done = { $count ->
    [one] Claude hat eine Seite gelesen.
   *[other] Claude hat { $count } Seiten gelesen.
}
ai-run-failed = { $count ->
    [one] Eine Seite konnte nicht gelesen werden:
   *[other] { $count } Seiten konnten nicht gelesen werden:
}
ai-run-retry = Fehlgeschlagene erneut versuchen
ai-cancel = Abbrechen
ai-cancel-help = Claude beim Lesen dieser Seite anhalten. Der Text der Seite bleibt, wie er ist.
ai-improve-title = Sie haben den Text von Seite { $number } geändert. Durch den Text von Claude ersetzen?
ai-improve-detail = Was Sie auf dieser Seite geschrieben haben, wird durch das ersetzt, was Claude aus dem Bild liest. Widerrufen holt es zurück.
ai-improve-many-help = Die Bilder der ausgewählten Seiten an Claude senden, um sie erneut zu lesen. Der Text von Claude ersetzt den jeder Seite; Widerrufen holt ihn Seite für Seite zurück.
ai-improve-many-title = Sie haben den Text der Seiten { $pages } geändert. Durch den Text von Claude ersetzen?
ai-improve-many-detail = Was Sie auf diesen Seiten geschrieben haben, wird durch das ersetzt, was Claude aus ihren Bildern liest. Widerrufen holt es zurück.
ai-undo-improve = Mit KI verbessern widerrufen
ai-redo-improve = Mit KI verbessern wiederholen
ai-suggest = Mit KI verbessern

# Fill Gaps
gaps-fill = Lücken füllen ({ $count })
gaps-fill-help = Die mit [?] markierten Wörter ergänzen, mit dem passenden Ausschnitt des Scans daneben
gaps-title = Lücken füllen
gaps-counter = Lücke { $number } von { $count }
gaps-all-filled = Alle Lücken gefüllt
gaps-view-help = Ziehen oder scrollen Sie, um die Seite zu bewegen. Halten Sie { $key } gedrückt und scrollen Sie, oder ziehen Sie mit zwei Fingern auf und zu, um zu zoomen. Doppelklicken Sie, um zwischen der ganzen Seite und der Lücke zu wechseln.
gaps-zoom-in = Vergrößern
gaps-zoom-out = Verkleinern
gaps-back = Zurück zur Lücke
gaps-whole = Ganze Seite
gaps-approximate = Ungefähre Stelle
gaps-approximate-help = Die Stelle ist anhand der Schriftzeilen im Scan geschätzt. Verschieben und zoomen Sie, um die genaue Stelle zu finden.
gaps-editor-help = Text um die Lücke. Das [?] ist ausgewählt: Tippen Sie, um es zu ersetzen, und korrigieren Sie bei Bedarf auch andere Wörter.
gaps-return-help = Der Zeilenschalter geht zur nächsten Lücke. Umschalt-Zeilenschalter beginnt eine neue Zeile.
gaps-previous = Zurück
gaps-next = Weiter
gaps-leave = Als [?] lassen
gaps-leave-help = Die [?]-Markierung für diese Lücke behalten und zur nächsten gehen
gaps-done = Fertig
gaps-done-help = Den ergänzten Text als Text der Seite sichern ({ $keys }). Abbrechen verwirft alle hier gemachten Änderungen.

split-help = Ziehen, um die Breiten von Scan und Text zu ändern. Doppelklicken für gleiche Breiten.

# The document text: the pages' texts, with a marker and its break toggle before each page
document-title = Dokumenttext
document-empty = Der Dokumenttext ist leer.
document-page-marker = — Seite { $number } —
document-markers-help = Diese „— Seite —“-Zeilen markieren, wo jede gescannte Seite beginnt; die Exporte lassen sie weg. Die Taste auf jeder zeigt, ob der Absatz auf der Seite weitergeht.
break-continues = ↪ geht weiter
break-breaks = ¶ Umbruch
break-continues-help = Der Absatz geht von der vorherigen Seite auf dieser weiter: Markdown, das PDF aus dem Dokumenttext und die Webseite verbinden ihn zu einem Absatz und ein über die Seite getrenntes Wort zu einem Wort. Klicken Sie, damit hier stattdessen ein neuer Absatz beginnt.
break-breaks-help = Auf dieser Seite beginnt ein neuer Absatz: Die Exporte halten ihn von der vorherigen Seite getrennt. Klicken Sie, damit der Absatz stattdessen über die Seite hinweg weitergeht.
break-guessed-help = Geschätzt danach, wie die vorherige Seite endet und diese beginnt, bis Sie es festlegen.
break-set-help = Von Ihnen festgelegt; Widerrufen ({ $keys }) nimmt es zurück.

# The editor: Find & Replace, Markdown
find-and-replace = Suchen und ersetzen
text-reading = Lesen
text-correcting = Korrigieren
find-help = { $next } sucht den nächsten Treffer, { $previous } den vorherigen.
find-find = Suchen
find-replace-field = Ersetzen
find-next = Weiter
find-previous = Zurück
find-no-results = Keine Treffer
find-invalid = Kein gültiger regulärer Ausdruck
find-match-case = Groß-/Kleinschreibung beachten
find-regexp = Regulärer Ausdruck
find-by-word = Ganze Wörter
find-replace = Ersetzen
find-replace-all = Alle ersetzen
find-replace-read-only = Dieser Text ist schreibgeschützt.
find-current = aktueller Treffer
find-on-line = in Zeile
find-replaced-count = { $n } Treffer ersetzt
find-replaced-on-line = Den Treffer in Zeile { $n } ersetzt
find-go-to-line = Gehe zu Zeile
find-go = Los
image-no-area-help = Dieses Bild hat noch keinen Bereich. Ziehen Sie, während die Einfügemarke hier steht, auf dem Scan, um ihn zu markieren.
image-no-caption-help = Fügen Sie eine Bildunterschrift hinzu: Ersetzen Sie „{ $caption }“ durch eine kurze Beschreibung des Bildes.
preview = Vorschau
preview-help = Den Dokumenttext so zeigen, wie er exportiert wird: Überschriften, Listen, Tabellen und Bilder. Die Vorschau öffnet sich an der Stelle des Textes.
preview-failed = Die Vorschau konnte nicht erstellt werden.
preview-missing-figure = Dieses Bild hat noch keinen Bereich: Markieren Sie ihn im Text auf dem Scan.
page-read-again-help = Den Text der Seite erneut aus dem Scan lesen. Text von Claude oder auf dieser Seite Geschriebenes wird durch das Gelesene ersetzt.
page-read-again-title = Sie haben den Text von Seite { $number } geändert. Durch den erneut gelesenen Text ersetzen?
page-read-again-detail = Was Sie auf dieser Seite geschrieben haben, wird durch das ersetzt, was aus dem Scan gelesen wird.
page-read-again-many-help = Den Text der ausgewählten Seiten erneut aus ihren Scans lesen. Text von Claude oder auf ihnen Geschriebenes wird durch das Gelesene ersetzt.
page-read-again-many-title = Sie haben den Text der Seiten { $pages } geändert. Durch den erneut gelesenen Text ersetzen?
page-read-again-many-detail = Was Sie auf diesen Seiten geschrieben haben, wird durch das ersetzt, was aus ihren Scans gelesen wird.
error-no-area = Der Bildbereich konnte so nicht geändert werden (zu klein, außerhalb der Seite oder in sich verdreht), daher bleibt er, wie er war.
error-spelling = Die Rechtschreibung konnte nicht geprüft werden: { $detail }
image-area-caption = Bild
image-area-add = Bildbereich hinzufügen
image-area-add-help = Ein Bild auf der Seite markieren: Ziehen Sie darüber. Sein Bild-Tag kommt an der Stelle in den Text, an der es auf der Seite steht.
image-area-draw-hint = Ziehen Sie über das Bild, um seinen Bereich zu markieren. Esc bricht ab.
image-area-selected-hint = Ziehen Sie die Ecken oder Kanten, um das Bild einzupassen: Eine Kante bewegt sich gerade nach innen oder außen. Halten Sie { $key } gedrückt, um an einer Ecke zu drehen oder an einer Kante zu scheren, und Umschalt, damit eine Ecke im rechten Winkel oder waagerecht bzw. senkrecht zu ihren Nachbarn einrastet (mit { $key }: in halben Grad drehen). Die Löschtaste entfernt ihn, Esc lässt ihn los.
image-area-fit = Ecken anpassen
image-area-fit-help = Die Ecken des Bereichs auf die Ränder des dort gefundenen Fotos oder der Karte legen
image-area-fit-none = Dort wurde kein Foto und keine Karte gefunden. Der Bereich bleibt, wie er war.
image-area-remove = Entfernen
image-area-remove-help = Den Bildbereich und seine Bild-Tags aus den Texten entfernen (Löschtaste)
image-area-undo-add = Bildbereich hinzufügen widerrufen
breaks-undo-join = Absätze über Seiten hinweg verbinden widerrufen
breaks-redo-join = Absätze über Seiten hinweg verbinden wiederholen
breaks-undo-keep = Seitenumbrüche beibehalten widerrufen
breaks-redo-keep = Seitenumbrüche beibehalten wiederholen
image-area-undo-change = Bildbereich ändern widerrufen
image-area-undo-fit = Ecken anpassen widerrufen
image-area-undo-remove = Bildbereich entfernen widerrufen
details = Angaben
details-help = Die Angaben zum Dokument (Titel, Autor:in, Datum …), die in die Metadaten der Exporte geschrieben werden
details-title = Angaben zum Dokument
details-caption = Wird in die Metadaten der Exporte (Dateieigenschaften) geschrieben, nicht in ihren Text.
details-suggest = Mit KI vorschlagen
details-suggest-help = Die KI (Claude) eine Beschreibung und Schlagwörter vorschlagen lassen, dazu Autor:in und Datum, wo das Dokument sie nennt. Die Sprache wird aus dem Text erkannt.
details-suggesting = Claude wird gefragt …
details-suggestion = Von der KI vorgeschlagen
details-use = Übernehmen
details-dismiss = Verwerfen
details-done = Fertig
details-title-field = Titel
details-author = Autor:in
details-author-placeholder = Vorname Nachname
details-date = Datum
details-date-day = Tag
details-date-month = Monat
details-date-year = Jahr
details-date-none = Kein Datum
details-date-pick = Das Datum aus einem Kalender wählen
details-date-calendar = Kalender
details-date-placeholder = 1.1.1950
details-date-typed-help = Geben Sie das Datum ein, zum Beispiel 14.3.1987 oder 14. März 1987, oder wählen Sie es im Kalender aus.
calendar-previous-month = Vorheriger Monat
calendar-next-month = Nächster Monat
calendar-year-help = Das Jahr wählen: scrollen oder eintippen
details-date-invalid = „{ $typed }“ ist kein Datum: Schreiben Sie es zum Beispiel als 14.3.1987 oder 14. März 1987.
details-year-invalid = „{ $typed }“ ist keine Jahreszahl.
details-language = Sprache
details-language-other = Andere …
details-language-code-help = Ein Sprachcode (BCP 47), zum Beispiel „smn“ für Inarisamisch
details-description = Beschreibung
details-description-placeholder = Eine kurze Beschreibung des Dokuments
details-keywords = Schlagwörter
details-keywords-placeholder = Thema, Ort, Jahr
details-source = Quelle
details-source-placeholder = Z. B. ein Archiv oder eine Sammlung

## Spelling
spelling-no-suggestions = Keine Vorschläge
spelling-learn = Wort lernen
spelling-ignore = Ignorieren

## Edit > Undo and Redo: the typing in a text, or the application's last change
edit-undo = Widerrufen
edit-redo = Wiederholen
image-area-redo-add = Bildbereich hinzufügen wiederholen
image-area-redo-change = Bildbereich ändern wiederholen
image-area-redo-fit = Ecken anpassen wiederholen
image-area-redo-remove = Bildbereich entfernen wiederholen

## Export
export = Exportieren …
export-help = Das Dokument exportieren: als PDFs, Markdown, Webseite oder Scanman-Dokument, in einen Ordner
export-title = „{ $title }“ exportieren
export-location = Ort:
export-choose = Auswählen …
export-choose-prompt = Wählen Sie, wohin der Ordner des Exports kommt
export-folder-note = Alles kommt in einen Ordner, der nach dem Titel des Dokuments benannt ist.
export-many-title = { $count } Dokumente exportieren
export-many-note = Jedes Dokument kommt in einen eigenen Ordner, der nach seinem Titel benannt ist.
export-many-update = ersetzt einen früheren Export
export-warning-of = { $title }: { $warning }
export-folder-update = Der Ordner „{ $name }“ ist schon da, leer oder mit einem früheren Export: Die Dateien dieses Exports ersetzen die gleichnamigen.
export-folder-numbered = Ein Ordner namens „{ $taken }“ ist schon da und enthält andere Dateien, daher kommt der Export in einen neuen Ordner, „{ $name }“.
export-scans-pdf = Durchsuchbares PDF der Scans
export-scans-pdf-help = Die gescannten Seiten als PDF, mit ihrem Text als unsichtbarer Ebene, sodass sich das PDF durchsuchen und sein Text kopieren lässt.
export-text-pdf = PDF aus dem Dokumenttext
export-text-pdf-help = Der Dokumenttext neu gesetzt auf A4-Seiten, mit Überschriften, Bildern und Tabellen, ohne die Scans.
export-markdown = Markdown
export-markdown-help = Der Dokumenttext als Markdown-Datei, mit seinen Bildern im Ordner „images“ daneben.
export-website = Webseite (index.html)
export-website-help = Der Dokumenttext als Webseite, die sich in jedem Browser öffnen lässt, mit seinen Bildern im Ordner „images“ daneben.
export-scanman-document = Scanman-Dokument
export-scanman-document-help = Das ganze Dokument in einer Datei, mit seinen Scans, Texten und Bildbereichen, damit jemand anderes es weiterbearbeiten kann. In dessen Scanman kommt es mit „Dokument importieren …“.
export-attention = Einige Seiten erfordern Aufmerksamkeit
export-warning-image-missing = Das Bild von Seite { $page } fehlt, daher lässt das PDF der Scans sie aus.
export-warning-reading = Seite { $page } wird noch gelesen.
export-warning-cut-off = Seite { $page } ist möglicherweise abgeschnitten.
export-confirm = Exportieren
export-exporting = Wird exportiert …
export-untitled = Ohne Titel
export-original-file = { $name } (Original)
export-date = Datum: { $date }
export-source = Quelle: { $source }
error-export-failed = Der Export konnte nicht geschrieben werden: { $detail }

## Settings

settings-general = Allgemein
settings-ui-language = Sprache der Anwendung
settings-ui-language-system = Systemstandard
settings-appearance = Erscheinungsbild
settings-appearance-system = System
settings-appearance-light = Hell
settings-appearance-dark = Dunkel
settings-language-packs-help = Laden Sie die Sprachen, in denen Ihre Dokumente geschrieben sind, oder entfernen Sie solche, die Sie nicht mehr brauchen.

## Menu bar ({ $app } is the application's name)

menu-about = Über { $app }
menu-settings = Einstellungen …
menu-services = Dienste
menu-hide = { $app } ausblenden
menu-hide-others = Andere ausblenden
menu-show-all = Alle einblenden
menu-quit = { $app } beenden
menu-exit = Beenden
menu-file = Ablage
menu-new-set = Neues Dokument …
menu-import-document = Dokument importieren …
menu-scan-page = Seite scannen
menu-import-files = Bilder oder PDF importieren …
menu-export = Exportieren …
menu-close-window = Fenster schließen
menu-edit = Bearbeiten
menu-undo = Widerrufen
menu-redo = Wiederholen
menu-cut = Ausschneiden
menu-copy = Kopieren
menu-paste = Einsetzen
menu-select-all = Alles auswählen
menu-find = Suchen …
menu-view = Darstellung
menu-fullscreen = Vollbildmodus aktivieren
menu-full-screen = Vollbild
menu-window = Fenster
menu-minimize = Im Dock ablegen
menu-zoom = Zoomen
menu-bring-all-to-front = Alle nach vorne bringen
menu-help = Hilfe
menu-website = Website von { $app }

## About

about-title = Über { $app }
about-version = Version { $version }
about-license = { $app } ist freie Software unter der MIT-Lizenz.
about-license-link = MIT-Lizenz
about-website = Website
about-built-with = Erstellt mit
about-role-ocr = liest den Text
about-role-images = verarbeitet Bilder für Tesseract
about-role-models = Sprachmodelle von Tesseract
about-role-detect = erkennt die Sprache des Textes
about-role-typeset = setzt das PDF des Textes
about-role-pdf = schreibt das PDF der Scans
about-role-markdown = liest Markdown
about-role-font = Schrift in den PDFs
about-role-window = das Fenster der Anwendung
about-role-editor = der Texteditor
about-role-ui = die Benutzeroberfläche
about-role-icons = einige der Tastensymbole
about-role-translations = Übersetzungen
about-spelling = Rechtschreibung
about-spelling-help = Die Rechtschreibung prüft ein eigenes Programm, der Rechtschreibhelfer, der mit dem ersten Sprachpaket mit Rechtschreibung geladen wird. Er und das finnische Wörterbuch (Voikko) stehen unter der GNU General Public License, Version 2 oder später; die Lizenzen der anderen Wörterbücher sind unter Sprachen verwalten zu sehen. { $app } selbst enthält nichts unter der GPL.
about-all = Alle Komponenten von Drittanbietern ({ $count })
about-license-texts = Alle Lizenztexte zeigen

## Importing files as pages

import-files = Bilder oder PDF importieren …
import-files-help = Bilddateien oder die Seiten von PDF-Dateien als Seiten am Ende des Dokuments hinzufügen ({ $keys }). Sie können sie auch auf die Seitenliste ziehen.
import-files-prompt = Wählen Sie Bilder oder PDF-Dateien, die als Seiten hinzugefügt werden sollen
import-files-kind = Bilder und PDF-Dateien
import-progress = Seiten werden importiert … { $done } / { $total }
error-import-unsupported = Diese Dateien können nicht als Seiten hinzugefügt werden: { $detail }. PNG-, JPEG-, TIFF- und HEIC-Bilder können es, ebenso unbeschädigte PDF-Dateien ohne Passwort.

## Next Unknown Word

menu-spelling = Rechtschreibung
menu-next-unknown-word = Nächstes unbekanntes Wort

## Updates

menu-check-updates = Nach Updates suchen …
settings-updates = Automatisch nach neuen Versionen suchen
settings-updates-help = { $app } fragt höchstens einmal am Tag bei GitHub nach der Nummer der neuesten Version. Geladen wird erst, wenn Sie das Update wählen.
update-checking = Es wird nach einer neuen Version gesucht …
update-none-title = { $app } ist auf dem neuesten Stand
update-none = Version { $version } ist die neueste.
update-found-title = { $app } { $version } ist verfügbar
update-found = Sie haben Version { $current }. { $app } lädt die neue Version, installiert sie und startet neu. Ihre Dokumente bleiben, wie sie sind.
update-install = Aktualisieren
update-later = Später
update-installing = Die neue Version wird installiert. { $app } startet gleich neu.
update-open = Aktualisieren …
update-releases = Seite der Version
error-update-check = GitHub konnte nicht nach einer neuen Version gefragt werden. Prüfen Sie die Internetverbindung und versuchen Sie es erneut.
error-update-failed = Die neue Version konnte nicht installiert werden, es hat sich also nichts geändert. Versuchen Sie es erneut oder laden Sie sie von der Seite der Version.
error-update-busy = Scanman scannt, importiert oder lässt Claude Seiten lesen. Aktualisieren Sie, wenn das fertig ist.

## Dokumente teilen

document-file-kind = Scanman-Dokumente
import-document = Dokument importieren
import-document-help = Ein Scanman-Dokument hinzufügen, das von jemand anderem oder auf einem anderen Computer exportiert wurde
import-document-prompt = Wählen Sie ein Scanman-Dokument zum Importieren
import-document-working = Das Dokument wird importiert …
document-there-title = „{ $name }“ ist bereits in Ihrer Bibliothek
document-there-detail = Die Datei enthält eine andere Version davon. „Ersetzen“ legt die Version in Ihrer Bibliothek in den Papierkorb und setzt die aus der Datei an ihre Stelle. „Beide behalten“ fügt die aus der Datei als eigenes Dokument hinzu.
document-there-here = In Ihrer Bibliothek: geändert { $date }
document-there-file = In der Datei: geändert { $date }
keep-both = Beide behalten
error-document-file = Diese Datei kann nicht importiert werden: Sie ist kein Scanman-Dokument, oder sie ist beschädigt. Bitten Sie darum, es noch einmal zu exportieren.
error-document-newer = Dieses Dokument wurde aus einer neueren Version von Scanman exportiert. Aktualisieren Sie Scanman und importieren Sie es noch einmal.
