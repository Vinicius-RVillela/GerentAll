# Monta o zip do GerentAll para Windows (x64). Roda no GitHub Actions (windows-latest) ou num Windows
# com o .NET 10 e o Flutter instalados:
#   scripts\empacotar-windows.ps1 -Saida dist-windows [-Porta 5280]
# Gera gerentall-<versão>-windows-x64.zip (tudo), gerentall-pdv-<versão>-windows-x64.zip (só o caixa, para o
# botão de atualizar do PDV) e o .sha256 de cada um.
[CmdletBinding()]
param(
    [string]$Saida = 'dist-windows',
    [int]$Porta = 5280,
    [string]$Certificados = ''
)
$ErrorActionPreference = 'Stop'
$Ferramentas = Split-Path -Parent $PSCommandPath
$Raiz = Split-Path -Parent $Ferramentas
New-Item -ItemType Directory -Force -Path $Saida | Out-Null
$Saida = (Resolve-Path $Saida).Path

$csproj = Join-Path $Raiz 'src\GerentAll.Api\GerentAll.Api.csproj'
$versaoApi = ([regex]::Match((Get-Content $csproj -Raw), '<Version>([^<]+)</Version>')).Groups[1].Value
$versaoApp = ([regex]::Match((Get-Content (Join-Path $Raiz 'frontend\gerentall_app\pubspec.yaml') -Raw), '(?m)^version:\s*([0-9.]+)')).Groups[1].Value
$versao = (@($versaoApi, $versaoApp) | ForEach-Object { [version]$_ } | Sort-Object | Select-Object -Last 1).ToString()
# Versão que a tag diz (v2.5.0-rc.1), para o nome do zip; sem tag, a do projeto.
$rotulo = if ($env:GITHUB_REF_TYPE -eq 'tag' -and $env:GITHUB_REF_NAME) { $env:GITHUB_REF_NAME.TrimStart('v') } else { $versao }

$trabalho = Join-Path ([IO.Path]::GetTempPath()) ('gerentall-win-' + [guid]::NewGuid().ToString('N'))
$nome = "gerentall-$rotulo-windows-x64"
$z = Join-Path $trabalho $nome
New-Item -ItemType Directory -Force -Path (Join-Path $z 'banco\atualizacoes') | Out-Null

Write-Host "== API $versaoApi"
& dotnet publish (Join-Path $Raiz 'src\GerentAll.Api') -c Release -r win-x64 --self-contained true "-p:Version=$versaoApi" -o (Join-Path $z 'api') --nologo -v q
if ($LASTEXITCODE -ne 0) { throw 'dotnet publish falhou.' }
Remove-Item (Join-Path $z 'api\certificados-icp-brasil') -Recurse -Force -ErrorAction SilentlyContinue
# Só servem no Linux ou no IIS: restaurador.sh (bash) e web.config.
foreach ($f in 'restaurador.sh', 'web.config') { Remove-Item (Join-Path $z "api\$f") -Force -ErrorAction SilentlyContinue }

Push-Location (Join-Path $Raiz 'frontend\gerentall_app')
try {
    & flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get falhou.' }
    foreach ($alvo in @(@('main.dart', 'programa'), @('main_pdv.dart', 'pdv'))) {
        Write-Host "== $($alvo[1]) $versaoApp"
        & flutter build windows --release --no-tree-shake-icons -t "lib/$($alvo[0])" `
            "--dart-define=VERSAO_DO_APP=$versaoApp" "--dart-define=API_URL=http://localhost:$Porta"
        if ($LASTEXITCODE -ne 0) { throw "flutter build windows ($($alvo[0])) falhou." }
        Copy-Item 'build\windows\x64\runner\Release' (Join-Path $z $alvo[1]) -Recurse
    }
}
finally { Pop-Location }
# O PDV tem o executável com o nome dele (a janela se chama "GerentAll PDV" por causa disso).
Rename-Item (Join-Path $z 'pdv\gerentall_app.exe') 'gerentall_pdv.exe'

# O botão "Procurar atualizações": no servidor, atualizador.ps1; no caixa, atualizador-pdv.ps1 dentro da pasta dele.
$chave = Join-Path $Raiz 'src\GerentAll.Api\Atualizacao\chave-publica.pem'
foreach ($f in 'atualizador.ps1', 'conferir-versao.ps1') { Copy-Item (Join-Path $Ferramentas $f) $z }
Copy-Item $chave $z
foreach ($f in 'atualizador-pdv.ps1', 'conferir-versao.ps1') { Copy-Item (Join-Path $Ferramentas $f) (Join-Path $z 'pdv') }
Copy-Item $chave (Join-Path $z 'pdv')
Set-Content -Path (Join-Path $z 'pdv\VERSAO') -Value $versaoApp -Encoding ASCII

Copy-Item (Join-Path $Raiz 'database\mariadb\01_estrutura.sql') (Join-Path $z 'banco')
Copy-Item (Join-Path $Raiz 'database\mariadb\atualizacoes\*.sql') (Join-Path $z 'banco\atualizacoes')
if (-not $Certificados) { $Certificados = Join-Path $Raiz 'src\GerentAll.Api\certificados-icp-brasil' }
if (Test-Path $Certificados) { Copy-Item $Certificados (Join-Path $z 'certificados-icp-brasil') -Recurse }
else { Write-Host "Aviso: sem os certificados da ICP-Brasil em $Certificados; o zip sai sem eles." }
foreach ($f in 'instalar.ps1', 'desinstalar.ps1', 'INSTALAR.bat') { Copy-Item (Join-Path $Ferramentas $f) $z }
Copy-Item (Join-Path $Raiz 'LICENSE'), (Join-Path $Raiz 'NOTICE') $z
Copy-Item (Join-Path $Raiz 'docs\ROTEIRO_DE_TESTE_WINDOWS.md') $z
(Get-Content (Join-Path $Ferramentas 'LEIA-ME-windows.txt') -Raw -Encoding UTF8).Replace('{VERSAO}', $rotulo) |
    Set-Content -Path (Join-Path $z 'LEIA-ME.txt') -Encoding UTF8
Set-Content -Path (Join-Path $z 'VERSAO') -Value $rotulo -Encoding ASCII

function Fechar-Zip([string]$origem, [string]$nomeDoZip) {
    $zip = Join-Path $Saida "$nomeDoZip.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }
    Compress-Archive -Path $origem -DestinationPath $zip -CompressionLevel Optimal
    $hash = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash.ToLowerInvariant()
    Set-Content -Path "$zip.sha256" -Value "$hash  $nomeDoZip.zip" -Encoding ASCII
    Write-Host "Zip: $zip"
    Write-Host "SHA-256: $hash"
}
Fechar-Zip $z $nome
Fechar-Zip (Join-Path $z 'pdv') "gerentall-pdv-$rotulo-windows-x64"
Remove-Item $trabalho -Recurse -Force -ErrorAction SilentlyContinue
