# Scanman's user interface in English, the fallback for every other language.
# Say "application", never "app".

## Documents

sets-title = Documents
set-new = New Document
set-new-help = Create a new document
set-new-title = New Document
set-untitled = Untitled Document
set-name = Name
set-rename = Rename…
set-more = Rename or delete
sets-selected = { $count } documents selected
set-rename-title = Rename Document
set-delete = Delete Document…
set-delete-title = Move the document { $name } to the Trash?
set-delete-detail = Its folder, with the scans and their texts, goes to the Trash, where you can still get it back.
set-delete-many = Delete { $count } Documents…
set-delete-many-title = Move { $count } documents to the Trash?
set-delete-many-detail = Their folders, with the scans and their texts, go to the Trash, where you can still get them back.
set-menu-one-document = Works on one document at a time
set-export-many-help = Export the selected documents together, each into a folder of its own
set-export-left-out = { $count ->
    [one] One of the selected documents has no pages, so it's left out.
   *[other] { $count } of the selected documents have no pages, so they're left out.
}
set-export-many-none = None of the selected documents has pages to export yet
set-pages = { $count ->
    [one] 1 page
   *[other] { $count } pages
}
no-sets = No documents
no-sets-help = Each document is a folder of its own for its scanned pages.
no-set-selected = Select a document
no-set-selected-help = Pick a document on the left, or create a new one.

## Languages

text-language = Text language
text-language-help = The language the pages are written in. Text recognition uses it.
language-detect = Detect automatically
language-detect-among = Chooses among: { $languages }
language-detect-none = Detect automatically needs at least two downloaded languages.
download-failed = Download failed
retry = Retry
reading-downloading-language = Downloading { $language }… { $percent }%
reading-download-failed = Downloading { $language } failed. Check the internet connection.
manage-languages = Manage Languages…
languages-title = Language Packs
languages-help = A language pack has what Scanman needs to read a language, to recognize it and to check its spelling. Only downloaded languages can be chosen for a document, and Detect automatically chooses among them.
language-downloaded = Downloaded
language-spelling = Spelling: { $licence }
licence-and = and
licence-or = or
language-spelling-missing = Spelling not downloaded
languages-spelling-help = Each spelling dictionary comes with its own license, named under the language. The spelling helper (GPL-2.0-or-later) is downloaded with the first one.
languages-download = { $count ->
    [one] Download 1 language ({ $size })
   *[other] Download { $count } languages ({ $size })
}
languages-download-none = Download
language-missing = { $language } (not downloaded)
language-pack-missing = The { $language } language pack isn't downloaded, so pages aren't read.
language-none = Download a language pack first.
reading-pack-missing = Pages wait for the { $language } language pack.

## Pages

page-number = Page { $number }
no-pages = No pages yet
no-pages-help = Place a page face down in the scanner's corner, then click Add Page and choose Scan Page, or import images or a PDF file. You can also drag files here.
drag-help = Drag pages to change their order.
no-page-selected = No page selected
no-page-selected-help = Select a page to see the scan, the check result and the text.
status-not-read = Not read yet
status-reading = Reading…
status-waiting = Waiting for the { $language } language pack
status-ok = No problems found
status-warning = Check this page
status-error = The page may be cut off
status-image-missing = The image file is missing

page-read-again = Read Again
page-rotate-left = Rotate Left
page-rotate-right = Rotate Right
page-rotate = Rotate
page-rotate-many-help = Turns each of the selected pages a quarter turn
page-rescan-help = Scan this page again in its place
page-rescan-no-scanner = No scanner is ready. Check that it's on and connected.
page-menu-one-page = Works on one page at a time
page-rescan = Rescan
page-remove = Remove Page
page-move-first = Move to First
page-move-last = Move to Last
page-remove-title = Remove page { $number }?
page-remove-detail = Its image goes to the Trash, and its text is removed from the document.
page-remove-many = Remove { $count } Pages
page-remove-many-title = Remove { $count } pages?
page-remove-many-detail = Their images go to the Trash, and their texts are removed from the document.
page-rescan-title = You've changed page { $number }'s text. Rescan it?
page-rescan-detail = The new scan is read from scratch, so what you typed on this page is replaced.

