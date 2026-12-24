#!/usr/bin/env bash
# =====================================================================
# Instalador do GerentAll PDV (o programa do caixa) para Linux.
#
# Serve para os computadores que SÓ fazem caixa: o servidor (API e banco) fica
# em outro computador, instalado com o ./instalar.sh. Aqui entra só o programa,
# o que ele precisa para abrir (GTK e o chaveiro do sistema) e o atalho.
#
#   ./instalar-pdv.sh                instala ou atualiza o PDV deste usuário
#   ./instalar-pdv.sh --desinstalar  tira o programa e o atalho
#
# Rode como o usuário que vai operar o caixa (não como root). O sudo é pedido
# só para instalar pacotes.
#
# Opções:
#   --sem-pacotes   não instala pacotes (já estão instalados)
#   --desinstalar   remove o PDV (o registro do terminal, no chaveiro, fica)
#
# Depois de instalar, abra o GerentAll PDV pelo menu. Na primeira vez ele pede
# o endereço da API e o código de 6 números que o Admin gera em
# GerentAll > Terminais. Para atualizar, rode o ./instalar-pdv.sh do zip novo:
# o registro do terminal e os endereços ficam.
# =====================================================================
set -euo pipefail

AQUI="$(cd "$(dirname "$0")" && pwd)"
BASE="$HOME/.local/share/gerentall-pdv"
PACOTES=1
DESINSTALAR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --sem-pacotes) PACOTES=""; shift ;;
    --desinstalar) DESINSTALAR=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "Opção desconhecida: $1 (veja ./instalar-pdv.sh --help)" >&2; exit 2 ;;
  esac
done

passo() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
falha() { printf '\n\033[31mNão deu para instalar:\033[0m %s\n' "$*" >&2; exit 1; }
aviso() { printf '\033[33mAtenção:\033[0m %s\n' "$*"; }

[ "$(id -u)" -ne 0 ] || falha "rode como o seu usuário, sem sudo (o instalador pede a senha quando precisa)."

if [ -n "$DESINSTALAR" ]; then
  rm -rf "$BASE" "$HOME/.local/share/applications/gerentall-pdv.desktop"
  command -v update-desktop-database >/dev/null && update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
  echo "GerentAll PDV desinstalado. O registro deste computador como terminal continua no chaveiro e no cadastro de Terminais do GerentAll."
  exit 0
fi

[ "$(uname -m)" = "x86_64" ] || falha "este pacote é para computador de 64 bits (x86-64); este é $(uname -m)."
[ -x "$AQUI/pdv/gerentall_pdv" ] || falha "rode o instalar-pdv.sh de dentro da pasta descompactada do zip."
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
echo "GerentAll PDV $VERSAO para ${PRETTY_NAME:-Linux}"

if [ -n "$PACOTES" ]; then
  command -v sudo >/dev/null || falha "o sudo não está instalado."
  echo "O instalador vai pedir a sua senha (sudo) para instalar o que falta."
  sudo -v || falha "sem o sudo não dá para continuar."
  passo "Instalando o que falta (GTK, chaveiro do sistema)"
  case "$FAMILIA" in
    apt)
      export DEBIAN_FRONTEND=noninteractive
      sudo apt-get update -q >/dev/null
      gtk=libgtk-3-0
      apt-cache show libgtk-3-0t64 >/dev/null 2>&1 && gtk=libgtk-3-0t64
      json=libjson-glib-1.0-0
      apt-cache show libjson-glib-1.0-0t64 >/dev/null 2>&1 && json=libjson-glib-1.0-0t64
      # O chaveiro (Secret Service) guarda o registro do terminal. O gnome-keyring
      # entra se nenhum outro (KWallet, KeePassXC...) estiver provendo o serviço.
      lista=("$gtk" libsecret-1-0 "$json" gnome-keyring ca-certificates openssl python3)
      sudo apt-get install -y -q "${lista[@]}" >/dev/null ;;
    dnf) sudo dnf install -y -q gtk3 libsecret json-glib gnome-keyring openssl python3 >/dev/null ;;
    zypper) sudo zypper --non-interactive -q install libgtk-3-0 libsecret-1-0 libjson-glib-1_0-0 gnome-keyring openssl python3 >/dev/null ;;
    pacman) sudo pacman -S --needed --noconfirm gtk3 libsecret json-glib gnome-keyring openssl python >/dev/null ;;
    *) falha "não conheço o gerenciador de pacotes de ${PRETTY_NAME:-desta distribuição}. Instale à mão: GTK 3, libsecret, json-glib, openssl, python3 e um chaveiro (gnome-keyring); depois rode ./instalar-pdv.sh --sem-pacotes" ;;
  esac
fi

passo "Copiando o PDV para $BASE"
mkdir -p "$BASE"
if [ -d "$BASE/app" ]; then rm -rf "$BASE/app.anterior"; mv "$BASE/app" "$BASE/app.anterior"; fi
cp -r "$AQUI/pdv" "$BASE/app"
install -m 755 "$AQUI/instalar-pdv.sh" "$BASE/"
echo "$VERSAO" >"$BASE/VERSAO"

mkdir -p "$HOME/.local/share/applications"
cat >"$HOME/.local/share/applications/gerentall-pdv.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=GerentAll PDV
Comment=Frente de caixa do GerentAll
Exec=$BASE/app/gerentall_pdv
Icon=applications-office
Terminal=false
Categories=Office;Finance;
DESK
command -v update-desktop-database >/dev/null && update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true

# O programa precisa de todas as bibliotecas dele: melhor avisar agora do que no primeiro dia de caixa.
if command -v ldd >/dev/null; then
  faltando="$(ldd "$BASE/app/gerentall_pdv" 2>/dev/null | grep 'not found' || true)"
  [ -z "$faltando" ] || aviso "faltam bibliotecas para abrir o PDV:
$faltando"
fi

# O chaveiro precisa estar rodando na sessão: sem ele o PDV avisa e não registra o terminal.
if command -v busctl >/dev/null && ! busctl --user list 2>/dev/null | grep -q 'org.freedesktop.secrets'; then
  aviso "não vi um chaveiro (Secret Service) rodando nesta sessão. Ele sobe sozinho ao entrar na área de trabalho
com o gnome-keyring (Linux Mint, Ubuntu, Zorin). Se o PDV disser que o chaveiro não está disponível, saia e entre de novo na sessão."
fi

passo "Pronto: GerentAll PDV $VERSAO instalado"
cat <<FIM
Abra pelo menu: GerentAll PDV (ou $BASE/app/gerentall_pdv).

Primeiro uso
  1. No GerentAll (gestão), o Admin abre Terminais e clica em "Registrar computador".
  2. No PDV, digite o endereço da API principal (ex.: https://192.168.0.10:5281),
     o da reserva (se houver) e o código de 6 números. Ele vale 10 minutos.
  3. Entre com o seu código de operador.

Para atualizar: rode o ./instalar-pdv.sh do zip novo.
Para desinstalar: $BASE/instalar-pdv.sh --desinstalar
FIM
