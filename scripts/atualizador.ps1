# Atualizador do GerentAll no Windows. Quem chama é o programa (Configurações > Procurar atualizações), depois
# que a API baixou a versão para atualizacao\<versão>\.
#
# Duas etapas, porque trocar o serviço e os programas exige administrador:
#   1. como o usuário: pede a permissão (UAC), espera, mostra o resultado e reabre o programa;
#   2. como administrador: NÃO confia no que está em atualizacao\ (a conta do serviço grava lá). Copia para uma
#      pasta só de administradores, confere a assinatura e o SHA-256 das cópias, recusa versão mais antiga e roda o
#      instalar.ps1 do próprio pacote, que faz backup e volta atrás se a versão nova não subir.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Versao,
    [int]$ProcessoDoPrograma = 0,
    [switch]$Elevado,
    [switch]$SemJanela
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$Base = Split-Path -Parent $PSCommandPath
$Resultado = Join-Path $Base 'ultimo-resultado.json'
# A versão vira nome de pasta: só números e pontos.
if ($Versao -notmatch '^\d+\.\d+\.\d+\z') { Write-Host 'Versão inválida.'; exit 2 }

function Mostrar([string]$texto) {
    # Aberto pelo programa o console é escondido: escrever nele não pode interromper nada.
    try { Write-Host $texto } catch { }
    if ($SemJanela) { return }
    try {
        Add-Type -AssemblyName PresentationFramework
        [void][System.Windows.MessageBox]::Show($texto, 'GerentAll')
    } catch { }
}

# ------------------------------------------------------------ etapa 1: usuário
# Vale também para quem já é administrador (sem UAC): é esta etapa que mostra o resultado e reabre o programa.
if (-not $Elevado) {
    if ($ProcessoDoPrograma -gt 0) { Wait-Process -Id $ProcessoDoPrograma -Timeout 60 -ErrorAction SilentlyContinue }
    $inicio = Get-Date
    $p = $null
    try {
        $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Versao', $Versao, '-Elevado', '-SemJanela')
    }
    catch { Mostrar 'A atualização precisa da permissão de administrador e ela não foi dada. Nada mudou.' }
    if ($p) {
        $texto = 'A atualização não terminou. Confira em Configurações a versão instalada.'
        try {
            if ((Test-Path $Resultado) -and (Get-Item $Resultado).LastWriteTime -ge $inicio) {
                $texto = (Get-Content $Resultado -Raw -Encoding UTF8 | ConvertFrom-Json).mensagem
            }
        } catch { }
        Mostrar $texto
    }
    $programa = Join-Path $Base 'app\gerentall_app.exe'
    if ((Test-Path $programa) -and -not $SemJanela) { Start-Process -FilePath $programa }
    exit 0
}

# ------------------------------------------------------ etapa 2: administrador
Write-Host "Atualizando o GerentAll para a versão $Versao. Não feche esta janela; leva alguns minutos."
if ($ProcessoDoPrograma -gt 0) { Wait-Process -Id $ProcessoDoPrograma -Timeout 60 -ErrorAction SilentlyContinue }
function Gravar-Resultado([bool]$sucesso, [string]$mensagem) {
    $json = [ordered]@{ versao = $Versao; sucesso = $sucesso; mensagem = $mensagem; em = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss') } | ConvertTo-Json
    [IO.File]::WriteAllText($Resultado, $json, (New-Object Text.UTF8Encoding $false))
    Write-Host $mensagem
}

# Direto na pasta base, que só administradores gravam: ninguém planta um atalho de pasta aqui dentro.
$trabalho = Join-Path $Base 'preparo-atualizacao'
try {
    if (Test-Path $trabalho) { Remove-Item $trabalho -Recurse -Force }
    New-Item -ItemType Directory -Path $trabalho | Out-Null
    & icacls.exe $trabalho /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'não consegui restringir a pasta de preparo.' }

    . (Join-Path $Base 'conferir-versao.ps1')
    $chave = Get-Content (Join-Path $Base 'chave-publica.pem') -Raw
    $pacote = Obter-Pacote (Join-Path $Base "atualizacao\$Versao") $trabalho $chave 'windows'
    if ((Ler-Versao $pacote.Versao) -ne [version]$Versao) { throw 'a versão baixada não é a que foi pedida.' }
    $instalada = Join-Path $Base 'VERSAO'
    if ((Test-Path $instalada) -and (Ler-Versao $pacote.Versao) -lt (Ler-Versao (Get-Content $instalada -Raw))) {
        throw 'a versão baixada é mais antiga que a instalada.'
    }
    Expand-Archive -Path $pacote.Arquivo -DestinationPath (Join-Path $trabalho 'pacote')
    $instalador = Get-ChildItem (Join-Path $trabalho 'pacote') -Recurse -Filter 'instalar.ps1' | Select-Object -First 1
    if (-not $instalador) { throw 'o pacote não tem o instalador.' }

    # Na pasta base, que só administradores gravam (em logs a conta do serviço também grava).
    $log = Join-Path $Base 'atualizador.log'
    $arquivoDoMotivo = Join-Path $Base 'motivo-da-falha.txt'
    if (Test-Path $arquivoDoMotivo) { Remove-Item $arquivoDoMotivo -Force }
    # Erro do instalador não pode parar este script: o resultado vem do código de saída dele.
    $ErrorActionPreference = 'Continue'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $instalador.FullName -Sim -ExigirCaixaFechado -Base $Base *> $log
    $codigo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($codigo -eq 0) { Gravar-Resultado $true "Atualizado para a versão $Versao." }
    else {
        $motivo = if (Test-Path $arquivoDoMotivo) { [IO.File]::ReadAllText($arquivoDoMotivo) } else { "veja $log." }
        Gravar-Resultado $false "A atualização para a versão $Versao não foi feita: $motivo"
    }
}
catch { Gravar-Resultado $false "A atualização para a versão $Versao não foi feita: $($_.Exception.Message)"; $codigo = 1 }
finally { Remove-Item $trabalho -Recurse -Force -ErrorAction SilentlyContinue }
exit $codigo
