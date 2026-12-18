# Desinstala o GerentAll do Windows: serviço, atalhos, regra do firewall e os programas.
# O banco, os backups e a configuração FICAM (são os dados da loja). Para apagá-los de vez:
#   -ApagarDados   remove também C:\ProgramData\GerentAll (backups e configuração) e o banco gerentall
# O MariaDB em si não é removido (pode ter outros bancos): use "Aplicativos" do Windows.
[CmdletBinding()]
param([switch]$ApagarDados, [string]$Base = (Join-Path $env:ProgramData 'GerentAll'))
$ErrorActionPreference = 'Stop'

$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $novos = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($ApagarDados) { $novos += '-ApagarDados' }
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $novos -Verb RunAs -Wait -PassThru
    exit $p.ExitCode
}

if ($ApagarDados) {
    $r = Read-Host 'Isto apaga o banco, os backups e a configuração, sem volta. Digite APAGAR para confirmar'
    if ($r -cne 'APAGAR') { Write-Host 'Cancelado.'; exit 1 }
}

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
    Remove-Item $Base -Recurse -Force
    Write-Host 'GerentAll removido, com os dados.'
}
else {
    foreach ($p in 'api', 'app', 'pdv', 'api.anterior', 'app.anterior', 'pdv.anterior', 'certificados-icp-brasil') {
        Remove-Item (Join-Path $Base $p) -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host "GerentAll removido. Os dados ficaram em $Base (backups, configuração) e no banco gerentall."
}
