#!/usr/bin/env bash
# =====================================================================
# Instalador do GerentAll para Linux (o que vai no zip).
#
# Prepara a máquina e deixa tudo pronto:
#   1. instala o que falta pelo gerenciador de pacotes (MariaDB, GTK, ICU...)
#   2. cria (ou atualiza) o banco gerentall e as contas dele, com senhas
#      geradas aqui
#   3. copia a API e o programa para ~/.local/share/gerentall
#   4. cria a configuração em ~/.config/gerentall (permissão 600)
#   5. liga o serviço gerentall-api (sobe junto com o computador) e põe o
#      atalho no menu
#
# Rode como o usuário que vai usar o sistema (não como root): ele pede a
# senha do sudo só para instalar pacotes e mexer no MariaDB.
#   ./instalar.sh
#
# Funciona em: Linux Mint 21+, Ubuntu 22.04+ e derivados (Zorin, Pop!_OS,
# elementary), Debian 12+, Fedora 40+, openSUSE e Arch. Só computador de
# 64 bits (x86-64).
#
# Opções:
#   --porta 5280            porta da API neste computador
#   --porta-celular 5281    porta https da rede da empresa (celular coletor)
#   --sem-celular           a API só atende este computador
#   --admin-nome NOME       nome do primeiro administrador (senão, pergunta)
#   --admin-email EMAIL     e-mail do primeiro administrador (senão, pergunta)
#   --sem-pacotes           não instala pacotes (já estão instalados)
#   --sem-systemd           não cria o serviço nem o atalho (testes)
#   --sim                   não pergunta nada (usa os padrões)
#
# Rodar de novo atualiza a instalação: o banco e a configuração ficam, a
# versão anterior da API vai para api.anterior e o banco ganha os scripts
# novos (com backup antes).
# =====================================================================
set -euo pipefail

AQUI="$(cd "$(dirname "$0")" && pwd)"
BASE="$HOME/.local/share/gerentall"
CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
PORTA=5280
PORTA_CELULAR=5281
CELULAR=true
ADMIN_NOME="${GERENTALL_ADMIN_NOME:-}"
ADMIN_EMAIL="${GERENTALL_ADMIN_EMAIL:-}"
PACOTES=1
SYSTEMD=1
PERGUNTAR=1
MARIADB_MINIMO="10.11"   # o banco usa o tipo UUID (10.7+); 10.11 é a LTS mais antiga testada
MARIADB_REPO="11.4"      # LTS usada no desenvolvimento, para quando a distribuição é mais velha

while [ $# -gt 0 ]; do
  case "$1" in
    --porta) PORTA="$2"; shift 2 ;;
    --porta-celular) PORTA_CELULAR="$2"; shift 2 ;;
    --sem-celular) CELULAR=false; shift ;;
    --admin-nome) ADMIN_NOME="$2"; shift 2 ;;
    --admin-email) ADMIN_EMAIL="$2"; shift 2 ;;
    --sem-pacotes) PACOTES=""; shift ;;
    --sem-systemd) SYSTEMD=""; shift ;;
    --sim) PERGUNTAR=""; shift ;;
    -h|--help) sed -n '2,38p' "$0"; exit 0 ;;
    *) echo "Opção desconhecida: $1 (veja ./instalar.sh --help)" >&2; exit 2 ;;
  esac
done

passo() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
falha() { printf '\n\033[31mNão deu para instalar:\033[0m %s\n' "$*" >&2; exit 1; }
aviso() { printf '\033[33mAtenção:\033[0m %s\n' "$*"; }

# --------------------------------------------------------------- conferências
[ "$(id -u)" -ne 0 ] || falha "rode como o seu usuário, sem sudo (o instalador pede a senha quando precisa)."
[ "$(uname -m)" = "x86_64" ] || falha "este pacote é para computador de 64 bits (x86-64); este é $(uname -m)."
[ -f "$AQUI/api/libcoreclr.so" ] && [ -d "$AQUI/programa" ] && [ -f "$AQUI/banco/01_estrutura.sql" ] \
  || falha "rode o instalar.sh de dentro da pasta descompactada do zip."
