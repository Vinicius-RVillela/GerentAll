#!/usr/bin/env bash
# Na PRINCIPAL: gera a cópia do banco que a API reserva (banco próprio) busca
# a cada hora. Fica em <instalação>/replica/replica.sql.gz, com o SHA-256 ao
# lado. O arquivo só aparece inteiro e conferido (sai de um .parcial).
#
#   exportar-replica.sh              gera a cópia agora
#   exportar-replica.sh --agendar    gera a cópia a cada hora (timer do systemd do usuário)
#   exportar-replica.sh --desagendar tira o agendamento
#
# A cópia tem os dados da loja (clientes, vendas): a pasta fica só para o seu
# usuário (permissão 700) e a reserva busca por SSH com chave.
set -euo pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
CNF="$CONFIG/migracao.cnf"
BANCO=gerentall
PASTA="$BASE/replica"
UNIDADE="$HOME/.config/systemd/user"

case "${1:-}" in
  --agendar)
    mkdir -p "$UNIDADE"
    cat >"$UNIDADE/gerentall-replica.service" <<UNIT
[Unit]
Description=GerentAll: cópia horária do banco para a API reserva

[Service]
Type=oneshot
ExecStart=$BASE/exportar-replica.sh
UNIT
    cat >"$UNIDADE/gerentall-replica.timer" <<UNIT
[Unit]
Description=GerentAll: cópia horária do banco para a API reserva

[Timer]
OnCalendar=hourly
Persistent=true
RandomizedDelaySec=120

[Install]
WantedBy=timers.target
UNIT
    systemctl --user daemon-reload
    systemctl --user enable --now gerentall-replica.timer >/dev/null
    "$0"   # a primeira cópia já
    echo "Cópia da réplica agendada: a cada hora (systemctl --user list-timers gerentall-replica)."
    exit 0 ;;
  --desagendar)
    systemctl --user disable --now gerentall-replica.timer >/dev/null 2>&1 || true
    rm -f "$UNIDADE/gerentall-replica.service" "$UNIDADE/gerentall-replica.timer"
    systemctl --user daemon-reload 2>/dev/null || true
    echo "Agendamento da réplica removido."
    exit 0 ;;
  ""|--agora) ;;
  -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
  *) echo "Opção desconhecida: $1" >&2; exit 2 ;;
esac

[ -f "$CNF" ] || { echo "Falta $CNF (usuário do banco para cópias)." >&2; exit 1; }
CLIENTE="$(command -v mariadb || command -v mysql || true)"
DUMP="$(command -v mariadb-dump || command -v mysqldump || true)"
[ -n "$CLIENTE" ] && [ -n "$DUMP" ] || { echo "Falta o cliente do MariaDB (mariadb e mariadb-dump)." >&2; exit 1; }

mkdir -p "$PASTA"; chmod 700 "$PASTA"
# Uma cópia por vez (o timer e uma chamada à mão não se atropelam).
exec 9>"$PASTA/.trava"
flock -n 9 || { echo "Já tem uma cópia sendo gerada."; exit 0; }

PARCIAL="$PASTA/.replica.sql.gz.parcial"
trap 'rm -f "$PARCIAL"' EXIT
# Views ficam de fora, como no backup da API: não guardam dados, continuam
# valendo quando as tabelas voltam, e o dump não recria as que usam UUID.
views="$("$CLIENTE" --defaults-extra-file="$CNF" -N -e \
  "SELECT CONCAT('--ignore-table=$BANCO.', table_name) FROM information_schema.views WHERE table_schema = '$BANCO'")"
# shellcheck disable=SC2086  # uma opção --ignore-table por view
( umask 077; "$DUMP" --defaults-extra-file="$CNF" --single-transaction --routines --triggers $views "$BANCO" \
    | gzip >"$PARCIAL" )
gzip -t "$PARCIAL"
gzip -dc "$PARCIAL" | tail -c 512 | grep -q -- '-- Dump completed' || { echo "O dump saiu incompleto." >&2; exit 1; }

SHA="$(sha256sum "$PARCIAL" | cut -d' ' -f1)"
mv -f "$PARCIAL" "$PASTA/replica.sql.gz"
( umask 077; printf '%s\n' "$SHA" >"$PASTA/replica.sha256.novo" )
mv -f "$PASTA/replica.sha256.novo" "$PASTA/replica.sha256"
echo "$(date '+%F %T') réplica gerada: $(stat -c %s "$PASTA/replica.sql.gz") bytes, sha256 $SHA"
