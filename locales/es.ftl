# La interfaz de Scanman en español. Los textos que faltan se muestran en inglés.
# Siempre "aplicación", nunca "app". Se tutea al usuario.

## Documents

sets-title = Documentos
set-new = Nuevo documento
set-new-help = Crear un documento nuevo
set-new-title = Nuevo documento
set-untitled = Documento sin título
set-name = Nombre
set-rename = Renombrar…
set-more = Renombrar o eliminar
sets-selected = { $count } documentos seleccionados
set-rename-title = Renombrar documento
set-delete = Eliminar documento…
set-delete-title = ¿Trasladar el documento { $name } a la papelera?
set-delete-detail = Su carpeta, con los escaneos y sus textos, va a la papelera, donde aún puedes recuperarla.
set-delete-many = Eliminar { $count } documentos…
set-delete-many-title = ¿Trasladar { $count } documentos a la papelera?
set-delete-many-detail = Sus carpetas, con los escaneos y sus textos, van a la papelera, donde aún puedes recuperarlas.
set-menu-one-document = Funciona con un documento a la vez
set-export-many-help = Exportar juntos los documentos seleccionados, cada uno en su propia carpeta
set-export-left-out = { $count ->
    [one] Uno de los documentos seleccionados no tiene páginas, así que se omite.
   *[other] { $count } de los documentos seleccionados no tienen páginas, así que se omiten.
}
set-export-many-none = Ninguno de los documentos seleccionados tiene aún páginas que exportar
set-pages = { $count ->
    [one] 1 página
   *[other] { $count } páginas
}
no-sets = No hay documentos
no-sets-help = Cada documento es una carpeta propia para sus páginas escaneadas.
no-set-selected = Selecciona un documento
no-set-selected-help = Elige un documento a la izquierda o crea uno nuevo.

## Languages

text-language = Idioma del texto
text-language-help = El idioma en el que están escritas las páginas. El reconocimiento de texto lo usa.
language-detect = Detectar automáticamente
language-detect-among = Elige entre: { $languages }
language-detect-none = Detectar automáticamente necesita al menos dos idiomas descargados.
download-failed = La descarga ha fallado
retry = Reintentar
reading-downloading-language = Descargando { $language }… { $percent } %
reading-download-failed = No se ha podido descargar { $language }. Comprueba la conexión a internet.
manage-languages = Gestionar idiomas…
languages-title = Paquetes de idioma
languages-help = Un paquete de idioma contiene lo que Scanman necesita para leer un idioma, reconocerlo y revisar su ortografía. Solo se pueden elegir idiomas descargados para un documento, y Detectar automáticamente elige entre ellos.
language-downloaded = Descargado
language-spelling = Ortografía: { $licence }
licence-and = y
licence-or = o
language-spelling-missing = Ortografía no descargada
languages-spelling-help = Cada diccionario ortográfico tiene su propia licencia, indicada bajo el idioma. El asistente de ortografía (GPL-2.0-or-later) se descarga con el primero.
languages-download = { $count ->
    [one] Descargar 1 idioma ({ $size })
   *[other] Descargar { $count } idiomas ({ $size })
}
languages-download-none = Descargar
language-missing = { $language } (no descargado)
language-pack-missing = El paquete de idioma { $language } no está descargado, así que las páginas no se leen.
language-none = Descarga primero un paquete de idioma.
reading-pack-missing = Las páginas esperan el paquete de idioma { $language }.

## Pages

page-number = Página { $number }
no-pages = Todavía no hay páginas
no-pages-help = Coloca una página boca abajo en la esquina del escáner, haz clic en Añadir página y elige Escanear página, o importa imágenes o un archivo PDF. También puedes arrastrar archivos aquí.
drag-help = Arrastra las páginas para cambiar su orden.
no-page-selected = Ninguna página seleccionada
no-page-selected-help = Selecciona una página para ver el escaneo, el resultado de la revisión y el texto.
status-not-read = Aún no leída
status-reading = Leyendo…
status-waiting = Esperando el paquete de idioma { $language }
status-ok = No se han encontrado problemas
status-warning = Revisa esta página
status-error = Puede que la página esté cortada
status-image-missing = Falta el archivo de imagen

