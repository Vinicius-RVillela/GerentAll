# Teste do botão "Procurar atualização" num Windows descartável (o CI). NÃO rode num computador de verdade:
# ele troca a chave que confere as atualizações por uma chave de teste e instala versões de mentira.
# Precisa do GerentAll já instalado pelo instalar.ps1 e de um PowerShell de administrador.
param(
    [Parameter(Mandatory = $true)][string]$Zip,
    [Parameter(Mandatory = $true)][string]$ZipPdv,
    [Parameter(Mandatory = $true)][string]$Senha,
    [int]$Porta = 5280
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Este teste só roda no CI: num computador de verdade ele trocaria a chave das atualizações.' }
$Base = Join-Path $env:ProgramData 'GerentAll'
$Api = "http://localhost:$Porta"
$T = Join-Path ([IO.Path]::GetTempPath()) ('teste-atualizacao-' + [guid]::NewGuid().ToString('N'))
$Origem = Join-Path $T 'origem'
New-Item -ItemType Directory -Force -Path $Origem | Out-Null
$SemBom = New-Object Text.UTF8Encoding $false

function Titulo($t) { Write-Host ''; Write-Host "== $t" }
function Exigir($condicao, [string]$oQue) {
    if (-not $condicao) { throw "FALHOU: $oQue" }
    Write-Host "ok   $oQue"
}

$openssl = (Get-Command openssl -ErrorAction SilentlyContinue | Select-Object -First 1)
$openssl = if ($openssl) { $openssl.Source } else { 'C:\Program Files\Git\usr\bin\openssl.exe' }
function Openssl {
    # O openssl escreve avisos no stderr; o que vale é o código de saída.
    $ErrorActionPreference = 'Continue'
    & $openssl @args
    if ($LASTEXITCODE -ne 0) { throw "openssl saiu com $LASTEXITCODE" }
}
function Nova-Chave([string]$nome) {
    Openssl ecparam -name prime256v1 -genkey -noout -out (Join-Path $T "$nome.pem")
    Openssl ec -in (Join-Path $T "$nome.pem") -pubout -out (Join-Path $T "$nome.pub.pem")
}
function Assinar([string]$arquivo, [string]$chave = 'teste') {
    Openssl dgst -sha256 -sign (Join-Path $T "$chave.pem") -out "$arquivo.sig" $arquivo
}
Nova-Chave 'teste'
Nova-Chave 'outra'
$pub = [IO.File]::ReadAllText((Join-Path $T 'teste.pub.pem'))

# ------------------------------------------------- a conferência da assinatura
Titulo 'Assinatura do openssl conferida pelo PowerShell'
. (Join-Path $PSScriptRoot 'conferir-versao.ps1')
$sorteio = New-Object Random 7
$arquivo = Join-Path $T 'dados.bin'
$recusadas = 0
# Muitas assinaturas: r e s às vezes saem com zero na frente ou mais curtos.
for ($i = 0; $i -lt 300; $i++) {
    $dados = New-Object byte[] (1 + $sorteio.Next(400))
    $sorteio.NextBytes($dados)
    [IO.File]::WriteAllBytes($arquivo, $dados)
    Assinar $arquivo
    if (-not (Test-Assinatura $dados ([IO.File]::ReadAllBytes("$arquivo.sig")) $pub)) { $recusadas++ }
}
Exigir ($recusadas -eq 0) "as 300 assinaturas certas são aceitas (recusadas: $recusadas)"
$assinatura = [IO.File]::ReadAllBytes("$arquivo.sig")
$dados[0] = $dados[0] -bxor 1
Exigir (-not (Test-Assinatura $dados $assinatura $pub)) 'dado alterado é recusado'
$dados[0] = $dados[0] -bxor 1
Exigir (-not (Test-Assinatura $dados $assinatura ([IO.File]::ReadAllText((Join-Path $T 'outra.pub.pem'))))) 'outra chave é recusada'

# ------------------------------------------------------ versões de mentira
function Abrir-Zip([string]$zipOriginal, [string]$destino) {
    Expand-Archive $zipOriginal -DestinationPath $destino
}
function Item([string]$arquivo, [string]$versao) {
    $caminho = Join-Path $Origem $arquivo
    [ordered]@{ versao = $versao; arquivo = $arquivo; tamanho = (Get-Item $caminho).Length
        sha256 = (Get-FileHash -Algorithm SHA256 -Path $caminho).Hash.ToLowerInvariant() }
}
function Gravar-Manifesto([string]$pasta, $manifesto) {
    $caminho = Join-Path $pasta 'manifesto.json'
    [IO.File]::WriteAllText($caminho, ($manifesto | ConvertTo-Json -Depth 5), $SemBom)
    Assinar $caminho
}
function Publicar([string]$versao, [scriptblock]$mexer = $null) {
    $aberto = Join-Path $T "v$versao"
    Abrir-Zip $Zip $aberto
    $pasta = (Get-ChildItem $aberto | Select-Object -First 1).FullName
    [IO.File]::WriteAllText((Join-Path $pasta 'VERSAO'), "$versao`r`n", $SemBom)
    if ($mexer) { & $mexer $pasta }
    $nome = "gerentall-$versao-windows-x64.zip"
    Compress-Archive -Path $pasta -DestinationPath (Join-Path $Origem $nome)
    $nada = [ordered]@{ versao = $versao; arquivo = 'nada.tar.gz'; tamanho = 1; sha256 = ('0' * 64) }
    Gravar-Manifesto $Origem ([ordered]@{ versao = $versao; publicadaEm = '2030-01-01T00:00:00+00:00'; notas = 'teste'
        api = $nada; app = $nada; sistema = $nada; windows = (Item $nome $versao) })
}

# ------------------------------------------------------------- servidor
function Saudavel([int]$segundos = 90) {
    for ($i = 0; $i -lt $segundos; $i++) {
        try { if ((Invoke-WebRequest -UseBasicParsing "$Api/health/ready" -TimeoutSec 3).Content.Trim() -eq 'Healthy') { return $true } } catch { }
        Start-Sleep -Seconds 1
    }
    return $false
}
function Chamar([string]$metodo, [string]$rota, $corpo = $null, [hashtable]$cabecalhos = @{}) {
    $p = @{ Method = $metodo; Uri = "$Api$rota"; Headers = $cabecalhos }
    if ($null -ne $corpo) { $p.Body = ($corpo | ConvertTo-Json); $p.ContentType = 'application/json' }
    Invoke-RestMethod @p
}
function Entrar { @{ Authorization = 'Bearer ' + (Chamar Post '/api/autenticacao/entrar' @{ login = 'ci@teste.local'; senha = $Senha }).token } }
function Preparar { Chamar Post '/api/sistema/atualizacao/preparar' @{ versaoDoApp = '1.0.0' } (Entrar) }
function Atualizar([string]$versao) {
    $resultado = Join-Path $Base 'ultimo-resultado.json'
    if (Test-Path $resultado) { Remove-Item $resultado -Force }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Base 'atualizador.ps1') -Versao $versao -SemJanela | Out-Host
    if (-not (Test-Path $resultado)) {
        Get-Content (Join-Path $Base 'atualizador.log') -ErrorAction SilentlyContinue | Out-Host
        throw "o atualizador não deixou resultado para a $versao"
    }
    $r = Get-Content $resultado -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-Host "resultado: $($r.sucesso) - $($r.mensagem)"
    $r
}
function Instalada { (Get-Content (Join-Path $Base 'VERSAO') -Raw).Trim() }
function Usar-Chave-De-Teste { Copy-Item (Join-Path $T 'teste.pub.pem') (Join-Path $Base 'chave-publica.pem') -Force }

