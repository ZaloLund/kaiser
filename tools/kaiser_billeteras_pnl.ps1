# kaiser_billeteras_pnl.ps1 - ¿QUE BILLETERAS GANAN DE VERDAD? (9/12, para renovar la lista del radar). Solo LEE la cadena.
# Para cada billetera del server (datos\billeteras_kimchi.json) lee sus transacciones de los ultimos -Dias dias con el RPC
# PUBLICO y gratis de Solana (no gasta Helius) y arma, token por token, cuanto SOL puso y cuanto saco.
# - Solo cuenta swaps que FIRMO ella, de SOL/WSOL contra UN token (sin USDC/USDT).
# - Resultado por token = SOL sacado - SOL puesto. Si no vendio y la primera compra tiene 24 h+, cuenta como 0 (perdida
#   entera: en memecoins lo que no se vende suele no valer). Tokens de menos de 24 h sin vender: no se cuentan todavia.
# - ANTI-SUERTE: parte los tokens en 2 mitades de tiempo (por la hora de la primera compra). Pasa si gana en LAS DOS
#   (suma de SOL y promedio por token con tope +300 %), con 4+ tokens en cada mitad, y aguanta 2+ min en promedio
#   (si vende en segundos, copiarla con ~2 s de atraso no sirve). Tambien se mira solo sus compras de 1+ SOL.
# Salida: datos\billeteras_pnl.csv (todas, con numeros) y datos\billeteras_nuevas.csv (las que pasan, formato del radar).
# Uso: kaiser_billeteras_pnl.ps1 [-Dias 7] [-MaxTx 250] [-Solo <dir1,dir2>]
param([int]$Dias = 7, [int]$MaxTx = 250, [string]$Rpc = 'https://api.mainnet-beta.solana.com', [string]$Solo = '', [switch]$Helius, [int]$PausaMs = 120, [string]$Lista = '', [string]$Sufijo = '', [string]$DirSalida = '',
    [string]$Parcial = '', [double]$MaxMin = 0)   # 15/12: -Parcial guarda cada billetera apenas se mide y al volver a correr saltea las ya medidas; -MaxMin corta antes del limite de la nube.   # 9/12: -Lista datos\billeteras_kolscan.json -Sufijo _kolscan
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$base = Split-Path $PSScriptRoot -Parent
$WSOL = 'So11111111111111111111111111111111111111112'
# -Helius: usa el RPC normal de Helius (1 credito por pedido, gratis; el publico corta con 429). La clave NUNCA se imprime.
if ($Helius) { $c = "$env:HELIUS_API_KEY".Trim(); $fk = Join-Path "$(if ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME })" '.kaiser\helius_key.txt'; if (-not $c -and (Test-Path $fk)) { $c = (Get-Content $fk -Raw).Trim() }
    if (-not $c) { throw 'falta la clave de Helius' }; $Rpc = 'https://mainnet.helius-rpc.com/?api-key=' + $c; Remove-Variable c }
