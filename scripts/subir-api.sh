#!/usr/bin/env bash
# Menu da API do GerentAll no terminal (o atalho "GerentAll - Subir API" da
# Área de Trabalho chama este script):
#   1) Iniciar a API   2) Desativar a API   3) Ver se está rodando
#   4) Ver o registro (log)   0) Sair
#
# Funciona com qualquer versão:
# - Instalada (serviço gerentall-api do systemd do usuário): liga e desliga o serviço.
# - Sem ela, pelo código-fonte: roda "dotnet run" num serviço temporário do
#   systemd do usuário (gerentall-api-dev), que continua no ar depois que a
#   janela do menu fecha, até alguém escolher "Desativar".
#
# Aberto fora de um terminal (pelo atalho), ele mesmo abre um terminal
# (Konsole no KDE, gnome-terminal no GNOME/Mint).
#
# Outros usos:
#   subir-api.sh iniciar|desativar|status   faz só isso, sem menu
#   subir-api.sh --instalar-atalho          cria/atualiza o atalho na Área de Trabalho
set -u

SCRIPT="$(readlink -f "$0")"
# GERENTALL_RAIZ: roda a API de outra pasta do código (o padrão é a deste script).
RAIZ="${GERENTALL_RAIZ:-$(cd "$(dirname "$SCRIPT")/.." && pwd)}"
SERVICO="gerentall-api.service"
SERVICO_DEV="gerentall-api-dev.service"
URL_DEV="http://localhost:5272"

# ------------------------------------------------------------ abre um terminal
if [ "${1:-}" = "" ] && ! [ -t 0 ]; then
  if command -v konsole >/dev/null 2>&1; then
    exec konsole --hide-menubar -p tabtitle="GerentAll API" -e "$SCRIPT"
  elif command -v gnome-terminal >/dev/null 2>&1; then
    exec gnome-terminal --title="GerentAll API" -- "$SCRIPT"
  elif command -v x-terminal-emulator >/dev/null 2>&1; then
    exec x-terminal-emulator -e "$SCRIPT"
  elif command -v xterm >/dev/null 2>&1; then
    exec xterm -T "GerentAll API" -e "$SCRIPT"
  fi
  notify-send -a GerentAll -i dialog-error "GerentAll" \
    "Não achei um terminal (Konsole ou gnome-terminal) para abrir o menu." 2>/dev/null
  exit 1
fi

# ------------------------------------------------------------------ utilidades
if [ -t 1 ]; then
  VERDE=$'\e[1;32m' AMARELO=$'\e[1;33m' VERMELHO=$'\e[1;31m' NEGRITO=$'\e[1m' FIM=$'\e[0m'
else
  VERDE='' AMARELO='' VERMELHO='' NEGRITO='' FIM=''
fi
ok()   { echo "${VERDE}$*${FIM}"; }
info() { echo "${AMARELO}$*${FIM}"; }
erro() { echo "${VERMELHO}$*${FIM}"; }

no_ar() { [ "$(curl -s -m 2 "$1/health/live" 2>/dev/null)" = "Healthy" ]; }

instalada() { systemctl --user cat "$SERVICO" >/dev/null 2>&1; }

ativo() { systemctl --user is-active --quiet "$1" 2>/dev/null; }

# Endereço da versão instalada: mesma leitura do atualizador.sh (o bash lê o
# api.env; com vários endereços, vale o primeiro).
url_instalada() {
  local config="${GERENTALL_CONFIG:-$HOME/.config/gerentall}" url
  url="$( set -a; [ -f "$config/api.env" ] && . "$config/api.env" >/dev/null 2>&1; echo "${ASPNETCORE_URLS:-}" )"
  url="${url%%;*}"
  echo "${url:-http://localhost:5280}"
}

if instalada; then
  MODO="versão instalada (serviço $SERVICO)"
  UNIDADE="$SERVICO"
  URL="$(url_instalada)"
else
  MODO="código-fonte ($RAIZ)"
  UNIDADE="$SERVICO_DEV"
  URL="$URL_DEV"
fi

# Espera a API responder; se o serviço cair antes, mostra o fim do registro.
esperar() {
  local limite="$1" i
  printf 'Esperando a API responder em %s ' "$URL"
  INTERROMPIDO=""
  for ((i = 0; i < limite; i++)); do
    if [ -n "$INTERROMPIDO" ]; then
      echo; info "Parei de esperar; a API continua ligando. Veja com a opção 3."
      return 1
    fi
    if no_ar "$URL"; then echo; ok "API no ar ($URL)."; return 0; fi
    if ! ativo "$UNIDADE" && [ "$i" -ge 2 ]; then
      echo; erro "A API parou antes de responder. Últimas linhas do registro:"
      journalctl --user -u "$UNIDADE" -n 20 --no-pager -o cat 2>/dev/null
      return 1
    fi
    printf '.'; sleep 1
  done
  echo; erro "A API não respondeu em ${limite}s. Veja o registro (opção 4)."
  return 1
}

