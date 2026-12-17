#!/usr/bin/env bash
# Na RESERVA (API com banco próprio): busca a cópia do banco da principal e
# restaura como réplica. O timer chama este script a cada hora.
#
#   sincronizar-reserva.sh                    busca e restaura, se há cópia nova
#   sincronizar-reserva.sh --apos-conferencia substitui mesmo com contingência no banco
#                                             (só depois de exportar e conferir: veja conferir-contingencia.sh)
#
# Regra de ouro: se este banco tem contingência (vendas feitas aqui enquanto a
# principal estava fora), a réplica NÃO é trocada. Trocar apagaria vendas que a
# principal ainda não conferiu. Quem libera é o conferir-contingencia.sh, depois
# que a principal aceitou o pacote.
#
# Precisa de $CONFIG/reserva.env (feito pelo instalar-reserva.sh):
#   PRINCIPAL_SSH=usuario@computador-da-principal
#   PRINCIPAL_BASE=.local/share/gerentall      (opcional)
set -uo pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
CNF="$CONFIG/migracao.cnf"
BANCO=gerentall
PASTA="$BASE/replica"
LOG="$PASTA/sincronizar.log"
APOS_CONFERENCIA=""
case "${1:-}" in
  --apos-conferencia) APOS_CONFERENCIA=1 ;;
  "") ;;
  -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
  *) echo "Opção desconhecida: $1" >&2; exit 2 ;;
esac

mkdir -p "$PASTA"; chmod 700 "$PASTA"
exec 9>"$PASTA/.trava"
flock -n 9 || { echo "Já tem uma sincronização rodando."; exit 0; }
exec > >(tee -a "$LOG") 2>&1
echo "=== $(date '+%F %T') sincronização da réplica"

[ -f "$CONFIG/reserva.env" ] || { echo "Falta $CONFIG/reserva.env: rode o instalar-reserva.sh."; exit 1; }
# shellcheck disable=SC1091
. "$CONFIG/reserva.env"
: "${PRINCIPAL_SSH:?falta PRINCIPAL_SSH em reserva.env}"
PRINCIPAL_BASE="${PRINCIPAL_BASE:-.local/share/gerentall}"
[ -f "$CNF" ] || { echo "Falta $CNF."; exit 1; }

CLIENTE="$(command -v mariadb || command -v mysql || echo mysql)"
mysql_() { "$CLIENTE" --defaults-extra-file="$CNF" "$@"; }
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=yes)

URL_API="$( set -a; [ -f "$CONFIG/api.env" ] && . "$CONFIG/api.env"; echo "${ASPNETCORE_URLS:-}" )"
URL_API="${URL_API%%;*}"; URL_API="${URL_API:-http://localhost:5280}"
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
  ( set -a; [ -f "$CONFIG/api.env" ] && . "$CONFIG/api.env"; set +a
    # 9>&-: a API não herda a trava (senão a próxima sincronização acharia que esta ainda roda).
    setsid "$BASE/iniciar-api.sh" >>"$BASE/atualizacao/api.log" 2>&1 </dev/null 9>&- &
    echo $! >"$BASE/api.pid" )
}
api_respondendo() {
  for _ in $(seq 1 60); do
    [ "$(curl -s -m 3 "$URL_API/health/ready" 2>/dev/null)" = "Healthy" ] && return 0
    sleep 1
  done
  return 1
}

# Quantas contingências o banco daqui tem. Falha de consulta = não troca nada.
contingencias() { mysql_ -N -B -e "SELECT COUNT(*) FROM contingencia" "$BANCO" 2>/dev/null; }

n="$(contingencias)" || { echo "Não consegui consultar o banco desta reserva. Nada foi feito."; exit 1; }
if [ "$n" != "0" ] && [ -z "$APOS_CONFERENCIA" ]; then
  echo "Esta reserva está em contingência (tem vendas que a principal ainda não conferiu). A réplica NÃO foi trocada."
  echo "Quando a principal voltar: ./conferir-contingencia.sh"
  exit 3
fi

# ---- busca a cópia
BUSCA="$(mktemp -d "$PASTA/busca.XXXXXX")"
trap 'rm -rf "$BUSCA"' EXIT
"${SSH[@]}" "$PRINCIPAL_SSH" "cat '$PRINCIPAL_BASE/replica/replica.sha256'" >"$BUSCA/sha" 2>"$BUSCA/erro" \
  || { echo "A principal não respondeu por SSH ($PRINCIPAL_SSH): $(head -c 300 "$BUSCA/erro"). Fica a réplica de antes."; exit 4; }
ESPERADO="$(tr -d '[:space:]' <"$BUSCA/sha")"
[[ "$ESPERADO" =~ ^[0-9a-f]{64}$ ]] || { echo "O SHA-256 que a principal mandou é inválido."; exit 4; }
if [ -z "$APOS_CONFERENCIA" ] && [ "$(cat "$PASTA/aplicada.sha256" 2>/dev/null)" = "$ESPERADO" ]; then
  echo "A réplica já é a cópia mais nova da principal."
  exit 0
fi
"${SSH[@]}" "$PRINCIPAL_SSH" "cat '$PRINCIPAL_BASE/replica/replica.sql.gz'" >"$BUSCA/replica.sql.gz" 2>"$BUSCA/erro" \
  || { echo "Não consegui baixar a cópia: $(head -c 300 "$BUSCA/erro")"; exit 4; }
[ "$(sha256sum "$BUSCA/replica.sql.gz" | cut -d' ' -f1)" = "$ESPERADO" ] \
  || { echo "A cópia baixada não bate com o SHA-256 (o gerador pode ter trocado o arquivo no meio). Tento na próxima."; exit 4; }
gzip -t "$BUSCA/replica.sql.gz" || { echo "A cópia está corrompida."; exit 4; }
gzip -dc "$BUSCA/replica.sql.gz" | tail -c 512 | grep -q -- '-- Dump completed' || { echo "A cópia está incompleta."; exit 4; }

# ---- troca
parar_api
n="$(contingencias)" || { iniciar_api; echo "Não consegui consultar o banco depois de parar a API."; exit 1; }
if [ "$n" != "0" ] && [ -z "$APOS_CONFERENCIA" ]; then
  iniciar_api
  echo "Uma venda entrou em contingência enquanto a cópia era baixada. A réplica NÃO foi trocada."
  exit 3
fi
if gzip -dc "$BUSCA/replica.sql.gz" | mysql_ "$BANCO"; then
  cp -f "$BUSCA/replica.sql.gz" "$PASTA/aplicada.sql.gz"
  printf '%s\n' "$ESPERADO" >"$PASTA/aplicada.sha256"
  iniciar_api
  if api_respondendo; then
    echo "Réplica trocada pela cópia $(date '+%F %T') da principal."
    exit 0
  fi
  echo "A API não respondeu com a réplica nova. Veja: journalctl --user -u gerentall-api -n 50"
  exit 5
fi
echo "A restauração falhou."
if [ -f "$PASTA/aplicada.sql.gz" ]; then
  echo "Voltando a réplica anterior."
  gzip -dc "$PASTA/aplicada.sql.gz" | mysql_ "$BANCO" || echo "Não deu para voltar a réplica anterior."
fi
iniciar_api
api_respondendo || echo "A API não respondeu."
exit 5