for porta in "$PORTA" "$PORTA_CELULAR"; do
  [[ "$porta" =~ ^[0-9]+$ ]] && [ "$porta" -ge 1024 ] && [ "$porta" -le 65535 ] \
    || falha "porta inválida: $porta (use de 1024 a 65535)."
done
VERSAO="$(cat "$AQUI/VERSAO" 2>/dev/null || echo '?')"

# shellcheck disable=SC1091
. /etc/os-release 2>/dev/null || falha "não achei /etc/os-release: distribuição desconhecida."
FAMILIA=""
for id in $ID ${ID_LIKE:-}; do
  case "$id" in
    debian|ubuntu) FAMILIA=apt; break ;;
    fedora|rhel|centos) FAMILIA=dnf; break ;;
    opensuse*|suse|sles) FAMILIA=zypper; break ;;
    arch) FAMILIA=pacman; break ;;
  esac
done
echo "GerentAll $VERSAO para ${PRETTY_NAME:-Linux}"

# O sudo serve para os pacotes e para entrar no MariaDB como root (pelo socket).
SUDO=(sudo)
command -v sudo >/dev/null || falha "o sudo não está instalado."
echo "O instalador vai pedir a sua senha (sudo) para instalar pacotes e preparar o MariaDB."
sudo -v || falha "sem o sudo não dá para continuar."

# ------------------------------------------------------------------ pacotes
versao_ok() {   # $1 >= $2 ?
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]
}

# Ubuntu 22.04 (Mint 21, Zorin 17...) e Debian 11 trazem MariaDB 10.6 ou
# mais velho: usa o repositório oficial do MariaDB, conferindo a chave.
repositorio_mariadb_apt() {
  local codinome="${UBUNTU_CODENAME:-}" distro=ubuntu
  if [ -z "$codinome" ]; then distro=debian; codinome="${VERSION_CODENAME:-}"; fi
  [ -n "$codinome" ] || falha "não sei o codinome desta versão para o repositório do MariaDB."
  echo "O MariaDB desta distribuição é mais velho que $MARIADB_MINIMO: usando o repositório oficial (mariadb.org), versão $MARIADB_REPO."
  "${SUDO[@]}" apt-get install -y -q gnupg curl ca-certificates >/dev/null
  local tmp; tmp="$(mktemp -d)"
  curl -fsSL https://mariadb.org/mariadb_release_signing_key.pgp -o "$tmp/chave.pgp" \
    || falha "não deu para baixar a chave do MariaDB (sem internet?)."
  # Impressão digital publicada pelo MariaDB. O keyring recebe SÓ a chave com
  # ela: outra chave que viesse junto no arquivo fica de fora.
  local digital=177F4010FE56CA3336300305F1656F24C74CD1D8
  export GNUPGHOME="$tmp/gnupg"; mkdir -m 700 "$GNUPGHOME"
  gpg --batch --quiet --import "$tmp/chave.pgp" 2>/dev/null \
    && gpg --batch --list-keys --with-colons "$digital" 2>/dev/null | grep -q "^fpr:::::::::$digital:" \
    || falha "a chave baixada do MariaDB não confere. Nada foi instalado."
  gpg --batch --export "$digital" >"$tmp/mariadb-keyring.gpg"
  unset GNUPGHOME
  "${SUDO[@]}" install -m 644 "$tmp/mariadb-keyring.gpg" /usr/share/keyrings/mariadb-keyring.gpg
  echo "deb [arch=amd64 signed-by=/usr/share/keyrings/mariadb-keyring.gpg] https://mirror.mariadb.org/repo/$MARIADB_REPO/$distro $codinome main" \
    | "${SUDO[@]}" tee /etc/apt/sources.list.d/mariadb.list >/dev/null
  rm -rf "$tmp"
  "${SUDO[@]}" apt-get update -q >/dev/null
}

