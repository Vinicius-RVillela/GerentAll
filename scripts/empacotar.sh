#!/usr/bin/env bash
# Empacota uma versão do GerentAll para a atualização automática:
#   gerentall-api-<v>-linux-x64.tar.gz   API publicada (dotnet publish)
#   gerentall-app-<v>-linux-x64.tar.gz   programa de gestão (flutter build linux)
#   gerentall-pdv-<v>-linux-x64.tar.gz   GerentAll PDV, o programa do caixa (lib/main_pdv.dart)
#   gerentall-sistema-<v>.tar.gz         atualizador.sh, iniciar-api.sh e os scripts do banco
#   manifesto.json + manifesto.json.sig  versões, tamanhos, SHA-256 e a assinatura
# e, com --zip, o pacote para baixar e instalar numa máquina nova:
#   gerentall-<v>-linux-x64.zip          tudo junto, com o instalar.sh e o LEIA-ME
#
# A API vai com o .NET junto (self-contained): a máquina do cliente não
# precisa instalar o .NET.
#
# Uso: scripts/empacotar.sh [--saida DIR] [--chave CHAVE.pem | --sem-assinatura] [--notas "texto"]
#                           [--versao-api X] [--versao-app Y] [--porta 5280]
#                           [--zip] [--nome-zip NOME] [--raiz DIR] [--app-pronto DIR]
#   --raiz        empacota o código de outra pasta (ex.: a tag v1.0.0 num worktree)
#                 com as ferramentas desta (instalador, iniciador, atualizador)
#   --certificados DIR  certificados das ACs da ICP-Brasil que vão no zip
#                 (padrão: src/<Api>/certificados-icp-brasil, que fica fora do Git)
#   --pdv-pronto  o mesmo, para o GerentAll PDV (montado com: montar-programa.sh ... pdv)
#   --app-pronto  usa o programa já montado (ex.: num Ubuntu 22.04, por
#                 scripts/montar-programa.sh) em vez de montar aqui
# A chave privada nunca vai para o Git: o padrão é ~/.config/gerentall/chave-atualizacao.pem.
# --sem-assinatura deixa o manifesto.json sem o .sig, para assinar em outro
# lugar (no GitHub, num job que não roda o build e não expõe a chave a ele):
#   openssl dgst -sha256 -sign CHAVE.pem -out manifesto.json.sig manifesto.json
set -euo pipefail

FERRAMENTAS="$(cd "$(dirname "$0")" && pwd)"
RAIZ="$(cd "$FERRAMENTAS/.." && pwd)"
SAIDA="$RAIZ/dist"
CHAVE="${CHAVE_ATUALIZACAO:-$HOME/.config/gerentall/chave-atualizacao.pem}"
NOTAS=""
PORTA=5280
ASSINAR=1
VERSAO_API=""
VERSAO_APP=""
ZIP=""
ZIP_ARQUIVO=""
NOME_ZIP=""
APP_PRONTO=""
PDV_PRONTO=""
CERTIFICADOS=""

while [ $# -gt 0 ]; do
  case "$1" in
    --saida) SAIDA="$2"; shift 2 ;;
    --chave) CHAVE="$2"; shift 2 ;;
    --notas) NOTAS="$2"; shift 2 ;;
    --versao-api) VERSAO_API="$2"; shift 2 ;;
    --versao-app) VERSAO_APP="$2"; shift 2 ;;
    --porta) PORTA="$2"; shift 2 ;;
    --sem-assinatura) ASSINAR=""; shift ;;
    --zip) ZIP=1; shift ;;
    --nome-zip) NOME_ZIP="$2"; shift 2 ;;
    --raiz) RAIZ="$(cd "$2" && pwd)"; shift 2 ;;
    --app-pronto) APP_PRONTO="$(cd "$2" && pwd)"; shift 2 ;;
    --pdv-pronto) PDV_PRONTO="$(cd "$2" && pwd)"; shift 2 ;;
    --certificados) CERTIFICADOS="$(cd "$2" && pwd)"; shift 2 ;;
    *) echo "Opção desconhecida: $1" >&2; exit 2 ;;
  esac
