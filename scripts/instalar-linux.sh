#!/usr/bin/env bash
# Instalação de DESENVOLVIMENTO: usa o user-secrets deste projeto e supõe o
# MariaDB e o banco prontos. Para a máquina de um cliente, use o zip
# (scripts/empacotar.sh --zip) e o instalar.sh que vai dentro dele.
#
# Instala o GerentAll nesta máquina (Linux), já pronto para se atualizar
# pelo botão "Procurar atualizações":
#   ~/.local/share/gerentall/{api,app,atualizador.sh}
#   ~/.config/gerentall/api.env          configuração da API (permissão 600)
#   serviço gerentall-api (systemd do usuário) e atalho do programa no menu
#
# Uso: scripts/instalar-linux.sh [--pacote DIR] [--base DIR] [--porta 5280]
#                                [--env ARQUIVO] [--sem-systemd]
#                                [--porta-celular 5281] [--sem-celular]
#   --pacote  pasta com os pacotes de scripts/empacotar.sh (sem ela, empacota agora)
#   --env     arquivo de configuração pronto; sem ele, copia do user-secrets do projeto
#   --porta-celular  porta https da rede da loja, para o celular coletor
#   --sem-celular    não abre a API para a rede da loja (só este computador)
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
BASE="$HOME/.local/share/gerentall"
CONFIG="${GERENTALL_CONFIG:-$HOME/.config/gerentall}"
PORTA=5280
PACOTE=""
ENV_PRONTO=""
SEM_SYSTEMD=""
PORTA_CELULAR=5281
CELULAR="true"

while [ $# -gt 0 ]; do
  case "$1" in
    --pacote) PACOTE="$2"; shift 2 ;;
    --base) BASE="$2"; shift 2 ;;
    --porta) PORTA="$2"; shift 2 ;;
    --env) ENV_PRONTO="$2"; shift 2 ;;
    --sem-systemd) SEM_SYSTEMD=1; shift ;;
    --porta-celular) PORTA_CELULAR="$2"; shift 2 ;;
    --sem-celular) CELULAR="false"; shift ;;
    *) echo "Opção desconhecida: $1" >&2; exit 2 ;;
  esac
done

if [ -z "$PACOTE" ]; then
  PACOTE="$RAIZ/dist"
  "$RAIZ/scripts/empacotar.sh" --saida "$PACOTE" --porta "$PORTA"
fi

# Confere a assinatura também na instalação.
openssl dgst -sha256 -verify "$RAIZ/src/GerentAll.Api/Atualizacao/chave-publica.pem" \
  -signature "$PACOTE/manifesto.json.sig" "$PACOTE/manifesto.json" >/dev/null \
  || { echo "Assinatura do pacote inválida." >&2; exit 1; }
item() { python3 -I -c "import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]]['arquivo'])" "$PACOTE/manifesto.json" "$1"; }

mkdir -p "$BASE" "$CONFIG"
chmod 700 "$CONFIG"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
for c in api app sistema; do tar -xzf "$PACOTE/$(item "$c")" -C "$TMP"; done
rm -rf "$BASE/api" "$BASE/app"
mv "$TMP/api" "$BASE/api"
mv "$TMP/app" "$BASE/app"
install -m 755 "$TMP/sistema/atualizador.sh" "$TMP/sistema/iniciar-api.sh" "$BASE/"
mkdir -p "$BASE/atualizacao"
if [ -d "$RAIZ/src/GerentAll.Api/certificados-icp-brasil" ]; then
  rm -rf "$BASE/certificados-icp-brasil"
  cp -r "$RAIZ/src/GerentAll.Api/certificados-icp-brasil" "$BASE/certificados-icp-brasil"
fi

# ------------------------------------------------------------ configuração
if [ -n "$ENV_PRONTO" ]; then
  install -m 600 "$ENV_PRONTO" "$CONFIG/api.env"
elif [ ! -f "$CONFIG/api.env" ]; then
  # Copia os segredos do projeto (conexão, chave JWT, admin) sem mostrar na tela.
  umask 077
  # Entre aspas simples: o systemd e o bash leem igual. Valor com aspas simples
  # dentro (raro) não tem como ficar igual nos dois: aí é preciso ajustar à mão.
  dotnet user-secrets list --project "$RAIZ/src/GerentAll.Api" 2>/dev/null | python3 -I -c '
import sys
for linha in sys.stdin:
    if " = " not in linha: continue
    chave, valor = linha.rstrip("\n").split(" = ", 1)
    if chr(39) in valor:
        sys.exit("O valor de %s tem aspas simples: grave o api.env à mão." % chave)
    print("%s=%s%s%s" % (chave.replace(":", "__"), chr(39), valor, chr(39)))
' >"$CONFIG/api.env"
fi
chmod 600 "$CONFIG/api.env"
# Valores que a versão instalada precisa (só entram se faltarem).
garante() { grep -q "^$1=" "$CONFIG/api.env" || echo "$1='$2'" >>"$CONFIG/api.env"; }
# Esta troca o valor mesmo se já existir (para as opções do instalador valerem de novo).
define() { sed -i "/^$1=/d" "$CONFIG/api.env"; echo "$1='$2'" >>"$CONFIG/api.env"; }
garante ASPNETCORE_ENVIRONMENT Production
garante ASPNETCORE_URLS "http://localhost:$PORTA"
garante GERENTALL_BASE "$BASE"
garante Email__Provedor Arquivo
garante Nfe__CertificadosIcpBrasil "$BASE/certificados-icp-brasil"
# Celular coletor: https na rede da loja, com certificado próprio que a API cria
# em $BASE/rede-da-loja. O celular conecta lendo o QR code de Configurações.
define RedeDaLoja__Ativa "$CELULAR"
define RedeDaLoja__Porta "$PORTA_CELULAR"

# ------------------------------------------------------- serviço e atalho
if [ -z "$SEM_SYSTEMD" ]; then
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
  systemctl --user enable --now gerentall-api.service
  systemctl --user restart gerentall-api.service

  mkdir -p "$HOME/.local/share/applications"
  cat >"$HOME/.local/share/applications/gerentall.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=GerentAll
Comment=Gestão de estoque, vendas e caixa
Exec=$BASE/app/gerentall_app
Terminal=false
Categories=Office;
DESK
fi

echo "Instalado em $BASE (API em http://localhost:$PORTA)."
if grep -q "^RedeDaLoja__Ativa='true'" "$CONFIG/api.env"; then
  PORTA_REDE="$(grep '^RedeDaLoja__Porta=' "$CONFIG/api.env" | cut -d"'" -f2)"
  echo "Celular: https na porta $PORTA_REDE da rede da loja. No programa, Configurações → Conectar celular."
  # ufw status só funciona como root: então só lembra.
  if command -v ufw >/dev/null; then
    echo "Se o firewall (ufw) estiver ligado, libere a porta:  sudo ufw allow $PORTA_REDE/tcp"
  fi
fi
if [ ! -f "$CONFIG/migracao.cnf" ]; then
  cat <<'AVISO'

Para o botão também atualizar o banco, e para o backup e a restauração da tela
Banco de dados, crie (uma vez) um usuário só para isso. No MariaDB, como root:
  CREATE USER 'gerentall_migracao'@'localhost' IDENTIFIED BY 'UMA_SENHA_FORTE';
  GRANT ALL PRIVILEGES ON gerentall.* TO 'gerentall_migracao'@'localhost';
E grave em ~/.config/gerentall/migracao.cnf (permissão 600):
  [client]
  host=127.0.0.1
  user=gerentall_migracao
  password=UMA_SENHA_FORTE
AVISO
fi
