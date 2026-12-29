# L’interface de Scanman en français. Les textes manquants s’affichent en anglais.
# Toujours « application », jamais « app ». L’utilisateur est vouvoyé.
# En français, la catégorie « one » couvre aussi 0 : ses variantes écrivent le nombre.

## Documents

sets-title = Documents
set-new = Nouveau document
set-new-help = Créer un nouveau document
set-new-title = Nouveau document
set-untitled = Document sans titre
set-name = Nom
set-rename = Renommer…
set-more = Renommer, partager ou supprimer
sets-selected = { $count } documents sélectionnés
set-rename-title = Renommer le document
set-delete = Supprimer le document…
set-delete-title = Placer le document { $name } dans la corbeille ?
set-delete-detail = Son dossier, avec les numérisations et leurs textes, va dans la corbeille, d’où vous pouvez encore le récupérer.
set-delete-many = Supprimer { $count } documents…
set-delete-many-title = Placer { $count } documents dans la corbeille ?
set-delete-many-detail = Leurs dossiers, avec les numérisations et leurs textes, vont dans la corbeille, d’où vous pouvez encore les récupérer.
set-menu-one-document = Agit sur un document à la fois
set-export-many-help = Exporter ensemble les documents sélectionnés, chacun dans son propre dossier
set-export-left-out = { $count ->
    [one] { $count } des documents sélectionnés n’a pas de pages, il est donc laissé de côté.
   *[other] { $count } des documents sélectionnés n’ont pas de pages, ils sont donc laissés de côté.
}
set-export-many-none = Aucun des documents sélectionnés n’a encore de pages à exporter
set-pages = { $count ->
    [one] { $count } page
   *[other] { $count } pages
}
no-sets = Aucun document
no-sets-help = Chaque document est un dossier à part pour ses pages numérisées.
no-set-selected = Sélectionnez un document
no-set-selected-help = Choisissez un document à gauche ou créez-en un nouveau.

## Languages

text-language = Langue du texte
text-language-help = La langue dans laquelle les pages sont écrites. La reconnaissance de texte l’utilise.
language-detect = Détecter automatiquement
language-detect-among = Choisit parmi : { $languages }
language-detect-none = Détecter automatiquement nécessite au moins deux langues téléchargées.
download-failed = Échec du téléchargement
retry = Réessayer
reading-downloading-language = Téléchargement de la langue { $language }… { $percent } %
reading-download-failed = Le téléchargement de la langue { $language } a échoué. Vérifiez la connexion à Internet.
manage-languages = Gérer les langues…
languages-title = Modules de langue
languages-help = Un module de langue contient ce dont Scanman a besoin pour lire une langue, la reconnaître et en vérifier l’orthographe. Seules les langues téléchargées peuvent être choisies pour un document, et Détecter automatiquement choisit parmi elles.
language-downloaded = Téléchargé
language-spelling = Orthographe : { $licence }
licence-and = et
licence-or = ou
language-spelling-missing = Orthographe non téléchargée
languages-spelling-help = Chaque dictionnaire orthographique a sa propre licence, indiquée sous la langue. L’assistant d’orthographe (GPL-2.0-or-later) est téléchargé avec le premier.
languages-download = { $count ->
    [one] Télécharger { $count } langue ({ $size })
   *[other] Télécharger { $count } langues ({ $size })
}
languages-download-none = Télécharger
language-missing = { $language } (non téléchargé)
language-pack-missing = Le module de langue { $language } n’est pas téléchargé, les pages ne sont donc pas lues.
language-none = Téléchargez d’abord un module de langue.
reading-pack-missing = Les pages attendent le module de langue { $language }.

## Pages

page-number = Page { $number }
no-pages = Aucune page pour l’instant
no-pages-help = Placez une page face vers le bas dans le coin du scanner, puis cliquez sur Ajouter une page et choisissez Numériser la page, ou importez des images ou un fichier PDF. Vous pouvez aussi faire glisser des fichiers ici.
drag-help = Faites glisser les pages pour changer leur ordre.
no-page-selected = Aucune page sélectionnée
no-page-selected-help = Sélectionnez une page pour voir la numérisation, le résultat de la vérification et le texte.
status-not-read = Pas encore lue
status-reading = Lecture…
status-waiting = En attente du module de langue { $language }
status-ok = Aucun problème trouvé
status-warning = Vérifiez cette page
status-error = La page est peut-être coupée
status-image-missing = Le fichier d’image est manquant