page-read-again = Volver a leer
page-rotate-left = Girar a la izquierda
page-rotate-right = Girar a la derecha
page-rotate = Girar
page-rotate-many-help = Gira cada una de las páginas seleccionadas un cuarto de vuelta
page-rescan-help = Volver a escanear esta página en su lugar
page-rescan-no-scanner = No hay ningún escáner listo. Comprueba que esté encendido y conectado.
page-menu-one-page = Funciona con una página a la vez
page-rescan = Volver a escanear
page-remove = Eliminar página
page-move-first = Mover al principio
page-move-last = Mover al final
page-remove-title = ¿Eliminar la página { $number }?
page-remove-detail = Su imagen va a la papelera y su texto se quita del documento.
page-remove-many = Eliminar { $count } páginas
page-remove-many-title = ¿Eliminar { $count } páginas?
page-remove-many-detail = Sus imágenes van a la papelera y sus textos se quitan del documento.
page-rescan-title = Has cambiado el texto de la página { $number }. ¿Volver a escanearla?
page-rescan-detail = El escaneo nuevo se lee desde cero, así que lo que escribiste en esta página se sustituye.

## Scan view

fit-page = Página entera
fit-width = Ajustar al ancho
scan-view-help = Arrastra o desplázate para mover el escaneo. Mantén pulsada { $key } y desplázate, o pellizca, para hacer zoom.
page-area = Área de página
page-area-paper = Ajustada al borde del papel.
page-area-text = Ajustada al texto; revisa los bordes.
page-area-hand = Fijada a mano.
page-area-whole = No se ha encontrado nada a lo que ajustarla: el escaneo entero.
page-area-not-yet = Se ajusta cuando la página se lee.
page-area-angle = Ángulo
page-area-angle-help = Gira el área: arrastra una esquina con { $key } pulsada, escribe los grados o pulsa { $key }-← y { $key }-→ (con Mayúsculas para grados enteros).
page-area-paper-size = Tamaño del papel
page-area-custom = Personalizado
page-area-width = Ancho
page-area-height = Alto
page-area-unit = Unidad
page-area-no-resolution = La imagen no indica su resolución, así que el tamaño de la página no se puede fijar en milímetros.
page-area-together = { $count } páginas superpuestas
page-area-move-hint = Arrastra para mover el área
page-area-reset-help-many = Ajustar de nuevo cada página a su página detectada
page-area-menu-help-many = Fijar una sola área de página para todas las páginas seleccionadas, con sus escaneos superpuestos. OK se la da a todas.
page-area-reset = Detectar automáticamente
page-area-done = OK
page-area-turn-hint = Arrastra una esquina con { $key } pulsada para girar
page-area-reset-help = Ajustar de nuevo a la página detectada
page-area-done-help = Guardar el área de página y terminar de editarla
page-area-cancel-help = Dejar de editar y descartar los cambios
page-area-unsaved-title = ¿Guardar los cambios del área de página?
page-area-unsaved-detail = La página se vuelve a leer con la nueva área.
page-area-save = Guardar
page-area-discard = Descartar cambios
page-area-keep-editing = Seguir editando
page-image-alt = Escaneo de la página { $number }
image-missing-detail = El archivo de imagen de esta página no está en la carpeta de páginas del documento. La página y su texto se conservan. Vuelve a poner el archivo o escanea la página de nuevo.

## Page check

check-not-read = La página se revisa cuando se ha leído.
issue-dismiss = Descartar
issue-dismiss-help = Descartar: lo he revisado y está bien
issue-restore = Restaurar
issue-text-at-edge = { $edge ->
    [top] El texto llega hasta el borde superior del escáner, así que probablemente parte de la página está cortada. Mueve la página y vuelve a escanear.
    [bottom] El texto llega hasta el borde inferior del escáner, así que probablemente parte de la página está cortada. Mueve la página y vuelve a escanear.
    [left] El texto llega hasta el borde izquierdo del escáner, así que probablemente parte de la página está cortada. Mueve la página y vuelve a escanear.
   *[right] El texto llega hasta el borde derecho del escáner, así que probablemente parte de la página está cortada. Mueve la página y vuelve a escanear.
}
issue-ink-at-edge = { $edge ->
    [top] Puede que la página siga más allá del borde superior del escáner. Comprueba que no se haya cortado nada y mueve la página si hace falta.
    [bottom] Puede que la página siga más allá del borde inferior del escáner. Comprueba que no se haya cortado nada y mueve la página si hace falta.
    [left] Puede que la página siga más allá del borde izquierdo del escáner. Comprueba que no se haya cortado nada y mueve la página si hace falta.
   *[right] Puede que la página siga más allá del borde derecho del escáner. Comprueba que no se haya cortado nada y mueve la página si hace falta.
}
issue-tilted = El texto está inclinado unos { $degrees }°. Gira el área de página para que coincida, o endereza la página sobre el cristal y vuelve a escanear.
issue-blank = La página parece en blanco. Comprueba que se colocó boca abajo.
issue-no-text = No se ha encontrado texto en esta página.
issue-hard-to-read = El texto era difícil de leer, algo habitual en la escritura a mano. Revisa y corrige el texto de la derecha.

