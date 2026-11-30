# Cambios

## [1.8.1] - 2026-11-30

### Cambiado
- **«Brillo general» respeta tus ajustes individuales**: si cambias brillo o contraste por separado, la barra general mueve los dos juntos conservando su relación. Al subir, cada uno recorre la misma fracción de lo que le falta hasta el máximo; al bajar, los dos se reducen en la misma proporción. Barra al 100 % = ambos al máximo; al 0 % = ambos a 0.
- La barra general se coloca en el mayor de los dos porcentajes al abrir el panel o tras un ajuste individual.

### Quitado
- Las curvas fijas de la 1.8.0 y su editor (`general curve|set|reset`).

## [1.8.0] - 2026-11-30

### Cambiado
- **«Brillo general» con curvas propias**: brillo y contraste ya no van al mismo porcentaje. Cada uno tiene mínimo, máximo y curva. Por defecto: barra 100 % → brillo 100 %, contraste 100 %; barra 50 % → brillo 55 %, contraste 40 %; barra 0 % → brillo 10 %, contraste 0 %.
- Debajo de la barra se ven el brillo y el contraste resultantes.
- Las teclas de brillo (con «contraste junto al brillo») mueven la barra «Brillo general».

### Agregado
- Editor de curvas en Configuración (mín, máx y curva de cada uno, con vista previa al 50 % y botón Restablecer).
- `odysseymenu general <0-100>`, `general curve`, `general set bMin=… cCurve=…` y `general reset`.

### Corregido
- Las preferencias se leían con un nombre de dominio que macOS rechaza dentro de la propia app.

## [1.7.6] - 2026-11-30

### Cambiado
- **Cada pestaña mide su contenido**: la ventana toma exactamente ese alto, sin espacio vacío (máximo 520 pt de contenido; si hay más, scroll). El borde superior se queda fijo bajo el ícono.
- La pestaña Info ya no tiene un recuadro de scroll propio de 220 pt: usa el del panel y muestra toda la ficha.

## [1.7.5] - 2026-11-30

### Cambiado
- La pestaña **Brillo** usa una ventana compacta, sin espacio vacío. Al cambiar de pestaña la ventana crece hacia abajo y el borde superior se queda fijo bajo el ícono.
- La barra combinada se llama **«Brillo general»**.

## [1.7.4] - 2026-11-30

### Corregido
- **Panel estable**: se sustituyó el `NSPopover` por una ventana propia de tamaño fijo (360 × 480) colocada bajo el ícono. El popover se desplazaba al hacer clic, cortaba el contenido por la izquierda al cambiar de pestaña y a veces se cerraba solo.
- El contenido tiene un ancho exacto: ningún elemento puede desbordarlo y desplazarlo.
- La fila de pestañas es más compacta: antes «Info» quedaba fuera.
- Las pestañas largas (Info, Configuración) se desplazan con scroll dentro del panel.

### QA
- Probado con clics y arrastres reales: abrir el panel, recorrer las 5 pestañas y mover una barra (el monitor aplicó el nuevo brillo). Capturas en cada paso sin desplazamientos ni recortes.

## [1.7.3] - 2026-11-30

### Corregido
- El panel se desalineaba durante la carga: aparecían filas provisionales de controles que el monitor no tiene y luego desaparecían, y el spinner movía la cabecera. Ahora solo hay filas provisionales en la primera carga, el spinner ocupa un hueco fijo y el tamaño se recalcula al terminar.
- El contenido quedaba cortado por la izquierda: el tamaño de la ventana no contaba el margen interior.

### Cambiado
- Las barras envían la orden al monitor **al soltarlas**; mientras arrastras solo se mueve el número. Así no se acumulan órdenes y el cambio llega en cuanto el monitor lo acepta.

## [1.7.2] - 2026-11-30

### Corregido
- La ventana se recolocaba sin parar al arrastrar una barra: se redimensionaba con cada cambio de texto. Ahora su tamaño solo se calcula al abrirla y al cambiar de pestaña, y los porcentajes tienen ancho fijo.

## [1.7.1] - 2026-11-30

### Corregido
- Algunos cambios de brillo y contraste no llegaban al monitor (el panel decía 100 % y el monitor seguía bajo). Se vuelve a escribir cada orden dos veces, hay una pausa de 120 ms entre órdenes y, al soltar la barra, se reenvía el valor final.
- `odysseymenu set` comprueba que el monitor aplicó el valor y reintenta hasta 3 veces.
- La ventana del panel cambiaba de tamaño mientras cargaba y se desalineaba. Ahora las filas aparecen desde el principio (atenuadas hasta tener su valor) y el indicador de carga está junto al botón de recargar.

## [1.7.0] - 2026-11-30