instalar_pacotes() {
  case "$FAMILIA" in
    apt)
      export DEBIAN_FRONTEND=noninteractive
      "${SUDO[@]}" apt-get update -q >/dev/null
      local candidato
      candidato="$(apt-cache policy mariadb-server | awk '/Candidate:|Candidato:/ {print $2; exit}' | sed -E 's/^[0-9]+://')"
      if [ -z "$candidato" ] || [ "$candidato" = "(none)" ] || ! versao_ok "${candidato%%[-+]*}" "$MARIADB_MINIMO"; then
        repositorio_mariadb_apt
      fi
      # Nomes que mudam de uma versão para outra: escolhe o que existe.
      local gtk=libgtk-3-0 icu
      apt-cache show libgtk-3-0t64 >/dev/null 2>&1 && gtk=libgtk-3-0t64
      icu="$(apt-cache pkgnames libicu 2>/dev/null | grep -E '^libicu[0-9]+$' | sort -V | tail -1)"
      # libsecret e json-glib: o plugin do chaveiro é carregado pelos dois programas (gestão e PDV).
      local json=libjson-glib-1.0-0
      apt-cache show libjson-glib-1.0-0t64 >/dev/null 2>&1 && json=libjson-glib-1.0-0t64
      local lista=(mariadb-server mariadb-client "$gtk" ${icu:+"$icu"} libsecret-1-0 "$json" gnome-keyring python3 curl openssl ca-certificates)
      apt-cache show mariadb-client-compat >/dev/null 2>&1 && lista+=(mariadb-client-compat)
      "${SUDO[@]}" apt-get install -y -q "${lista[@]}" >/dev/null
      ;;
    dnf)
      "${SUDO[@]}" dnf install -y -q mariadb-server mariadb gtk3 libicu libsecret json-glib gnome-keyring python3 curl openssl >/dev/null ;;
    zypper)
      "${SUDO[@]}" zypper --non-interactive -q install mariadb mariadb-client gtk3-tools libgtk-3-0 libicu libsecret-1-0 libjson-glib-1_0-0 gnome-keyring python3 curl openssl >/dev/null ;;
    pacman)
      "${SUDO[@]}" pacman -S --needed --noconfirm mariadb gtk3 icu libsecret json-glib gnome-keyring python curl openssl >/dev/null
      # No Arch o MariaDB vem sem a pasta de dados criada.
      if [ ! -d /var/lib/mysql/mysql ]; then
        "${SUDO[@]}" mariadb-install-db --user=mysql --basedir=/usr --datadir=/var/lib/mysql >/dev/null
      fi ;;
    *)
      falha "não conheço o gerenciador de pacotes de ${PRETTY_NAME:-desta distribuição}. Instale à mão: MariaDB $MARIADB_MINIMO ou mais novo (servidor e cliente), GTK 3, ICU, python3, curl e openssl; depois rode ./instalar.sh --sem-pacotes" ;;
  esac
}

if [ -n "$PACOTES" ]; then
  passo "Instalando o que falta (MariaDB, GTK, ICU)"
  instalar_pacotes
fi

command -v mariadb >/dev/null || command -v mysql >/dev/null || falha "o cliente do MariaDB não está instalado."
CLIENTE="$(command -v mariadb || command -v mysql)"
DUMP="$(command -v mariadb-dump || command -v mysqldump || true)"

passo "Ligando o MariaDB"
if [ -d /run/systemd/system ]; then
  "${SUDO[@]}" systemctl enable --now mariadb >/dev/null 2>&1 || "${SUDO[@]}" systemctl enable --now mysql >/dev/null 2>&1 \
    || falha "o serviço do MariaDB não subiu (veja: sudo journalctl -u mariadb)."
elif command -v service >/dev/null; then
  # Sem systemd (contêiner, WSL): o script de serviço do pacote.
  "${SUDO[@]}" service mariadb start >/dev/null 2>&1 || "${SUDO[@]}" service mysql start >/dev/null 2>&1 || true
fi
# root do MariaDB entra pelo socket, sem senha, quando chamado com sudo.
COMO_ROOT=("${SUDO[@]}" "$CLIENTE" --protocol=socket -u root)
[ -n "${GERENTALL_MARIADB_ROOT:-}" ] && read -r -a COMO_ROOT <<<"$GERENTALL_MARIADB_ROOT"
for _ in $(seq 1 30); do "${COMO_ROOT[@]}" -e 'SELECT 1' >/dev/null 2>&1 && break; sleep 1; done
"${COMO_ROOT[@]}" -e 'SELECT 1' >/dev/null 2>&1 \
  || falha "não consegui entrar no MariaDB como root pelo socket. Se o root tem senha, rode com GERENTALL_MARIADB_ROOT=\"mariadb -u root -p\"."