## Text


## Scanning

scan-page = Escanear página
scan-page-help = Escanear una página y añadirla al final
add-page = Añadir página
add-page-help = Escanear una página ({ $scan }) o importar imágenes o un PDF ({ $import }), al final
scan-cancel = Cancelar
scan-cancel-help = Detener el escaneo en curso
scanner = Escáner
scanner-looking = Buscando escáneres…
scanner-none = No se han encontrado escáneres
scanner-none-help = Comprueba que el escáner esté encendido y conectado.
scanner-connecting = Conectando con el escáner…
scanner-scanning = Escaneando… { $percent } %
resolution = Resolución
dpi-150 = 150 ppp (rápido)
dpi-300 = 300 ppp (recomendado)
dpi-600 = 600 ppp (escritura pequeña o tenue)
color-mode = Color
color-gray = Escala de grises
color-color = Color

## Reading

reading-progress = Leyendo páginas… { $done } / { $total }
reading-waiting = { $pages ->
    [one] 1 página lo espera.
   *[other] { $pages } páginas lo esperan.
}
reading-download = Descargar ({ $size })
reading-downloading = Descargando… { $percent } %

## Buttons

ok = Aceptar
cancel = Cancelar
create = Crear
rename = Renombrar
delete = Trasladar a la papelera
remove = Eliminar
replace = Sustituir
rescan = Volver a escanear
close = Cerrar

## Errors

error-title = Algo ha fallado
error-on-page = Página { $number }: { $message }
error-library = No se ha podido leer o escribir la carpeta de la biblioteca.
error-no-set = El documento ya no está.
error-no-page = La página ya no está.
error-set-exists = Ya existe un documento con este nombre.
error-save = No se ha podido guardar el documento.
error-scanner-busy = Ya hay un escaneo en curso.
error-no-scanner = No se ha encontrado ningún escáner. Comprueba que el escáner esté encendido y conectado.
error-scanner-disconnected = El escáner se ha desconectado.
error-scanner-no-answer = El escáner no ha respondido. Apágalo y vuelve a encenderlo, o vuelve a conectar su cable, e inténtalo de nuevo.
error-scan-failed = El escaneo ha fallado: { $detail }
error-read-failed = No se ha podido leer la página.
error-unsupported-language = Este idioma no se puede leer.
error-unsupported-script = La página está en una escritura que Scanman aún no puede leer.
error-no-detection-models = Faltan los modelos para detectar el idioma. Elige en su lugar el idioma del texto del documento.
error-no-detection-languages = Detectar automáticamente necesita idiomas descargados. Descárgalos en Idioma del texto → Gestionar idiomas…
error-download-failed = No se ha podido descargar el paquete de idioma. Comprueba la conexión a internet e inténtalo de nuevo.
error-image-failed = No se ha podido cambiar la imagen de la página.
error-details = Detalles: { $detail }
error-ai-no-key = Añade primero tu clave de API: Ajustes ({ $settings }) → Ayuda de IA.
error-ai-invalid-key = Se ha rechazado la clave de API. Revísala en Ajustes → Ayuda de IA.
error-ai-forbidden = La clave de API no tiene permiso para hacer esto. Revisa su espacio de trabajo y sus límites en la Claude Console.
error-ai-rate-limited = Claude ha limitado la solicitud por exceso de peticiones. Inténtalo de nuevo en breve.
error-ai-spend-limit = Has alcanzado el límite de gasto de la API de Claude o se ha agotado el saldo. Revísalos en la Claude Console.
error-ai-overloaded = Claude está ocupado. Inténtalo de nuevo dentro de un momento.
error-ai-api = La API de Claude ha devuelto un error.
error-ai-connection = No se ha podido contactar con la API de Claude. Comprueba la conexión a internet.
error-ai-refused = { $detail ->
    [cyber] Claude se ha negado a leer esta página: sus controles de seguridad la consideraron sobre ciberseguridad.
    [bio] Claude se ha negado a leer esta página: sus controles de seguridad la consideraron sobre biología.
   *[other] Claude se ha negado a leer esta página.
}
error-ai-too-long = La respuesta de Claude se ha cortado, porque la página es demasiado larga para leerla de una vez.
error-ai-bad-response = No se ha podido leer la respuesta de Claude.
error-ai-cancelled = Detenido.
error-ai-keyring = No se ha podido leer la clave del llavero del sistema ni guardarla en él.