### Cambiado
- **Pestaña nueva «Brillo»** (la primera): solo la barra «Brillo + contraste».
- La pestaña **Imagen** queda con los controles individuales: brillo, contraste, volumen, atenuación, tono cálido y presets.

## [1.6.3] - 2026-11-30

### Cambiado
- El panel carga en dos fases: **brillo y contraste primero**, el resto de controles después y la ficha del monitor al final.
- **Indicador de carga** («Cargando controles…» con un spinner) en cada pestaña mientras se leen los datos, en lugar de que aparezcan de golpe.

## [1.6.2] - 2026-11-30

### Corregido
- El panel tardaba varios segundos en mostrar los controles: desde 1.5.3 cada lectura esperaba hasta ~3 s, también en los códigos que el monitor no soporta. Ahora el panel lee rápido y solo `odysseymenu get` espera.

## [1.6.1] - 2026-11-30

### Cambiado
- «Brillo + contraste» (barra y teclas) pone el contraste en **el mismo porcentaje** que el brillo: al máximo, los dos al máximo.

## [1.6.0] - 2026-11-30

### Agregado
- **Barra «Brillo + contraste»** en la pestaña Imagen: mueve los dos a la vez en la misma proporción.

### Cambiado
- Las barras de **Brillo** y **Contraste** vuelven a ser independientes.

## [1.5.3] - 2026-11-30

### Corregido
- Las lecturas DDC reintentan hasta ~3 s: justo después de un cambio, el monitor tarda en volver a responder y `odysseymenu get` fallaba.

## [1.5.2] - 2026-11-30

### Corregido
- Los deslizadores (brillo, contraste, colores…) tardaban varios segundos en aplicarse: cada movimiento se encolaba como una orden DDC. Ahora solo se envía el último valor de cada control, y cada escritura correcta se hace una sola vez en lugar de dos.

## [1.5.1] - 2026-11-30

### Cambiado
- El deslizador de **brillo del panel** también mueve el contraste en la misma proporción cuando «Bajar el contraste junto con el brillo» está activado (antes solo lo hacían las teclas).

## [1.5.0] - 2026-11-30

### Agregado
- **Contraste junto con el brillo**: al usar las teclas de brillo sobre el monitor externo, el contraste sube o baja el mismo paso proporcional. Activado por defecto; se cambia en Configuración o con `odysseymenu link-contrast on|off`.

## [1.4.0] - 2026-11-30

### Agregado
- **Teclas de brillo del teclado para el monitor externo**: con el puntero sobre el monitor, las teclas de brillo cambian su brillo por DDC y muestran un indicador en pantalla. Sobre la pantalla de la Mac funcionan como siempre. ⌥⇧ + tecla = paso fino.
  - Requiere el permiso de **Accesibilidad**. Se activa solo en cuanto se concede.
  - Interruptor en Configuración y `odysseymenu brightness-keys on|off`.

### Notas
- Como la app no está firmada con un certificado de desarrollador, macOS puede pedir de nuevo el permiso de Accesibilidad tras cada actualización.

## [1.3.2] - 2026-11-30

### Corregido
- La resolución fijada se reaplicaba también cuando el usuario la cambiaba a mano en Ajustes. Ahora solo se restaura cuando cambian las pantallas conectadas (abrir o cerrar la tapa, conectar un monitor), y si la cambias tú, esa pasa a ser la fijada.

## [1.3.1] - 2026-11-30

### Corregido
- La pestaña Info mostraba la resolución, el perfil y el HDR de cuando se abrió la app. Ahora se actualiza al cambiar la configuración de pantallas y cada vez que se abre el panel.

## [1.3.0] - 2026-11-30

### Agregado
- **Resolución del monitor desde la terminal**: `odysseymenu resolution list` muestra los modos (marca los HiDPI, que son los nítidos) y `odysseymenu resolution 3840x1620` cambia de modo, prefiriendo HiDPI.
- **Resolución fijada**: `odysseymenu resolution lock` guarda la resolución actual y la app la vuelve a aplicar cada vez que macOS cambia la configuración de pantallas (abrir o cerrar la tapa, despertar, reconectar). `resolution unlock` la libera.

## [1.2.0] - 2026-11-30

### Agregado
- **Ficha completa del monitor** en la pestaña Info y en `odysseymenu info`, leída del EDID, de DDC y de macOS:
  - Identificación: modelo, fabricante, número de serie, ID de producto y fecha de fabricación.
  - Panel y color: tamaño, gamma, punto blanco (con su temperatura en K), primarios RGB y **cobertura de sRGB, Display P3 y Rec.2020**.
  - HDR: formatos soportados, brillo máximo y colorimetría.
  - macOS: resolución aparente y de renderizado (HiDPI), frecuencia, perfil de color y estado de HDR.
  - DDC: versión MCCS, firmware, controlador y tecnología.