page-read-again = Relire
page-rotate-left = Faire pivoter à gauche
page-rotate-right = Faire pivoter à droite
page-rotate = Faire pivoter
page-rotate-many-help = Fait pivoter chacune des pages sélectionnées d’un quart de tour
page-rescan-help = Numériser à nouveau cette page à sa place
page-rescan-no-scanner = Aucun scanner n’est prêt. Vérifiez qu’il est allumé et connecté.
page-menu-one-page = Agit sur une page à la fois
page-rescan = Numériser à nouveau
page-remove = Supprimer la page
page-move-first = Placer en premier
page-move-last = Placer en dernier
page-remove-title = Supprimer la page { $number } ?
page-remove-detail = Son image va dans la corbeille et son texte est retiré du document.
page-remove-many = Supprimer { $count } pages
page-remove-many-title = Supprimer { $count } pages ?
page-remove-many-detail = Leurs images vont dans la corbeille et leurs textes sont retirés du document.
page-rescan-title = Vous avez modifié le texte de la page { $number }. La numériser à nouveau ?
page-rescan-detail = La nouvelle numérisation est lue depuis le début, ce que vous avez tapé sur cette page est donc remplacé.

## Scan view

fit-page = Page entière
fit-width = Ajuster à la largeur
scan-view-help = Faites glisser ou défiler pour déplacer la numérisation. Maintenez { $key } et faites défiler, ou pincez, pour zoomer.
page-area = Zone de page
page-area-paper = Ajustée au bord du papier.
page-area-text = Ajustée au texte ; vérifiez les bords.
page-area-hand = Définie à la main.
page-area-whole = Rien trouvé à quoi l’ajuster : la numérisation entière.
page-area-not-yet = Ajustée lorsque la page est lue.
page-area-angle = Angle
page-area-angle-help = Faites pivoter la zone : faites glisser un coin en maintenant { $key }, tapez les degrés, ou appuyez sur { $key }-← et { $key }-→ (avec Maj pour des degrés entiers).
page-area-paper-size = Format du papier
page-area-custom = Personnalisé
page-area-width = Largeur
page-area-height = Hauteur
page-area-unit = Unité
page-area-no-resolution = L’image n’indique pas sa résolution, la taille de la page ne peut donc pas être définie en millimètres.
page-area-together = { $count } pages superposées
page-area-move-hint = Faites glisser pour déplacer la zone
page-area-reset-help-many = Ajuster de nouveau chaque page à sa page détectée
page-area-menu-help-many = Définir une seule zone de page pour toutes les pages sélectionnées, leurs numérisations affichées en superposition. Terminé la leur donne à toutes.
page-area-reset = Détecter automatiquement
page-area-done = Terminé
page-area-turn-hint = Faites glisser un coin en maintenant { $key } pour faire pivoter
page-area-reset-help = Ajuster de nouveau à la page détectée
page-area-done-help = Enregistrer la zone de page et terminer sa modification
page-area-cancel-help = Arrêter la modification et oublier les changements
page-area-unsaved-title = Enregistrer les modifications de la zone de page ?
page-area-unsaved-detail = La page est relue avec la nouvelle zone.
page-area-save = Enregistrer
page-area-discard = Ignorer les modifications
page-area-keep-editing = Continuer la modification
page-image-alt = Numérisation de la page { $number }
image-missing-detail = Le fichier d’image de cette page n’est pas dans le dossier des pages du document. La page et son texte sont conservés. Remettez le fichier en place ou numérisez la page à nouveau.

## Page check

check-not-read = La page est vérifiée une fois qu’elle a été lue.
issue-dismiss = Ignorer
issue-dismiss-help = Ignorer : j’ai vérifié, tout est en ordre
issue-restore = Rétablir
issue-text-at-edge = { $edge ->
    [top] Le texte atteint le bord supérieur du scanner, une partie de la page est donc probablement coupée. Déplacez la page et numérisez à nouveau.
    [bottom] Le texte atteint le bord inférieur du scanner, une partie de la page est donc probablement coupée. Déplacez la page et numérisez à nouveau.
    [left] Le texte atteint le bord gauche du scanner, une partie de la page est donc probablement coupée. Déplacez la page et numérisez à nouveau.
   *[right] Le texte atteint le bord droit du scanner, une partie de la page est donc probablement coupée. Déplacez la page et numérisez à nouveau.
}
issue-ink-at-edge = { $edge ->
    [top] La page dépasse peut-être le bord supérieur du scanner. Vérifiez que rien n’est coupé et déplacez la page si nécessaire.
    [bottom] La page dépasse peut-être le bord inférieur du scanner. Vérifiez que rien n’est coupé et déplacez la page si nécessaire.
    [left] La page dépasse peut-être le bord gauche du scanner. Vérifiez que rien n’est coupé et déplacez la page si nécessaire.
   *[right] La page dépasse peut-être le bord droit du scanner. Vérifiez que rien n’est coupé et déplacez la page si nécessaire.
}
issue-tilted = Le texte est incliné d’environ { $degrees }°. Faites pivoter la zone de page pour l’aligner, ou redressez la page sur la vitre et numérisez à nouveau.
issue-blank = La page semble vide. Vérifiez qu’elle a été placée face vers le bas.
issue-no-text = Aucun texte n’a été trouvé sur cette page.
issue-hard-to-read = Le texte était difficile à lire, ce qui est courant pour l’écriture manuscrite. Vérifiez et corrigez le texte à droite.