## Scan view

fit-page = Fit Page
fit-width = Fit Width
scan-view-help = Drag or scroll to move the scan. Hold { $key } and scroll, or pinch, to zoom.
page-area = Page Area
page-area-paper = Fitted to the paper edge.
page-area-text = Fitted to the text; check the edges.
page-area-hand = Set by hand.
page-area-whole = Nothing found to fit to: the whole scan.
page-area-not-yet = Fitted when the page is read.
page-area-angle = Angle
page-area-angle-help = Turn the area: drag a corner with { $key } held, type the degrees, or press { $key }-← and { $key }-→ (with Shift for whole degrees).
page-area-paper-size = Paper Size
page-area-custom = Custom
page-area-width = Width
page-area-height = Height
page-area-unit = Unit
page-area-no-resolution = The image doesn't say its resolution, so the page's size can't be set in millimetres.
page-area-together = { $count } pages on top of each other
page-area-move-hint = Drag to move the area
page-area-reset-help-many = Fit each page to its detected page again
page-area-menu-help-many = Set one page area for all the selected pages, their scans shown on top of each other. Done gives it to them all.
page-area-reset = Detect Automatically
page-area-done = Done
page-area-turn-hint = Drag a corner with { $key } held to turn
page-area-reset-help = Fit to the detected page again
page-area-done-help = Save the page area and stop editing it
page-area-cancel-help = Stop editing and forget the changes
page-area-unsaved-title = Save the changes to the page area?
page-area-unsaved-detail = The page is read again with the new area.
page-area-save = Save
page-area-discard = Discard Changes
page-area-keep-editing = Keep Editing
page-image-alt = Scan of page { $number }
image-missing-detail = The image file of this page isn't in the document's pages folder. The page and its text are kept. Put the file back, or rescan the page.

## Page check

check-not-read = The page is checked when it has been read.
issue-dismiss = Dismiss
issue-dismiss-help = Dismiss: I've checked this and it's fine
issue-restore = Restore
issue-text-at-edge = { $edge ->
    [top] Text runs into the scanner's top edge, so part of the page is probably cut off. Move the page and rescan.
    [bottom] Text runs into the scanner's bottom edge, so part of the page is probably cut off. Move the page and rescan.
    [left] Text runs into the scanner's left edge, so part of the page is probably cut off. Move the page and rescan.
   *[right] Text runs into the scanner's right edge, so part of the page is probably cut off. Move the page and rescan.
}
issue-ink-at-edge = { $edge ->
    [top] The page may continue past the scanner's top edge. Check that nothing is cut off, and move the page if needed.
    [bottom] The page may continue past the scanner's bottom edge. Check that nothing is cut off, and move the page if needed.
    [left] The page may continue past the scanner's left edge. Check that nothing is cut off, and move the page if needed.
   *[right] The page may continue past the scanner's right edge. Check that nothing is cut off, and move the page if needed.
}
issue-tilted = The text is tilted by about { $degrees }°. Turn the page area to match, or straighten the page on the glass and rescan.
issue-blank = The page looks blank. Check it was placed face down.
issue-no-text = No text was found on this page.
issue-hard-to-read = The text was hard to read, which is common for handwriting. Check and correct the text on the right.

## Text


## Scanning

scan-page = Scan Page
scan-page-help = Scan a page and add it to the end
add-page = Add Page
add-page-help = Scan a page ({ $scan }) or import images or a PDF ({ $import }), to the end
scan-cancel = Cancel
scan-cancel-help = Stop the scan in progress
scanner = Scanner
scanner-looking = Looking for scanners…
scanner-none = No scanners found
scanner-none-help = Check that the scanner is on and connected.
scanner-connecting = Connecting to scanner…
scanner-scanning = Scanning… { $percent }%
resolution = Resolution
dpi-150 = 150 dpi (fast)
dpi-300 = 300 dpi (recommended)
dpi-600 = 600 dpi (small or faint writing)
color-mode = Color
color-gray = Grayscale
color-color = Color