VERSAO_MARIADB="$("${COMO_ROOT[@]}" -N -e 'SELECT VERSION()' | sed -E 's/-.*//')"
versao_ok "$VERSAO_MARIADB" "$MARIADB_MINIMO" \
  || falha "o MariaDB instalado é o $VERSAO_MARIADB; o GerentAll precisa do $MARIADB_MINIMO ou mais novo."
echo "MariaDB $VERSAO_MARIADB."

# ------------------------------------------------------------------- banco
mkdir -p "$BASE/atualizacao" "$CONFIG"
chmod 700 "$CONFIG"

passo "Preparando o banco"
if [ -z "$("${COMO_ROOT[@]}" -N -e "SHOW DATABASES LIKE 'gerentall'")" ]; then
  "${COMO_ROOT[@]}" <"$AQUI/banco/01_estrutura.sql" >/dev/null || falha "erro ao criar o banco."
  echo "Banco gerentall criado."
else
  # Já existe: guarda um backup e roda só os scripts que ainda não rodaram.
  if [ -n "$DUMP" ]; then
    backup="$BASE/atualizacao/banco-antes-instalacao-$(date +%Y%m%d-%H%M%S).sql"
    ( umask 077; "${SUDO[@]}" "$DUMP" --protocol=socket -u root --single-transaction --routines --triggers gerentall >"$backup" ) \
      || falha "não deu para fazer o backup do banco; nada foi mudado."
    echo "Backup do banco em $backup"
  fi
  "${COMO_ROOT[@]}" gerentall -e "CREATE TABLE IF NOT EXISTS atualizacao_banco (
      arquivo VARCHAR(120) NOT NULL PRIMARY KEY,
      aplicada_em DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB"
  for s in "$AQUI"/banco/atualizacoes/*.sql; do
    nome="$(basename "$s")"
    [[ "$nome" =~ ^[0-9A-Za-z._-]+$ ]] || continue
    [ -n "$("${COMO_ROOT[@]}" -N gerentall -e "SELECT 1 FROM atualizacao_banco WHERE arquivo='$nome'")" ] && continue
    echo "Atualizando o banco: $nome"
    "${COMO_ROOT[@]}" gerentall <"$s" >/dev/null || falha "erro no script $nome (o backup está em ${backup:-?})."
    "${COMO_ROOT[@]}" gerentall -e "INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('$nome')"
  done
  echo "Banco gerentall em dia."
fi

senha_nova() { openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c "${1:-32}"; }

# Contas do banco: a da API só lê e grava dados; a de migração roda os
# scripts das atualizações e o backup. As senhas vão pelo stdin (não
# aparecem na lista de processos) e ficam só nos arquivos 600 do usuário.
conta_do_banco() {   # $1 usuário, $2 senha, $3 privilégios
  {
    for host in localhost 127.0.0.1; do
      printf "CREATE USER IF NOT EXISTS '%s'@'%s' IDENTIFIED BY '%s';\n" "$1" "$host" "$2"
      printf "ALTER USER '%s'@'%s' IDENTIFIED BY '%s';\n" "$1" "$host" "$2"
      printf "GRANT %s ON gerentall.* TO '%s'@'%s';\n" "$3" "$1" "$host"
    done
  } | "${COMO_ROOT[@]}"
}

NOVA_CONFIG=""
if [ ! -f "$CONFIG/api.env" ]; then
  NOVA_CONFIG=1
  SENHA_APP="$(senha_nova 32)"
  conta_do_banco gerentall_app "$SENHA_APP" "SELECT, INSERT, UPDATE, DELETE, EXECUTE"
fi
if [ ! -f "$CONFIG/migracao.cnf" ]; then
  SENHA_MIGRACAO="$(senha_nova 32)"
  conta_do_banco gerentall_migracao "$SENHA_MIGRACAO" "ALL PRIVILEGES"
  ( umask 077; printf '[client]\nhost=127.0.0.1\nuser=gerentall_migracao\npassword=%s\n' "$SENHA_MIGRACAO" >"$CONFIG/migracao.cnf" )
fi
chmod 600 "$CONFIG/migracao.cnf"

# ---------------------------------------------------------- configuração
if [ -n "$NOVA_CONFIG" ]; then
  passo "Primeiro administrador"
  if [ -n "$PERGUNTAR" ]; then
    [ -n "$ADMIN_NOME" ] || read -r -p "Nome do administrador [Administrador]: " ADMIN_NOME
    while [ -z "$ADMIN_EMAIL" ]; do read -r -p "E-mail do administrador (é o login): " ADMIN_EMAIL; done
  fi
  ADMIN_NOME="${ADMIN_NOME:-Administrador}"
  ADMIN_EMAIL="${ADMIN_EMAIL:-admin@empresa.local}"
  [[ "$ADMIN_EMAIL" =~ ^[^@[:space:]\']+@[^@[:space:]\']+\.[^@[:space:]\']+$ ]] || falha "e-mail inválido: $ADMIN_EMAIL"
  [[ "$ADMIN_NOME" != *"'"* ]] || falha "o nome não pode ter aspas simples."
  SENHA_ADMIN="$(senha_nova 16)"
  ( umask 077
    # Entre aspas simples: o systemd e o bash leem igual.
    cat >"$CONFIG/api.env" <<ENV
ConnectionStrings__Default='Server=127.0.0.1;Port=3306;Database=gerentall;Uid=gerentall_app;Pwd=$SENHA_APP'
Jwt__Chave='$(senha_nova 64)'
AdminInicial__Nome='$ADMIN_NOME'
AdminInicial__Email='$ADMIN_EMAIL'
AdminInicial__Senha='$SENHA_ADMIN'
ENV
  )
fi
chmod 600 "$CONFIG/api.env"
garante() { grep -q "^$1=" "$CONFIG/api.env" || echo "$1='$2'" >>"$CONFIG/api.env"; }
define() { sed -i "/^$1=/d" "$CONFIG/api.env"; echo "$1='$2'" >>"$CONFIG/api.env"; }
garante ASPNETCORE_ENVIRONMENT Production
define ASPNETCORE_URLS "http://localhost:$PORTA"
garante GERENTALL_BASE "$BASE"
garante Email__Provedor Arquivo
garante Nfe__CertificadosIcpBrasil "$BASE/certificados-icp-brasil"
define RedeDaLoja__Ativa "$CELULAR"
define RedeDaLoja__Porta "$PORTA_CELULAR"

# ------------------------------------------------------------- arquivos
passo "Copiando a API e o programa para $BASE"
if [ -n "$SYSTEMD" ] && systemctl --user cat gerentall-api.service >/dev/null 2>&1; then
  systemctl --user stop gerentall-api.service || true
fi
if [ -d "$BASE/api" ]; then rm -rf "$BASE/api.anterior"; mv "$BASE/api" "$BASE/api.anterior"; fi
if [ -d "$BASE/app" ]; then rm -rf "$BASE/app.anterior"; mv "$BASE/app" "$BASE/app.anterior"; fi
cp -r "$AQUI/api" "$BASE/api"
cp -r "$AQUI/programa" "$BASE/app"
# O GerentAll PDV (2.0 em diante): o mesmo computador também pode operar o caixa.
if [ -d "$AQUI/pdv" ]; then
  if [ -d "$BASE/pdv" ]; then rm -rf "$BASE/pdv.anterior"; mv "$BASE/pdv" "$BASE/pdv.anterior"; fi
  cp -r "$AQUI/pdv" "$BASE/pdv"
fi
install -m 755 "$AQUI/atualizador.sh" "$AQUI/iniciar-api.sh" "$AQUI/desinstalar.sh" "$BASE/"
for extra in instalar-reserva.sh sincronizar-reserva.sh exportar-replica.sh conferir-contingencia.sh; do
  [ -f "$AQUI/$extra" ] && install -m 755 "$AQUI/$extra" "$BASE/"
done
if [ -d "$AQUI/certificados-icp-brasil" ]; then
  rm -rf "$BASE/certificados-icp-brasil"
  cp -r "$AQUI/certificados-icp-brasil" "$BASE/certificados-icp-brasil"
fi
echo "$VERSAO" >"$BASE/VERSAO"

# ------------------------------------------------------- serviço e atalho
if [ -n "$SYSTEMD" ]; then
  passo "Ligando o serviço gerentall-api"
  mkdir -p "$HOME/.config/systemd/user"
  cat >"$HOME/.config/systemd/user/gerentall-api.service" <<UNIT
[Unit]
Description=GerentAll API
After=network-online.target

[Service]
WorkingDirectory=$BASE/api
ExecStart=$BASE/iniciar-api.sh
EnvironmentFile=$CONFIG/api.env
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
UNIT
  systemctl --user daemon-reload
  systemctl --user enable gerentall-api.service >/dev/null 2>&1
  systemctl --user restart gerentall-api.service
  # Sobe junto com o computador, mesmo antes do login (celular e outros caixas usam).
  "${SUDO[@]}" loginctl enable-linger "$USER" 2>/dev/null || aviso "não deu para ligar a API antes do login (loginctl enable-linger)."

  mkdir -p "$HOME/.local/share/applications"
  cat >"$HOME/.local/share/applications/gerentall.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=GerentAll
Comment=Gestão de estoque, vendas e caixa
Exec=$BASE/app/gerentall_app
Icon=applications-office
Terminal=false
Categories=Office;Finance;
DESK
  if [ -x "$BASE/pdv/gerentall_pdv" ]; then
    cat >"$HOME/.local/share/applications/gerentall-pdv.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=GerentAll PDV
Comment=Frente de caixa do GerentAll
Exec=$BASE/pdv/gerentall_pdv
Icon=applications-office
Terminal=false
Categories=Office;Finance;
DESK
  fi
  command -v update-desktop-database >/dev/null && update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true

  passo "Esperando a API responder"
  pronta=""
  for _ in $(seq 1 90); do
    if [ "$(curl -s -m 3 "http://localhost:$PORTA/health/ready" 2>/dev/null)" = "Healthy" ]; then pronta=1; break; fi
    sleep 1
  done
  [ -n "$pronta" ] || falha "a API não respondeu em 90 s. Veja o motivo com: journalctl --user -u gerentall-api -n 50"
fi

# A senha do primeiro administrador só serve uma vez: depois de criado, sai
# da configuração e fica só com você.
if [ -n "${SENHA_ADMIN:-}" ] && [ -n "$SYSTEMD" ]; then
  sed -i '/^AdminInicial__Senha=/d' "$CONFIG/api.env"
fi

passo "Pronto: GerentAll $VERSAO instalado"
echo "Abra pelo menu: GerentAll (ou $BASE/app/gerentall_app)."
[ -x "$BASE/pdv/gerentall_pdv" ] && echo "O caixa é o GerentAll PDV, também no menu. Outros computadores de caixa: ./instalar-pdv.sh do mesmo zip."
if [ -n "${SENHA_ADMIN:-}" ]; then
  cat <<FIM

  Primeiro acesso
    E-mail: $ADMIN_EMAIL
    Senha:  $SENHA_ADMIN

  Anote a senha: ela não fica guardada em lugar nenhum. Para trocar, use
  "Esqueci minha senha" na tela de login. Enquanto o envio de e-mail não
  estiver configurado, o código chega em ~/.local/share/GerentAll/emails.
FIM
fi
if [ "$CELULAR" = true ]; then
  echo
  echo "Celular coletor: https na porta $PORTA_CELULAR da rede da empresa. No programa, Configurações → Conectar celular."
  if command -v ufw >/dev/null; then
    echo "Se o firewall (ufw) estiver ligado, libere a porta:  sudo ufw allow $PORTA_CELULAR/tcp"
  elif command -v firewall-cmd >/dev/null; then
    echo "Se o firewall estiver ligado, libere a porta:  sudo firewall-cmd --permanent --add-port=$PORTA_CELULAR/tcp && sudo firewall-cmd --reload"
  fi
fi
echo
echo "Para desinstalar: $BASE/desinstalar.sh"