## Text


## Scanning

scan-page = Numériser la page
scan-page-help = Numériser une page et l’ajouter à la fin
add-page = Ajouter une page
add-page-help = Numériser une page ({ $scan }) ou importer des images ou un PDF ({ $import }), à la fin
scan-cancel = Annuler
scan-cancel-help = Arrêter la numérisation en cours
scanner = Scanner
scanner-looking = Recherche de scanners…
scanner-none = Aucun scanner trouvé
scanner-none-help = Vérifiez que le scanner est allumé et connecté.
scanner-connecting = Connexion au scanner…
scanner-scanning = Numérisation… { $percent } %
resolution = Résolution
dpi-150 = 150 ppp (rapide)
dpi-300 = 300 ppp (recommandé)
dpi-600 = 600 ppp (écriture petite ou pâle)
color-mode = Couleur
color-gray = Niveaux de gris
color-color = Couleur

## Reading

reading-progress = Lecture des pages… { $done } / { $total }
reading-waiting = { $pages ->
    [one] { $pages } page l’attend.
   *[other] { $pages } pages l’attendent.
}
reading-download = Télécharger ({ $size })
reading-downloading = Téléchargement… { $percent } %

## Buttons

ok = OK
cancel = Annuler
create = Créer
rename = Renommer
delete = Placer dans la corbeille
remove = Supprimer
replace = Remplacer
rescan = Numériser à nouveau
close = Fermer

## Errors

error-title = Un problème est survenu
error-on-page = Page { $number } : { $message }
error-library = Le dossier de la bibliothèque n’a pas pu être lu ou modifié.
error-no-set = Le document n’existe plus.
error-no-page = La page n’existe plus.
error-set-exists = Un document portant ce nom existe déjà.
error-save = Le document n’a pas pu être enregistré.
error-scanner-busy = Une numérisation est déjà en cours.
error-no-scanner = Aucun scanner trouvé. Vérifiez que le scanner est allumé et connecté.
error-scanner-disconnected = Le scanner a été déconnecté.
error-scanner-no-answer = Le scanner n’a pas répondu. Éteignez-le et rallumez-le, ou rebranchez son câble, puis réessayez.
error-scan-failed = La numérisation a échoué : { $detail }
error-read-failed = La page n’a pas pu être lue.
error-unsupported-language = Cette langue ne peut pas être lue.
error-unsupported-script = La page est dans une écriture que Scanman ne sait pas encore lire.
error-no-detection-models = Les modèles de détection de la langue sont manquants. Choisissez plutôt la langue du texte du document.
error-no-detection-languages = Détecter automatiquement nécessite des langues téléchargées. Téléchargez-les dans Langue du texte → Gérer les langues…
error-download-failed = Le module de langue n’a pas pu être téléchargé. Vérifiez la connexion à Internet et réessayez.
error-image-failed = L’image de la page n’a pas pu être modifiée.
error-details = Détails : { $detail }
error-ai-no-key = Ajoutez d’abord votre clé API : Réglages ({ $settings }) → Aide IA.
error-ai-invalid-key = La clé API a été refusée. Vérifiez-la dans Réglages → Aide IA.
error-ai-forbidden = La clé API n’est pas autorisée à faire cela. Vérifiez son espace de travail et ses limites dans la Claude Console.
error-ai-rate-limited = Claude a limité la requête, trop de demandes ayant été faites. Réessayez sous peu.
error-ai-spend-limit = La limite de dépenses de l’API Claude est atteinte ou le crédit est épuisé. Vérifiez-les dans la Claude Console.
error-ai-overloaded = Claude est occupé. Réessayez dans un instant.
error-ai-api = L’API Claude a renvoyé une erreur.
error-ai-connection = L’API Claude n’a pas pu être jointe. Vérifiez la connexion à Internet.
error-ai-refused = { $detail ->
    [cyber] Claude a refusé de lire cette page : ses contrôles de sécurité l’ont jugée liée à la cybersécurité.
    [bio] Claude a refusé de lire cette page : ses contrôles de sécurité l’ont jugée liée à la biologie.
   *[other] Claude a refusé de lire cette page.
}
error-ai-too-long = La réponse de Claude a été tronquée, la page étant trop longue pour être lue d’un seul coup.
error-ai-bad-response = La réponse de Claude n’a pas pu être lue.
error-ai-cancelled = Arrêté.
error-ai-keyring = La clé n’a pas pu être lue dans le trousseau du système ni y être enregistrée.

