<p align="center"><img src="Resources/odysseymenu-logo.png" width="128" alt="Odyssey Menu"></p>

# Odyssey Menu

**Controla tu monitor Samsung Odyssey desde la barra de menús de macOS.** Brillo, contraste, volumen, colores, entrada y más, por DDC/CI. Así no tienes que usar el joystick del monitor.

> Odyssey Menu no está afiliado a Samsung. «Samsung» y «Odyssey» son marcas de Samsung Electronics. Debería funcionar con la mayoría de monitores externos compatibles con DDC/CI.

## Funciones

- **Imagen**: brillo y contraste por hardware, volumen, más **atenuación por software** (para bajar más allá del mínimo del monitor) y **tono cálido**.
- **Presets**: Máx, Día, Noche y Cueva, más los tuyos. Guarda los valores actuales con un nombre y borra un preset con clic derecho.
- **Color**: ganancia de rojo, verde y azul, nitidez, saturación, temperatura y restaurar colores de fábrica.
- **Avanzado**: cambiar la entrada (DP, HDMI1, HDMI2, USB-C), apagar la pantalla, leer y escribir cualquier código VCP y escanear todos los códigos.
- **Info**: datos del monitor y estado HDR.
- **Configuración (⚙︎ / ⌘,)**: ícono de la barra (Odyssey, Sol, Monitor, Destello, Luna, Perilla o una imagen tuya), abrir al iniciar sesión, actualizaciones y backup.
- **Actualización** con un clic desde el último release de GitHub.
- **Carpeta personal `~/.odysseymenu`** con presets, íconos y backups (permisos 700/600, como `~/.ssh`).

## Terminal

La misma app funciona como comando. `./install.sh` crea el enlace `odysseymenu` en `/opt/homebrew/bin` (o `~/.local/bin`). Si instalaste desde el `.dmg`:

```sh
ln -sf /Applications/OdysseyMenu.app/Contents/MacOS/OdysseyMenu /opt/homebrew/bin/odysseymenu
```

```sh
odysseymenu status               # todos los valores
odysseymenu brillo 70            # o 70%, +10, -5
odysseymenu volumen              # leer
odysseymenu input hdmi1
odysseymenu preset apply noche
odysseymenu dim 60               # atenuación por software (app abierta)
odysseymenu status --json
odysseymenu help                 # todas las órdenes
```

Códigos de salida: `0` ok, `1` error, `2` uso incorrecto, `3` sin DDC, `4` la orden necesita la app abierta.

## Requisitos

- macOS 14 o superior, en Apple Silicon (el DDC usa `IOAVService`).
- **DDC/CI activado** en el menú (OSD) del monitor. Si el brillo no cambia, desactiva Eco, Eye Saver y Brillo dinámico. En modo HDR, el monitor puede bloquear el brillo.

## Instalación

1. Descarga `OdysseyMenu-x.y.z.dmg` desde [Releases](../../releases) y arrastra la app a `/Applications`.
2. La app no está notarizada, así que la primera vez haz clic derecho → **Abrir**, o ejecuta:
   ```sh
   xattr -dr com.apple.quarantine /Applications/OdysseyMenu.app
   ```

## Carpeta `~/.odysseymenu`

```
~/.odysseymenu/          (700)
├── presets.json         tus presets (600)
├── icons/               ícono personalizado
└── backups/             odysseymenu-backup-AAAAMMDD-HHMMSS.zip
```

Un backup es un `.zip` con `presets.json`, `icons/` y `settings.json` (las preferencias). Al restaurar uno, la app primero guarda el estado actual en `backups/antes-de-restaurar-….zip`.

## Compilar desde el código

```sh
./build.sh 1.0.0     # genera build/OdysseyMenu.app (universal)
./install.sh         # compila, instala en /Applications y abre la app
```

## Releases

Los cambios de cada versión están en [CHANGELOG.md](CHANGELOG.md). Cada push a `main` compila la app en GitHub Actions, y un tag `vX.Y.Z` publica un Release con el `.dmg`, el `.zip` y los checksums.

## Licencia

MIT