## Reading

reading-progress = Reading pages… { $done } / { $total }
reading-waiting = { $pages ->
    [one] 1 page waits for it.
   *[other] { $pages } pages wait for it.
}
reading-download = Download ({ $size })
reading-downloading = Downloading… { $percent }%

## Buttons

ok = OK
cancel = Cancel
create = Create
rename = Rename
delete = Move to Trash
remove = Remove
replace = Replace
rescan = Rescan
close = Close

## Errors

error-title = Something went wrong
error-on-page = Page { $number }: { $message }
error-library = The library folder couldn't be read or written.
error-no-set = The document isn't there any more.
error-no-page = The page isn't there any more.
error-set-exists = A document with this name already exists.
error-save = The document couldn't be saved.
error-scanner-busy = A scan is already in progress.
error-no-scanner = No scanner found. Check that the scanner is on and connected.
error-scanner-disconnected = The scanner was disconnected.
error-scanner-no-answer = The scanner didn't answer. Turn it off and on again, or reconnect its cable, and try again.
error-scan-failed = The scan failed: { $detail }
error-read-failed = The page couldn't be read.
error-unsupported-language = This language can't be read.
error-unsupported-script = The page is in a script Scanman can't read yet.
error-no-detection-models = The models for detecting the language are missing. Choose the text language for the document instead.
error-no-detection-languages = Detect automatically needs downloaded languages. Download them under Text language → Manage Languages…
error-download-failed = The language pack couldn't be downloaded. Check the internet connection and try again.
error-image-failed = The page image couldn't be changed.
error-details = Details: { $detail }
error-ai-no-key = Add your API key first: Settings ({ $settings }) → AI assist.
error-ai-invalid-key = The API key was rejected. Check it in Settings → AI assist.
error-ai-forbidden = The API key isn't allowed to do this. Check its workspace and limits in the Claude Console.
error-ai-rate-limited = Claude rate limited the request. Try again shortly.
error-ai-spend-limit = Your Claude API spend limit is reached or your credit is used up. Check them in the Claude Console.
error-ai-overloaded = Claude is busy. Try again in a moment.
error-ai-api = The Claude API returned an error.
error-ai-connection = The Claude API couldn't be reached. Check the internet connection.
error-ai-refused = { $detail ->
    [cyber] Claude declined to read this page: its safety checks took it to be about cybersecurity.
    [bio] Claude declined to read this page: its safety checks took it to be about biology.
   *[other] Claude declined to read this page.
}
error-ai-too-long = Claude's reply was cut off, as the page is too long to read in one go.
error-ai-bad-response = Claude's reply couldn't be read.
error-ai-cancelled = Stopped.
error-ai-keyring = The key couldn't be read from or saved to the system's keychain.

settings-title = Settings
ai-assist = AI assist
ai-assist-help = Improve with AI sends a page image to Anthropic's Claude, which reads it again: best for handwriting and hard pages. Suggest with AI in Document Details sends the document text to Claude for a description and keywords. Both need your own API key.
ai-key-steps = To get an API key:
ai-key-step-1 = Sign in or create an account in the Claude Console.
ai-key-step-2 = Add credit under Billing. The API is pay as you go and separate from a Claude.ai subscription.
ai-key-step-3 = Open API keys, click Create key and name it, for example Scanman.
ai-key-step-4 = Copy the key (it starts with sk-ant- and is shown only once), paste it below and click Save.
ai-link-console = Claude Console
ai-link-billing = Billing
ai-link-keys = API keys
ai-key = API key
ai-key-saved = Key saved in the system's keychain
ai-key-none = No key saved
ai-key-save = Save
ai-key-test = Test Key
ai-key-test-help = Checks the key with Anthropic. Nothing is generated, so it costs nothing.
ai-key-testing = Testing…
ai-key-works = Key works
ai-assist-footer = Anthropic's Claude API gets a page image only when you press Improve with AI, and the document text only when you press Suggest with AI. Each costs a small amount. Testing the key costs nothing.