settings-title = Réglages
ai-assist = Aide IA
ai-assist-help = Améliorer avec l’IA envoie l’image d’une page à Claude, d’Anthropic, qui la relit : idéal pour l’écriture manuscrite et les pages difficiles. Suggérer avec l’IA, dans Informations du document, envoie le texte du document à Claude pour obtenir une description et des mots-clés. Les deux nécessitent votre propre clé API.
ai-key-steps = Pour obtenir une clé API :
ai-key-step-1 = Connectez-vous ou créez un compte dans la Claude Console.
ai-key-step-2 = Ajoutez du crédit dans Billing. L’API est facturée à l’usage et n’est pas comprise dans un abonnement Claude.ai.
ai-key-step-3 = Ouvrez API keys, cliquez sur Create key et donnez un nom à la clé, par exemple Scanman.
ai-key-step-4 = Copiez la clé (elle commence par sk-ant- et n’est affichée qu’une fois), collez-la ci-dessous et cliquez sur Enregistrer.
ai-link-console = Claude Console
ai-link-billing = Billing
ai-link-keys = API keys
ai-key = Clé API
ai-key-saved = Clé enregistrée dans le trousseau du système
ai-key-none = Aucune clé enregistrée
ai-key-save = Enregistrer
ai-key-test = Tester la clé
ai-key-test-help = Vérifie la clé auprès d’Anthropic. Rien n’est généré, cela ne coûte donc rien.
ai-key-testing = Test…
ai-key-works = La clé fonctionne
ai-assist-footer = L’API Claude d’Anthropic reçoit une image de page uniquement lorsque vous cliquez sur Améliorer avec l’IA, et le texte du document uniquement lorsque vous cliquez sur Suggérer avec l’IA. Chacun coûte une petite somme. Tester la clé ne coûte rien.

# Improve with AI
error-ai-page-changed = La page a changé pendant que Claude la lisait. Améliorez-la de nouveau avec l’IA.
ai-improve = Améliorer avec l’IA
ai-improve-help = Envoyer l’image de la page à Claude pour qu’il la relise : idéal pour l’écriture manuscrite et les pages difficiles. Le texte de Claude remplace celui de la page ; Annuler le rétablit.
ai-improving-start = Envoi à Claude…
ai-improving = Claude lit… { $chars } caractères
ai-improving-mark = Claude lit cette page
ai-mark = Claude a lu cette page
ai-waiting = En attente d’être lue par Claude
ai-run-progress = Amélioration avec l’IA : { $done } pages sur { $total } terminées.
ai-run-paused = { $why ->
    [aiRateLimited] Claude limite l’utilisation. Le reste reprendra tout seul après une pause.
    [aiConnection] L’API Claude est injoignable. Nouvel essai sous peu.
   *[other] Claude est occupé. Nouvel essai sous peu.
}
ai-run-stop = Arrêter
ai-run-stop-help = Arrêter la lecture des pages restantes. Les pages déjà lues gardent le texte de Claude.
ai-run-done = { $count ->
    [one] Claude a lu { $count } page.
   *[other] Claude a lu { $count } pages.
}
ai-run-failed = { $count ->
    [one] { $count } page n’a pas pu être lue :
   *[other] { $count } pages n’ont pas pu être lues :
}
ai-run-retry = Réessayer les pages en échec
ai-cancel = Annuler
ai-cancel-help = Arrêter la lecture de cette page par Claude. Le texte de la page reste tel quel.
ai-improve-title = Vous avez modifié le texte de la page { $number }. Le remplacer par le texte de Claude ?
ai-improve-detail = Ce que vous avez tapé sur cette page est remplacé par ce que Claude lit dans l’image. Annuler le rétablit.
ai-improve-many-help = Envoyer les images des pages sélectionnées à Claude pour qu’il les relise. Le texte de Claude remplace celui de chaque page ; Annuler le rétablit page par page.
ai-improve-many-title = Vous avez modifié le texte des pages { $pages }. Le remplacer par le texte de Claude ?
ai-improve-many-detail = Ce que vous avez tapé sur ces pages est remplacé par ce que Claude lit dans leurs images. Annuler le rétablit.
ai-undo-improve = Annuler Améliorer avec l’IA
ai-redo-improve = Rétablir Améliorer avec l’IA
ai-suggest = Améliorer avec l’IA