settings-title = Ajustes
ai-assist = Ayuda de IA
ai-assist-help = Mejorar con IA envía la imagen de una página a Claude, de Anthropic, que la vuelve a leer: ideal para la escritura a mano y las páginas difíciles. Sugerir con IA, en Datos del documento, envía el texto del documento a Claude para obtener una descripción y palabras clave. Ambos necesitan tu propia clave de API.
ai-key-steps = Para obtener una clave de API:
ai-key-step-1 = Inicia sesión o crea una cuenta en la Claude Console.
ai-key-step-2 = Añade saldo en Billing. La API se paga según el uso y no está incluida en una suscripción de Claude.ai.
ai-key-step-3 = Abre API keys, haz clic en Create key y ponle un nombre a la clave, por ejemplo Scanman.
ai-key-step-4 = Copia la clave (empieza por sk-ant- y solo se muestra una vez), pégala abajo y haz clic en Guardar.
ai-link-console = Claude Console
ai-link-billing = Billing
ai-link-keys = API keys
ai-key = Clave de API
ai-key-saved = Clave guardada en el llavero del sistema
ai-key-none = No hay ninguna clave guardada
ai-key-save = Guardar
ai-key-test = Probar clave
ai-key-test-help = Comprueba la clave con Anthropic. No se genera nada, así que no cuesta nada.
ai-key-testing = Probando…
ai-key-works = La clave funciona
ai-assist-footer = La API de Claude de Anthropic recibe una imagen de página solo cuando pulsas Mejorar con IA, y el texto del documento solo cuando pulsas Sugerir con IA. Cada uso cuesta una pequeña cantidad. Probar la clave no cuesta nada.

# Improve with AI
error-ai-page-changed = La página ha cambiado mientras Claude la leía. Vuelve a mejorarla con IA.
ai-improve = Mejorar con IA
ai-improve-help = Enviar la imagen de la página a Claude para que la vuelva a leer: ideal para la escritura a mano y las páginas difíciles. El texto de Claude sustituye al de la página; Deshacer lo recupera.
ai-improving-start = Enviando a Claude…
ai-improving = Claude está leyendo… { $chars } caracteres
ai-improving-mark = Claude está leyendo esta página
ai-mark = Claude ha leído esta página
ai-waiting = Esperando su turno para que Claude la lea
ai-run-progress = Mejorando con IA: { $done } de { $total } páginas listas.
ai-run-paused = { $why ->
    [aiRateLimited] Claude está limitando el uso. El resto seguirá solo tras una pausa.
    [aiConnection] No se puede contactar con la API de Claude. Se volverá a intentar en breve.
   *[other] Claude está ocupado. Se volverá a intentar en breve.
}
ai-run-stop = Detener
ai-run-stop-help = Dejar de leer las páginas que quedan. Las ya leídas conservan el texto de Claude.
ai-run-done = { $count ->
    [one] Claude ha leído una página.
   *[other] Claude ha leído { $count } páginas.
}
ai-run-failed = { $count ->
    [one] No se ha podido leer una página:
   *[other] No se han podido leer { $count } páginas:
}
ai-run-retry = Reintentar las fallidas
ai-cancel = Cancelar
ai-cancel-help = Detener la lectura de esta página por Claude. El texto de la página se queda como está.
ai-improve-title = Has cambiado el texto de la página { $number }. ¿Sustituirlo por el texto de Claude?
ai-improve-detail = Lo que escribiste en esta página se sustituye por lo que Claude lee en la imagen. Deshacer lo recupera.
ai-improve-many-help = Enviar las imágenes de las páginas seleccionadas a Claude para que las vuelva a leer. El texto de Claude sustituye al de cada página; Deshacer lo recupera página a página.
ai-improve-many-title = Has cambiado el texto de las páginas { $pages }. ¿Sustituirlo por el texto de Claude?
ai-improve-many-detail = Lo que escribiste en estas páginas se sustituye por lo que Claude lee en sus imágenes. Deshacer lo recupera.
ai-undo-improve = Deshacer Mejorar con IA
ai-redo-improve = Rehacer Mejorar con IA
ai-suggest = Mejorar con IA