$pedidos = 0
$ESTABLES = @('EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v', 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB')
$desde = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - $Dias * 86400
$ahora = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
function Rpc([string]$metodo, $params) {
    $body = @{ jsonrpc = '2.0'; id = 1; method = $metodo; params = $params } | ConvertTo-Json -Depth 6 -Compress
    for ($k = 0; $k -lt 5; $k++) {
        try { $script:pedidos++; $r = Invoke-RestMethod $Rpc -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 20; Start-Sleep -Milliseconds $PausaMs; return $r.result }
        catch { Start-Sleep -Milliseconds (800 * [Math]::Pow(2, $k)) }   # 429: esperar y reintentar (sin imprimir el error: trae la URL)
    }
    $script:fallidos++; $null
}
if (-not $Lista) { $Lista = Join-Path $base 'datos\billeteras_kimchi.json' }
$todas = Get-Content $Lista -Raw -Encoding UTF8 | ConvertFrom-Json
if ($Solo) { $s = $Solo -split ','; $todas = @($todas | Where-Object { $_.trackedWalletAddress -in $s }) }
$filas = [Collections.Generic.List[object]]::new(); $vistas = @{}; $n = 0; $script:fallidos = 0; $tCorrida = Get-Date; $completo = $true
if ($Parcial -and (Test-Path $Parcial)) { $enLista = @{}; foreach ($w in $todas) { if ($w.trackedWalletAddress) { $enLista[$w.trackedWalletAddress] = 1 } }
    foreach ($x in (Import-Csv $Parcial)) { if ($enLista.ContainsKey($x.billetera) -and -not $vistas.ContainsKey($x.billetera)) { $vistas[$x.billetera] = 1; $x.pasa = $x.pasa -eq 'True'; $filas.Add($x) } }
    Write-Host ("  retoma: {0} billeteras ya medidas en este ciclo" -f $filas.Count) }
foreach ($w in $todas) {
    $dir = $w.trackedWalletAddress; if (-not $dir -or $vistas.ContainsKey($dir)) { continue }; $vistas[$dir] = 1
    $nom = ($w.name -replace '[,"]', ' ').Trim(); $n++
    if ($nom -match '(?i)bybit|binance|coinbase|kraken|okx|foundation|exchange') { continue }
    if ($MaxMin -gt 0 -and ((Get-Date) - $tCorrida).TotalMinutes -ge $MaxMin) { $completo = $false; break }
    $fall0 = $script:fallidos
    # 1) firmas de los ultimos dias (hasta MaxTx)
    $sigs = [Collections.Generic.List[object]]::new(); $antes = $null
    while ($sigs.Count -lt $MaxTx) {
        $p = @{ limit = 100 }; if ($antes) { $p.before = $antes }
        $r = @(Rpc 'getSignaturesForAddress' @($dir, $p)); if (-not $r -or -not $r.Count -or -not $r[0]) { break }
        foreach ($x in $r) { if ($x.blockTime -ge $desde -and -not $x.err) { $sigs.Add($x) } }
        $antes = $r[-1].signature; if ($r[-1].blockTime -lt $desde -or $r.Count -lt 100) { break }
    }
    $lleno = $sigs.Count -ge $MaxTx
    $tok = @{}
    if ($sigs.Count -ge 4) {
        foreach ($s in $sigs) {
            $t = Rpc 'getTransaction' @($s.signature, @{ encoding = 'jsonParsed'; maxSupportedTransactionVersion = 0 })
            if (-not $t -or -not $t.meta) { continue }
            $keys = @($t.transaction.message.accountKeys); $i = -1
            for ($k = 0; $k -lt $keys.Count; $k++) { if ($keys[$k].pubkey -eq $dir) { $i = $k; break } }
            if ($i -lt 0 -or -not $keys[$i].signer) { continue }   # solo lo que firmo ella
            $sol = ([double]$t.meta.postBalances[$i] - [double]$t.meta.preBalances[$i]) / 1e9
            $d = @{}
            foreach ($b in @($t.meta.preTokenBalances)) { if ($b -and $b.owner -eq $dir) { $d[$b.mint] = [double]$d[$b.mint] - [double]$b.uiTokenAmount.uiAmountString } }
            foreach ($b in @($t.meta.postTokenBalances)) { if ($b -and $b.owner -eq $dir) { $d[$b.mint] = [double]$d[$b.mint] + [double]$b.uiTokenAmount.uiAmountString } }
            if ($d.ContainsKey($WSOL)) { $sol += $d[$WSOL]; $d.Remove($WSOL) }
            $m = @($d.Keys | Where-Object { [Math]::Abs($d[$_]) -gt 0 }); if ($m.Count -ne 1 -or $m[0] -in $ESTABLES) { continue }
            $m = $m[0]; $q = $d[$m]
            if (-not $tok[$m]) { $tok[$m] = @{ t0 = [long]::MaxValue; tUltVenta = 0; puesto = 0.0; sacado = 0.0; comprado = 0.0; vendido = 0.0; maxCompra = 0.0 } }
            $x = $tok[$m]
            if ($q -gt 0 -and $sol -lt -0.005) { $x.puesto += -$sol; $x.comprado += $q; if ($s.blockTime -lt $x.t0) { $x.t0 = $s.blockTime }; if (-$sol -gt $x.maxCompra) { $x.maxCompra = -$sol } }
            elseif ($q -lt 0 -and $sol -gt 0) { $x.sacado += $sol; $x.vendido += -$q; if ($s.blockTime -gt $x.tUltVenta) { $x.tUltVenta = $s.blockTime } }
        }
    }
    # 2) por token, resultado
    $res = @(foreach ($m in $tok.Keys) { $x = $tok[$m]
        if ($x.puesto -le 0 -or $x.t0 -eq [long]::MaxValue) { continue }
        $cerrado = $x.comprado -gt 0 -and $x.vendido -ge 0.9 * $x.comprado
        if (-not $cerrado -and $ahora - $x.t0 -lt 86400) { continue }
        [pscustomobject]@{ t0 = $x.t0; sol = $x.sacado - $x.puesto; pct = [Math]::Min(300, 100 * ($x.sacado / $x.puesto - 1)); grande = $x.maxCompra -ge 1
            hold = $(if ($x.tUltVenta -gt $x.t0) { ($x.tUltVenta - $x.t0) / 60 } else { $null }) } })
    $res = @($res | Sort-Object t0)
    $h = [int][Math]::Floor($res.Count / 2)
    $m1 = if ($h) { @($res[0..($h - 1)]) } else { @() }; $m2 = if ($res.Count - $h) { @($res[$h..($res.Count - 1)]) } else { @() }
    function S($z) { if ($z.Count) { ($z | Measure-Object sol -Sum).Sum } else { 0 } }
    function P($z) { if ($z.Count) { ($z | Measure-Object pct -Average).Average } else { 0 } }
    $holds = @($res | Where-Object { $null -ne $_.hold } | ForEach-Object { $_.hold } | Sort-Object)
    $hold = if ($holds.Count) { $holds[[int]($holds.Count / 2)] } else { $null }
    $gr = @($res | Where-Object grande)
    $pasa = $m1.Count -ge 4 -and $m2.Count -ge 4 -and (S $m1) -gt 0 -and (S $m2) -gt 0 -and (P $m1) -gt 0 -and (P $m2) -gt 0 -and $null -ne $hold -and $hold -ge 2
    $fila = [pscustomobject]@{ nombre = $nom; billetera = $dir; tx_leidas = $sigs.Count; tope_tx = $lleno; tokens = $res.Count
        ganados = @($res | Where-Object { $_.sol -gt 0 }).Count; sol_total = [Math]::Round((S $res), 3); sol_mitad1 = [Math]::Round((S $m1), 3); sol_mitad2 = [Math]::Round((S $m2), 3)
        pct_mitad1 = [Math]::Round((P $m1), 1); pct_mitad2 = [Math]::Round((P $m2), 1); tokens_mitad1 = $m1.Count; tokens_mitad2 = $m2.Count
        hold_mediana_min = $(if ($null -ne $hold) { [Math]::Round($hold, 1) } else { '' })
        tokens_1sol = $gr.Count; sol_1sol = [Math]::Round((S $gr), 3); pasa = $pasa
        pedidos_fallidos = $script:fallidos - $fall0; medida = (Get-Date).ToString('yyyy-MM-dd HH:mm', $inv) }
    $filas.Add($fila); if ($Parcial) { $fila | Export-Csv $Parcial -Append -NoTypeInformation -Encoding UTF8 }
    if ($n % 25 -eq 0) { Write-Host ("  {0} billeteras revisadas ({1} pasan, {2} pedidos)" -f $n, @($filas | Where-Object pasa).Count, $pedidos) }
}
if (-not $completo) { "INCOMPLETO: {0} billeteras medidas en el ciclo, {1} en la lista. Pedidos: {2}, fallidos: {3}. Sigue en la proxima corrida." -f $filas.Count, @($todas).Count, $pedidos, $script:fallidos; return }
if (-not $DirSalida) { $DirSalida = Join-Path $base 'datos' }
$fPnl = Join-Path $DirSalida "billeteras_pnl$Sufijo.csv"
$filas | Sort-Object { -[double]$_.sol_total } | Export-Csv $fPnl -NoTypeInformation -Encoding UTF8
$nuevas = @($filas | Where-Object pasa | Sort-Object { -([Math]::Min([double]$_.sol_mitad1, [double]$_.sol_mitad2)) })
$nuevas | ForEach-Object { [pscustomobject]@{ nombre = $_.nombre; billetera = $_.billetera; tx_24h = $_.tx_leidas; ultima = ''; leida = 'True'; propias_24h = [Math]::Max(1, $_.tokens) } } |
    Export-Csv (Join-Path $DirSalida "billeteras_nuevas$Sufijo.csv") -NoTypeInformation -Encoding UTF8
"Listo: {0} billeteras medidas, {1} con tokens contables, {2} PASAN (ganan en las 2 mitades). Pedidos: {3}. Detalle: datos\billeteras_pnl.csv" -f $filas.Count, @($filas | Where-Object { $_.tokens -gt 0 }).Count, $nuevas.Count, $pedidos