- Botón «Copiar informe» en la pestaña Info.

## [1.1.0] - 2026-11-30

### Agregado
- **Modo terminal (`odysseymenu`)**: el mismo ejecutable acepta órdenes y sale sin abrir el panel.
  - Monitor: `status`, `list`, `get`, `set` (valor, `%`, `+N`, `-N`), atajos como `odysseymenu brillo 70`, `input`, `on`/`off`, `reset-color`, `scan`, `info`.
  - Software (con la app abierta): `dim`, `warm`, `reset-software`.
  - `preset list|apply|save|delete|reset`, `icon`, `login`, `auto-update`, `backup list|create|restore`.
  - `update [install]`, `app status|open|quit|panel`, `version`, `help`.
  - Salida `--json` y códigos de salida (0 ok, 1 error, 2 uso, 3 sin DDC, 4 app cerrada).
- La app escucha las órdenes de la terminal: aplica atenuación y tono, recarga ícono y presets, se actualiza o se cierra.
- `install.sh` crea el enlace `odysseymenu` en `/opt/homebrew/bin` (o `~/.local/bin`).

## [1.0.0] - 2026-11-10

Primera versión pública. Antes se llamaba «MonitorBrillo» y era de uso personal.

### Agregado
- **Nombre e ícono nuevos: Odyssey Menu**, con un ícono propio (monitor curvo con un sol). Identificador `io.github.sebastianeph.odysseymenu`.
- **Panel nativo (`NSStatusItem` + `NSPopover`)**: se ajusta solo al contenido de cada pestaña, sin estirarse ni dejar espacios vacíos.
- **Configuración (⚙︎ / ⌘,)** dentro del mismo panel:
  - **Ícono** de la barra de menús, con 7 opciones: Odyssey (por defecto), Sol, Monitor, Destello, Luna, Perilla y Personalizado (cualquier PNG/JPEG/TIFF/HEIC). Los íconos del sistema se adaptan al modo claro y oscuro.
  - **Abrir al iniciar sesión** (activado la primera vez).
  - **Actualizaciones**: versión instalada, botón «Buscar actualizaciones» o «Actualizar ahora», y opción para buscar sola al abrir el panel. Cuando hay una versión nueva, el engranaje muestra un punto naranja.
  - **Presets**: restaurar los presets de fábrica y abrir `presets.json`.
  - **Backup**: Crear backup, Guardar en…, Restaurar… y abrir la carpeta.
- **Presets propios**: en la pestaña Imagen, escribe un nombre y pulsa «Guardar actual» para guardar el brillo, el contraste, la atenuación y el tono cálido actuales. Clic derecho sobre un preset para eliminarlo. Al pasar el mouse se ven sus valores.
- **Carpeta personal `~/.odysseymenu`** (como `~/.ssh`), con carpetas 700 y archivos 600:
  | Ruta | Contenido |
  |---|---|
  | `presets.json` | Presets (al principio, los 4 de fábrica) |
  | `icons/` | Ícono personalizado |
  | `backups/` | Backups `.zip` |
- **Backup y restauración**: un `.zip` con `presets.json`, `icons/` y `settings.json` (versión, fecha y preferencias: ícono, buscar actualizaciones y pestaña seleccionada). Antes de restaurar se guarda automáticamente `antes-de-restaurar-….zip`, y se valida que el archivo sea un backup de Odyssey Menu.
- **Botón Salir (⏻ / ⌘Q)**, que restaura la atenuación por software al cerrar. La atenuación también se restaura al actualizar o si macOS cierra la app.
- Compilación universal, `.dmg` y `.zip` generados por GitHub Actions, con checksums SHA-256.

### Cambiado
- La pestaña que elegiste (Imagen, Color, Avanzado o Info) se recuerda entre aperturas.
- El mensaje sin DDC ahora menciona también que el monitor puede estar desconectado.
- El código se separó en `DDC.swift`, `Monitor.swift`, `Panel.swift`, `Support.swift` y `App.swift`.

### Quitado
- Los presets fijos en el código. Ahora viven en `presets.json` y se pueden editar.
- El botón de texto «Salir». Lo reemplaza el botón ⏻ del pie.

### QA
- Backup → restaurar: se creó el backup, se restauró y se generó la copia previa automática. Los permisos quedaron en 700/600.
- El control DDC es el mismo de MonitorBrillo, sin cambios en `DDC.swift`. No se pudo probar con el monitor porque no estaba conectado.
- Para desarrolladores: `ODYSSEYMENU_QA=1` recorre pestañas y configuración, y `ODYSSEYMENU_QA_BACKUP=1` prueba backup y restauración.