dotnet_do_codigo() {
  # O atalho não carrega o ~/.bashrc, onde costuma estar o PATH do dotnet
  # instalado pelo script da Microsoft (~/.dotnet): procura nos dois lugares.
  # Usa o que tem o ASP.NET Core 10 (a API é net10.0). Outro dotnet no PATH
  # (ex.: o .NET 11 do pacote do Arch, sem o ASP.NET Core) até compila, mas a
  # API morre ao rodar com "framework missing" (código de saída 150).
  local d
  for d in "$HOME/.dotnet/dotnet" "$(command -v dotnet || true)" /usr/share/dotnet/dotnet /usr/lib/dotnet/dotnet; do
    [ -n "$d" ] && [ -x "$d" ] || continue
    if "$d" --list-runtimes 2>/dev/null | grep -q '^Microsoft\.AspNetCore\.App 10\.'; then
      echo "$d"
      return
    fi
  done
  # Nenhum com o ASP.NET Core 10: devolve o primeiro que achar (o erro aparece no log).
  d="$(command -v dotnet || true)"
  [ -z "$d" ] && [ -x "$HOME/.dotnet/dotnet" ] && d="$HOME/.dotnet/dotnet"
  echo "$d"
}

iniciar() {
  if no_ar "$URL"; then ok "A API já está no ar ($URL)."; return 0; fi
  if instalada; then
    info "Ligando o serviço $SERVICO…"
    systemctl --user start "$SERVICO" || { erro "Não consegui ligar o serviço."; return 1; }
    esperar 30
    return
  fi

  local dotnet
  dotnet="$(dotnet_do_codigo)"
  if [ -z "$dotnet" ]; then
    erro "Não achei o dotnet. Instale o .NET 10 SDK ou ponha ele no PATH."
    return 1
  fi
  if [ ! -d "$RAIZ/src/Mercadinho.Api" ]; then
    erro "Não achei o código-fonte da API em $RAIZ/src/Mercadinho.Api."
    return 1
  fi
  if ativo "$SERVICO_DEV"; then
    info "A API já está subindo pelo código-fonte."
    esperar 180
    return
  fi
  # Sobra de uma vez que deu erro: limpa para poder usar o nome de novo.
  systemctl --user stop "$SERVICO_DEV" >/dev/null 2>&1
  systemctl --user reset-failed "$SERVICO_DEV" >/dev/null 2>&1
  info "Subindo a API pelo código-fonte (a primeira vez compila e demora um pouco)…"
  # Serviço temporário: some quando a API é desligada, e o "dotnet run" e a
  # API são desligados juntos.
  systemd-run --user --quiet --collect \
    --unit="$SERVICO_DEV" \
    --description="GerentAll API (código-fonte)" \
    --working-directory="$RAIZ" \
    --setenv=DOTNET_ROOT="${DOTNET_ROOT:-$(dirname "$(readlink -f "$dotnet")")}" \
    --setenv=PATH="$(dirname "$(readlink -f "$dotnet")"):/usr/local/bin:/usr/bin:/bin" \
    --setenv=DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    --setenv=MSBUILDDISABLENODEREUSE=1 \
    "$dotnet" run --project src/Mercadinho.Api --launch-profile http \
    || { erro "Não consegui subir a API (systemd-run)."; return 1; }
  esperar 180
}

desativar() {
  local algum=""
  if instalada && ativo "$SERVICO"; then
    info "Desligando o serviço $SERVICO…"
    systemctl --user stop "$SERVICO" && algum=1
  fi
  if ativo "$SERVICO_DEV"; then
    info "Desligando a API do código-fonte…"
    systemctl --user stop "$SERVICO_DEV" && algum=1
  fi
  systemctl --user reset-failed "$SERVICO_DEV" >/dev/null 2>&1

  if no_ar "$URL"; then
    erro "A API continua respondendo em $URL: ela foi aberta por fora deste menu"
    erro "(outro terminal ou Docker). Feche por lá."
    return 1
  fi
  if [ -n "$algum" ]; then
    ok "API desligada."
    if instalada; then info "O serviço instalado volta a ligar sozinho quando o computador reiniciar."; fi
  else
    ok "A API já estava desligada."
  fi
}