# Fill Gaps
gaps-fill = Combler les lacunes ({ $count })
gaps-fill-help = Compléter les mots marqués [?], avec la partie correspondante de la numérisation affichée
gaps-title = Combler les lacunes
gaps-counter = Lacune { $number } sur { $count }
gaps-all-filled = Toutes les lacunes sont comblées
gaps-view-help = Faites glisser ou défiler pour déplacer la page. Maintenez { $key } et faites défiler, ou pincez, pour zoomer. Double-cliquez pour passer de la page entière à la lacune.
gaps-zoom-in = Zoom avant
gaps-zoom-out = Zoom arrière
gaps-back = Retour à la lacune
gaps-whole = Page entière
gaps-approximate = Emplacement approximatif
gaps-approximate-help = L’emplacement est estimé d’après les lignes d’écriture de la numérisation. Déplacez et zoomez pour trouver l’endroit exact.
gaps-editor-help = Texte autour de la lacune. Le [?] est sélectionné : tapez pour le remplacer, et corrigez aussi d’autres mots si nécessaire.
gaps-return-help = Retour passe à la lacune suivante. Maj-Retour commence une nouvelle ligne.
gaps-previous = Précédent
gaps-next = Suivant
gaps-leave = Laisser [?]
gaps-leave-help = Conserver la marque [?] pour cette lacune et passer à la suivante
gaps-done = Terminé
gaps-done-help = Enregistrer le texte complété comme texte de la page ({ $keys }). Annuler abandonne tous les changements faits ici.

split-help = Faites glisser pour changer la largeur de la numérisation et du texte. Double-cliquez pour des largeurs égales.

# The document text: the pages' texts, with a marker and its break toggle before each page
document-title = Texte du document
document-empty = Le texte du document est vide.
document-page-marker = — Page { $number } —
document-markers-help = Ces lignes « — Page — » indiquent où commence chaque page numérisée ; les exportations les omettent. Le bouton de chacune indique si le paragraphe se poursuit sur la page.
break-continues = ↪ se poursuit
break-breaks = ¶ saut
break-continues-help = Le paragraphe se poursuit de la page précédente sur celle-ci : le Markdown, le PDF du texte du document et la page web le réunissent en un seul paragraphe, et un mot coupé entre les pages en un seul mot. Cliquez pour qu’un nouveau paragraphe commence ici à la place.
break-breaks-help = Un nouveau paragraphe commence sur cette page : les exportations le gardent séparé de la page précédente. Cliquez pour que le paragraphe se poursuive par-delà la page à la place.
break-guessed-help = Déduit de la façon dont la page précédente se termine et dont celle-ci commence, jusqu’à ce que vous le définissiez.
break-set-help = Défini par vous ; Annuler ({ $keys }) revient en arrière.