Titulo 'Configurando a API para ler a versão de teste'
Exigir (Test-Path (Join-Path $Base 'atualizador.ps1')) 'o instalador deixou o atualizador'
Exigir (Test-Path (Join-Path $Base 'chave-publica.pem')) 'e a chave pública'
$arquivoApi = Join-Path $Base 'config\api.json'
$cfg = [IO.File]::ReadAllText($arquivoApi) | ConvertFrom-Json
$cfg | Add-Member -NotePropertyName Atualizacao -NotePropertyValue ([pscustomobject]@{ Origem = 'Pasta'; Pasta = $Origem; ChavePublica = $pub }) -Force
[IO.File]::WriteAllText($arquivoApi, ($cfg | ConvertTo-Json -Depth 5), $SemBom)
& icacls.exe $T /grant '*S-1-1-0:(OI)(CI)RX' /T | Out-Null
Restart-Service GerentAllApi
Exigir (Saudavel) 'a API voltou depois de reconfigurada'

Titulo 'Atualização que dá certo'
Publicar '9.9.9'
$p = Preparar
Exigir ($p.versaoNova -eq '9.9.9' -and (Test-Path (Join-Path $p.pasta 'manifesto.json.sig'))) 'a API baixou a versão (conta do serviço grava em atualizacao)'
$antes = Instalada
$r = Atualizar '9.9.9'
Exigir (-not $r.sucesso -and $r.mensagem -match 'assinatura' -and (Instalada) -eq $antes) 'assinada com chave de fora: recusada'
Usar-Chave-De-Teste
$r = Atualizar '9.9.9'
if (-not $r.sucesso) { Get-Content (Join-Path $Base 'atualizador.log') | Out-Host }
Exigir ($r.sucesso -and (Instalada) -eq '9.9.9') 'instalou a 9.9.9'
Exigir (Saudavel) "a API responde na mesma porta ($Porta)"
$cfg = [IO.File]::ReadAllText($arquivoApi) | ConvertFrom-Json
Exigir ($cfg.RedeDaLoja.Ativa -eq $false) 'o celular coletor continua desligado'
Exigir ($cfg.AdminInicial.Nome -eq "Jos$([char]0xE9) da Concei$([char]0xE7)$([char]0xE3)o") 'os acentos da configuração continuam certos'
Exigir (-not (Test-Path (Join-Path $Base 'preparo-atualizacao'))) 'a pasta de preparo foi apagada'
Exigir (@(Get-ChildItem (Join-Path $Base 'copias-do-instalador') -Filter '*.sql').Count -ge 1) 'ficou o backup do banco feito antes'

