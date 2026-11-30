#!/bin/zsh
# Compila e instala Odyssey Menu en /Applications y la abre.
set -e
cd ${0:A:h}
./build.sh "$@"
pkill -x OdysseyMenu || true
rm -rf /Applications/OdysseyMenu.app
cp -R build/OdysseyMenu.app /Applications/
open /Applications/OdysseyMenu.app

# Comando de terminal `odysseymenu` (enlace al ejecutable de la app)
BIN=/opt/homebrew/bin
[[ -w $BIN ]] || { BIN=$HOME/.local/bin; mkdir -p $BIN; }
ln -sf /Applications/OdysseyMenu.app/Contents/MacOS/OdysseyMenu $BIN/odysseymenu
echo "Comando instalado: $BIN/odysseymenu"
