#!/usr/bin/env bash
# Restaurador do GerentAll instalado: volta o banco para um backup feito na
# tela Banco de dados. Quem chama é o programa, depois que a API conferiu o
# backup (SHA-256, conteúdo completo e versão do banco). Vai junto com a API,
# em <instalação>/api/restaurador.sh.
#
# Uso: restaurador.sh <backup.sql.gz> [pid-do-programa]
#
# Passos: espera o programa fechar; confere o arquivo de novo; para a API;
# faz um backup do banco como está agora ("antes-de-restaurar"); restaura;
# sobe a API. Se a restauração falhar ou a API não responder em 60 s, volta
# o backup de agora. Tudo fica em restauracao/restaurador.log.
set -uo pipefail

BASE="$(cd "$(dirname "$0")/.." && pwd)"
ARQUIVO="${1:?informe o arquivo do backup}"
PID_PROGRAMA="${2:-}"
CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
CNF="$CONFIG/migracao.cnf"
BANCO=gerentall
PASTA_BACKUPS="$BASE/backups"
LOG="$BASE/restauracao/restaurador.log"
RESULTADO="$BASE/restauracao/ultimo-resultado.json"
mkdir -p "$BASE/restauracao"
exec >>"$LOG" 2>&1
echo "=== $(date '+%F %T') restauração de $ARQUIVO"

resultado() {   # $1 = true/false, $2 = mensagem
  python3 -I -c "import json,sys,datetime; json.dump({'sucesso':sys.argv[1]=='true','mensagem':sys.argv[2],'backup':sys.argv[3],'em':datetime.datetime.now().astimezone().isoformat(timespec='seconds')}, open(sys.argv[4],'w'), ensure_ascii=False)" \
    "$1" "$2" "$(basename "$ARQUIVO")" "$RESULTADO"
  echo "Resultado: $2"
}

abrir_programa() {
  if [ -x "$BASE/app/gerentall_app" ] && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    setsid nohup "$BASE/app/gerentall_app" >/dev/null 2>&1 &
  fi
}

falhar() {   # $1 = mensagem; a API volta (se foi parada) e o programa abre de novo
  resultado false "$1"
  abrir_programa
  exit 1
}

# ------------------------------------------------- API (igual ao atualizador.sh)
URL_API="$( set -a; [ -f "$CONFIG/api.env" ] && . "$CONFIG/api.env"; echo "${ASPNETCORE_URLS:-}" )"
URL_API="${URL_API%%;*}"
URL_API="${URL_API:-http://localhost:5280}"

usa_systemd() { [ -z "${GERENTALL_SEM_SYSTEMD:-}" ] && systemctl --user cat gerentall-api.service >/dev/null 2>&1; }