# The editor: Find & Replace, Markdown
find-and-replace = Rechercher et remplacer
text-reading = Lecture
text-correcting = Correction
find-help = { $next } trouve le suivant, { $previous } le précédent.
find-find = Rechercher
find-replace-field = Remplacer
find-next = Suivant
find-previous = Précédent
find-no-results = Aucun résultat
find-invalid = Expression régulière non valide
find-match-case = Respecter la casse
find-regexp = Expression régulière
find-by-word = Mots entiers
find-replace = Remplacer
find-replace-all = Tout remplacer
find-replace-read-only = Ce texte est en lecture seule.
find-current = occurrence actuelle
find-on-line = à la ligne
find-replaced-count = { $n } occurrences remplacées
find-replaced-on-line = Occurrence remplacée à la ligne { $n }
find-go-to-line = Aller à la ligne
find-go = Aller
image-no-area-help = Cette image n’a pas encore de zone. Avec le curseur ici, faites glisser sur la numérisation pour la délimiter.
image-no-caption-help = Ajoutez une légende : remplacez « { $caption } » par une brève description de l’image.
preview = Aperçu
preview-help = Afficher le texte du document tel qu’il sera exporté : titres, listes, tableaux et images. L’aperçu s’ouvre à la place du texte.
preview-failed = L’aperçu n’a pas pu être créé.
preview-missing-figure = Cette image n’a pas encore de zone : délimitez-la sur la numérisation depuis le texte.
page-read-again-help = Relire le texte de la page à partir de la numérisation. Le texte venu de Claude ou tapé sur cette page est remplacé par ce qui est lu.
page-read-again-title = Vous avez modifié le texte de la page { $number }. Le remplacer par le texte relu ?
page-read-again-detail = Ce que vous avez tapé sur cette page est remplacé par ce qui est lu sur la numérisation.
page-read-again-many-help = Relire le texte des pages sélectionnées à partir de leurs numérisations. Le texte venu de Claude ou tapé sur ces pages est remplacé par ce qui est lu.
page-read-again-many-title = Vous avez modifié le texte des pages { $pages }. Le remplacer par le texte relu ?
page-read-again-many-detail = Ce que vous avez tapé sur ces pages est remplacé par ce qui est lu sur leurs numérisations.
error-no-area = La zone d’image n’a pas pu être modifiée ainsi (trop petite, hors de la page ou repliée sur elle-même), elle reste donc telle quelle.
error-spelling = L’orthographe n’a pas pu être vérifiée : { $detail }
image-area-caption = Image
image-area-add = Ajouter une zone d’image
image-area-add-help = Délimiter une image sur la page : faites glisser par-dessus. Sa balise d’image est placée dans le texte là où elle se trouve sur la page.
image-area-draw-hint = Faites glisser sur l’image pour délimiter sa zone. Échap annule.
image-area-selected-hint = Faites glisser les coins ou les bords pour ajuster la zone à l’image : un bord se déplace tout droit vers l’intérieur ou l’extérieur. Maintenez { $key } pour la faire pivoter par un coin ou l’incliner par un bord, et Maj pour qu’un coin se cale à angle droit ou à l’horizontale ou la verticale de ses voisins (avec { $key } : pivoter par demi-degrés). Supprimer l’efface, Échap la relâche.
image-area-fit = Ajuster les coins
image-area-fit-help = Placer les coins de la zone sur les bords de la photo ou de la carte trouvée à cet endroit
image-area-fit-none = Aucune photo ni carte n’a été trouvée à cet endroit. La zone reste telle quelle.
image-area-remove = Supprimer
image-area-remove-help = Supprimer la zone d’image et ses balises d’image des textes (Supprimer)
image-area-undo-add = Annuler Ajouter une zone d’image
breaks-undo-join = Annuler Joindre les paragraphes entre les pages
breaks-redo-join = Rétablir Joindre les paragraphes entre les pages
breaks-undo-keep = Annuler Conserver les sauts de page
breaks-redo-keep = Rétablir Conserver les sauts de page
image-area-undo-change = Annuler Modifier la zone d’image
image-area-undo-fit = Annuler Ajuster les coins
image-area-undo-remove = Annuler Supprimer la zone d’image
details = Informations
details-help = Les informations du document (titre, auteur, date…), écrites dans les métadonnées des exportations
details-title = Informations du document
details-caption = Écrites dans les métadonnées des exportations (propriétés du fichier), pas dans leur texte.
details-suggest = Suggérer avec l’IA
details-suggest-help = Demander à l’IA (Claude) de suggérer une description et des mots-clés, ainsi que l’auteur et la date lorsque le document les indique. La langue est détectée à partir du texte.
details-suggesting = Interrogation de Claude…
details-suggestion = Suggéré par l’IA
details-use = Utiliser
details-dismiss = Ignorer
details-done = Terminé
details-title-field = Titre
details-author = Auteur
details-author-placeholder = Prénom Nom
details-date = Date
details-date-day = Jour
details-date-month = Mois
details-date-year = Année
details-date-none = Aucune date
details-date-pick = Choisir la date dans un calendrier
details-date-calendar = Calendrier
details-date-placeholder = 1 janv. 1950
details-date-typed-help = Tapez la date, par exemple 14 mars 1987 ou 14.3.1987, ou choisissez-la dans le calendrier.
calendar-previous-month = Mois précédent
calendar-next-month = Mois suivant
calendar-year-help = Choisissez l’année : faites défiler ou tapez-la
details-date-invalid = « { $typed } » n’est pas une date : écrivez-la par exemple 14 mars 1987 ou 14.3.1987.
details-year-invalid = « { $typed } » n’est pas une année.
details-language = Langue
details-language-other = Autre…
details-language-code-help = Un code de langue (BCP 47), par exemple « smn » pour le same d’Inari
details-description = Description
details-description-placeholder = Une brève description du document
details-keywords = Mots-clés
details-keywords-placeholder = sujet, lieu, année
details-source = Source
details-source-placeholder = Par ex. des archives ou une collection