# Improve with AI
error-ai-page-changed = The page changed while Claude was reading it. Improve it with AI again.
ai-improve = Improve with AI
ai-improve-help = Send the page's image to Claude to read again: best for handwriting and hard pages. Claude's text replaces the page's; Undo brings it back.
ai-improving-start = Sending to Claude…
ai-improving = Claude is reading… { $chars } characters
ai-improving-mark = Claude is reading this page
ai-mark = Claude has read this page
ai-waiting = Waiting for its turn to be read by Claude
ai-run-progress = Improving with AI: { $done } of { $total } pages done.
ai-run-paused = { $why ->
    [aiRateLimited] Claude is limiting usage. The rest go on by themselves after a pause.
    [aiConnection] The Claude API can't be reached. Trying again shortly.
   *[other] Claude is busy. Trying again shortly.
}
ai-run-stop = Stop
ai-run-stop-help = Stop reading the pages left. Pages already read keep Claude's text.
ai-run-done = { $count ->
    [one] Claude read one page.
   *[other] Claude read { $count } pages.
}
ai-run-failed = { $count ->
    [one] One page couldn't be read:
   *[other] { $count } pages couldn't be read:
}
ai-run-retry = Retry Failed Pages
ai-cancel = Cancel
ai-cancel-help = Stop Claude reading this page. The page's text stays as it is.
ai-improve-title = You've changed page { $number }'s text. Replace it with Claude's text?
ai-improve-detail = What you typed on this page is replaced by what Claude reads from the image. Undo brings it back.
ai-improve-many-help = Send the selected pages' images to Claude to read again. Claude's text replaces each page's; Undo brings it back, a page at a time.
ai-improve-many-title = You've changed the text of pages { $pages }. Replace it with Claude's text?
ai-improve-many-detail = What you typed on these pages is replaced by what Claude reads from their images. Undo brings it back.
ai-undo-improve = Undo Improve with AI
ai-redo-improve = Redo Improve with AI
ai-suggest = Improve with AI

# Fill Gaps
gaps-fill = Fill Gaps ({ $count })
gaps-fill-help = Fill in the words marked [?], with the matching part of the scan shown
gaps-title = Fill Gaps
gaps-counter = Gap { $number } of { $count }
gaps-all-filled = All gaps filled
gaps-view-help = Drag or scroll to move the page. Hold { $key } and scroll, or pinch, to zoom. Double-click to switch between the whole page and the gap.
gaps-zoom-in = Zoom In
gaps-zoom-out = Zoom Out
gaps-back = Back to Gap
gaps-whole = Whole Page
gaps-approximate = Approximate location
gaps-approximate-help = The place is estimated from the rows of writing on the scan. Move and zoom to find the exact spot.
gaps-editor-help = Text around the gap. The [?] is selected: type to replace it, and correct other words too if needed.
gaps-return-help = Return goes to the next gap. Shift-Return starts a new line.
gaps-previous = Previous
gaps-next = Next
gaps-leave = Leave as [?]
gaps-leave-help = Keep the [?] mark for this gap and go to the next one
gaps-done = Done
gaps-done-help = Save the filled text as the page's text ({ $keys }). Cancel discards all changes made here.

split-help = Drag to change the widths of the scan and the text. Double-click for equal widths.

# The document text: the pages' texts, with a marker and its break toggle before each page
document-title = Document Text
document-empty = The document text is empty.
document-page-marker = — Page { $number } —
document-markers-help = These “— Page —” lines mark where each scanned page starts; the exports leave them out. The button on each says whether the paragraph continues onto the page.
break-continues = ↪ continues
break-breaks = ¶ break
break-continues-help = The paragraph goes on from the page before onto this one: the Markdown, the PDF from the document text and the web page join it into one paragraph, a word hyphenated over the page into one word. Click to start a new paragraph here instead.
break-breaks-help = A new paragraph starts on this page: the exports keep it apart from the page before. Click to have the paragraph continue across the page instead.
break-guessed-help = Guessed from how the page before ends and this one starts, until you set it.
break-set-help = Set by you; Undo ({ $keys }) takes it back.

