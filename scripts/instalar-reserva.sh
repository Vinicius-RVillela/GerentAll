#!/usr/bin/env bash
# =====================================================================
# Instala a API RESERVA com banco próprio (modo B) neste computador.
#
#   ./instalar-reserva.sh usuario@computador-da-principal
#
# A reserva é uma segunda instalação do GerentAll, em OUTRO computador, com o
# banco dela. Ela serve os caixas quando o servidor inteiro (API e banco) cai:
# aceita só as operações de caixa, numera as vendas a partir de 900.000 e, na
# volta da principal, o que vendeu é conferido (conferir-contingencia.sh).
#
# O que este script faz:
#   1. confere o SSH por chave até a principal (cria a chave deste usuário se
#      faltar e diz o comando para autorizar);
#   2. roda o instalar.sh (MariaDB, API, serviço);
#   3. copia a Jwt__Chave da principal (os caixas continuam logados na troca) e
#      liga Reserva__BancoProprio;
#   4. agenda, na principal, a cópia horária do banco e, aqui, a busca dela
#      (a cada hora, 10 minutos depois);
#   5. faz a primeira cópia agora.
#
# Qualquer outra opção vai para o instalar.sh (--sem-pacotes, --porta 5280...).
# =====================================================================
set -euo pipefail

AQUI="$(cd "$(dirname "$0")" && pwd)"
BASE="$HOME/.local/share/gerentall"
CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
PRINCIPAL_BASE=".local/share/gerentall"
[ $# -ge 1 ] && [[ "$1" != -* ]] || { sed -n '2,21p' "$0"; exit 2; }
PRINCIPAL_SSH="$1"; shift
[[ "$PRINCIPAL_SSH" =~ ^[A-Za-z0-9._][A-Za-z0-9._-]*@[A-Za-z0-9._][A-Za-z0-9._-]*$ ]] || { echo "Use o formato usuario@computador (recebi: $PRINCIPAL_SSH)." >&2; exit 2; }

passo() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
falha() { printf '\n\033[31mNão deu para instalar a reserva:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || falha "rode como o seu usuário, sem sudo."
[ -x "$AQUI/instalar.sh" ] && [ -x "$AQUI/sincronizar-reserva.sh" ] || falha "rode de dentro da pasta descompactada do zip."

passo "SSH até a principal"
[ -f "$HOME/.ssh/id_ed25519" ] || [ -f "$HOME/.ssh/id_rsa" ] || ssh-keygen -q -t ed25519 -N '' -f "$HOME/.ssh/id_ed25519"
# Primeira conexão: grava a identidade da principal (as seguintes recusam se ela mudar).
if ! ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new "$PRINCIPAL_SSH" true 2>/dev/null; then
  echo "O SSH por chave ainda não está autorizado. Rode:"
  echo "  ssh-copy-id $PRINCIPAL_SSH"
  echo "e depois rode este script de novo."
  exit 1
fi
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=yes "$PRINCIPAL_SSH")
"${SSH[@]}" "test -x '$PRINCIPAL_BASE/exportar-replica.sh'" \
  || falha "a principal não tem o GerentAll 2.0 instalado (falta $PRINCIPAL_BASE/exportar-replica.sh). Atualize a principal primeiro."
JWT="$("${SSH[@]}" "grep '^Jwt__Chave=' .config/gerentall/api.env")" || falha "não consegui ler a chave do JWT da principal."
[[ "$JWT" =~ ^Jwt__Chave=\'[A-Za-z0-9]{32,}\'$ ]] || falha "a chave do JWT da principal tem um formato que o instalador não esperava."

passo "Instalando o GerentAll nesta máquina"
"$AQUI/instalar.sh" --sim "$@"

passo "Ligando o modo reserva"
define() { sed -i "/^$1=/d" "$CONFIG/api.env"; echo "$1='$2'" >>"$CONFIG/api.env"; }
sed -i "/^Jwt__Chave=/d;/^AdminInicial__/d" "$CONFIG/api.env"
echo "$JWT" >>"$CONFIG/api.env"
define Reserva__BancoProprio true
( umask 077; printf 'PRINCIPAL_SSH=%s\nPRINCIPAL_BASE=%s\nPRINCIPAL_PORTA=5280\n' "$PRINCIPAL_SSH" "$PRINCIPAL_BASE" >"$CONFIG/reserva.env" )
systemctl --user restart gerentall-api.service 2>/dev/null || true

passo "Cópia horária do banco"
"${SSH[@]}" "'$PRINCIPAL_BASE/exportar-replica.sh' --agendar"
mkdir -p "$HOME/.config/systemd/user"
cat >"$HOME/.config/systemd/user/gerentall-sincronizar-reserva.service" <<UNIT
[Unit]
Description=GerentAll reserva: busca a cópia do banco da principal

[Service]
Type=oneshot
ExecStart=$BASE/sincronizar-reserva.sh
UNIT
cat >"$HOME/.config/systemd/user/gerentall-sincronizar-reserva.timer" <<UNIT
[Unit]
Description=GerentAll reserva: busca a cópia do banco da principal

[Timer]
OnCalendar=*:10
Persistent=true

[Install]
WantedBy=timers.target
UNIT
systemctl --user daemon-reload
systemctl --user enable --now gerentall-sincronizar-reserva.timer >/dev/null
"$BASE/sincronizar-reserva.sh" || echo "A primeira cópia não rodou; o timer tenta de novo na próxima hora (veja $BASE/replica/sincronizar.log)."

passo "Reserva pronta"
cat <<FIM
Esta máquina agora é a API reserva da principal ($PRINCIPAL_SSH).

  - Cadastre o endereço dela no GerentAll PDV (Configurações, API reserva).
  - Os usuários e senhas são os da principal (vieram na cópia). A senha do
    primeiro acesso que o instalador mostrou acima NÃO vale: o banco foi
    substituído pelo da principal.
  - Depois de uma queda, quando a principal voltar:
        $BASE/conferir-contingencia.sh
FIM
