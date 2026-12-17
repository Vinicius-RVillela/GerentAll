#!/usr/bin/env bash
# Desinstala o GerentAll deste usuário: para e remove o serviço, o atalho e
# os arquivos em ~/.local/share/gerentall.
#
# O BANCO E A CONFIGURAÇÃO FICAM, a não ser que você peça:
#   ./desinstalar.sh                  tira o programa; banco e configuração ficam
#   ./desinstalar.sh --apagar-banco   também apaga o banco gerentall e as contas
#                                     dele (com um backup antes, e confirmação)
#   ./desinstalar.sh --tudo           banco, contas e ~/.config/gerentall
# Os pacotes do sistema (MariaDB, GTK...) ficam: outros programas podem usar.
set -euo pipefail

BASE="$HOME/.local/share/gerentall"
CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
APAGAR_BANCO=""
APAGAR_CONFIG=""
case "${1:-}" in
  "") ;;
  --apagar-banco) APAGAR_BANCO=1 ;;
  --tudo) APAGAR_BANCO=1; APAGAR_CONFIG=1 ;;
  -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
  *) echo "Opção desconhecida: $1" >&2; exit 2 ;;
esac

[ "$(id -u)" -ne 0 ] || { echo "Rode como o seu usuário, sem sudo." >&2; exit 1; }

if [ -n "$APAGAR_BANCO" ]; then
  echo "Isto APAGA o banco gerentall (vendas, estoque, clientes) e as contas dele."
  read -r -p "Para confirmar, digite APAGAR: " resposta
  [ "$resposta" = "APAGAR" ] || { echo "Nada foi apagado."; exit 1; }
fi

if systemctl --user cat gerentall-api.service >/dev/null 2>&1; then
  systemctl --user disable --now gerentall-api.service >/dev/null 2>&1 || true
fi
# Timers da API reserva (2.0), se esta máquina era uma.
for timer in gerentall-sincronizar-reserva.timer gerentall-replica.timer; do
  systemctl --user disable --now "$timer" >/dev/null 2>&1 || true
done
rm -f "$HOME/.config/systemd/user/gerentall-api.service" "$HOME/.local/share/applications/gerentall.desktop" \
  "$HOME/.local/share/applications/gerentall-pdv.desktop" "$HOME/.config/systemd/user/gerentall-replica.service" "$HOME/.config/systemd/user/gerentall-replica.timer" \
  "$HOME/.config/systemd/user/gerentall-sincronizar-reserva.service" "$HOME/.config/systemd/user/gerentall-sincronizar-reserva.timer"
systemctl --user daemon-reload 2>/dev/null || true

if [ -n "$APAGAR_BANCO" ]; then
  cliente="$(command -v mariadb || command -v mysql)"
  dump="$(command -v mariadb-dump || command -v mysqldump || true)"
  backup="$HOME/gerentall-backup-$(date +%Y%m%d-%H%M%S).sql"
  if [ -n "$dump" ]; then
    ( umask 077; sudo "$dump" --protocol=socket -u root --single-transaction --routines --triggers gerentall >"$backup" ) \
      || { echo "Não deu para fazer o backup: o banco NÃO foi apagado." >&2; exit 1; }
    echo "Backup do banco em $backup"
  fi
  sudo "$cliente" --protocol=socket -u root <<'SQL'
DROP DATABASE IF EXISTS gerentall;
DROP USER IF EXISTS 'gerentall_app'@'localhost', 'gerentall_app'@'127.0.0.1',
                   'gerentall_migracao'@'localhost', 'gerentall_migracao'@'127.0.0.1';
SQL
  echo "Banco e contas apagados."
fi

rm -rf "$BASE"
[ -n "$APAGAR_CONFIG" ] && rm -rf "$CONFIG"
echo "GerentAll desinstalado."
[ -z "$APAGAR_BANCO" ] && echo "O banco gerentall e a configuração em $CONFIG continuam: instalar de novo usa os mesmos dados."
exit 0