## Spelling
spelling-no-suggestions = Aucune suggestion
spelling-learn = Apprendre le mot
spelling-ignore = Ignorer

## Edit > Undo and Redo: the typing in a text, or the application's last change
edit-undo = Annuler
edit-redo = Rétablir
image-area-redo-add = Rétablir Ajouter une zone d’image
image-area-redo-change = Rétablir Modifier la zone d’image
image-area-redo-fit = Rétablir Ajuster les coins
image-area-redo-remove = Rétablir Supprimer la zone d’image

## Export
export = Exporter…
export-help = Exporter le document : en PDF, en Markdown ou en page web, dans un dossier
export-title = Exporter « { $title } »
export-location = Emplacement :
export-choose = Choisir…
export-choose-prompt = Choisissez où placer le dossier de l’exportation
export-folder-note = Tout va dans un dossier nommé d’après le titre du document.
export-many-title = Exporter { $count } documents
export-many-note = Chaque document va dans son propre dossier, nommé d’après son titre.
export-many-update = remplace une exportation précédente
export-warning-of = { $title } : { $warning }
export-folder-update = Le dossier « { $name } » existe déjà, vide ou avec une exportation précédente : les fichiers de cette exportation remplacent ceux du même nom.
export-folder-numbered = Un dossier nommé « { $taken } » existe déjà et contient d’autres fichiers, l’exportation va donc dans un nouveau dossier, « { $name } ».
export-scans-pdf = PDF interrogeable des numérisations
export-scans-pdf-help = Les pages numérisées en PDF, avec leur texte sous forme de couche invisible, pour qu’on puisse faire des recherches dans le PDF et en copier le texte.
export-text-pdf = PDF du texte du document
export-text-pdf-help = Le texte du document recomposé sur des pages A4, avec ses titres, images et tableaux, sans les numérisations.
export-markdown = Markdown
export-markdown-help = Le texte du document en fichier Markdown, avec ses images dans le dossier images à côté.
export-website = Page web (index.html)
export-website-help = Le texte du document en page web qui s’ouvre dans n’importe quel navigateur, avec ses images dans le dossier images à côté.
export-attention = Certaines pages sont à vérifier
export-warning-image-missing = L’image de la page { $page } est manquante, le PDF des numérisations l’omet donc.
export-warning-reading = La page { $page } est encore en cours de lecture.
export-warning-cut-off = La page { $page } est peut-être coupée.
export-confirm = Exporter
export-exporting = Exportation…
export-untitled = Sans titre
export-original-file = { $name } (original)
export-date = Date : { $date }
export-source = Source : { $source }
error-export-failed = L’exportation n’a pas pu être écrite : { $detail }

## Settings

settings-general = Général
settings-ui-language = Langue de l’application
settings-ui-language-system = Langue du système
settings-appearance = Apparence
settings-appearance-system = Système
settings-appearance-light = Clair
settings-appearance-dark = Sombre
settings-language-packs-help = Téléchargez les langues dans lesquelles sont vos documents, ou supprimez celles dont vous n’avez plus besoin.

## Menu bar ({ $app } is the application's name)

menu-about = À propos de { $app }
menu-settings = Réglages…
menu-services = Services
menu-hide = Masquer { $app }
menu-hide-others = Masquer les autres
menu-show-all = Tout afficher
menu-quit = Quitter { $app }
menu-exit = Quitter
menu-file = Fichier
menu-new-set = Nouveau document…
menu-import-shared = Importer un document…
menu-scan-page = Numériser la page
menu-import-files = Importer des images ou un PDF…
menu-export = Exporter…
menu-share = Partager le document…
menu-close-window = Fermer la fenêtre
menu-edit = Édition
menu-undo = Annuler
menu-redo = Rétablir
menu-cut = Couper
menu-copy = Copier
menu-paste = Coller
menu-select-all = Tout sélectionner
menu-find = Rechercher…
menu-view = Présentation
menu-fullscreen = Passer en plein écran
menu-full-screen = Plein écran
menu-window = Fenêtre
menu-minimize = Placer dans le Dock
menu-zoom = Réduire/agrandir
menu-bring-all-to-front = Tout ramener au premier plan
menu-help = Aide
menu-website = Site web de { $app }

## About