# The editor: Find & Replace, Markdown
find-and-replace = Find & Replace
text-reading = Reading
text-correcting = Correcting
find-help = { $next } finds the next one, { $previous } the one before.
find-find = Find
find-replace-field = Replace
find-next = Next
find-previous = Previous
find-no-results = No results
find-invalid = Not a valid regular expression
find-match-case = Match case
find-regexp = Regular expression
find-by-word = Whole words
find-replace = Replace
find-replace-all = Replace All
find-replace-read-only = This text is read-only.
find-current = current match
find-on-line = on line
find-replaced-count = Replaced { $n } matches
find-replaced-on-line = Replaced the match on line { $n }
find-go-to-line = Go to line
find-go = Go
image-no-area-help = This image has no area yet. With the cursor here, drag on the scan to mark it.
image-no-caption-help = Add a caption: replace “{ $caption }” with a short description of the image.
preview = Preview
preview-help = Show the document text as it will be exported: headings, lists, tables and images. It opens where the text was.
preview-failed = The preview couldn't be made.
preview-missing-figure = This image has no area yet: mark it on the scan in the text.
page-read-again-help = Read the page's text from the scan again. Text taken from Claude or typed on this page is replaced by what's read.
page-read-again-title = You've changed page { $number }'s text. Replace it with the text read again?
page-read-again-detail = What you typed on this page is replaced by what's read from the scan.
page-read-again-many-help = Read the selected pages' texts from their scans again. Text taken from Claude or typed on them is replaced by what's read.
page-read-again-many-title = You've changed the text of pages { $pages }. Replace it with the text read again?
page-read-again-many-detail = What you typed on these pages is replaced by what's read from their scans.
error-no-area = The image area couldn't be changed like that (too small, off the page or folded over itself), so it stays as it was.
error-spelling = Spelling couldn't be checked: { $detail }
image-area-caption = Image
image-area-add = Add Image Area
image-area-add-help = Mark a picture on the page: drag over it. Its image tag goes into the text where it is on the page.
image-area-draw-hint = Drag over the picture to mark its area. Esc cancels.
image-area-selected-hint = Drag the corners or edges to fit the picture: an edge moves straight in or out. Hold { $key } to turn it by a corner or skew it by an edge, Shift to make a corner stick to a right angle or level or plumb with its neighbors (with { $key }: turn in half degrees). Delete removes it, Esc lets go.
image-area-fit = Fit Corners
image-area-fit-help = Move the area's corners onto the edges of the photo or card found there
image-area-fit-none = No photo or card was found there. The area stays as it was.
image-area-remove = Remove
image-area-remove-help = Remove the image area and its image tags from the texts (Delete)
image-area-undo-add = Undo Add Image Area
breaks-undo-join = Undo Join Paragraphs Across Pages
breaks-redo-join = Redo Join Paragraphs Across Pages
breaks-undo-keep = Undo Keep Page Breaks
breaks-redo-keep = Redo Keep Page Breaks
image-area-undo-change = Undo Change Image Area
image-area-undo-fit = Undo Fit Corners
image-area-undo-remove = Undo Remove Image Area
details = Details
details-help = The document's details (title, author, date…), written into the exports' metadata
details-title = Document Details
details-caption = Written into the exports' metadata (file properties), not into their text.
details-suggest = Suggest with AI
details-suggest-help = Ask AI (Claude) to suggest a description and keywords, and the author and date where the document states them. The language is detected from the text.
details-suggesting = Asking Claude…
details-suggestion = Suggested by AI
details-use = Use
details-dismiss = Dismiss
details-done = Done
details-title-field = Title
details-author = Author
details-author-placeholder = First Name Last Name
details-date = Date
details-date-day = Day
details-date-month = Month
details-date-year = Year
details-date-none = No Date
details-date-pick = Pick the date from a calendar
details-date-calendar = Calendar
details-date-placeholder = Jan 1, 1950
details-date-typed-help = Type the date, like Mar 14, 1987 or 14.3.1987, or pick it from the calendar.
calendar-previous-month = Previous Month
calendar-next-month = Next Month
calendar-year-help = Choose the year: scroll, or type it
details-date-invalid = “{ $typed }” isn't a date: write it like Mar 14, 1987 or 14.3.1987.
details-year-invalid = “{ $typed }” isn't a year.
details-language = Language
details-language-other = Other…
details-language-code-help = A language code (BCP 47), such as “smn” for Inari Sami
details-description = Description
details-description-placeholder = A short description of the document
details-keywords = Keywords
details-keywords-placeholder = subject, place, year
details-source = Source
details-source-placeholder = E.g. an archive or a collection

