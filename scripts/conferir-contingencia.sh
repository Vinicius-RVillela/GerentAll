#!/usr/bin/env bash
# Na RESERVA, quando a principal voltou: leva o que a reserva gravou durante a
# queda para a principal conferir, e depois libera a troca da réplica.
#
#   conferir-contingencia.sh          pede o e-mail e a senha de um Admin e faz tudo
#
# Passos (os mesmos da tela Contingência do programa de gestão, em uma tacada):
#   1. entra como Admin na reserva e na principal (a principal por SSH);
#   2. baixa o pacote da reserva (GET /api/contingencia/exportacao) e guarda uma
#      cópia em replica/pacotes/ (só o seu usuário lê: tem todas as vendas);
#   3. manda para a principal conferir (POST /api/contingencia/conferir): ela faz
#      um backup de si mesma antes e importa pela chave de idempotência. Rodar de
#      novo com o mesmo pacote não duplica nada;
#   4. mostra o resultado (e as pendências, que o Admin resolve no programa);
#   5. pergunta se já pode trocar a réplica desta reserva por uma cópia nova da
#      principal (sincronizar-reserva.sh --apos-conferencia).
#
# Precisa de $CONFIG/reserva.env (PRINCIPAL_SSH e, se não for a 5280,
# PRINCIPAL_PORTA) e de SSH por chave até a principal.
set -uo pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
PASTA="$BASE/replica"
[ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] && { sed -n '2,19p' "$0"; exit 0; }

[ -f "$CONFIG/reserva.env" ] || { echo "Falta $CONFIG/reserva.env: esta máquina não foi instalada como reserva." >&2; exit 1; }
# shellcheck disable=SC1091
. "$CONFIG/reserva.env"
: "${PRINCIPAL_SSH:?falta PRINCIPAL_SSH em reserva.env}"
PRINCIPAL_PORTA="${PRINCIPAL_PORTA:-5280}"
URL_RESERVA="$( set -a; [ -f "$CONFIG/api.env" ] && . "$CONFIG/api.env"; echo "${ASPNETCORE_URLS:-}" )"
URL_RESERVA="${URL_RESERVA%%;*}"; URL_RESERVA="${URL_RESERVA:-http://localhost:5280}"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=yes --)
mkdir -p "$PASTA/pacotes"; chmod 700 "$PASTA" "$PASTA/pacotes"

json() {   # $1 = JSON em texto, $2 = campo (vazio se não houver)
  python3 -I -c 'import json,sys
try:
    v = json.loads(sys.argv[1]).get(sys.argv[2], "")
except Exception:
    v = ""
print("" if v is None else v)' "$1" "$2"
}

# A principal tem que responder antes de tudo.
"${SSH[@]}" "$PRINCIPAL_SSH" "curl -s -m 5 http://localhost:$PRINCIPAL_PORTA/health/ready" 2>/dev/null | grep -q Healthy \
  || { echo "A principal ($PRINCIPAL_SSH) não está pronta (SSH ou API fora). Tente de novo quando ela voltar." >&2; exit 4; }

read -r -p "E-mail de um Admin: " EMAIL
read -r -s -p "Senha: " SENHA; echo
# Senha e tokens nunca vão como argumento (apareceriam em ps e em /proc/<pid>/cmdline): só por variável de
# ambiente do python (que não entra na linha de comando) e pela entrada padrão do curl e do ssh.
CORPO="$(EMAIL="$EMAIL" SENHA="$SENHA" python3 -I -c 'import json,os; print(json.dumps({"login": os.environ["EMAIL"], "senha": os.environ["SENHA"]}))')"
unset SENHA

entrar_reserva() {
  printf '%s' "$CORPO" | curl -s -m 20 -X POST -H 'Content-Type: application/json' --data-binary @- "$URL_RESERVA/api/autenticacao/entrar"
}
# A senha vai pela entrada do SSH, não pela linha de comando.
entrar_principal() {
  printf '%s' "$CORPO" | "${SSH[@]}" "$PRINCIPAL_SSH" \
    "curl -s -m 20 -X POST -H 'Content-Type: application/json' --data-binary @- http://localhost:$PRINCIPAL_PORTA/api/autenticacao/entrar"
}
R_RES="$(entrar_reserva)"; TOK_RES="$(json "$R_RES" token)"
R_PRI="$(entrar_principal)"; TOK_PRI="$(json "$R_PRI" token)"
unset CORPO
[ -n "$TOK_RES" ] || { echo "Não consegui entrar na reserva: $(json "$R_RES" detail)" >&2; exit 1; }
[ -n "$TOK_PRI" ] || { echo "Não consegui entrar na principal: $(json "$R_PRI" detail)" >&2; exit 1; }
[ "$(json "$R_PRI" perfil)" = "Admin" ] || { echo "Só um Admin pode conferir a contingência." >&2; exit 1; }