about-title = À propos de { $app }
about-version = Version { $version }
about-license = { $app } est un logiciel libre sous licence MIT.
about-license-link = Licence MIT
about-website = Site web
about-built-with = Réalisé avec
about-role-ocr = lit le texte
about-role-images = traite les images pour Tesseract
about-role-models = modèles de langue de Tesseract
about-role-detect = détecte la langue du texte
about-role-typeset = compose le PDF du texte
about-role-pdf = écrit le PDF des numérisations
about-role-markdown = lit le Markdown
about-role-font = police des PDF
about-role-window = la fenêtre de l’application
about-role-editor = l’éditeur de texte
about-role-ui = l’interface utilisateur
about-role-icons = certaines icônes des boutons
about-role-translations = traductions
about-spelling = Orthographe
about-spelling-help = L’orthographe est vérifiée par un programme distinct, l’assistant d’orthographe, téléchargé avec le premier module de langue qui comprend l’orthographe. Celui-ci et le dictionnaire finnois (Voikko) sont sous la GNU General Public License, version 2 ou ultérieure ; les licences des autres dictionnaires sont indiquées dans Gérer les langues. { $app } lui-même ne contient rien sous GPL.
about-all = Tous les composants tiers ({ $count })
about-license-texts = Afficher tous les textes de licence

## Importing files as pages

import-files = Importer des images ou un PDF…
import-files-help = Ajouter des fichiers d’image ou les pages de fichiers PDF comme pages à la fin du document ({ $keys }). Vous pouvez aussi les faire glisser sur la liste des pages.
import-files-prompt = Choisissez les images ou les fichiers PDF à ajouter comme pages
import-files-kind = Images et fichiers PDF
import-progress = Importation des pages… { $done } / { $total }
error-import-unsupported = Ces fichiers ne peuvent pas être ajoutés comme pages : { $detail }. Les images PNG, JPEG, TIFF et HEIC le peuvent, ainsi que les fichiers PDF intacts et sans mot de passe.

## Next Unknown Word

menu-spelling = Orthographe
menu-next-unknown-word = Mot inconnu suivant

## Updates

menu-check-updates = Rechercher les mises à jour…
settings-updates = Rechercher automatiquement les nouvelles versions
settings-updates-help = Une fois par jour au plus, { $app } demande à GitHub le numéro de la dernière version. Rien n’est téléchargé avant que vous choisissiez la mise à jour.
update-checking = Recherche d’une nouvelle version…
update-none-title = { $app } est à jour
update-none = La version { $version } est la plus récente.
update-found-title = { $app } { $version } est disponible
update-found = Vous avez la version { $current }. { $app } télécharge la nouvelle version, l’installe et redémarre. Vos documents restent tels quels.
update-install = Mettre à jour
update-later = Plus tard
update-installing = Installation de la nouvelle version. { $app } redémarre dans un instant.
update-open = Mettre à jour…
update-releases = Page de la version
error-update-check = Impossible de demander à GitHub s’il y a une nouvelle version. Vérifiez la connexion à Internet et réessayez.
error-update-failed = La nouvelle version n’a pas pu être installée, rien n’a donc changé. Réessayez ou téléchargez-la depuis la page de la version.
error-update-busy = Scanman numérise, importe ou fait lire des pages par Claude. Faites la mise à jour quand ce sera terminé.

## Partager des documents

share = Partager le document…
share-help = Enregistrer le document, avec ses numérisations et ses textes, dans un seul fichier pour qu’une autre personne continue à le modifier dans son Scanman
share-prompt = Enregistrez le document dans un fichier à partager
share-working = Enregistrement de { $name } dans un fichier…
shared-kind = Documents Scanman
import-shared-prompt = Choisissez le document partagé à importer
import-shared-working = Importation du document…
shared-there-title = « { $name } » est déjà dans votre bibliothèque
shared-there-detail = Le fichier en contient une autre version. Remplacer place la version de votre bibliothèque dans la corbeille et met celle du fichier à sa place. Conserver les deux ajoute celle du fichier comme document distinct.
shared-there-here = Dans votre bibliothèque : modifié le { $date }
shared-there-file = Dans le fichier : modifié le { $date }
keep-both = Conserver les deux
error-share-failed = Le document n’a pas pu être enregistré dans un fichier : { $detail }
error-shared-document = Ce fichier ne peut pas être importé : ce n’est pas un document partagé depuis Scanman, ou il est endommagé. Demandez qu’il soit partagé à nouveau.
error-shared-newer = Ce document a été partagé depuis une version plus récente de Scanman. Mettez Scanman à jour, puis importez-le à nouveau.
