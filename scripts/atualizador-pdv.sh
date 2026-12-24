#!/usr/bin/env bash
# Atualizador do GerentAll PDV no Linux. Fica na pasta do próprio PDV; quem chama é o PDV (menu de
# configuração), depois de baixar a versão para uma pasta temporária. Confere a assinatura com a chave que está
# aqui, então um servidor comprometido não consegue empurrar outro programa.
#
# Uso: atualizador-pdv.sh <pasta-baixada> [pid-do-pdv]
set -euo pipefail

PDV="$(cd "$(dirname "$0")" && pwd)"
PASTA="${1:?informe a pasta da versão baixada}"
PID_PDV="${2:-}"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/gerentall-pdv-atualizador.log"
mkdir -p "$(dirname "$LOG")"
exec >>"$LOG" 2>&1
echo "=== $(date '+%F %T') atualização do PDV a partir de $PASTA"

TRABALHO="$(mktemp -d)"
# A pasta que o PDV criou para baixar não precisa ficar (outra pasta, de quem rodou à mão, fica).
limpar() {
  rm -rf "$TRABALHO"
  case "$(basename "$PASTA")" in gerentall-pdv-baixado-*) rm -rf "$PASTA" ;; esac
}
trap limpar EXIT
avisar() {
  echo "$1"
  if command -v notify-send >/dev/null; then notify-send 'GerentAll PDV' "$1" || true; fi
}
abrir_pdv() {
  if [ -x "$PDV/gerentall_pdv" ] && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    setsid nohup "$PDV/gerentall_pdv" >/dev/null 2>&1 &
  fi
}
falha() { avisar "O PDV não foi atualizado: $1"; abrir_pdv; exit 1; }

if [ -n "$PID_PDV" ]; then
  for _ in $(seq 1 60); do kill -0 "$PID_PDV" 2>/dev/null || break; sleep 1; done
fi

# Confere as CÓPIAS: quem gravou na pasta baixada não troca o arquivo depois de conferido.
cp "$PASTA/manifesto.json" "$PASTA/manifesto.json.sig" "$TRABALHO/" || falha "a pasta baixada está incompleta."
openssl dgst -sha256 -verify "$PDV/chave-publica.pem" -signature "$TRABALHO/manifesto.json.sig" \
  "$TRABALHO/manifesto.json" >/dev/null || falha "a assinatura da versão não confere com a do GerentAll."

# nome do arquivo, sha256, tamanho e versão do componente "pdv".
LIDO="$(python3 -I -c '
import json, re, sys
p = json.load(open(sys.argv[1], encoding="utf-8")).get("pdv") or {}
nome, sha, tam, versao = p.get("arquivo", ""), p.get("sha256", ""), p.get("tamanho", 0), p.get("versao", "")
if not re.fullmatch(r"[0-9A-Za-z][0-9A-Za-z._-]*\.tar\.gz", nome) or not re.fullmatch(r"[0-9a-fA-F]{64}", sha) \
        or not re.fullmatch(r"\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?", versao):
    sys.exit(1)
print(nome, sha.lower(), int(tam), versao)
' "$TRABALHO/manifesto.json")" || falha "esta versão não tem pacote para este computador."
read -r NOME SHA TAMANHO VERSAO <<<"$LIDO"

cp "$PASTA/$NOME" "$TRABALHO/$NOME" || falha "o pacote não foi baixado."
[ "$(stat -c %s "$TRABALHO/$NOME")" = "$TAMANHO" ] && [ "$(sha256sum "$TRABALHO/$NOME" | cut -d' ' -f1)" = "$SHA" ] \
  || falha "o pacote baixado é diferente do que a versão assinada diz."

# Só para frente: a versão nova tem de ser maior que a instalada (o -rc não conta na comparação).
ATUAL="$(cat "$PDV/VERSAO" 2>/dev/null || echo 0.0.0)"
if [ "${VERSAO%%-*}" = "${ATUAL%%-*}" ] || [ "$(printf '%s\n%s\n' "${ATUAL%%-*}" "${VERSAO%%-*}" | sort -V | tail -1)" != "${VERSAO%%-*}" ]; then
  falha "a versão baixada ($VERSAO) não é mais nova que a instalada ($ATUAL)."
fi

mkdir "$TRABALHO/aberto"
tar -xzf "$TRABALHO/$NOME" -C "$TRABALHO/aberto" || falha "o pacote está corrompido."
[ -x "$TRABALHO/aberto/pdv/gerentall_pdv" ] || falha "o pacote não tem o programa do caixa."

# Copia para o lado da pasta atual (mesmo disco) e só então troca os nomes.
rm -rf "$PDV.novo" "$PDV.anterior"
cp -a "$TRABALHO/aberto/pdv" "$PDV.novo" || falha "não deu para copiar a versão nova (falta espaço?)."
mv "$PDV" "$PDV.anterior" || falha "sem permissão para trocar a pasta do PDV."
mv "$PDV.novo" "$PDV" || { mv "$PDV.anterior" "$PDV"; falha "não deu para trocar a pasta do PDV."; }
avisar "PDV atualizado para a versão $VERSAO."
abrir_pdv