# Fill Gaps
gaps-fill = Rellenar huecos ({ $count })
gaps-fill-help = Completar las palabras marcadas con [?], mostrando la parte correspondiente del escaneo
gaps-title = Rellenar huecos
gaps-counter = Hueco { $number } de { $count }
gaps-all-filled = Todos los huecos rellenados
gaps-view-help = Arrastra o desplázate para mover la página. Mantén pulsada { $key } y desplázate, o pellizca, para hacer zoom. Haz doble clic para cambiar entre la página entera y el hueco.
gaps-zoom-in = Ampliar
gaps-zoom-out = Reducir
gaps-back = Volver al hueco
gaps-whole = Página entera
gaps-approximate = Ubicación aproximada
gaps-approximate-help = La ubicación se estima a partir de las líneas de escritura del escaneo. Desplázate y haz zoom para encontrar el punto exacto.
gaps-editor-help = Texto alrededor del hueco. El [?] está seleccionado: escribe para sustituirlo, y corrige también otras palabras si hace falta.
gaps-return-help = Retorno pasa al siguiente hueco. Mayúsculas-Retorno empieza una línea nueva.
gaps-previous = Anterior
gaps-next = Siguiente
gaps-leave = Dejar como [?]
gaps-leave-help = Mantener la marca [?] en este hueco y pasar al siguiente
gaps-done = OK
gaps-done-help = Guardar el texto completado como texto de la página ({ $keys }). Cancelar descarta todos los cambios hechos aquí.

split-help = Arrastra para cambiar el ancho del escaneo y del texto. Haz doble clic para igualarlos.

# The document text: the pages' texts, with a marker and its break toggle before each page
document-title = Texto del documento
document-empty = El texto del documento está vacío.
document-page-marker = — Página { $number } —
document-markers-help = Estas líneas «— Página —» marcan dónde empieza cada página escaneada; las exportaciones las omiten. El botón de cada una indica si el párrafo continúa en la página.
break-continues = ↪ continúa
break-breaks = ¶ salto
break-continues-help = El párrafo continúa de la página anterior en esta: el Markdown, el PDF del texto del documento y la página web lo unen en un solo párrafo, y una palabra dividida entre las páginas en una sola palabra. Haz clic para que aquí empiece un párrafo nuevo.
break-breaks-help = En esta página empieza un párrafo nuevo: las exportaciones lo mantienen separado de la página anterior. Haz clic para que el párrafo continúe a través de la página.
break-guessed-help = Deducido de cómo termina la página anterior y cómo empieza esta, hasta que lo fijes tú.
break-set-help = Fijado por ti; Deshacer ({ $keys }) lo revierte.

