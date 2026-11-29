#!/usr/bin/env bash
# Empacota uma versão do GerentAll para a atualização automática:
#   gerentall-api-<v>-linux-x64.tar.gz   API publicada (dotnet publish)
#   gerentall-app-<v>-linux-x64.tar.gz   programa (flutter build linux)
#   gerentall-sistema-<v>.tar.gz         atualizador.sh e os scripts do banco
#   manifesto.json + manifesto.json.sig  versões, tamanhos, SHA-256 e a assinatura
#
# Uso: scripts/empacotar.sh [--saida DIR] [--chave CHAVE.pem | --sem-assinatura] [--notas "texto"]
#                           [--versao-api X] [--versao-app Y] [--porta 5280]
# A chave privada nunca vai para o Git: o padrão é ~/.config/gerentall/chave-atualizacao.pem.
# --sem-assinatura deixa o manifesto.json sem o .sig, para assinar em outro
# lugar (no GitHub, num job que não roda o build e não expõe a chave a ele):
#   openssl dgst -sha256 -sign CHAVE.pem -out manifesto.json.sig manifesto.json
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
SAIDA="$RAIZ/dist"
CHAVE="${CHAVE_ATUALIZACAO:-$HOME/.config/gerentall/chave-atualizacao.pem}"
NOTAS=""
PORTA=5280
ASSINAR=1
VERSAO_API="$(grep -oPm1 '(?<=<Version>)[^<]+' "$RAIZ/src/Mercadinho.Api/Mercadinho.Api.csproj")"
VERSAO_APP="$(grep -oPm1 '^version:\s*\K[0-9.]+' "$RAIZ/frontend/gerentall_app/pubspec.yaml")"

while [ $# -gt 0 ]; do
  case "$1" in
    --saida) SAIDA="$2"; shift 2 ;;
    --chave) CHAVE="$2"; shift 2 ;;
    --notas) NOTAS="$2"; shift 2 ;;
    --versao-api) VERSAO_API="$2"; shift 2 ;;
    --versao-app) VERSAO_APP="$2"; shift 2 ;;
    --porta) PORTA="$2"; shift 2 ;;
    --sem-assinatura) ASSINAR=""; shift ;;
    *) echo "Opção desconhecida: $1" >&2; exit 2 ;;
  esac
done

if [ -n "$ASSINAR" ] && [ ! -f "$CHAVE" ]; then
  echo "Chave de assinatura não encontrada em $CHAVE" >&2; exit 1
fi

# A versão do pacote é a maior das duas.
VERSAO="$(printf '%s\n%s\n' "$VERSAO_API" "$VERSAO_APP" | sort -V | tail -1)"
TRABALHO="$(mktemp -d)"
trap 'rm -rf "$TRABALHO"' EXIT
mkdir -p "$SAIDA"

echo "== API $VERSAO_API"
dotnet publish "$RAIZ/src/Mercadinho.Api" -c Release -r linux-x64 --self-contained false \
  -p:Version="$VERSAO_API" -o "$TRABALHO/api" --nologo -v q
# A pasta de certificados não vai no pacote (o instalador copia para a instalação).
rm -rf "$TRABALHO/api/certificados-icp-brasil"

echo "== programa $VERSAO_APP"
( cd "$RAIZ/frontend/gerentall_app" && flutter build linux --release --no-tree-shake-icons \
    --dart-define=VERSAO_DO_APP="$VERSAO_APP" --dart-define=API_URL="http://localhost:$PORTA" >/dev/null )
cp -r "$RAIZ/frontend/gerentall_app/build/linux/x64/release/bundle" "$TRABALHO/app"

echo "== sistema"
mkdir -p "$TRABALHO/sistema/banco"
cp "$RAIZ/scripts/atualizador.sh" "$TRABALHO/sistema/"
cp "$RAIZ"/database/mariadb/atualizacoes/*.sql "$TRABALHO/sistema/banco/"

API_TGZ="gerentall-api-$VERSAO_API-linux-x64.tar.gz"
APP_TGZ="gerentall-app-$VERSAO_APP-linux-x64.tar.gz"
SIS_TGZ="gerentall-sistema-$VERSAO.tar.gz"
tar -czf "$SAIDA/$API_TGZ" -C "$TRABALHO" api
tar -czf "$SAIDA/$APP_TGZ" -C "$TRABALHO" app
tar -czf "$SAIDA/$SIS_TGZ" -C "$TRABALHO" sistema

python3 -I - "$SAIDA" "$VERSAO" "$NOTAS" "$VERSAO_API" "$API_TGZ" "$VERSAO_APP" "$APP_TGZ" "$SIS_TGZ" <<'PY'
import hashlib, json, os, sys, datetime, glob
saida, versao, notas, v_api, api, v_app, app, sis = sys.argv[1:]
def arquivo(nome):
    caminho = os.path.join(saida, nome)
    with open(caminho, "rb") as f:
        sha = hashlib.sha256(f.read()).hexdigest()
    return {"arquivo": nome, "sha256": sha, "tamanho": os.path.getsize(caminho)}
manifesto = {
    "versao": versao,
    "publicadaEm": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    "notas": notas,
    "api": {"versao": v_api, **arquivo(api)},
    "app": {"versao": v_app, **arquivo(app)},
    "sistema": arquivo(sis),
}
with open(os.path.join(saida, "manifesto.json"), "w", encoding="utf-8") as f:
    json.dump(manifesto, f, ensure_ascii=False, indent=2)
PY

if [ -n "$ASSINAR" ]; then
  openssl dgst -sha256 -sign "$CHAVE" -out "$SAIDA/manifesto.json.sig" "$SAIDA/manifesto.json"
else
  rm -f "$SAIDA/manifesto.json.sig"
  echo "Manifesto sem assinatura: assine antes de publicar."
fi
echo "Pronto: versão $VERSAO em $SAIDA (API $VERSAO_API, programa $VERSAO_APP)"