Titulo 'Com caixa aberto não atualiza'
# Versão nova quebrada (a API não liga) e com uma mudança no banco: serve para os dois testes.
Publicar '9.9.10' {
    param($pasta)
    [IO.File]::WriteAllText((Join-Path $pasta 'api\GerentAll.Api.dll'), 'isto não é um programa')
    [IO.File]::WriteAllText((Join-Path $pasta 'banco\atualizacoes\2030-01-01_teste_ci.sql'),
        'ALTER TABLE produto ADD COLUMN IF NOT EXISTS teste_ci INT NULL;', $SemBom)
}
$p = Preparar
Usar-Chave-De-Teste
$gestor = Entrar
$codigo = Chamar Post '/api/terminais/codigos' @{ nome = 'Caixa do CI' } $gestor
$terminal = Chamar Post '/api/terminais/parear' @{ codigo = $codigo.codigo }
$noCaixa = @{ Authorization = $gestor.Authorization; 'X-Terminal' = $terminal.token }
[void](Chamar Post '/api/pdv/caixa/abrir' @{ valorAbertura = 10 } $noCaixa)
$r = Atualizar '9.9.10'
Exigir (-not $r.sucesso -and $r.mensagem -match 'caixa aberto' -and (Instalada) -eq '9.9.9') 'o instalador recusa com o caixa aberto'
$recusou = $false
try { [void](Preparar) } catch { $recusou = [int]$_.Exception.Response.StatusCode -eq 409 }
Exigir $recusou 'a API também recusa preparar com o caixa aberto'
[void](Chamar Post '/api/pdv/caixa/fechar' @{ valorContado = 10 } $noCaixa)