# The editor: Find & Replace, Markdown
find-and-replace = Buscar y reemplazar
text-reading = Lectura
text-correcting = Corrección
find-help = { $next } busca el siguiente, { $previous } el anterior.
find-find = Buscar
find-replace-field = Reemplazar
find-next = Siguiente
find-previous = Anterior
find-no-results = No hay resultados
find-invalid = No es una expresión regular válida
find-match-case = Distinguir mayúsculas
find-regexp = Expresión regular
find-by-word = Palabras completas
find-replace = Reemplazar
find-replace-all = Reemplazar todo
find-replace-read-only = Este texto es de solo lectura.
find-current = coincidencia actual
find-on-line = en la línea
find-replaced-count = { $n } coincidencias reemplazadas
find-replaced-on-line = Coincidencia de la línea { $n } reemplazada
find-go-to-line = Ir a la línea
find-go = Ir
image-no-area-help = Esta imagen aún no tiene área. Con el cursor aquí, arrastra sobre el escaneo para marcarla.
image-no-caption-help = Añade un pie de imagen: sustituye «{ $caption }» por una breve descripción de la imagen.
preview = Vista previa
preview-help = Mostrar el texto del documento tal como se exportará: títulos, listas, tablas e imágenes. Se abre donde estaba el texto.
preview-failed = No se ha podido crear la vista previa.
preview-missing-figure = Esta imagen aún no tiene área: márcala en el escaneo desde el texto.
page-read-again-help = Volver a leer el texto de la página a partir del escaneo. El texto tomado de Claude o escrito en esta página se sustituye por lo leído.
page-read-again-title = Has cambiado el texto de la página { $number }. ¿Sustituirlo por el texto leído de nuevo?
page-read-again-detail = Lo que escribiste en esta página se sustituye por lo que se lee del escaneo.
page-read-again-many-help = Volver a leer el texto de las páginas seleccionadas a partir de sus escaneos. El texto tomado de Claude o escrito en ellas se sustituye por lo leído.
page-read-again-many-title = Has cambiado el texto de las páginas { $pages }. ¿Sustituirlo por el texto leído de nuevo?
page-read-again-many-detail = Lo que escribiste en estas páginas se sustituye por lo que se lee de sus escaneos.
error-no-area = El área de imagen no se ha podido cambiar así (demasiado pequeña, fuera de la página o doblada sobre sí misma), así que se queda como estaba.
error-spelling = No se ha podido revisar la ortografía: { $detail }
image-area-caption = Imagen
image-area-add = Añadir área de imagen
image-area-add-help = Marcar una imagen en la página: arrastra sobre ella. Su etiqueta de imagen va al texto en el lugar donde está en la página.
image-area-draw-hint = Arrastra sobre la imagen para marcar su área. Esc cancela.
image-area-selected-hint = Arrastra las esquinas o los bordes para ajustarla a la imagen: un borde se mueve en línea recta hacia dentro o hacia fuera. Mantén pulsada { $key } para girarla desde una esquina o inclinarla desde un borde, y Mayúsculas para que una esquina quede en ángulo recto o alineada en horizontal o vertical con sus vecinas (con { $key }: girar en medios grados). La tecla Eliminar la quita, Esc la suelta.
image-area-fit = Ajustar esquinas
image-area-fit-help = Mover las esquinas del área a los bordes de la foto o tarjeta encontrada ahí
image-area-fit-none = No se ha encontrado ninguna foto ni tarjeta ahí. El área se queda como estaba.
image-area-remove = Eliminar
image-area-remove-help = Eliminar el área de imagen y sus etiquetas de imagen de los textos (tecla Eliminar)
image-area-undo-add = Deshacer Añadir área de imagen
breaks-undo-join = Deshacer Unir párrafos entre páginas
breaks-redo-join = Rehacer Unir párrafos entre páginas
breaks-undo-keep = Deshacer Mantener saltos de página
breaks-redo-keep = Rehacer Mantener saltos de página
image-area-undo-change = Deshacer Cambiar área de imagen
image-area-undo-fit = Deshacer Ajustar esquinas
image-area-undo-remove = Deshacer Eliminar área de imagen
details = Datos
details-help = Los datos del documento (título, autor, fecha…), que se escriben en los metadatos de las exportaciones
details-title = Datos del documento
details-caption = Se escriben en los metadatos de las exportaciones (propiedades del archivo), no en su texto.
details-suggest = Sugerir con IA
details-suggest-help = Pedir a la IA (Claude) que sugiera una descripción y palabras clave, y el autor y la fecha cuando el documento los indique. El idioma se detecta a partir del texto.
details-suggesting = Preguntando a Claude…
details-suggestion = Sugerido por la IA
details-use = Usar
details-dismiss = Descartar
details-done = OK
details-title-field = Título
details-author = Autor
details-author-placeholder = Nombre Apellido
details-date = Fecha
details-date-day = Día
details-date-month = Mes
details-date-year = Año
details-date-none = Sin fecha
details-date-pick = Elegir la fecha en un calendario
details-date-calendar = Calendario
details-date-placeholder = 1 ene 1950
details-date-typed-help = Escribe la fecha, como 14 mar 1987 o 14.3.1987, o elígela en el calendario.
calendar-previous-month = Mes anterior
calendar-next-month = Mes siguiente
calendar-year-help = Elige el año: desplázate o escríbelo
details-date-invalid = «{ $typed }» no es una fecha: escríbela como 14 mar 1987 o 14.3.1987.
details-year-invalid = «{ $typed }» no es un año.
details-language = Idioma
details-language-other = Otro…
details-language-code-help = Un código de idioma (BCP 47), como «smn» para el sami de Inari
details-description = Descripción
details-description-placeholder = Una breve descripción del documento
details-keywords = Palabras clave
details-keywords-placeholder = tema, lugar, año
details-source = Fuente
details-source-placeholder = P. ej., un archivo o una colección

