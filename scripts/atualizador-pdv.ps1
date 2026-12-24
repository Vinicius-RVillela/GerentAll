# Atualizador do GerentAll PDV no Windows (computador só de caixa). Fica na pasta do próprio PDV; quem chama é o
# PDV (menu de configuração), depois de baixar a versão para uma pasta temporária. Confere a assinatura com a chave
# que está aqui, então um servidor comprometido não consegue empurrar outro programa.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Pasta,
    [int]$ProcessoDoPrograma = 0,
    [switch]$SemJanela
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$Pdv = Split-Path -Parent $PSCommandPath
# Fora da pasta do PDV, senão ela não pode ser renomeada.
Set-Location ([IO.Path]::GetTempPath())
[Environment]::CurrentDirectory = [IO.Path]::GetTempPath()

function Mostrar([string]$texto) {
    # Aberto pelo programa o console é escondido: escrever nele não pode interromper nada.
    try { Write-Host $texto } catch { }
    if ($SemJanela) { return }
    try {
        Add-Type -AssemblyName PresentationFramework
        [void][System.Windows.MessageBox]::Show($texto, 'GerentAll PDV')
    } catch { }
}

$trabalho = Join-Path ([IO.Path]::GetTempPath()) ('gerentall-pdv-' + [guid]::NewGuid().ToString('N'))
$codigo = 0
try {
    if ($ProcessoDoPrograma -gt 0) { Wait-Process -Id $ProcessoDoPrograma -Timeout 60 -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Path $trabalho | Out-Null
    . (Join-Path $Pdv 'conferir-versao.ps1')
    $pacote = Obter-Pacote $Pasta $trabalho (Get-Content (Join-Path $Pdv 'chave-publica.pem') -Raw) 'pdvWindows'
    $atual = Join-Path $Pdv 'VERSAO'
    if ((Test-Path $atual) -and (Ler-Versao $pacote.Versao) -le (Ler-Versao (Get-Content $atual -Raw))) {
        throw 'a versão baixada não é mais nova que a instalada.'
    }
    Expand-Archive -Path $pacote.Arquivo -DestinationPath (Join-Path $trabalho 'pacote')
    $novo = Join-Path $trabalho 'pacote\pdv'
    if (-not (Test-Path (Join-Path $novo 'gerentall_pdv.exe'))) { throw 'o pacote não tem o programa do caixa.' }

    # Copia para o lado da pasta atual (mesmo disco) e só então troca os nomes.
    foreach ($f in "$Pdv.novo", "$Pdv.anterior") { if (Test-Path $f) { Remove-Item $f -Recurse -Force } }
    Copy-Item $novo "$Pdv.novo" -Recurse
    Move-Item $Pdv "$Pdv.anterior"
    try { Move-Item "$Pdv.novo" $Pdv }
    catch { Move-Item "$Pdv.anterior" $Pdv; throw }
    Get-ChildItem $Pdv -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
    Mostrar "PDV atualizado para a versão $($pacote.Versao)."
}
catch { Mostrar "O PDV não foi atualizado: $($_.Exception.Message)"; $codigo = 1 }
finally {
    Remove-Item $trabalho -Recurse -Force -ErrorAction SilentlyContinue
    # A pasta que o PDV criou para baixar não precisa ficar (outra pasta, de quem rodou à mão, fica).
    if ((Split-Path -Leaf $Pasta) -like 'gerentall-pdv-baixado-*') { Remove-Item $Pasta -Recurse -Force -ErrorAction SilentlyContinue }
}
$programa = Join-Path $Pdv 'gerentall_pdv.exe'
if ((Test-Path $programa) -and -not $SemJanela) { Start-Process -FilePath $programa -WorkingDirectory $Pdv }
exit $codigo