## Spelling
spelling-no-suggestions = No Suggestions
spelling-learn = Learn Word
spelling-ignore = Ignore

## Edit > Undo and Redo: the typing in a text, or the application's last change
edit-undo = Undo
edit-redo = Redo
image-area-redo-add = Redo Add Image Area
image-area-redo-change = Redo Change Image Area
image-area-redo-fit = Redo Fit Corners
image-area-redo-remove = Redo Remove Image Area

## Export
export = Export…
export-help = Export the document: as PDFs, Markdown, a web page or a Scanman document, into one folder
export-title = Export “{ $title }”
export-location = Location:
export-choose = Choose…
export-choose-prompt = Choose where the export's folder goes
export-folder-note = Everything goes into one folder named after the document's title.
export-many-title = Export { $count } Documents
export-many-note = Each document goes into a folder of its own, named after its title.
export-many-update = replaces an earlier export
export-warning-of = { $title }: { $warning }
export-folder-update = The folder “{ $name }” is already there, empty or with an earlier export: the files of this export replace those of the same names.
export-folder-numbered = A folder named “{ $taken }” is already there with other files in it, so the export goes into a new folder, “{ $name }”.
export-scans-pdf = Searchable PDF of the Scans
export-scans-pdf-help = The scanned pages as a PDF, with their text as an invisible layer so that the PDF can be searched and its text copied.
export-text-pdf = PDF from the Document Text
export-text-pdf-help = The document text typeset anew on A4 pages, with its headings, images and tables, without the scans.
export-markdown = Markdown
export-markdown-help = The document text as a Markdown file, with its images in the images folder next to it.
export-website = Web Page (index.html)
export-website-help = The document text as a web page that opens in any browser, with its images in the images folder next to it.
export-scanman-document = Scanman Document
export-scanman-document-help = The whole document in one file, with its scans, texts and image areas, for someone else to go on editing. They add it to their Scanman with Import Document…
export-attention = Some pages need attention
export-warning-image-missing = The image of page { $page } is missing, so the PDF of the scans leaves it out.
export-warning-reading = Page { $page } is still being read.
export-warning-cut-off = Page { $page } may be cut off.
export-confirm = Export
export-exporting = Exporting…
export-untitled = Untitled
export-original-file = { $name } (original)
export-date = Date: { $date }
export-source = Source: { $source }
error-export-failed = The export couldn't be written: { $detail }

## Settings

settings-general = General
settings-ui-language = Application language
settings-ui-language-system = System default
settings-appearance = Appearance
settings-appearance-system = System
settings-appearance-light = Light
settings-appearance-dark = Dark
settings-language-packs-help = Download the languages your documents are in, or remove ones you no longer need.

## Menu bar ({ $app } is the application's name)