SIT="$(curl -s -m 10 -H @<(printf 'Authorization: Bearer %s\n' "$TOK_RES") "$URL_RESERVA/api/contingencia")"
if [ "$(json "$SIT" ativa)" != "True" ]; then
  echo "Esta reserva não registrou contingência: não há o que conferir."
  read -r -p "Trocar a réplica por uma cópia nova da principal agora? [s/N] " r
  [[ "$r" =~ ^[sS]$ ]] && exec "$BASE/sincronizar-reserva.sh"
  exit 0
fi
echo "Contingência iniciada em $(json "$SIT" iniciadaEm) (UTC)."

PACOTE="$PASTA/pacotes/contingencia-$(date +%Y%m%d-%H%M%S).json"
( umask 077; curl -s -m 120 -H @<(printf 'Authorization: Bearer %s\n' "$TOK_RES") -o "$PACOTE" -w '%{http_code}' \
    "$URL_RESERVA/api/contingencia/exportacao" >"$PACOTE.status" )
if [ "$(cat "$PACOTE.status")" != "200" ]; then
  echo "A reserva não exportou o pacote (HTTP $(cat "$PACOTE.status")): $(head -c 300 "$PACOTE")" >&2
  rm -f "$PACOTE" "$PACOTE.status"; exit 1
fi
rm -f "$PACOTE.status"
# Só os 5 últimos pacotes ficam (cada um tem todas as vendas de uma queda).
ls -1t "$PASTA"/pacotes/contingencia-*.json 2>/dev/null | tail -n +6 | xargs -r rm -f
echo "Pacote guardado em $PACOTE ($(stat -c %s "$PACOTE") bytes)."

# O token vai na primeira linha da entrada; o resto é o pacote. Nada disso aparece na lista de processos.
RESP="$( { printf '%s\n' "$TOK_PRI"; cat "$PACOTE"; } | "${SSH[@]}" "$PRINCIPAL_SSH" \
  "bash -c 'read -r tok; curl -s -m 900 -w \"\\n%{http_code}\" -X POST -H @<(printf \"Authorization: Bearer %s\\n\" \"\$tok\") -H \"Content-Type: application/json\" --data-binary @- http://localhost:$PRINCIPAL_PORTA/api/contingencia/conferir'" )"
unset TOK_PRI TOK_RES
CODIGO="${RESP##*$'\n'}"; CORPO_RESP="${RESP%$'\n'*}"
if [ "$CODIGO" != "200" ]; then
  echo "A principal recusou a conferência (HTTP $CODIGO): $(json "$CORPO_RESP" detail)" >&2
  echo "Nada foi trocado. O pacote continua em $PACOTE e pode ser enviado de novo." >&2
  exit 1
fi

python3 -I -c '
import json, sys
r = json.loads(sys.argv[1])
print("Conferência feita:")
print("  vendas no pacote:    %s" % r["vendasNoPacote"])
print("  importadas:          %s" % r["vendasImportadas"])
print("  já existiam:         %s" % r["vendasJaExistiam"])
print("  recusadas:           %s" % r["vendasRecusadas"])
print("  sangrias/suprimentos: %s / %s" % (r["sangriasImportadas"], r["suprimentosImportados"]))
print("  turnos fechados:     %s" % r["turnosFechados"])
print("  pendências:          %s (críticas: %s)" % (r["pendencias"], r["pendenciasCriticas"]))
print("  backup da principal: %s" % r["backupAntes"])
' "$CORPO_RESP"
if [ "$(json "$CORPO_RESP" pendencias)" != "0" ]; then
  echo "Há pendências: o Admin ou o Gerente resolve no programa de gestão (Contingência)."
fi

echo
read -r -p "A principal aceitou o pacote. Trocar a réplica desta reserva por uma cópia nova agora? [s/N] " r
if [[ "$r" =~ ^[sS]$ ]]; then
  "${SSH[@]}" "$PRINCIPAL_SSH" "'${PRINCIPAL_BASE:-.local/share/gerentall}/exportar-replica.sh'" \
    || { echo "A principal não gerou uma cópia nova: a réplica NÃO foi trocada."; exit 4; }
  exec "$BASE/sincronizar-reserva.sh" --apos-conferencia
fi
echo "A réplica continua com a contingência. Quando quiser trocar: ./sincronizar-reserva.sh --apos-conferencia"