done

# Até a 1.x a API se chamava Mercadinho.Api; da 2.0 em diante, GerentAll.Api.
if [ -d "$RAIZ/src/GerentAll.Api" ]; then API_PROJ=GerentAll.Api; else API_PROJ=Mercadinho.Api; fi
VERSAO_API="${VERSAO_API:-$(grep -oPm1 '(?<=<Version>)[^<]+' "$RAIZ/src/$API_PROJ/$API_PROJ.csproj")}"
VERSAO_APP="${VERSAO_APP:-$(grep -oPm1 '^version:\s*\K[0-9.]+' "$RAIZ/frontend/gerentall_app/pubspec.yaml")}"

if [ -n "$ASSINAR" ] && [ ! -f "$CHAVE" ]; then
  echo "Chave de assinatura não encontrada em $CHAVE" >&2; exit 1
fi

# A versão do pacote é a maior das duas.
VERSAO="$(printf '%s\n%s\n' "$VERSAO_API" "$VERSAO_APP" | sort -V | tail -1)"
TRABALHO="$(mktemp -d)"
trap 'rm -rf "$TRABALHO"' EXIT
mkdir -p "$SAIDA"
# Caminho absoluto: o zip é criado de dentro de outra pasta, e "dist" (como o workflow passa) não existiria lá.
SAIDA="$(cd "$SAIDA" && pwd)"

echo "== API $VERSAO_API"
dotnet publish "$RAIZ/src/$API_PROJ" -c Release -r linux-x64 --self-contained true \
  -p:Version="$VERSAO_API" -o "$TRABALHO/api" --nologo -v q
# A pasta de certificados não vai no pacote (o instalador copia para a instalação).
rm -rf "$TRABALHO/api/certificados-icp-brasil"

echo "== programa $VERSAO_APP"
if [ -n "$APP_PRONTO" ]; then
  cp -r "$APP_PRONTO" "$TRABALHO/app"
else
  "$FERRAMENTAS/montar-programa.sh" "$RAIZ" "$VERSAO_APP" "$PORTA" "$TRABALHO/app"
fi

# O PDV nasceu na 2.0: a raiz de uma versão mais velha (--raiz v1.0.0) não tem o main_pdv.dart.
TEM_PDV=""
if [ -f "$RAIZ/frontend/gerentall_app/lib/main_pdv.dart" ]; then
  TEM_PDV=1
  echo "== PDV $VERSAO_APP"
  if [ -n "$PDV_PRONTO" ]; then
    cp -r "$PDV_PRONTO" "$TRABALHO/pdv"
  else
    "$FERRAMENTAS/montar-programa.sh" "$RAIZ" "$VERSAO_APP" "$PORTA" "$TRABALHO/pdv" pdv
  fi
  # O botão "Procurar atualização" do PDV: o atualizador e a chave pública vão dentro da pasta dele.
  install -m 755 "$FERRAMENTAS/atualizador-pdv.sh" "$TRABALHO/pdv/"
  cp "$RAIZ/src/$API_PROJ/Atualizacao/chave-publica.pem" "$TRABALHO/pdv/"
  echo "$VERSAO_APP" >"$TRABALHO/pdv/VERSAO"
fi

