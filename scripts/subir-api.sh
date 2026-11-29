#!/usr/bin/env bash
# Sobe a API do GerentAll (o atalho "Subir API" da Área de Trabalho chama este script).
# - Instalado (serviço gerentall-api): liga o serviço e avisa quando responder.
# - Pelo código-fonte: abre um terminal "GerentAll API" rodando a API;
#   fechar a janela desliga a API.
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"

avisar() { notify-send -a GerentAll -i "${3:-network-server}" "$1" "$2" 2>/dev/null || echo "$1: $2"; }

no_ar() { [ "$(curl -s -m 2 "$1/health/live" 2>/dev/null)" = "Healthy" ]; }

if systemctl --user cat gerentall-api.service >/dev/null 2>&1; then
  # Mesma leitura do atualizador.sh: o bash lê o api.env; com vários endereços, vale o primeiro.
  CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
  URL="$( set -a; [ -f "$CONFIG/api.env" ] && . "$CONFIG/api.env"; echo "${ASPNETCORE_URLS:-}" )"
  URL="${URL%%;*}"
  URL="${URL:-http://localhost:5280}"
  if no_ar "$URL"; then avisar "GerentAll" "A API já está no ar."; exit 0; fi
  systemctl --user start gerentall-api.service
  for _ in $(seq 1 30); do
    if no_ar "$URL"; then avisar "GerentAll" "API no ar ($URL)."; exit 0; fi
    sleep 1
  done
  avisar "GerentAll" "A API não respondeu. Veja: journalctl --user -u gerentall-api" dialog-error
  exit 1
fi

URL="http://localhost:5272"
if no_ar "$URL"; then avisar "GerentAll" "A API já está no ar ($URL)."; exit 0; fi
avisar "GerentAll" "Subindo a API… a janela do terminal mostra o que ela está fazendo."
# O atalho não carrega o ~/.bashrc, onde costuma estar o PATH do dotnet
# instalado pelo script da Microsoft (~/.dotnet): procura nos dois lugares.
DOTNET="$(command -v dotnet || true)"
[ -z "$DOTNET" ] && [ -x "$HOME/.dotnet/dotnet" ] && DOTNET="$HOME/.dotnet/dotnet"
if [ -z "$DOTNET" ]; then
  avisar "GerentAll" "Não achei o dotnet. Instale o .NET 10 SDK ou ponha ele no PATH." dialog-error
  exit 1
fi
export DOTNET_ROOT="${DOTNET_ROOT:-$(dirname "$(readlink -f "$DOTNET")")}"
exec gnome-terminal --title="GerentAll API" -- bash -c "cd '$RAIZ' && '$DOTNET' run --project src/Mercadinho.Api; echo; read -rp 'A API parou. Enter para fechar.'"
