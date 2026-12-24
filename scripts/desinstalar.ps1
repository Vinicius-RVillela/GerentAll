# Desinstala o GerentAll do Windows: serviço, atalhos, regra do firewall e os programas.
# O banco, os backups e a configuração FICAM (são os dados da loja). Para apagá-los de vez:
#   -ApagarDados   remove também C:\ProgramData\GerentAll (backups e configuração) e o banco gerentall
# O MariaDB em si não é removido (pode ter outros bancos): use "Aplicativos" do Windows.
[CmdletBinding()]
param([switch]$ApagarDados, [switch]$SemPausa, [string]$Base = (Join-Path $env:ProgramData 'GerentAll'))
$ErrorActionPreference = 'Stop'

$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $novos = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($ApagarDados) { $novos += '-ApagarDados' }
    if ($SemPausa) { $novos += '-SemPausa' }
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $novos -Verb RunAs -Wait -PassThru
    exit $p.ExitCode
}

if ($ApagarDados) {
    $r = Read-Host 'Isto apaga o banco, os backups e a configuração, sem volta. Digite APAGAR para confirmar'
    if ($r -cne 'APAGAR') { Write-Host 'Cancelado.'; if (-not $SemPausa) { Read-Host 'Aperte Enter para fechar' | Out-Null }; exit 1 }
}

try {
Get-Process -Name 'gerentall_app', 'gerentall_pdv' -ErrorAction SilentlyContinue | Stop-Process -Force
if (Get-Service -Name 'GerentAllApi' -ErrorAction SilentlyContinue) {
    Stop-Service -Name 'GerentAllApi' -Force -ErrorAction SilentlyContinue
    & sc.exe delete GerentAllApi | Out-Null
}
Get-NetFirewallRule -DisplayName 'GerentAll celular' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
Remove-Item (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\GerentAll') -Recurse -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2

if ($ApagarDados) {
    $guardada = Join-Path $Base 'config\mariadb-root.cnf'
    $cliente = Get-ChildItem 'C:\Program Files\MariaDB*\bin\mariadb.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cliente -and (Test-Path $guardada)) {
        & $cliente.FullName "--defaults-extra-file=$guardada" -e 'DROP DATABASE IF EXISTS gerentall; DROP USER IF EXISTS ''gerentall_app''@''localhost''; DROP USER IF EXISTS ''gerentall_app''@''127.0.0.1''; DROP USER IF EXISTS ''gerentall_migracao''@''localhost''; DROP USER IF EXISTS ''gerentall_migracao''@''127.0.0.1'';'
    } else { Write-Host 'Não achei o MariaDB ou a senha dele: o banco gerentall não foi apagado.' }
    # O MariaDB fica instalado com a senha do root: guarda uma cópia fora da pasta que vai ser apagada,
    # senão reinstalar pediria uma senha que ninguém sabe.
    if (Test-Path $guardada) {
        $fora = Join-Path (Split-Path -Parent $Base) 'GerentAll-MariaDB'
        # ProgramData deixa qualquer usuário criar pastas: uma pasta que já existia e não é do sistema nem dos
        # administradores pode ser armadilha para ler a senha do root. Nesse caso não copia (e avisa).
        $donoOk = $true
        if (Test-Path $fora) {
            $dono = (Get-Acl $fora).GetOwner([Security.Principal.SecurityIdentifier]).Value
            $donoOk = $dono -in @('S-1-5-18', 'S-1-5-32-544')
        }
        if ($donoOk) {
            New-Item -ItemType Directory -Force -Path $fora | Out-Null
            & icacls.exe $fora /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
            Copy-Item $guardada (Join-Path $fora 'mariadb-root.cnf') -Force
            Write-Host "A senha do root do MariaDB ficou guardada em $fora (só administradores abrem)."
        }
        else { Write-Host "Atenção: $fora já existia e não pertence aos administradores; a senha do root do MariaDB NÃO foi guardada lá. Apague essa pasta e anote a senha de $guardada antes de apagar os dados." -ForegroundColor Yellow; exit 1 }
    }
    Remove-Item $Base -Recurse -Force
    Write-Host 'GerentAll removido, com os dados.'
}
else {
    foreach ($p in 'api', 'app', 'pdv', 'api.anterior', 'app.anterior', 'pdv.anterior', 'certificados-icp-brasil',
        'atualizador.ps1', 'conferir-versao.ps1', 'chave-publica.pem', 'preparo-atualizacao', 'atualizador.log',
        'motivo-da-falha.txt', 'ultimo-resultado.json', 'VERSAO', 'VERSAO.anterior') {
        Remove-Item (Join-Path $Base $p) -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host "GerentAll removido. Os dados ficaram em $Base (backups, configuração) e no banco gerentall."
}
}
catch { Write-Host "A desinstalação parou: $($_.Exception.Message)" -ForegroundColor Red; $falhou = $true }
if (-not $SemPausa) { Write-Host ''; Read-Host 'Aperte Enter para fechar' | Out-Null }
if ($falhou) { exit 1 }