menu-about = About { $app }
menu-settings = Settings…
menu-services = Services
menu-hide = Hide { $app }
menu-hide-others = Hide Others
menu-show-all = Show All
menu-quit = Quit { $app }
menu-exit = Exit
menu-file = File
menu-new-set = New Document…
menu-import-document = Import Document…
menu-scan-page = Scan Page
menu-import-files = Import Images or PDF…
menu-export = Export…
menu-close-window = Close Window
menu-edit = Edit
menu-undo = Undo
menu-redo = Redo
menu-cut = Cut
menu-copy = Copy
menu-paste = Paste
menu-select-all = Select All
menu-find = Find…
menu-view = View
menu-fullscreen = Enter Full Screen
menu-full-screen = Full Screen
menu-window = Window
menu-minimize = Minimize
menu-zoom = Zoom
menu-bring-all-to-front = Bring All to Front
menu-help = Help
menu-website = { $app } Website

## About

about-title = About { $app }
about-version = Version { $version }
about-license = { $app } is free software under the MIT License.
about-license-link = MIT License
about-website = Website
about-built-with = Built with
about-role-ocr = reads the text
about-role-images = handles images for Tesseract
about-role-models = Tesseract's language models
about-role-detect = detects the text's language
about-role-typeset = typesets the PDF of the text
about-role-pdf = writes the PDF of the scans
about-role-markdown = reads Markdown
about-role-font = font in the PDFs
about-role-window = the application's window
about-role-editor = the text editor
about-role-ui = the user interface
about-role-icons = some of the button icons
about-role-translations = translations
about-spelling = Spelling
about-spelling-help = Spelling is checked by a separate program, the spelling helper, which is downloaded with the first language pack that has spelling. It and the Finnish dictionary (Voikko) are under the GNU General Public License, version 2 or later; the other dictionaries' licenses are shown in Manage Languages. { $app } itself contains nothing under the GPL.
about-all = All third-party components ({ $count })
about-license-texts = Show All License Texts

## Importing files as pages

import-files = Import Images or PDF…
import-files-help = Add image files or the pages of PDF files as pages at the end of the document ({ $keys }). You can also drag them onto the page list.
import-files-prompt = Choose images or PDF files to add as pages
import-files-kind = Images and PDF files
import-progress = Importing pages… { $done } / { $total }
error-import-unsupported = These files can't be added as pages: { $detail }. PNG, JPEG, TIFF and HEIC images can, and undamaged PDF files without a password.

## Next Unknown Word

menu-spelling = Spelling
menu-next-unknown-word = Next Unknown Word

## Updates

menu-check-updates = Check for Updates…
settings-updates = Look for new versions automatically
settings-updates-help = At most once a day, { $app } asks GitHub for the newest version's number. Nothing is downloaded before you choose to update.
update-checking = Looking for a new version…
update-none-title = { $app } is up to date
update-none = Version { $version } is the newest.
update-found-title = { $app } { $version } is available
update-found = You have version { $current }. { $app } downloads the new version, installs it and starts again. Your documents stay as they are.
update-install = Update
update-later = Later
update-installing = Installing the new version. { $app } starts again in a moment.
update-open = Update…
update-releases = Release page
error-update-check = GitHub couldn't be asked for a new version. Check the internet connection and try again.
error-update-failed = The new version couldn't be installed, so nothing changed. Try again, or download it from the release page.
error-update-busy = Scanman is scanning, importing or having Claude read pages. Update when that's finished.

## Importing documents

document-file-kind = Scanman documents
import-document = Import Document
import-document-help = Add a Scanman document exported by someone else, or on another computer
import-document-prompt = Choose a Scanman document to import
import-document-working = Importing the document…
document-there-title = “{ $name }” is already in your library
document-there-detail = The file has another version of it. Replace moves the version in your library to the Trash and puts the one in the file in its place. Keep Both adds the one in the file as a document of its own.
document-there-here = In your library: changed { $date }
document-there-file = In the file: changed { $date }
keep-both = Keep Both
error-document-file = This file can't be imported: it isn't a Scanman document, or it's damaged. Ask for it to be exported again.
error-document-newer = This document was exported from a newer version of Scanman. Update Scanman and import it again.
