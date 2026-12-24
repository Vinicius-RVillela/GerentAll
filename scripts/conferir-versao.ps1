# Confere uma versão baixada antes de instalar, sem depender do que baixou: a assinatura do manifesto
# (ECDSA P-256 com SHA-256, como o openssl assina) e o SHA-256 do pacote. Usado pelo atualizador.ps1 (servidor)
# e pelo atualizador-pdv.ps1 (caixa). Funciona no Windows PowerShell 5.1.

# A assinatura do openssl vem em DER (SEQUENCE de dois INTEGER); o .NET do Windows quer r e s com 32 bytes cada.
function Converter-Assinatura([byte[]]$der) {
    if ($der.Length -lt 8 -or $der[0] -ne 0x30 -or $der[1] -ne $der.Length - 2) { throw 'assinatura em formato desconhecido.' }
    $saida = New-Object byte[] 64
    $i = 2
    foreach ($inicio in 0, 32) {
        if ($der[$i] -ne 0x02) { throw 'assinatura em formato desconhecido.' }
        $tamanho = [int]$der[$i + 1]
        $de = $i + 2
        $i = $de + $tamanho
        # INTEGER pode vir com um zero na frente (para não parecer negativo) ou com menos de 32 bytes.
        while ($tamanho -gt 0 -and $der[$de] -eq 0) { $de++; $tamanho-- }
        if ($tamanho -gt 32 -or $i -gt $der.Length) { throw 'assinatura em formato desconhecido.' }
        [Array]::Copy($der, $de, $saida, $inicio + 32 - $tamanho, $tamanho)
    }
    return , $saida
}

function Test-Assinatura([byte[]]$dados, [byte[]]$assinatura, [string]$pem) {
    $der = [Convert]::FromBase64String(($pem -replace '-----[^-]+-----', '' -replace '\s', ''))
    # Chave pública P-256: cabeçalho fixo de 26 bytes, depois 0x04, X e Y.
    $cabecalho = '3059301306072A8648CE3D020106082A8648CE3D030107034200'
    if ($der.Length -ne 91 -or (($der[0..25] | ForEach-Object { $_.ToString('X2') }) -join '') -ne $cabecalho -or $der[26] -ne 4) {
        throw 'a chave pública não é P-256.'
    }
    # Formato do Windows: "ECS1", o tamanho (32) e X seguido de Y.
    $blob = New-Object byte[] 72
    [Array]::Copy([BitConverter]::GetBytes([uint32]0x31534345), 0, $blob, 0, 4)
    [Array]::Copy([BitConverter]::GetBytes([uint32]32), 0, $blob, 4, 4)
    [Array]::Copy($der, 27, $blob, 8, 64)
    $chave = [Security.Cryptography.CngKey]::Import($blob, [Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)
    $ecdsa = New-Object Security.Cryptography.ECDsaCng($chave)
    try { return $ecdsa.VerifyData($dados, (Converter-Assinatura $assinatura), [Security.Cryptography.HashAlgorithmName]::SHA256) }
    finally { $ecdsa.Dispose(); $chave.Dispose() }
}

# "2.5.0-rc.1" vale 2.5.0 na comparação.
function Ler-Versao([string]$texto) { [version](($texto.Trim() -split '-')[0]) }

# Copia o manifesto, a assinatura e o pacote do componente para $destino e confere AS CÓPIAS (quem gravou em
# $origem não consegue trocar o arquivo depois de conferido). Devolve o caminho do pacote e a versão dele.
function Obter-Pacote([string]$origem, [string]$destino, [string]$chavePem, [string]$componente) {
    foreach ($f in 'manifesto.json', 'manifesto.json.sig') { Copy-Item (Join-Path $origem $f) (Join-Path $destino $f) -Force }
    $bytes = [IO.File]::ReadAllBytes((Join-Path $destino 'manifesto.json'))
    $assinatura = [IO.File]::ReadAllBytes((Join-Path $destino 'manifesto.json.sig'))
    if (-not (Test-Assinatura $bytes $assinatura $chavePem)) { throw 'a assinatura da versão não confere com a do GerentAll.' }
    $manifesto = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
    if ($manifesto.PSObject.Properties.Name -notcontains $componente) { throw 'esta versão não tem pacote para este computador.' }
    $item = $manifesto.$componente
    $nome = [string]$item.arquivo
    if ($nome -notmatch '^[0-9A-Za-z][0-9A-Za-z._-]*\.zip$') { throw "nome de pacote inválido no manifesto." }
    $pacote = Join-Path $destino $nome
    Copy-Item (Join-Path $origem $nome) $pacote -Force
    if ((Get-Item $pacote).Length -ne [long]$item.tamanho -or
        (Get-FileHash -Algorithm SHA256 -Path $pacote).Hash.ToLowerInvariant() -ne ([string]$item.sha256).ToLowerInvariant()) {
        throw 'o pacote baixado é diferente do que a versão assinada diz.'
    }
    return [pscustomobject]@{ Arquivo = $pacote; Versao = [string]$item.versao }
}