parar_api() {
  if usa_systemd; then systemctl --user stop gerentall-api.service; return; fi
  if [ -f "$BASE/api.pid" ]; then
    local pid; pid="$(cat "$BASE/api.pid")"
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
    local dotnet; dotnet="$(command -v dotnet || echo "$HOME/.dotnet/dotnet")"
    export DOTNET_ROOT="${DOTNET_ROOT:-$(dirname "$(readlink -f "$dotnet")")}"
    mkdir -p "$BASE/atualizacao"
    setsid "$dotnet" Mercadinho.Api.dll >>"$BASE/atualizacao/api.log" 2>&1 </dev/null &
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

# ---------------------------------------------------------------- banco
# O nome novo do cliente primeiro, como a API (há distros sem mysql/mysqldump).
CLIENTE="$(command -v mariadb || command -v mysql || echo mysql)"
DUMP="$(command -v mariadb-dump || command -v mysqldump || echo mysqldump)"
mysql_() { "$CLIENTE" --defaults-extra-file="$CNF" "$@"; }

campo_json() {   # $1 = arquivo .json, $2 = campo
  python3 -I -c "import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])" "$1" "$2"
}

# O mesmo que a API confere: o .json do lado, tamanho, SHA-256 e o gzip inteiro.
conferir_backup() {
  local json="${ARQUIVO%.sql.gz}.json"
  [ -f "$ARQUIVO" ] && [ -f "$json" ] || { echo "Falta o backup ou o .json dele."; return 1; }
  local esperado; esperado="$(campo_json "$json" sha256)" || return 1
  [ "$(sha256sum "$ARQUIVO" | cut -d' ' -f1)" = "$esperado" ] || { echo "SHA-256 diferente."; return 1; }
  gzip -t "$ARQUIVO" || return 1
  gzip -dc "$ARQUIVO" | tail -c 512 | grep -q -- '-- Dump completed' || { echo "Dump incompleto."; return 1; }
}

ATUAL=""
backup_de_agora() {
  local nome; nome="gerentall-$(date '+%Y-%m-%d_%H%M%S')-antes-de-restaurar"
  rm -f "$PASTA_BACKUPS"/.restaurador-*.parcial   # sobras de uma restauração interrompida
  local parcial="$PASTA_BACKUPS/.restaurador-$nome.parcial"
  local views
  views="$(mysql_ -N -e "SELECT CONCAT('--ignore-table=$BANCO.', table_name) FROM information_schema.views WHERE table_schema = '$BANCO'")" \
    || return 1
  # shellcheck disable=SC2086  # uma opção --ignore-table por view
  ( umask 077; "$DUMP" --defaults-extra-file="$CNF" --single-transaction --routines --triggers $views "$BANCO" \
      | gzip >"$parcial" ) || { rm -f "$parcial"; return 1; }
  local scripts
  scripts="$(mysql_ -N -B -e "SELECT arquivo FROM atualizacao_banco ORDER BY CAST(arquivo AS BINARY)" "$BANCO")" \
    || { rm -f "$parcial"; return 1; }
  ATUAL="$PASTA_BACKUPS/$nome.sql.gz"
  mv "$parcial" "$ATUAL"
  # O .json no mesmo formato da API, para ele aparecer na tela e poder ser restaurado.
  ( umask 077; python3 -I -c '
import json, sys, datetime, hashlib, os
caminho, json_, tipo, scripts = sys.argv[1:5]
with open(caminho, "rb") as f:
    sha = hashlib.sha256(f.read()).hexdigest()
json.dump({"nome": os.path.basename(caminho),
           "criadoEm": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
           "tipo": tipo, "sha256": sha, "tamanho": os.path.getsize(caminho),
           "scripts": [s for s in scripts.split("\n") if s], "versaoDaApi": None},
          open(json_, "w"), ensure_ascii=False, indent=2)
' "$ATUAL" "${ATUAL%.sql.gz}.json" antes-de-restaurar "$scripts" ) || return 1
  # Ficam só os 3 últimos deste tipo.
  ls -1t "$PASTA_BACKUPS"/gerentall-*-antes-de-restaurar.sql.gz 2>/dev/null | tail -n +4 | while read -r velho; do
    rm -f "$velho" "${velho%.sql.gz}.json"
  done
}

restaurar() {   # $1 = arquivo .sql.gz
  gzip -dc "$1" | mysql_ "$BANCO"
}

# ------------------------------------------------------------- passos
# Só backups da pasta da instalação (o programa e a API já conferiram; aqui de novo).
case "$(readlink -f "$ARQUIVO")" in
  "$(readlink -f "$PASTA_BACKUPS")"/gerentall-*.sql.gz) ;;
  *) falhar "O arquivo não é um backup da pasta $PASTA_BACKUPS. Nada foi feito." ;;
esac
[ -f "$CNF" ] || falhar "Falta $CNF (usuário do banco). Nada foi feito."

if [ -n "$PID_PROGRAMA" ]; then
  for _ in $(seq 1 30); do kill -0 "$PID_PROGRAMA" 2>/dev/null || break; sleep 1; done
fi

conferir_backup || falhar "O backup não passou na conferência. Nada foi feito."

parar_api
if [ "$(curl -s -m 2 "$URL_API/health/live" 2>/dev/null)" = "Healthy" ]; then
  falhar "A API continua no ar (foi iniciada fora do instalador). Pare ela e tente de novo. Nada foi feito."
fi

if ! backup_de_agora; then
  iniciar_api
  api_respondendo || echo "A API não respondeu depois de voltar."
  falhar "Não deu para fazer o backup do banco como está agora. Nada foi restaurado."
fi
echo "Backup de agora: $ATUAL"

if ! restaurar "$ARQUIVO"; then
  echo "A restauração falhou: voltando o banco de agora."
  restaurar "$ATUAL" || echo "Não deu para voltar o backup de agora: $ATUAL"
  iniciar_api
  api_respondendo || echo "A API não respondeu depois de voltar o banco de agora."
  falhar "A restauração falhou e o banco voltou a como estava. O detalhe está em restauracao/restaurador.log."
fi

iniciar_api
if ! api_respondendo; then
  echo "A API não respondeu depois da restauração: voltando o banco de agora."
  parar_api
  restaurar "$ATUAL" || echo "Não deu para voltar o backup de agora: $ATUAL"
  iniciar_api
  api_respondendo || echo "A API também não respondeu com o banco de agora."
  falhar "A API não subiu com o backup restaurado; o banco voltou a como estava."
fi

resultado true "Banco restaurado para o backup $(basename "$ARQUIVO"). Se precisar desfazer, restaure o $(basename "$ATUAL")."
abrir_programa