echo "== sistema"
mkdir -p "$TRABALHO/sistema/banco"
cp "$FERRAMENTAS/atualizador.sh" "$FERRAMENTAS/iniciar-api.sh" "$TRABALHO/sistema/"
cp "$RAIZ"/database/mariadb/atualizacoes/*.sql "$TRABALHO/sistema/banco/"

API_TGZ="gerentall-api-$VERSAO_API-linux-x64.tar.gz"
APP_TGZ="gerentall-app-$VERSAO_APP-linux-x64.tar.gz"
SIS_TGZ="gerentall-sistema-$VERSAO.tar.gz"
tar -czf "$SAIDA/$API_TGZ" -C "$TRABALHO" api
tar -czf "$SAIDA/$APP_TGZ" -C "$TRABALHO" app
PDV_TGZ=""
if [ -n "$TEM_PDV" ]; then
  PDV_TGZ="gerentall-pdv-$VERSAO_APP-linux-x64.tar.gz"
  tar -czf "$SAIDA/$PDV_TGZ" -C "$TRABALHO" pdv
fi
tar -czf "$SAIDA/$SIS_TGZ" -C "$TRABALHO" sistema

# ------------------------------------------------------------ zip completo
if [ -n "$ZIP" ]; then
  NOME_ZIP="${NOME_ZIP:-gerentall-$VERSAO-linux-x64}"
  Z="$TRABALHO/zip/$NOME_ZIP"
  mkdir -p "$Z/banco/atualizacoes"
  cp -r "$TRABALHO/api" "$Z/api"
  cp -r "$TRABALHO/app" "$Z/programa"
  [ -n "$TEM_PDV" ] && cp -r "$TRABALHO/pdv" "$Z/pdv"
  cp "$RAIZ/database/mariadb/01_estrutura.sql" "$Z/banco/"
  cp "$RAIZ"/database/mariadb/atualizacoes/*.sql "$Z/banco/atualizacoes/"
  CERTIFICADOS="${CERTIFICADOS:-$RAIZ/src/$API_PROJ/certificados-icp-brasil}"
  if [ -d "$CERTIFICADOS" ]; then
    cp -r "$CERTIFICADOS" "$Z/certificados-icp-brasil"
  else
    echo "Aviso: sem os certificados da ICP-Brasil em $CERTIFICADOS; o zip sai sem eles."
  fi
  install -m 755 "$FERRAMENTAS/instalar.sh" "$FERRAMENTAS/desinstalar.sh" \
    "$FERRAMENTAS/atualizador.sh" "$FERRAMENTAS/iniciar-api.sh" "$Z/"
  # Da 2.0 em diante: PDV em outro computador, API reserva e a cópia do banco para ela.
  if [ -n "$TEM_PDV" ]; then
    install -m 755 "$FERRAMENTAS/instalar-pdv.sh" "$FERRAMENTAS/instalar-reserva.sh" \
      "$FERRAMENTAS/sincronizar-reserva.sh" "$FERRAMENTAS/exportar-replica.sh" \
      "$FERRAMENTAS/conferir-contingencia.sh" "$Z/"
  fi
  cp "$RAIZ/LICENSE" "$RAIZ/NOTICE" "$Z/"
  sed "s/{VERSAO}/$VERSAO/g" "$FERRAMENTAS/LEIA-ME-zip.txt" >"$Z/LEIA-ME.txt"
  echo "$VERSAO" >"$Z/VERSAO"
  rm -f "$SAIDA/$NOME_ZIP.zip"
  ( cd "$TRABALHO/zip" && zip -qry "$SAIDA/$NOME_ZIP.zip" "$NOME_ZIP" )
  ( cd "$SAIDA" && sha256sum "$NOME_ZIP.zip" >"$NOME_ZIP.zip.sha256" )
  ZIP_ARQUIVO="$NOME_ZIP.zip"
  echo "Zip: $SAIDA/$NOME_ZIP.zip"
fi

# O manifesto assinado também leva o hash do zip: quem baixa o zip confere a
# assinatura do manifesto e depois o SHA-256 (veja "Conferir o download" no README).
python3 -I - "$SAIDA" "$VERSAO" "$NOTAS" "$VERSAO_API" "$API_TGZ" "$VERSAO_APP" "$APP_TGZ" "$SIS_TGZ" "${ZIP_ARQUIVO:-}" "${PDV_TGZ:-}" <<'PY'
import hashlib, json, os, sys, datetime, glob
saida, versao, notas, v_api, api, v_app, app, sis, zip_, pdv = sys.argv[1:]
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
if pdv:
    manifesto["pdv"] = {"versao": v_app, **arquivo(pdv)}
if zip_:
    manifesto["zip"] = arquivo(zip_)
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
