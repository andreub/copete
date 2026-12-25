# <img src="docs/logo.png" width="56" align="absmiddle" alt=""> *Copón, copín y...* **copete**

[English](README.md) · **Español**

[![License: AGPL-3.0-or-later](https://img.shields.io/badge/license-AGPL--3.0--or--later-blue.svg)](LICENSE)

Historial del portapapeles para la barra de menús de macOS. App nativa (Swift), sin
dependencias ni conexiones de red.

La app y la orden `copete` están en inglés y en español. Siguen el idioma de tu Mac, o el que elijas para Copete en
Ajustes del Sistema › General › Idioma y región › Aplicaciones.

![Panel de Copete con la vista previa de una imagen](docs/es/panel.png)

## ✨ Novedades

### Diciembre de 2026

| | |
|---|---|
| 🔐 **Historial cifrado** | Un interruptor en los ajustes cifra todo lo que guarda Copete. Se desbloquea una vez, con Touch ID o tu contraseña. [Cómo funciona](#cifrado) |
| 🔒 **Bloqueo al momento** | Oculta el historial con el candado, <kbd>⇧</kbd><kbd>⌘</kbd><kbd>L</kbd> o `copete lock`, y recupéralo con `copete unlock`. |
| ⌨️ **Línea de órdenes** | `copete` lista, busca, copia y edita tus clips, con autocompletado en zsh, bash y fish. [Órdenes](#línea-de-órdenes) |
| 📋 **Copiar desde una tubería** | `echo prueba \| copete` funciona como `pbcopy`, también con imágenes. |
| 🌍 **Inglés y español** | La app y la línea de órdenes siguen el idioma del Mac. |
| 🌆 **Tema Blade Runner** | Claro u oscuro, según el sistema. |

## Capturas

Tema Blade Runner, que sigue el modo claro u oscuro del sistema:

![Panel y vista previa con el tema Blade Runner](docs/es/blade-runner.png)

| Modo privado | Ajustes |
|---|---|
| ![Panel con el aviso de modo privado](docs/es/private-mode.png) | ![Ventana de ajustes](docs/es/settings.png) |

## Instalación

No hay versión compilada: se compila en tu Mac con macOS 14 y Xcode 16 o posteriores.

```sh
git clone https://github.com/andreub/copete.git
cd copete
./scripts/build-app.sh
open dist/Copete.app
```

## Uso

1. Copia texto, imágenes o archivos como siempre: Copete lo guarda.
2. Haz clic en el pájaro de la barra de menús.
3. Haz clic en un clip: queda en el portapapeles, listo para ⌘V.

- **Botones al pasar el ratón por un clip:** vista previa, editar, fijar y borrar. Se resalta el que
  vas a pulsar. Los clips fijados van arriba y no caducan.
- **Vista previa:** también con la barra espaciadora (si no estás buscando) o ⌘Y. Los archivos usan Quick Look.
  En Ajustes puedes hacer que salga siempre al abrir el panel.
  Se oculta mientras una búsqueda no da resultados. Haz clic en ella para editar el clip.
- **Clic derecho en un clip:** todas las acciones. Indica qué hace el clic normal y qué hace ⌥ clic.
  Con el teclado: → (si no estás buscando) o ⌃↩ sobre el clip elegido; luego ↑ ↓ y ↩.
- **Editar (⌘E):** cambia el texto o el nombre de un clip. El nombre también sirve para buscar.
- **Editar imágenes:** se abren en Vista Previa y el clip se actualiza cada vez que guardas (⌘S). Para ponerles
  nombre: clic derecho › Cambiar nombre.
- **Temas:** Sistema, Claro, Oscuro, Cardenal, Bosque, Noche, Papel y
  [Blade Runner](https://github.com/andreub/blade-runner.nvim) (claro u oscuro según el
  sistema), en Ajustes.
- **Buscar:** escribe con el panel abierto. No importan las mayúsculas ni los acentos. «imagen» muestra solo
  las imágenes y los textos con esa palabra.
- **Clic derecho en el icono:** modo privado, borrar historial, ajustes y salir.
- **Teclado (opcional):** ↑ ↓ y ↩, ⌘1–⌘0 para los diez primeros, ⎋ para cerrar, ⇧⌘F para quitar el formato, ⇧⌘P para el
  modo privado, ⇧⌘L para bloquear un historial cifrado, ⇧⌘⌫ para borrar el historial (pide confirmación) y ⌘, para los ajustes (⎋ los cierra). En Ajustes puedes
  activar un atajo global que abre el panel junto al cursor.
- **Formato:** por defecto se conserva. «Sin formato» lo quita; ⌥ al elegir hace lo contrario.
- **Pegar directamente:** opcional, en Ajustes. Necesita el permiso de Accesibilidad.

## Línea de órdenes

`./scripts/install-cli.sh` enlaza `copete` en `~/.local/bin` (o en la carpeta que le pases). Funciona con la app
abierta o cerrada; si está abierta, se actualiza al momento.

```sh
copete                         # el historial, con el número de cada clip; ▸ es lo que hay en el portapapeles
copete 2                       # pone el clip 2 en el portapapeles (--plain: sin formato)
echo prueba | copete           # copia la entrada, como pbcopy; también imágenes: copete < foto.png
copete list factura            # busca; -n 50 para ver más, --json para scripts
copete get last                # escribe el clip más reciente; -o foto.png para una imagen
git diff | copete add --name "Mi diff"
copete pin 2                   # también unpin, rename y delete
copete private                 # activa o desactiva el modo privado; también on, off y status
copete lock                    # bloquea un historial cifrado; copete unlock pide la huella, con la app abierta
copete open                    # abre el panel
copete completion install      # autocompletado con el tabulador
```

El autocompletado sirve para zsh, bash y fish, y propone también tus clips. En zsh, `copete` y Tab
avanza por el historial (⇧Tab retrocede) e Intro copia el elegido; con una letra, completa las órdenes. `install` detecta tu terminal y añade una
línea a `.zshrc` o `.bash_profile` (en fish, crea un fichero); `copete completion zsh` solo escribe el script.

El 1 es siempre el último clip copiado o usado, así que los números se mueven al copiar: mira la lista antes de borrar.
Para scripts, `add` y `list --json` dan una referencia fija, que sirve igual que el número: `copete get id:22`.

`copete --help` lo explica todo. Las órdenes que cambian algo terminan con 0 si va bien, 1 si falla y 2 si están mal
escritas. En modo privado, `add` no guarda nada.

## Modo privado y privacidad

- Con el **modo privado** (interruptor del panel, ⇧⌘P con el panel abierto o clic derecho en el icono)
  no se guarda nada de lo que copies, tampoco al desactivarlo. El icono aparece tachado y el
  modo se mantiene al reiniciar. Los clips anteriores siguen disponibles.
- No se guarda lo que otras apps marcan como confidencial o temporal
  ([nspasteboard.org](https://nspasteboard.org)), ni lo que se copia desde las apps excluidas.
- El historial está en `~/Library/Application Support/Copete/clips.sqlite`, en una carpeta que solo puede leer tu
  usuario. Está **sin cifrar salvo que lo actives** (ver abajo).
- Mientras editas una imagen hay una copia temporal en la carpeta `Edits`, junto al historial. Se borra al cerrar
  Vista Previa o al salir de Copete.
- macOS puede pedir permiso para leer el portapapeles. Elige permitirlo siempre en
  Ajustes del Sistema › Privacidad y seguridad.

## Cifrado

Activa «Cifrar el historial» en los ajustes. Cifra lo que ya está guardado y todo lo que copies desde entonces; al
desactivarlo, se vuelve a guardar sin cifrar. Necesita un Mac con chip de Apple o T2.

- **Desbloqueo:** con Touch ID, Apple Watch o la contraseña del Mac, la primera vez que abres el panel. Sigue
  desbloqueado hasta que lo bloqueas o sales de Copete. Lo que copies mientras está bloqueado también se guarda, ya
  cifrado.
- **Bloqueo:** ⇧⌘L o un candado del panel, «Bloquear historial» con clic derecho en el icono, o `copete lock`. Oculta el
  historial, también en la terminal, hasta que lo vuelvas a desbloquear. Desde el panel, que sigue abierto, lo
  desbloquea la misma tecla o el mismo candado. Al bloquear se cierra el editor de clips sin guardar, y los
  cambios que hagas después en una imagen abierta en Vista Previa ya no llegan a su clip. Lo último que copiaste sigue
  en el portapapeles.
- **Línea de órdenes:** usa la app abierta, así que no vuelve a preguntar. Con la app cerrada, o con firma ad hoc,
  pregunta en cada orden que necesite el historial. El tabulador nunca pregunta: solo propone clips si la app está
  desbloqueada.
- **Qué se cifra:** textos, formato, imágenes, miniaturas, nombres, rutas de archivos y apps de origen (AES-256-GCM).
  Las fechas, el tamaño de las imágenes, el orden y qué clips están fijados, no.
- **La clave** la protege el Secure Enclave y no sale del Mac. Si el Mac se estropea o cambias a otro, **el historial no
  se puede recuperar**, tampoco los clips fijados. Desactiva el cifrado antes de cambiar.
- **Qué no protege:** el portapapeles en sí, que otras apps pueden leer; el historial mientras está desbloqueado, que
  cualquier programa de tu usuario puede leer con la orden `copete`; las imágenes abiertas en Vista Previa; y las copias
  de seguridad anteriores del historial, por ejemplo en Time Machine.

## Límites

- Texto (con su formato RTF/HTML) hasta 1 MB e imágenes hasta 20 MB. Las imágenes se guardan como PNG, así que
  un GIF pierde la animación.
- Las imágenes sin fijar ocupan como máximo 500 MB en total; al superarlo se borran las más antiguas.
- De los archivos se guarda la ruta, no el contenido: si mueves o borras el archivo, ese clip deja de servir.
- Si una copia trae texto e imagen (por ejemplo, celdas de una hoja de cálculo), se guarda el texto.
- La app de origen es la que estaba activa al detectar la copia, salvo que la app indique otra.
- El portapapeles se consulta cada 0,5 s: si copias dos veces más rápido, se guarda la última.

## Desarrollo

Requiere macOS 14 y Xcode 16 o posteriores.

```sh
swift test                 # pruebas; usan portapapeles privados. Una abre la app con datos de ejemplo unos segundos
./scripts/build-app.sh     # crea dist/Copete.app
./scripts/reopen.sh        # cierra Copete y abre la última compilación
./scripts/make-icon.sh     # regenera el icono si cambias BirdShape.swift
dist/Copete.app/Contents/MacOS/Copete --demo   # datos de ejemplo, sin tocar tu portapapeles
# con --demo: --theme=night, --system=dark, --show=preview|editor|settings|private|menu|click|keys|settings-escape, --select=N, --queries=a,b, --no-focus
# --demo --self-test comprueba el atajo global, el menú del icono y el bloqueo (solo en compilaciones de desarrollo)
# COPETE_LANG=en o es fuerza el idioma, también en las pruebas
```

El script firma con tu certificado «Apple Development» si existe (o el de `COPETE_SIGN_IDENTITY`),
para que macOS recuerde los permisos entre compilaciones.

- `Sources/CopeteCore`: historial (SQLite), captura, reglas de privacidad y cifrado.
- `Sources/CopeteCLI` y `Sources/copete-cli`: la orden `copete`.
- `Sources/Copete`: barra de menús, panel, ajustes, atajo y pegado.

## License

Copyright (C) 2026 andreub

[AGPL-3.0-or-later](LICENSE).
