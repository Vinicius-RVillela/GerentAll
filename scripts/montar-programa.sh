#!/usr/bin/env bash
# Monta o programa de gerenciamento (Flutter, Linux) e copia a pasta pronta.
#
# Uso: scripts/montar-programa.sh RAIZ VERSAO PORTA SAIDA [pdv]
#   RAIZ    pasta do projeto (a do script ou outra, como a da tag v1.0.0)
#   VERSAO  versão mostrada nas telas
#   PORTA   porta da API em http://localhost
#   SAIDA   pasta que recebe o programa pronto (é apagada antes)
#   pdv     monta o GerentAll PDV (lib/main_pdv.dart) no lugar do programa de
#           gestão; o executável sai como gerentall_pdv (a janela se chama
#           "GerentAll PDV" por causa disso)
#
# O programa liga na glibc da máquina que monta: montado num Linux novo, não
# abre num mais velho. Para servir do Mint 21 / Ubuntu 22.04 em diante, monte
# num Ubuntu 22.04 (o GitHub usa o runner ubuntu-22.04).
set -euo pipefail

RAIZ="$1"; VERSAO="$2"; PORTA="$3"; SAIDA="$4"; QUAL="${5:-gestao}"
cd "$RAIZ/frontend/gerentall_app"
flutter pub get >/dev/null
alvo=lib/main.dart
[ "$QUAL" = "pdv" ] && alvo=lib/main_pdv.dart
flutter build linux --release --no-tree-shake-icons -t "$alvo" \
  --dart-define=VERSAO_DO_APP="$VERSAO" --dart-define=API_URL="http://localhost:$PORTA" >/dev/null
rm -rf "$SAIDA"
cp -r build/linux/x64/release/bundle "$SAIDA"
[ "$QUAL" = "pdv" ] && mv "$SAIDA/gerentall_app" "$SAIDA/gerentall_pdv"
exit 0
