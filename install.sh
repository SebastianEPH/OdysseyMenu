#!/bin/zsh
# Compila e instala Odyssey Menu en /Applications y la abre.
set -e
cd ${0:A:h}
./build.sh "$@"
pkill -x OdysseyMenu || true
rm -rf /Applications/OdysseyMenu.app
cp -R build/OdysseyMenu.app /Applications/
open /Applications/OdysseyMenu.app
