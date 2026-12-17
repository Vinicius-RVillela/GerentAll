#!/usr/bin/env bash
# Inicia a API instalada em <base>/api, seja qual for a versão:
#   - com o .NET junto (zip da 1.0 e 2.0 em diante): o executável GerentAll.Api
#     (ou Mercadinho.Api, na 1.x);
#   - sem o .NET junto (instalação de desenvolvimento): dotnet <nome>.dll.
# O serviço gerentall-api chama este script, e não a API direto: assim a troca
# de versão (e a volta para a anterior, se a atualização falhar) não muda o serviço.
set -euo pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
cd "$BASE/api"

for nome in GerentAll.Api Mercadinho.Api; do
  # libcoreclr.so na pasta = publicado com o .NET junto.
  if [ -x "$nome" ] && [ -f libcoreclr.so ]; then
    exec "./$nome"
  fi
done

# Aberto pelo programa ou pelo systemd, sem o ~/.bashrc: o dotnet pode estar só em ~/.dotnet.
dotnet="$(command -v dotnet || echo "$HOME/.dotnet/dotnet")"
export DOTNET_ROOT="${DOTNET_ROOT:-$(dirname "$(readlink -f "$dotnet")")}"
for nome in GerentAll.Api Mercadinho.Api; do
  if [ -f "$nome.dll" ]; then
    exec "$dotnet" "$nome.dll"
  fi
done

echo "Nenhuma API encontrada em $BASE/api." >&2
exit 1
