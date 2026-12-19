# =====================================================================
# Instalador do GerentAll para Windows 10 e 11 (64 bits). É o que vai no zip.
#
# O servidor e a API do GerentAll foram pensados para um servidor Linux
# (veja o LEIA-ME). No Windows ele funciona para uma loja com um computador
# (ou poucos), mas a reserva/contingência, a réplica e a conferência só
# existem no Linux.
#
# O que faz:
#   1. instala o MariaDB 11.4 (versão fixa, conferida por SHA-256) se não houver
#   2. cria (ou atualiza) o banco gerentall e as contas dele, com senhas geradas aqui
#   3. copia a API e os programas para C:\ProgramData\GerentAll
#   4. guarda a configuração em C:\ProgramData\GerentAll\config (só administradores
#      e o serviço da API abrem)
#   5. registra o serviço "GerentAllApi" (sobe junto com o Windows) e põe os atalhos
#      "GerentAll" e "GerentAll PDV" no menu Iniciar
#
# Use o INSTALAR.bat (ele chama este script e pede permissão de administrador).
# Pelo PowerShell:   powershell -ExecutionPolicy Bypass -File .\instalar.ps1
#
# Opções:
#   -Porta 5280            porta da API neste computador
#   -PortaCelular 5281     porta https da rede da empresa (celular coletor)
#   -SemCelular            a API só atende este computador (e não abre porta no firewall)
#   -AdminNome / -AdminEmail   primeiro administrador (senão, pergunta)
#   -SenhaRootMariaDB      senha do root de um MariaDB que já existe neste computador
#   -Sim                   não pergunta nada (usa os padrões)
#   -SemServico            não registra o serviço nem os atalhos (testes)
#
# Rodar de novo atualiza a instalação: banco e configuração ficam, a versão
# anterior vai para api.anterior/app.anterior/pdv.anterior e o banco ganha os
# scripts novos (com backup antes).
# =====================================================================
[CmdletBinding()]
param(
    [int]$Porta = 5280,
    [int]$PortaCelular = 5281,
    [switch]$SemCelular,
    [string]$AdminNome = $env:GERENTALL_ADMIN_NOME,
    [string]$AdminEmail = $env:GERENTALL_ADMIN_EMAIL,
    [string]$SenhaRootMariaDB = $env:GERENTALL_MARIADB_ROOT_SENHA,
    [switch]$Sim,
    [switch]$SemServico,
    [string]$Base = (Join-Path $env:ProgramData 'GerentAll')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version 2.0
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Aqui = Split-Path -Parent $PSCommandPath
$NomeServico = 'GerentAllApi'
$ContaServico = "NT SERVICE\$NomeServico"
$MariaDbVersao = '11.4.14'
$MariaDbUrl = "https://archive.mariadb.org/mariadb-$MariaDbVersao/winx64-packages/mariadb-$MariaDbVersao-winx64.msi"
# SHA-256 publicado pelo MariaDB para este arquivo (downloads.mariadb.org). Se não bater, não instala.
$MariaDbSha256 = 'a5ce9558d2af6fd960185719a2b0659a2dd9dc91ef0ef772d22b7ce241a72c3c'
$MariaDbMinimo = [version]'10.11'
$PortaBanco = 3306
$Config = Join-Path $Base 'config'

function Passo($t) { Write-Host ''; Write-Host "== $t" -ForegroundColor Cyan }
function Aviso($t) { Write-Host "Atenção: $t" -ForegroundColor Yellow }
function Falha($t) { Write-Host ''; Write-Host "Não deu para instalar: $t" -ForegroundColor Red; throw $t }

# ------------------------------------------------------------ administrador
$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'O instalador precisa de permissão de administrador (para o serviço e o banco). Pedindo...'
    $novos = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    foreach ($k in $PSBoundParameters.Keys) {
        $v = $PSBoundParameters[$k]
        if ($v -is [switch]) { if ($v.IsPresent) { $novos += "-$k" } }
        else { $novos += "-$k"; $novos += "`"$v`"" }
    }
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $novos -Verb RunAs -Wait -PassThru
    exit $p.ExitCode
}

$cnfRoot = $null
try {

# ------------------------------------------------------------ conferências
if ([Environment]::OSVersion.Version.Build -lt 17763) { Falha 'precisa do Windows 10 versão 1809 ou mais novo (ou o Windows 11).' }
if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'X64') { Falha 'este pacote é para computador de 64 bits (x64).' }
if (-not ((Test-Path (Join-Path $Aqui 'api\GerentAll.Api.exe')) -and (Test-Path (Join-Path $Aqui 'programa')) -and (Test-Path (Join-Path $Aqui 'banco\01_estrutura.sql')))) {
    Falha 'rode o instalar.ps1 de dentro da pasta descompactada do zip (não de dentro do zip).'
}
foreach ($p in @($Porta, $PortaCelular)) { if ($p -lt 1024 -or $p -gt 65535) { Falha "porta inválida: $p (use de 1024 a 65535)." } }
$Versao = if (Test-Path (Join-Path $Aqui 'VERSAO')) { (Get-Content (Join-Path $Aqui 'VERSAO') -Raw).Trim() } else { '?' }
Write-Host "GerentAll $Versao para $((Get-CimInstance Win32_OperatingSystem).Caption)"

function Nova-Senha([int]$tamanho = 32) {
    $letras = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
    $limite = 256 - (256 % $letras.Length)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $saida = New-Object System.Text.StringBuilder
    $b = New-Object byte[] 1
    while ($saida.Length -lt $tamanho) {
        $rng.GetBytes($b)
        if ($b[0] -lt $limite) { [void]$saida.Append($letras[$b[0] % $letras.Length]) }
    }
    $saida.ToString()
}

# SID conhecidos (funcionam em qualquer idioma do Windows).
$SidSistema = '*S-1-5-18'; $SidAdmins = '*S-1-5-32-544'; $SidUsuarios = '*S-1-5-32-545'

function Restringir([string]$pasta, [string[]]$extras = @()) {
    # Só o sistema e os administradores, mais o que vier em $extras (ex.: "NT SERVICE\GerentAllApi:(OI)(CI)M").
    New-Item -ItemType Directory -Force -Path $pasta | Out-Null
    $args2 = @($pasta, '/inheritance:r', '/grant:r', "${SidSistema}:(OI)(CI)F", "${SidAdmins}:(OI)(CI)F") + $extras
    & icacls.exe @args2 | Out-Null
    if ($LASTEXITCODE -ne 0) { Falha "não consegui restringir o acesso à pasta $pasta." }
}

# ------------------------------------------------------------------ MariaDB
function Escrever-Cnf([string]$caminho, [string]$usuario, [string]$senha) {
    $senhaEsc = $senha.Replace('\', '\\').Replace('"', '\"')
    $texto = "[client]`r`nhost=127.0.0.1`r`nport=$PortaBanco`r`nuser=$usuario`r`npassword=`"$senhaEsc`"`r`n"
    [IO.File]::WriteAllText($caminho, $texto, (New-Object Text.UTF8Encoding $false))
}

function Achar-ServicoMariaDb {
    Get-CimInstance Win32_Service | Where-Object { $_.PathName -match 'mariadbd?\.exe|mysqld\.exe' -and $_.PathName -notmatch 'MySQL Server' } | Select-Object -First 1
}

Passo 'MariaDB'
$svcDb = Achar-ServicoMariaDb
$senhaRoot = $null
if ($null -eq $svcDb) {
    $msi = Get-ChildItem -Path (Join-Path $Aqui 'banco') -Filter "mariadb-$MariaDbVersao-winx64.msi" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($msi) { $msi = $msi.FullName }
    else {
        $msi = Join-Path ([IO.Path]::GetTempPath()) "mariadb-$MariaDbVersao-winx64.msi"
        Write-Host "Baixando o MariaDB $MariaDbVersao (cerca de 85 MB)..."
        try { Invoke-WebRequest -UseBasicParsing -Uri $MariaDbUrl -OutFile $msi }
        catch { Falha "não deu para baixar o MariaDB (sem internet?). Baixe $MariaDbUrl e ponha na pasta banco\ do zip. $_" }
    }
    $hash = (Get-FileHash -Algorithm SHA256 -Path $msi).Hash.ToLowerInvariant()
    if ($hash -ne $MariaDbSha256) {
        Remove-Item $msi -Force -ErrorAction SilentlyContinue
        Falha "o arquivo do MariaDB não confere com o SHA-256 esperado (veio $hash). Nada foi instalado."
    }
    Write-Host 'Arquivo conferido (SHA-256). Instalando o MariaDB...'
    # Outro banco (ex.: um MySQL) já usando a 3306: o MariaDB do GerentAll vai para a primeira porta livre depois dela.
    while (Get-NetTCPConnection -State Listen -LocalPort $PortaBanco -ErrorAction SilentlyContinue) { $PortaBanco++ }
    if ($PortaBanco -ne 3306) { Aviso "a porta 3306 está ocupada; o MariaDB do GerentAll vai usar a $PortaBanco." }
    $senhaRoot = Nova-Senha 32
    # A senha do root é guardada ANTES de instalar: se algo falhar no meio, ela não se perde.
    New-Item -ItemType Directory -Force -Path $Base | Out-Null
    Restringir $Config
    Escrever-Cnf (Join-Path $Config 'mariadb-root.cnf') 'root' $senhaRoot
    $log = Join-Path ([IO.Path]::GetTempPath()) 'gerentall-mariadb-msi.log'
    $msiArgs = @('/i', "`"$msi`"", '/qn', '/norestart', '/l*v', "`"$log`"",
        'SERVICENAME=MariaDB', "PASSWORD=$senhaRoot", "PORT=$PortaBanco", 'UTF8=1')
    $r = Start-Process -FilePath 'msiexec.exe' -ArgumentList $msiArgs -Wait -PassThru
    if ($r.ExitCode -ne 0 -and $r.ExitCode -ne 3010) { Falha "a instalação do MariaDB terminou com erro $($r.ExitCode). O registro está em $log" }
    Remove-Item $log -Force -ErrorAction SilentlyContinue
    $svcDb = Achar-ServicoMariaDb
    if ($null -eq $svcDb) { Falha 'o MariaDB foi instalado mas o serviço dele não apareceu.' }

    # O banco atende só este computador.
    $ini = $null
    if ($svcDb.PathName -match '--defaults-file="?([^"]+?\.(ini|cnf))"?') { $ini = $Matches[1] }
    if ($ini -and (Test-Path $ini)) {
        $texto = [IO.File]::ReadAllText($ini)
        if ($texto -notmatch 'bind-address') {
            $texto = $texto -replace '(?m)^\[mysqld\]', "[mysqld]`r`nbind-address=127.0.0.1"
            [IO.File]::WriteAllText($ini, $texto, (New-Object Text.UTF8Encoding $false))
            Restart-Service -Name $svcDb.Name -Force
        }
    } else { Aviso 'não achei o my.ini do MariaDB para limitá-lo a este computador; confira o bind-address.' }
}
else {
    Write-Host "Já existe um MariaDB neste computador (serviço $($svcDb.Name)): vou usá-lo."
    if ($svcDb.State -ne 'Running') { Start-Service -Name $svcDb.Name; Start-Sleep -Seconds 3; $svcDb = Achar-ServicoMariaDb }
    $ouvindo = Get-NetTCPConnection -State Listen -OwningProcess $svcDb.ProcessId -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($ouvindo) { $PortaBanco = $ouvindo.LocalPort }
    $senhaRoot = $SenhaRootMariaDB
    $guardada = Join-Path $Config 'mariadb-root.cnf'
    # O desinstalar.ps1 -ApagarDados deixa uma cópia aqui, porque o MariaDB continua instalado com essa senha.
    $guardadaFora = Join-Path (Split-Path -Parent $Base) 'GerentAll-MariaDB\mariadb-root.cnf'
    # Só confia na cópia se a pasta for dos administradores/sistema (ProgramData deixa qualquer usuário criar pastas).
    if (-not (Test-Path $guardada) -and (Test-Path $guardadaFora) -and
        ((Get-Acl (Split-Path -Parent $guardadaFora)).GetOwner([Security.Principal.SecurityIdentifier]).Value -in @('S-1-5-18', 'S-1-5-32-544'))) { $guardada = $guardadaFora }
    if (-not $senhaRoot -and (Test-Path $guardada)) {
        # Instalação anterior deste instalador: a senha do root ficou guardada na pasta de configuração.
        $linha = Select-String -Path $guardada -Pattern '^password="(.*)"\s*$' | Select-Object -First 1
        if ($linha) { $senhaRoot = $linha.Matches[0].Groups[1].Value.Replace('\"', '"').Replace('\\', '\') }
    }
    if (-not $senhaRoot) {
        if ($Sim) { Falha 'o MariaDB que já existe precisa da senha do root: use -SenhaRootMariaDB.' }
        $sec = Read-Host 'Senha do usuário root desse MariaDB' -AsSecureString
        $senhaRoot = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
    }
}

$exeDb = if ($svcDb.PathName -match '^"([^"]+)"') { $Matches[1] } else { ($svcDb.PathName -split ' ')[0] }
$PastaBin = Split-Path -Parent $exeDb
$Cliente = Join-Path $PastaBin 'mariadb.exe'
if (-not (Test-Path $Cliente)) { $Cliente = Join-Path $PastaBin 'mysql.exe' }
$Dump = Join-Path $PastaBin 'mariadb-dump.exe'
if (-not (Test-Path $Dump)) { $Dump = Join-Path $PastaBin 'mysqldump.exe' }
if (-not (Test-Path $Cliente)) { Falha "não achei o cliente do MariaDB em $PastaBin." }

# ---------------------------------------------------------------- pastas
New-Item -ItemType Directory -Force -Path $Base | Out-Null
# Base: administradores e sistema controlam; os usuários só leem e executam (os programas ficam aqui).
& icacls.exe $Base /inheritance:r /grant:r "${SidSistema}:(OI)(CI)F" "${SidAdmins}:(OI)(CI)F" "${SidUsuarios}:(OI)(CI)RX" | Out-Null
Restringir $Config
Restringir (Join-Path $Base 'backups')
Restringir (Join-Path $Base 'restauracao')
Restringir (Join-Path $Base 'atualizacao')
Restringir (Join-Path $Base 'emails')
Restringir (Join-Path $Base 'rede-da-loja')
Restringir (Join-Path $Base 'logs')

# Arquivo temporário com a senha do root: só administradores, e some no fim.
$cnfRoot = Join-Path $Config 'root-temporario.cnf'
Escrever-Cnf $cnfRoot 'root' $senhaRoot
# Guarda a senha do root (só administradores abrem) para atualizações futuras e para quem for administrar o banco.
if (-not (Test-Path (Join-Path $Config 'mariadb-root.cnf'))) { Escrever-Cnf (Join-Path $Config 'mariadb-root.cnf') 'root' $senhaRoot }

function Sql([string]$comando, [string]$banco = '') {
    # Saída (sem cabeçalho) do comando; erro vira exceção.
    $a = @("--defaults-extra-file=$cnfRoot", '--default-character-set=utf8mb4', '-N', '-B')
    if ($banco) { $a += $banco }
    $a += @('-e', $comando)
    $saida = & $Cliente @a
    if ($LASTEXITCODE -ne 0) { Falha "o MariaDB recusou um comando (veja a mensagem acima)." }
    $saida
}
function Sql-Arquivo([string]$arquivo, [string]$banco = '') {
    # O arquivo entra pela entrada padrão, em bytes (os acentos do SQL não passam por conversão).
    $a = @("--defaults-extra-file=$cnfRoot", '--default-character-set=utf8mb4')
    if ($banco) { $a += $banco }
    $erro = Join-Path ([IO.Path]::GetTempPath()) ('gerentall-sql-' + [guid]::NewGuid().ToString('N') + '.txt')
    try {
        $r = Start-Process -FilePath $Cliente -ArgumentList $a -RedirectStandardInput $arquivo -RedirectStandardError $erro -Wait -PassThru -NoNewWindow
        if ($r.ExitCode -ne 0) { Falha "erro ao rodar $(Split-Path -Leaf $arquivo): $((Get-Content $erro -Raw))" }
    } finally { Remove-Item $erro -Force -ErrorAction SilentlyContinue }
}

# Espera o banco aceitar conexão (o serviço acabou de subir).
$ok = $false
for ($i = 0; $i -lt 40; $i++) { try { [void](Sql 'SELECT 1'); $ok = $true; break } catch { Start-Sleep -Seconds 1 } }
if (-not $ok) { Falha 'não consegui entrar no MariaDB como root. Se o root tem senha própria, use -SenhaRootMariaDB.' }
$versaoDb = [version](((Sql 'SELECT VERSION()') -replace '-.*$', '') -replace '^(\d+\.\d+).*$', '$1')
if ($versaoDb -lt $MariaDbMinimo) { Falha "o MariaDB instalado é o $versaoDb; o GerentAll precisa do $MariaDbMinimo ou mais novo." }
Write-Host "MariaDB $versaoDb."

# ------------------------------------------------------------------- banco
Passo 'Preparando o banco'
$backupAntes = $null
if (-not (Sql "SHOW DATABASES LIKE 'gerentall'")) {
    Sql-Arquivo (Join-Path $Aqui 'banco\01_estrutura.sql')
    Write-Host 'Banco gerentall criado.'
}
else {
    if (Test-Path $Dump) {
        $backupAntes = Join-Path $Base ('backups\banco-antes-instalacao-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.sql')
        & $Dump "--defaults-extra-file=$cnfRoot" --single-transaction --routines --triggers --result-file=$backupAntes gerentall
        if ($LASTEXITCODE -ne 0) { Falha 'não deu para fazer o backup do banco; nada foi mudado.' }
        Write-Host "Backup do banco em $backupAntes"
    }
    [void](Sql 'CREATE TABLE IF NOT EXISTS atualizacao_banco (arquivo VARCHAR(120) NOT NULL PRIMARY KEY, aplicada_em DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB' 'gerentall')
    $scripts = Get-ChildItem -Path (Join-Path $Aqui 'banco\atualizacoes') -Filter '*.sql' -ErrorAction SilentlyContinue | Sort-Object Name
    foreach ($s in $scripts) {
        if ($s.Name -notmatch '^[0-9A-Za-z._-]+$') { continue }
        if (Sql "SELECT 1 FROM atualizacao_banco WHERE arquivo='$($s.Name)'" 'gerentall') { continue }
        Write-Host "Atualizando o banco: $($s.Name)"
        Sql-Arquivo $s.FullName 'gerentall'
        [void](Sql "INSERT IGNORE INTO atualizacao_banco (arquivo) VALUES ('$($s.Name)')" 'gerentall')
    }
    Write-Host 'Banco gerentall em dia.'
}

# Contas do banco: a da API só lê e grava dados; a de migração roda os scripts das atualizações e o backup.
function Conta-Do-Banco([string]$usuario, [string]$senha, [string]$privilegios) {
    foreach ($h in @('localhost', '127.0.0.1')) {
        [void](Sql "CREATE USER IF NOT EXISTS '$usuario'@'$h' IDENTIFIED BY '$senha'")
        [void](Sql "ALTER USER '$usuario'@'$h' IDENTIFIED BY '$senha'")
        [void](Sql "GRANT $privilegios ON gerentall.* TO '$usuario'@'$h'")
    }
}
$arquivoApi = Join-Path $Config 'api.json'
$novaConfig = -not (Test-Path $arquivoApi)
$senhaApp = $null
if ($novaConfig) {
    $senhaApp = Nova-Senha 32
    Conta-Do-Banco 'gerentall_app' $senhaApp 'SELECT, INSERT, UPDATE, DELETE, EXECUTE'
}
$arquivoMigracao = Join-Path $Config 'migracao.cnf'
if (-not (Test-Path $arquivoMigracao)) {
    $senhaMigracao = Nova-Senha 32
    Conta-Do-Banco 'gerentall_migracao' $senhaMigracao 'ALL PRIVILEGES'
    Escrever-Cnf $arquivoMigracao 'gerentall_migracao' $senhaMigracao
}

# ---------------------------------------------------------- configuração
$senhaAdmin = $null
if ($novaConfig) {
    Passo 'Primeiro administrador'
    if (-not $Sim) {
        if (-not $AdminNome) { $AdminNome = Read-Host 'Nome do administrador [Administrador]' }
        while (-not $AdminEmail) { $AdminEmail = Read-Host 'E-mail do administrador (é o login)' }
    }
    if (-not $AdminNome) { $AdminNome = 'Administrador' }
    if (-not $AdminEmail) { $AdminEmail = 'admin@empresa.local' }
    if ($AdminEmail -notmatch "^[^@\s']+@[^@\s']+\.[^@\s']+$") { Falha "e-mail inválido: $AdminEmail" }
    if ($AdminNome.Contains("'")) { Falha 'o nome não pode ter aspas simples.' }
    $senhaAdmin = Nova-Senha 16
    $cfg = [ordered]@{
        ConnectionStrings = [ordered]@{ Default = "Server=127.0.0.1;Port=$PortaBanco;Database=gerentall;Uid=gerentall_app;Pwd=$senhaApp" }
        Jwt               = [ordered]@{ Chave = (Nova-Senha 64) }
        AdminInicial      = [ordered]@{ Nome = $AdminNome; Email = $AdminEmail; Senha = $senhaAdmin }
        Email             = [ordered]@{ Provedor = 'Arquivo' }
        Nfe               = [ordered]@{ CertificadosIcpBrasil = (Join-Path $Base 'certificados-icp-brasil') }
        RedeDaLoja        = [ordered]@{ Ativa = (-not $SemCelular.IsPresent); Porta = $PortaCelular }
    }
    [IO.File]::WriteAllText($arquivoApi, ($cfg | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
}
else {
    # Reinstalando: mantém tudo, só acerta as portas e o celular.
    $cfg = Get-Content $arquivoApi -Raw | ConvertFrom-Json
    if (-not ($cfg.PSObject.Properties.Name -contains 'RedeDaLoja')) { $cfg | Add-Member -NotePropertyName RedeDaLoja -NotePropertyValue ([pscustomobject]@{}) }
    $cfg.RedeDaLoja | Add-Member -NotePropertyName Ativa -NotePropertyValue (-not $SemCelular.IsPresent) -Force
    $cfg.RedeDaLoja | Add-Member -NotePropertyName Porta -NotePropertyValue $PortaCelular -Force
    [IO.File]::WriteAllText($arquivoApi, ($cfg | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
}

# ------------------------------------------------------------- arquivos
Passo "Copiando a API e os programas para $Base"
Get-Process -Name 'gerentall_app', 'gerentall_pdv' -ErrorAction SilentlyContinue | ForEach-Object {
    Aviso "fechando $($_.ProcessName) para trocar os arquivos."
    $_ | Stop-Process -Force
}
$servicoExiste = [bool](Get-Service -Name $NomeServico -ErrorAction SilentlyContinue)
if ($servicoExiste) { Stop-Service -Name $NomeServico -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 2 }

function Trocar-Pasta([string]$origem, [string]$destino) {
    if (Test-Path $destino) {
        $anterior = "$destino.anterior"
        if (Test-Path $anterior) { Remove-Item $anterior -Recurse -Force }
        Move-Item $destino $anterior
    }
    Copy-Item $origem $destino -Recurse
}
Trocar-Pasta (Join-Path $Aqui 'api') (Join-Path $Base 'api')
Trocar-Pasta (Join-Path $Aqui 'programa') (Join-Path $Base 'app')
if (Test-Path (Join-Path $Aqui 'pdv')) { Trocar-Pasta (Join-Path $Aqui 'pdv') (Join-Path $Base 'pdv') }
if (Test-Path (Join-Path $Aqui 'certificados-icp-brasil')) {
    if (Test-Path (Join-Path $Base 'certificados-icp-brasil')) { Remove-Item (Join-Path $Base 'certificados-icp-brasil') -Recurse -Force }
    Copy-Item (Join-Path $Aqui 'certificados-icp-brasil') (Join-Path $Base 'certificados-icp-brasil') -Recurse
}
Copy-Item (Join-Path $Aqui 'desinstalar.ps1') $Base -Force
if (Test-Path (Join-Path $Base 'VERSAO')) { Copy-Item (Join-Path $Base 'VERSAO') (Join-Path $Base 'VERSAO.anterior') -Force }
Set-Content -Path (Join-Path $Base 'VERSAO') -Value $Versao -Encoding ASCII
# Arquivos baixados da internet vêm marcados; sem isto o Windows pergunta "deseja executar?" a cada abertura.
Get-ChildItem -Path $Base -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue

# ------------------------------------------------------- serviço e atalhos
if (-not $SemServico) {
    Passo "Registrando o serviço $NomeServico"
    $exeApi = Join-Path $Base 'api\GerentAll.Api.exe'
    if (-not $servicoExiste) {
        & sc.exe create $NomeServico "binPath=" "`"$exeApi`"" "start=" delayed-auto "DisplayName=" 'GerentAll API' | Out-Null
        if ($LASTEXITCODE -ne 0) { Falha 'não consegui registrar o serviço da API.' }
    } else {
        & sc.exe config $NomeServico "binPath=" "`"$exeApi`"" "start=" delayed-auto | Out-Null
    }
    # Fonte do Visualizador de Eventos: a conta do serviço não tem como criá-la sozinha.
    if (-not [Diagnostics.EventLog]::SourceExists($NomeServico)) { New-EventLog -LogName Application -Source $NomeServico }
    & sc.exe description $NomeServico 'API do GerentAll (estoque, vendas e caixa).' | Out-Null
    # Conta própria do serviço, sem senha e sem poder nenhum além do que as pastas deixam.
    & sc.exe config $NomeServico "obj=" $ContaServico | Out-Null
    if ($LASTEXITCODE -ne 0) { Aviso 'não deu para usar a conta própria do serviço; ele roda como Serviço Local.'; & sc.exe config $NomeServico "obj=" 'NT AUTHORITY\LocalService' | Out-Null; $ContaServico = 'NT AUTHORITY\LocalService' }
    & sc.exe config $NomeServico "depend=" $svcDb.Name | Out-Null
    & sc.exe failure $NomeServico "reset=" 86400 "actions=" 'restart/5000/restart/5000/restart/30000' | Out-Null

    # O serviço lê e roda a API; grava só nas pastas de dados.
    & icacls.exe (Join-Path $Base 'config') /grant "${ContaServico}:(OI)(CI)RX" | Out-Null
    foreach ($d in @('backups', 'restauracao', 'atualizacao', 'emails', 'rede-da-loja', 'logs')) {
        & icacls.exe (Join-Path $Base $d) /grant "${ContaServico}:(OI)(CI)M" | Out-Null
    }
    & icacls.exe (Join-Path $Base 'api') /grant "${ContaServico}:(OI)(CI)RX" | Out-Null

    $ambiente = @(
        'ASPNETCORE_ENVIRONMENT=Production',
        "ASPNETCORE_URLS=http://localhost:$Porta",
        "GERENTALL_BASE=$Base",
        "GERENTALL_CONFIG=$Config",
        "GERENTALL_MARIADB_BIN=$PastaBin"
    )
    New-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\$NomeServico" -Name 'Environment' -PropertyType MultiString -Value $ambiente -Force | Out-Null

    # Celular coletor: só na rede privada (casa/empresa), nunca na pública.
    Get-NetFirewallRule -DisplayName 'GerentAll celular' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    if (-not $SemCelular) {
        New-NetFirewallRule -DisplayName 'GerentAll celular' -Direction Inbound -Action Allow -Protocol TCP `
            -LocalPort $PortaCelular -Profile Private -Program $exeApi | Out-Null
    }

    # O Windows às vezes recusa o Start-Service logo depois de parar o serviço e trocar o tipo de início
    # (testado: Start-Service falhou e o sc.exe start logo depois funcionou). Tenta de novo, com espera.
    function Ligar-Servico {
        $script:erroAoLigar = ''
        for ($t = 1; $t -le 4; $t++) {
            try {
                $svc = Get-Service -Name $NomeServico
                if ($svc.Status -eq 'StopPending') { $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30)) }
                if ((Get-Service -Name $NomeServico).Status -eq 'Stopped') { Start-Service -Name $NomeServico }
            } catch { $script:erroAoLigar = $_.Exception.Message }
            Start-Sleep -Seconds 3
            if ((Get-Service -Name $NomeServico).Status -notin 'Running', 'StartPending') {
                & sc.exe start $NomeServico | Out-Null
                Start-Sleep -Seconds 3
            }
            if ((Get-Service -Name $NomeServico).Status -in 'Running', 'StartPending') { return $true }
            Start-Sleep -Seconds (4 * $t)
        }
        return $false
    }
    $erroAoLigar = ''
    $ligou = Ligar-Servico
    if (-not $ligou) {
        $texto = "O serviço $NomeServico não ligou depois de 4 tentativas. $erroAoLigar"
        Aviso $texto
        try { Write-EventLog -LogName Application -Source $NomeServico -EventId 1 -EntryType Error -Message $texto } catch { }
    }

    # Menu Iniciar
    $menu = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\GerentAll'
    New-Item -ItemType Directory -Force -Path $menu | Out-Null
    $shell = New-Object -ComObject WScript.Shell
    function Atalho([string]$nome, [string]$exe) {
        if (-not (Test-Path $exe)) { return }
        $a = $shell.CreateShortcut((Join-Path $menu "$nome.lnk"))
        $a.TargetPath = $exe
        $a.WorkingDirectory = Split-Path -Parent $exe
        $a.Save()
    }
    Atalho 'GerentAll' (Join-Path $Base 'app\gerentall_app.exe')
    Atalho 'GerentAll PDV' (Join-Path $Base 'pdv\gerentall_pdv.exe')

    Passo 'Esperando a API responder'
    $pronta = $false
    # Serviço que nem ligou não vai responder: vai direto para a volta da versão anterior.
    for ($i = 0; $ligou -and $i -lt 90; $i++) {
        try {
            $r = Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:$Porta/health/ready" -TimeoutSec 3
            if ($r.Content.Trim() -eq 'Healthy') { $pronta = $true; break }
        } catch { }
        Start-Sleep -Seconds 1
    }
    if (-not $pronta) {
        # Atualização que não subiu: volta para a versão anterior (api, app e pdv guardados em *.anterior).
        if ($servicoExiste -and (Test-Path (Join-Path $Base 'api.anterior'))) {
            Aviso 'a nova versão não subiu; voltando para a versão anterior.'
            Stop-Service -Name $NomeServico -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
            Get-Process -Name 'gerentall_app', 'gerentall_pdv' -ErrorAction SilentlyContinue | Stop-Process -Force
            foreach ($pasta in @('api', 'app', 'pdv')) {
                $atual = Join-Path $Base $pasta
                $antes = "$atual.anterior"
                if (Test-Path $antes) {
                    if (Test-Path $atual) { Remove-Item $atual -Recurse -Force }
                    Move-Item $antes $atual
                }
            }
            if (Test-Path (Join-Path $Base 'VERSAO.anterior')) { Move-Item (Join-Path $Base 'VERSAO.anterior') (Join-Path $Base 'VERSAO') -Force }
            $voltou = $false
            $religou = Ligar-Servico
            for ($i = 0; $religou -and $i -lt 60; $i++) {
                try {
                    $r = Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:$Porta/health/ready" -TimeoutSec 3
                    if ($r.Content.Trim() -eq 'Healthy') { $voltou = $true; break }
                } catch { }
                Start-Sleep -Seconds 1
            }
            $banco = if ($backupAntes) { " O backup do banco de antes da atualização está em $backupAntes." } else { '' }
            if ($voltou) { Falha "a versão $Versao não subiu; a versão anterior voltou a funcionar.$banco Veja o motivo no Visualizador de Eventos (Aplicativo), fonte GerentAllApi." }
            Falha "a versão $Versao não subiu e a anterior também não respondeu.$banco Veja o Visualizador de Eventos (Aplicativo), fonte GerentAllApi."
        }
        if (-not $ligou) { Falha "o serviço $NomeServico não ligou ($erroAoLigar). Num PowerShell de administrador, rode: sc.exe start $NomeServico  (e veja o Visualizador de Eventos, fonte GerentAllApi). Os arquivos e o banco já foram gravados." }
        Falha "a API não respondeu em 90 s. Veja o motivo no Visualizador de Eventos (Aplicativo), fonte GerentAllApi, ou rode: sc.exe query $NomeServico"
    }

    # A senha do primeiro administrador só serve uma vez: depois de criado, sai da configuração.
    if ($senhaAdmin) {
        $cfg = Get-Content $arquivoApi -Raw | ConvertFrom-Json
        $cfg.AdminInicial.PSObject.Properties.Remove('Senha')
        [IO.File]::WriteAllText($arquivoApi, ($cfg | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
    }
}

Passo "Pronto: GerentAll $Versao instalado"
Write-Host 'Abra pelo menu Iniciar: GerentAll (gestão) ou GerentAll PDV (caixa).'
if ($senhaAdmin) {
    Write-Host ''
    Write-Host '  Primeiro acesso'
    Write-Host "    E-mail: $AdminEmail"
    Write-Host "    Senha:  $senhaAdmin"
    Write-Host ''
    Write-Host '  Anote a senha: ela não fica guardada em lugar nenhum. Para trocar, use'
    Write-Host '  "Esqueci minha senha" na tela de login. Enquanto o envio de e-mail não'
    Write-Host "  estiver configurado, o código chega em $(Join-Path $Base 'emails')."
}
if (-not $SemCelular) {
    Write-Host ''
    Write-Host "Celular coletor: https na porta $PortaCelular, só na rede marcada como Privada. No programa, Configurações > Conectar celular."
}
Write-Host ''
Write-Host "Para desinstalar: $(Join-Path $Base 'desinstalar.ps1')"
Write-Host 'Lembrete: o servidor e a API do GerentAll foram pensados para um servidor Linux; no Windows não há reserva/contingência.'
# A janela do administrador é nova e fecha sozinha: sem esta pausa a senha acima some antes de alguém anotar.
if (-not $Sim) { Write-Host ''; Read-Host 'Anote a senha acima e aperte Enter para fechar' | Out-Null }

}
catch {
    Write-Host ''
    Write-Host "A instalação parou: $($_.Exception.Message)" -ForegroundColor Red
    if ($Sim) { exit 1 }
    Read-Host 'Aperte Enter para fechar'
    exit 1
}
finally {
    if ($cnfRoot -and (Test-Path $cnfRoot)) { Remove-Item $cnfRoot -Force -ErrorAction SilentlyContinue }
}