Titulo 'Versão que não sobe: volta tudo'
$r = Atualizar '9.9.10'
Exigir (-not $r.sucesso -and $r.mensagem -match 'anterior voltou') 'avisou que a anterior voltou'
Exigir ((Instalada) -eq '9.9.9') 'continua na 9.9.9'
Exigir (Saudavel) 'a API anterior responde'
$mariadb = (Get-ChildItem 'C:\Program Files\MariaDB*\bin\mariadb.exe' | Select-Object -First 1).FullName
$cnf = "--defaults-extra-file=$(Join-Path $Base 'config\mariadb-root.cnf')"
$coluna = & $mariadb $cnf -N -e "SHOW COLUMNS FROM gerentall.produto LIKE 'teste_ci'"
Exigir (-not $coluna) 'a coluna criada pela versão que falhou saiu do banco'
$registro = & $mariadb $cnf -N -e "SELECT arquivo FROM gerentall.atualizacao_banco WHERE arquivo LIKE '2030-%'"
Exigir (-not $registro) 'o script dela não ficou marcado como aplicado'

# ------------------------------------------------------------------- PDV
Titulo 'Atualização do computador só de caixa'
$instalado = Join-Path $T 'caixa'
Abrir-Zip $ZipPdv $instalado
$pdv = Join-Path $instalado 'pdv'
Copy-Item (Join-Path $T 'teste.pub.pem') (Join-Path $pdv 'chave-publica.pem') -Force
function Publicar-Pdv([string]$versao) {
    $script:baixado = Join-Path $T "gerentall-pdv-baixado-$versao"
    New-Item -ItemType Directory -Force -Path $script:baixado | Out-Null
    $aberto = Join-Path $T "pdv$versao"
    Abrir-Zip $ZipPdv $aberto
    [IO.File]::WriteAllText((Join-Path $aberto 'pdv\VERSAO'), "$versao`r`n", $SemBom)
    $nome = "gerentall-pdv-$versao-windows-x64.zip"
    Compress-Archive -Path (Join-Path $aberto 'pdv') -DestinationPath (Join-Path $Origem $nome)
    $item = Item $nome $versao
    Copy-Item (Join-Path $Origem $nome) $script:baixado
    Gravar-Manifesto $script:baixado ([ordered]@{ versao = $versao; pdvWindows = $item })
}
function Atualizar-Pdv {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $pdv 'atualizador-pdv.ps1') -Pasta $script:baixado -SemJanela | Out-Host
    $LASTEXITCODE
}
Publicar-Pdv '9.9.9'
Exigir ((Atualizar-Pdv) -eq 0) 'o atualizador do PDV terminou bem'
Exigir ((Get-Content (Join-Path $pdv 'VERSAO') -Raw).Trim() -eq '9.9.9') 'PDV na 9.9.9'
Exigir (Test-Path (Join-Path "$pdv.anterior" 'gerentall_pdv.exe')) 'a versão anterior ficou guardada'
Exigir (-not (Test-Path $script:baixado)) 'a pasta baixada foi apagada'
# O pacote trouxe a chave de verdade: uma versão assinada com a de teste tem de ser recusada agora.
Publicar-Pdv '9.9.10'
Exigir ((Atualizar-Pdv) -ne 0 -and (Get-Content (Join-Path $pdv 'VERSAO') -Raw).Trim() -eq '9.9.9') 'PDV recusa assinatura de outra chave'

Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
Write-Host 'Atualização no Windows: tudo certo.'
# Sem isto o passo do CI herdaria o código da última recusa de propósito. Qualquer falha de verdade já parou antes.
exit 0