status() {
  echo "${NEGRITO}Modo:${FIM} $MODO"
  echo "${NEGRITO}Endereço:${FIM} $URL"
  if no_ar "$URL"; then
    ok "A API está no ar."
    if no_ar_banco; then ok "E está falando com o banco de dados."
    else erro "Mas não está conseguindo falar com o banco de dados (MariaDB)."; fi
  elif ativo "$UNIDADE"; then
    info "A API está ligando (ainda não responde)."
  else
    erro "A API está desligada."
  fi
  if instalada && ativo "$SERVICO_DEV"; then
    info "A API do código-fonte também está ligada ($URL_DEV); \"Desativar\" desliga as duas."
  fi
}

no_ar_banco() { [ "$(curl -s -m 3 "$URL/health/ready" 2>/dev/null)" = "Healthy" ]; }

registro() {
  if ! journalctl --user -u "$UNIDADE" -n 1 --no-pager >/dev/null 2>&1 \
     || [ -z "$(journalctl --user -u "$UNIDADE" -n 1 --no-pager -o cat 2>/dev/null)" ]; then
    info "Ainda não há registro da API neste modo."
    return
  fi
  info "Registro da API — Ctrl+C volta ao menu."
  echo
  journalctl --user -u "$UNIDADE" -n 40 -f -o cat
}

instalar_atalho() {
  local pasta arquivo
  pasta="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
  [ -n "$pasta" ] && [ -d "$pasta" ] || pasta="$HOME/Desktop"
  mkdir -p "$pasta"
  arquivo="$pasta/GerentAll - Subir API.desktop"
  # Regras do Exec: dentro de aspas, \ " ` $ levam \ na frente; % vira %%.
  aspas_exec() {
    local t="$1"
    t="${t//\\/\\\\}"; t="${t//\"/\\\"}"; t="${t//\`/\\\`}"; t="${t//\$/\\\$}"
    t="${t//\\/\\\\}"   # e o arquivo .desktop ainda lê \\ como \
    t="${t//%/%%}"
    printf '"%s"' "$t"
  }
  local exec
  exec="$(aspas_exec "$SCRIPT")"
  [ -n "${GERENTALL_RAIZ:-}" ] && exec="env $(aspas_exec "GERENTALL_RAIZ=$RAIZ") $exec"
  cat >"$arquivo" <<DESK
[Desktop Entry]
Type=Application
Name=GerentAll - Subir API
Comment=Menu para iniciar, desativar e ver a API do GerentAll
Exec=$exec
Icon=network-server
Terminal=false
Categories=Office;
DESK
  chmod +x "$arquivo"
  # KDE e GNOME só abrem atalho da Área de Trabalho marcado como confiável.
  command -v gio >/dev/null 2>&1 && gio set "$arquivo" metadata::trusted true 2>/dev/null
  ok "Atalho criado em: $arquivo"
}

# ----------------------------------------------------------------- sem o menu
case "${1:-}" in
  iniciar)   iniciar; exit ;;
  desativar) desativar; exit ;;
  status)    status; no_ar "$URL"; exit ;;
  --instalar-atalho) instalar_atalho; exit ;;
  "") ;;
  *) echo "Uso: $0 [iniciar|desativar|status|--instalar-atalho]"; exit 2 ;;
esac

# ---------------------------------------------------------------------- menu
# Ctrl+C (no registro ou esperando a API) volta ao menu em vez de fechar a janela.
# (um trap com comando, não trap '', para os comandos chamados continuarem recebendo o Ctrl+C.)
INTERROMPIDO=""
trap 'INTERROMPIDO=1' INT

while true; do
  clear 2>/dev/null
  echo "${NEGRITO}GerentAll API${FIM}"
  echo "-------------"
  status
  echo
  echo "  1) Iniciar a API"
  echo "  2) Desativar a API"
  echo "  3) Ver se está rodando"
  echo "  4) Ver o registro (log)"
  echo "  0) Sair"
  echo
  read -rp "Escolha e aperte Enter: " opcao || exit 0
  echo
  case "$opcao" in
    1) iniciar ;;
    2) desativar ;;
    3) status ;;
    4) registro ;;
    0|q|Q|s|S)
      if no_ar "$URL"; then info "A API continua no ar. Para desligar, abra o atalho de novo e escolha 2."; sleep 2; fi
      exit 0 ;;
    "") continue ;;
    *) erro "Opção inválida: $opcao" ;;
  esac
  echo
  read -rp "Enter para voltar ao menu." _ || exit 0
done
