#!/usr/bin/env bash
# Atualizador do GerentAll instalado. Quem chama é o programa, depois que a
# API baixou e conferiu a atualização (assinatura e SHA-256).
#
# Uso: atualizador.sh <pasta-da-atualizacao> [pid-do-programa]
#
# Passos: espera o programa fechar; se a API mudou, para a API, roda os
# scripts novos do banco, troca a pasta da API e sobe de novo; se ela não
# responder em 60 s, volta a versão anterior. Depois troca o programa e
# abre de novo. Tudo fica em atualizacao/atualizador.log.
set -uo pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
PASTA="${1:?informe a pasta da atualização}"
PID_PROGRAMA="${2:-}"
CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
LOG="$BASE/atualizacao/atualizador.log"
RESULTADO="$BASE/atualizacao/ultimo-resultado.json"
mkdir -p "$BASE/atualizacao"
exec >>"$LOG" 2>&1
echo "=== $(date '+%F %T') atualização a partir de $PASTA"

plano() { python3 -I -c "import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])" "$PASTA/plano.json" "$1"; }
VERSAO="$(plano versao)"
ATUALIZA_API="$(plano atualizaApi)"
ATUALIZA_APP="$(plano atualizaApp)"

resultado() {   # $1 = true/false, $2 = mensagem
  python3 -I -c "import json,sys,datetime; json.dump({'versao':sys.argv[1],'sucesso':sys.argv[2]=='true','mensagem':sys.argv[3],'em':datetime.datetime.now().isoformat(timespec='seconds')}, open(sys.argv[4],'w'), ensure_ascii=False)" \
    "$VERSAO" "$1" "$2" "$RESULTADO"
  echo "Resultado: $2"
}

abrir_programa() {
  if [ -x "$BASE/app/gerentall_app" ] && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    setsid nohup "$BASE/app/gerentall_app" >/dev/null 2>&1 &
  fi
}

# ------------------------------------------------------------------ API
# No api.env os valores ficam entre aspas simples: elas não entram no endereço.
URL_API="$(grep -oP "^ASPNETCORE_URLS='?\K[^';[:space:]]+" "$CONFIG/api.env" 2>/dev/null | head -1)"
URL_API="${URL_API:-http://localhost:5280}"

usa_systemd() { [ -z "${GERENTALL_SEM_SYSTEMD:-}" ] && systemctl --user cat gerentall-api.service >/dev/null 2>&1; }

parar_api() {
  if usa_systemd; then systemctl --user stop gerentall-api.service; return; fi
  if [ -f "$BASE/api.pid" ]; then
    local pid; pid="$(cat "$BASE/api.pid")"
    # A API sobe num grupo próprio (setsid): para o grupo inteiro.
    kill -TERM -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null
    for _ in $(seq 1 30); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    rm -f "$BASE/api.pid"
  fi
}

iniciar_api() {
  if usa_systemd; then systemctl --user start gerentall-api.service; return; fi
  (
    set -a; [ -f "$CONFIG/api.env" ] && . "$CONFIG/api.env"; set +a
    cd "$BASE/api" || exit 1
    setsid dotnet Mercadinho.Api.dll >>"$BASE/atualizacao/api.log" 2>&1 </dev/null &
    echo $! >"$BASE/api.pid"
  )
}

api_respondendo() {
  for _ in $(seq 1 60); do
    [ "$(curl -s -m 3 "$URL_API/health/ready" 2>/dev/null)" = "Healthy" ] && return 0
    sleep 1
  done
  return 1
}

migrar_banco() {
  # Ordem dos bytes: "2026-11-28_x" vem antes de "2026-11-28b_y" (o sort do pt_BR ignora o "_").
  local scripts=("$PASTA"/sistema/banco/*.sql)
  [ -e "${scripts[0]}" ] || return 0
  if [ ! -f "$CONFIG/migracao.cnf" ]; then
    echo "Falta $CONFIG/migracao.cnf (usuário do banco para as atualizações)."
    return 1
  fi
  local mysql=(mysql --defaults-extra-file="$CONFIG/migracao.cnf" gerentall)
  "${mysql[@]}" -e "CREATE TABLE IF NOT EXISTS atualizacao_banco (
      arquivo VARCHAR(120) NOT NULL PRIMARY KEY,
      aplicada_em DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB" || return 1
  for s in $(printf '%s\n' "${scripts[@]}" | LC_ALL=C sort); do
    local nome; nome="$(basename "$s")"
    if [ -n "$("${mysql[@]}" -N -e "SELECT 1 FROM atualizacao_banco WHERE arquivo='$nome'")" ]; then continue; fi
    echo "Banco: $nome"
    "${mysql[@]}" <"$s" || return 1
    "${mysql[@]}" -e "INSERT INTO atualizacao_banco (arquivo) VALUES ('$nome')" || return 1
  done
}

# ------------------------------------------------------------- passos
if [ -n "$PID_PROGRAMA" ]; then
  for _ in $(seq 1 30); do kill -0 "$PID_PROGRAMA" 2>/dev/null || break; sleep 1; done
fi

if [ "$ATUALIZA_API" = "True" ]; then
  parar_api
  # Se ainda responde, alguém mais mantém a API no ar: trocar agora derrubaria a nova.
  if [ "$(curl -s -m 2 "$URL_API/health/live" 2>/dev/null)" = "Healthy" ]; then
    resultado false "A API antiga continua no ar (foi iniciada fora do atualizador). Pare ela e tente de novo."
    abrir_programa
    exit 1
  fi
  if ! migrar_banco; then
    iniciar_api
    resultado false "Não deu para atualizar o banco. Nada foi trocado; a versão anterior continua."
    abrir_programa
    exit 1
  fi
  rm -rf "$BASE/api.anterior"
  mv "$BASE/api" "$BASE/api.anterior" && mv "$PASTA/api" "$BASE/api"
  iniciar_api
  if ! api_respondendo; then
    echo "A API nova não respondeu: voltando a anterior."
    parar_api
    rm -rf "$BASE/api" && mv "$BASE/api.anterior" "$BASE/api"
    iniciar_api
    api_respondendo || echo "A API anterior também não respondeu."
    resultado false "A API $VERSAO não subiu; a versão anterior foi restaurada."
    abrir_programa
    exit 1
  fi
fi

if [ "$ATUALIZA_APP" = "True" ]; then
  rm -rf "$BASE/app.anterior"
  mv "$BASE/app" "$BASE/app.anterior" && mv "$PASTA/app" "$BASE/app"
fi

cp "$PASTA/sistema/atualizador.sh" "$BASE/atualizador.sh" && chmod +x "$BASE/atualizador.sh"
resultado true "Atualizado para a versão $VERSAO."
rm -rf "$PASTA"
abrir_programa