## Spelling
spelling-no-suggestions = No hay sugerencias
spelling-learn = Aprender palabra
spelling-ignore = Ignorar

## Edit > Undo and Redo: the typing in a text, or the application's last change
edit-undo = Deshacer
edit-redo = Rehacer
image-area-redo-add = Rehacer Añadir área de imagen
image-area-redo-change = Rehacer Cambiar área de imagen
image-area-redo-fit = Rehacer Ajustar esquinas
image-area-redo-remove = Rehacer Eliminar área de imagen

## Export
export = Exportar…
export-help = Exportar el documento: como PDF, Markdown, página web o documento de Scanman, en una carpeta
export-title = Exportar «{ $title }»
export-location = Ubicación:
export-choose = Elegir…
export-choose-prompt = Elige dónde va la carpeta de la exportación
export-folder-note = Todo va a una carpeta con el nombre del título del documento.
export-many-title = Exportar { $count } documentos
export-many-note = Cada documento va a su propia carpeta, con el nombre de su título.
export-many-update = sustituye una exportación anterior
export-warning-of = { $title }: { $warning }
export-folder-update = La carpeta «{ $name }» ya existe, vacía o con una exportación anterior: los archivos de esta exportación sustituyen a los que tengan el mismo nombre.
export-folder-numbered = Ya existe una carpeta llamada «{ $taken }» con otros archivos, así que la exportación va a una carpeta nueva, «{ $name }».
export-scans-pdf = PDF con búsqueda de los escaneos
export-scans-pdf-help = Las páginas escaneadas como PDF, con su texto como una capa invisible para que se pueda buscar en el PDF y copiar su texto.
export-text-pdf = PDF del texto del documento
export-text-pdf-help = El texto del documento compuesto de nuevo en páginas A4, con sus títulos, imágenes y tablas, sin los escaneos.
export-markdown = Markdown
export-markdown-help = El texto del documento como archivo Markdown, con sus imágenes en la carpeta images junto a él.
export-website = Página web (index.html)
export-website-help = El texto del documento como página web que se abre en cualquier navegador, con sus imágenes en la carpeta images junto a él.
export-scanman-document = Documento de Scanman
export-scanman-document-help = Todo el documento en un solo archivo, con sus escaneos, textos y áreas de imagen, para que otra persona siga editándolo. Lo añade a su Scanman con Importar documento…
export-attention = Algunas páginas requieren atención
export-warning-image-missing = Falta la imagen de la página { $page }, así que el PDF de los escaneos la omite.
export-warning-reading = La página { $page } aún se está leyendo.
export-warning-cut-off = Puede que la página { $page } esté cortada.
export-confirm = Exportar
export-exporting = Exportando…
export-untitled = Sin título
export-original-file = { $name } (original)
export-date = Fecha: { $date }
export-source = Fuente: { $source }
error-export-failed = No se ha podido escribir la exportación: { $detail }

## Settings

settings-general = General
settings-ui-language = Idioma de la aplicación
settings-ui-language-system = Predeterminado del sistema
settings-appearance = Apariencia
settings-appearance-system = Sistema
settings-appearance-light = Claro
settings-appearance-dark = Oscuro
settings-language-packs-help = Descarga los idiomas en los que están tus documentos, o elimina los que ya no necesites.

## Menu bar ({ $app } is the application's name)

menu-about = Acerca de { $app }
menu-settings = Ajustes…
menu-services = Servicios
menu-hide = Ocultar { $app }
menu-hide-others = Ocultar otros
menu-show-all = Mostrar todo
menu-quit = Salir de { $app }
menu-exit = Salir
menu-file = Archivo
menu-new-set = Nuevo documento…
menu-import-document = Importar documento…
menu-scan-page = Escanear página
menu-import-files = Importar imágenes o PDF…
menu-export = Exportar…
menu-close-window = Cerrar ventana
menu-edit = Edición
menu-undo = Deshacer
menu-redo = Rehacer
menu-cut = Cortar
menu-copy = Copiar
menu-paste = Pegar
menu-select-all = Seleccionar todo
menu-find = Buscar…
menu-view = Visualización
menu-fullscreen = Entrar en pantalla completa
menu-full-screen = Pantalla completa
menu-window = Ventana
menu-minimize = Minimizar
menu-zoom = Zoom
menu-bring-all-to-front = Traer todo al frente
menu-help = Ayuda
menu-website = Sitio web de { $app }

## About

about-title = Acerca de { $app }
about-version = Versión { $version }
about-license = { $app } es software libre con la licencia MIT.
about-license-link = Licencia MIT
about-website = Sitio web
about-built-with = Hecho con
about-role-ocr = lee el texto
about-role-images = procesa las imágenes para Tesseract
about-role-models = modelos de idioma de Tesseract
about-role-detect = detecta el idioma del texto
about-role-typeset = compone el PDF del texto
about-role-pdf = escribe el PDF de los escaneos
about-role-markdown = lee Markdown
about-role-font = tipo de letra de los PDF
about-role-window = la ventana de la aplicación
about-role-editor = el editor de texto
about-role-ui = la interfaz de usuario
about-role-icons = algunos de los iconos de los botones
about-role-translations = traducciones
about-spelling = Ortografía
about-spelling-help = La ortografía la revisa un programa aparte, el asistente de ortografía, que se descarga con el primer paquete de idioma que tiene ortografía. Este y el diccionario finés (Voikko) tienen la licencia GNU General Public License, versión 2 o posterior; las licencias de los otros diccionarios se muestran en Gestionar idiomas. { $app } en sí no contiene nada bajo la GPL.
about-all = Todos los componentes de terceros ({ $count })
about-license-texts = Mostrar todos los textos de licencia

## Importing files as pages

import-files = Importar imágenes o PDF…
import-files-help = Añadir archivos de imagen o las páginas de archivos PDF como páginas al final del documento ({ $keys }). También puedes arrastrarlos a la lista de páginas.
import-files-prompt = Elige las imágenes o los archivos PDF que quieres añadir como páginas
import-files-kind = Imágenes y archivos PDF
import-progress = Importando páginas… { $done } / { $total }
error-import-unsupported = Estos archivos no se pueden añadir como páginas: { $detail }. Las imágenes PNG, JPEG, TIFF y HEIC sí, y también los archivos PDF sin daños y sin contraseña.

## Next Unknown Word

menu-spelling = Ortografía
menu-next-unknown-word = Siguiente palabra desconocida

## Updates

menu-check-updates = Buscar actualizaciones…
settings-updates = Buscar versiones nuevas automáticamente
settings-updates-help = Como máximo una vez al día, { $app } pregunta a GitHub el número de la última versión. No se descarga nada hasta que decidas actualizar.
update-checking = Buscando una versión nueva…
update-none-title = { $app } está actualizado
update-none = La versión { $version } es la más reciente.
update-found-title = { $app } { $version } está disponible
update-found = Tienes la versión { $current }. { $app } descarga la versión nueva, la instala y se vuelve a abrir. Tus documentos se quedan como están.
update-install = Actualizar
update-later = Más tarde
update-installing = Instalando la versión nueva. { $app } se volverá a abrir en un momento.
update-open = Actualizar…
update-releases = Página de la versión
error-update-check = No se ha podido preguntar a GitHub por una versión nueva. Comprueba la conexión a internet e inténtalo de nuevo.
error-update-failed = No se ha podido instalar la versión nueva, así que nada ha cambiado. Inténtalo de nuevo o descárgala de la página de la versión.
error-update-busy = Scanman está escaneando, importando o haciendo que Claude lea páginas. Actualiza cuando termine.

## Compartir documentos

document-file-kind = Documentos de Scanman
import-document = Importar documento
import-document-help = Añadir un documento de Scanman exportado por otra persona o en otro ordenador
import-document-prompt = Elige el documento de Scanman que quieres importar
import-document-working = Importando el documento…
document-there-title = «{ $name }» ya está en tu biblioteca
document-there-detail = El archivo contiene otra versión. Sustituir traslada la versión de tu biblioteca a la papelera y pone la del archivo en su lugar. Conservar ambos añade la del archivo como un documento aparte.
document-there-here = En tu biblioteca: modificado el { $date }
document-there-file = En el archivo: modificado el { $date }
keep-both = Conservar ambos
error-document-file = Este archivo no se puede importar: no es un documento de Scanman o está dañado. Pide que lo vuelvan a exportar.
error-document-newer = Este documento se exportó desde una versión más reciente de Scanman. Actualiza Scanman y vuelve a importarlo.
