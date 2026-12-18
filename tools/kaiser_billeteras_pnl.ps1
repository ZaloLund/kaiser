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
param([int]$Dias = 7, [int]$MaxTx = 250, [string]$Rpc = 'https://api.mainnet-beta.solana.com', [string]$Solo = '', [switch]$Helius, [int]$PausaMs = 0, [string]$Lista = '', [string]$Sufijo = '', [string]$DirSalida = '',
    [string]$Parcial = '', [double]$MaxMin = 0, [int]$MaxLeer = 450, [int]$SinFirmaCorte = 80, [int]$TopeDia = 0, [string]$Uso = '', [int]$MaxIntentos = 3, [string]$Detalle = '', [string]$Freno = '', [string]$Actividad = '', [string]$Primero = '', [int]$MaxPaginas = 10)
# 18/12: una billetera-robot con miles de transacciones FALLIDAS por minuto trababa la medicion para siempre (las fallidas no contaban para ningun
# tope). Ahora lee -MaxPaginas paginas de 1000 firmas como mucho. -Actividad <csv>: primero 1 pedido por billetera; sin firmas en -Dias dias =
# «inactiva», 1000 seguidas fallidas = «robot»: se anotan y no se miden. -Primero <kaiser_real.csv>: las que Kaiser ya copia se miden primero.
# 16/12 (la corrida del 15/12 agoto el cupo de Helius y anoto ceros falsos). Ahora: 1) -MaxTx cuenta transacciones FIRMADAS por la billetera, no
# el ruido que otros le mandan (lee hasta -MaxLeer; si las primeras -SinFirmaCorte no tienen ninguna firmada, corta: «ruido», no se puede medir). 2) Si falla
# un solo pedido la billetera queda «sin_medir» (nunca en cero) y se reintenta en otra corrida, hasta -MaxIntentos. 3) -TopeDia pedidos
# por dia (archivo -Uso). 4) Si el RPC dice que no hay cupo, para ahi. 5) La nube usa el RPC publico: no toca el cupo del radar.
#      # 15/12: -Parcial guarda cada billetera apenas se mide y al volver a correr saltea las ya medidas; -MaxMin corta antes del limite de la nube.   # 9/12: -Lista datos\billeteras_kolscan.json -Sufijo _kolscan
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$base = Split-Path $PSScriptRoot -Parent
$WSOL = 'So11111111111111111111111111111111111111112'
# -Helius: usa el RPC normal de Helius (1 credito por pedido, gratis; el publico corta con 429). La clave NUNCA se imprime.
if ($Helius) { $c = "$env:HELIUS_API_KEY".Trim(); $fk = Join-Path "$(if ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME })" '.kaiser\helius_key.txt'; if (-not $c -and (Test-Path $fk)) { $c = (Get-Content $fk -Raw).Trim() }
    if (-not $c) { throw 'falta la clave de Helius' }; $Rpc = 'https://mainnet.helius-rpc.com/?api-key=' + $c; Remove-Variable c }
if (-not $PausaMs) { $PausaMs = if ($Helius) { 120 } else { 900 } }   # 16/12: el RPC publico aguanta ~1 pedido por segundo; mas rapido contesta 429
$pedidos = 0
$ESTABLES = @('EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v', 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB')
$desde = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - $Dias * 86400
$ahora = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
function Rpc([string]$metodo, $params) {
    $script:fallo = $false; if ($script:parar) { $script:fallo = $true; return $null }
    $body = @{ jsonrpc = '2.0'; id = 1; method = $metodo; params = $params } | ConvertTo-Json -Depth 6 -Compress
    for ($k = 0; $k -lt 6; $k++) {
        if ($Freno -and (Test-Path $Freno)) { $script:parar = 'freno: ' + (Get-Content $Freno -TotalCount 1); break }   # 16/12: el radar primero (kaiser_radar_freno.ps1)
        if ($MaxMin -gt 0 -and ((Get-Date) - $tCorrida).TotalMinutes -ge $MaxMin + 25) { $script:parar = "limite de tiempo"; break }
        if ($TopeDia -gt 0 -and $usoN + $script:pedidos -ge $TopeDia) { $script:parar = "tope de $TopeDia pedidos por dia"; break }
        try { $script:pedidos++; $r = Invoke-RestMethod $Rpc -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 20; Start-Sleep -Milliseconds $PausaMs; if ($r.error) { throw 'error del RPC' }; return $r.result }
        catch { if ("$($_.ErrorDetails.Message)" -match 'max usage') { $script:parar = 'el RPC no tiene mas cupo'; break }
            Start-Sleep -Milliseconds (800 * [Math]::Pow(2, $k)) }   # 429: esperar y reintentar (sin imprimir el error: trae la URL)
    }
    $script:fallidos++; $script:fallo = $true; $null
}
$parar = ''; $fallo = $false; $usoN = 0; $hoyU = (Get-Date).ToString('yyyy-MM-dd', $inv)
if ($Uso -and (Test-Path $Uso)) { $ju = Get-Content $Uso -Raw | ConvertFrom-Json; if ("$($ju.fecha)" -eq $hoyU) { $usoN = [int]$ju.n } }
function GuardarUso { if ($Uso) { @{ fecha = $hoyU; n = $usoN + $script:pedidos } | ConvertTo-Json -Compress | Set-Content $Uso -Encoding Ascii } }
if (-not $Lista) { $Lista = Join-Path $base 'datos\billeteras_kimchi.json' }
$todas = Get-Content $Lista -Raw -Encoding UTF8 | ConvertFrom-Json
if ($Solo) { $s = $Solo -split ','; $todas = @($todas | Where-Object { $_.trackedWalletAddress -in $s }) }
$filas = [Collections.Generic.List[object]]::new(); $vistas = @{}; $n = 0; $script:fallidos = 0; $tCorrida = Get-Date; $completo = $true
if ($Parcial -and (Test-Path $Parcial)) { $enLista = @{}; foreach ($w in $todas) { if ($w.trackedWalletAddress) { $enLista[$w.trackedWalletAddress] = 1 } }
    $ult = [ordered]@{}; $int = @{}; foreach ($x in (Import-Csv $Parcial)) { if ($enLista.ContainsKey($x.billetera)) { $ult[$x.billetera] = $x; $int[$x.billetera] = 1 + [int]$int[$x.billetera] } }   # vale la ultima fila de cada una
    foreach ($b in @($ult.Keys)) { $x = $ult[$b]; if ($x.estado -ne 'sin_medir' -or $int[$b] -ge $MaxIntentos) { $vistas[$b] = 1; $x.pasa = $x.pasa -eq 'True'; $filas.Add($x) } }
    Write-Host ("  retoma: {0} billeteras ya medidas en este ciclo" -f $filas.Count) }
function Anotar($f) { $filas.Add($f); if ($Parcial) { $f | Export-Csv $Parcial -Append -NoTypeInformation -Encoding UTF8 } }
$EXCH = '(?i)bybit|binance|coinbase|kraken|okx|foundation|exchange'
if ($Actividad) {
    $act = @{}; if (Test-Path $Actividad) { foreach ($x in (Import-Csv $Actividad)) { $act[$x.billetera] = $x } }
    foreach ($w in $todas) { $dir = $w.trackedWalletAddress; if (-not $dir -or $vistas.ContainsKey($dir) -or $act.ContainsKey($dir) -or $w.name -match $EXCH) { continue }
        $r = @(Rpc 'getSignaturesForAddress' @($dir, @{ limit = 1000 }) | ForEach-Object { $_ } | Where-Object { $_ }); if ($parar) { break }; if ($fallo) { continue }   # fallo: se vuelve a consultar en otra corrida
        $re = @($r | Where-Object { $_.blockTime -ge $desde }); $ok = @($re | Where-Object { -not $_.err })
        $x = [pscustomobject]@{ nombre = ($w.name -replace '[,"]', ' ').Trim(); billetera = $dir; actividad = $(if (-not $re.Count) { 'inactiva' } elseif (-not $ok.Count -and $r.Count -ge 1000) { 'robot' } elseif (-not $ok.Count) { 'inactiva' } else { 'activa' })
            ultima = $(if ($r.Count) { [DateTimeOffset]::FromUnixTimeSeconds([long]$r[0].blockTime).ToLocalTime().ToString('yyyy-MM-dd HH:mm', $inv) } else { '' }); firmas_7d = $ok.Count; pagina_llena = $r.Count -ge 1000; consultada = (Get-Date).ToString('yyyy-MM-dd HH:mm', $inv) }
        $act[$dir] = $x; $x | Export-Csv $Actividad -Append -NoTypeInformation -Encoding UTF8 }
    GuardarUso
    foreach ($w in $todas) { $dir = $w.trackedWalletAddress; if (-not $dir -or $vistas.ContainsKey($dir) -or -not $act.ContainsKey($dir) -or $act[$dir].actividad -eq 'activa') { continue }; $vistas[$dir] = 1
        Anotar ([pscustomobject]@{ nombre = $act[$dir].nombre; billetera = $dir; estado = $act[$dir].actividad; tx_leidas = 0; tx_firmadas = 0; tope_tx = $false; tokens = ''; ganados = ''; sol_total = ''; sol_mitad1 = ''; sol_mitad2 = ''; pct_mitad1 = ''; pct_mitad2 = ''
            tokens_mitad1 = ''; tokens_mitad2 = ''; hold_mediana_min = ''; tokens_1sol = ''; sol_1sol = ''; pasa = $false; tokens_incompletos = 0; pedidos_fallidos = 0; medida = (Get-Date).ToString('yyyy-MM-dd HH:mm', $inv) }) }
    $cop = @{}; if ($Primero -and (Test-Path $Primero)) { foreach ($x in (Import-Csv $Primero)) { if ($x.estado -eq 'cerrada') { $cop[$x.billetera] = 1 } } }
    $todas = @($todas | Where-Object { $cop.ContainsKey("$($_.trackedWalletAddress)") }) + @($todas | Where-Object { -not $cop.ContainsKey("$($_.trackedWalletAddress)") })
    $faltan = @($todas | Where-Object { $_.trackedWalletAddress -and -not $vistas.ContainsKey($_.trackedWalletAddress) -and $_.name -notmatch $EXCH })
    $lec = 0; foreach ($w in $faltan) { $z = $act[$w.trackedWalletAddress]; if ($z) { $lec += [Math]::Min($MaxLeer, [int]$z.firmas_7d) } }
    $cA = @($act.Values | Where-Object actividad -eq 'activa').Count; $cI = @($act.Values | Where-Object actividad -eq 'inactiva').Count; $cR = @($act.Values | Where-Object actividad -eq 'robot').Count
    Write-Host ("  actividad: {0} consultadas: {1} activas, {2} inactivas, {3} robots. Faltan medir {4} ({5} de las que Kaiser copia), hasta {6} lecturas." -f $act.Count, $cA, $cI, $cR, $faltan.Count, @($faltan | Where-Object { $cop.ContainsKey($_.trackedWalletAddress) }).Count, $lec)
}
foreach ($w in $todas) {
    $dir = $w.trackedWalletAddress; if (-not $dir -or $vistas.ContainsKey($dir)) { continue }; $vistas[$dir] = 1
    $nom = ($w.name -replace '[,"]', ' ').Trim(); $n++
    if ($nom -match $EXCH) { continue }
    if ($parar -or ($MaxMin -gt 0 -and ((Get-Date) - $tCorrida).TotalMinutes -ge $MaxMin)) { $completo = $false; break }
    $fall0 = $script:fallidos
    # 1) transacciones de los ultimos dias, de la mas nueva a la mas vieja, hasta juntar MaxTx firmadas por ella
    $tok = @{}; $firmadas = 0; $leidas = 0; $nulas = 0; $antes = $null; $sigo = $true; $mal = $false; $ruido = $false; $pag = 0
    while ($sigo) {
        if (++$pag -gt $MaxPaginas) { if (-not $firmadas) { $ruido = $true }; break }
        $p = @{ limit = 1000 }; if ($antes) { $p.before = $antes }
        $r = @(Rpc 'getSignaturesForAddress' @($dir, $p) | ForEach-Object { $_ } | Where-Object { $_ }); if ($fallo) { $mal = $true; break }; if (-not $r.Count) { break }
        $antes = $r[-1].signature; if ($r[-1].blockTime -lt $desde -or $r.Count -lt 1000) { $sigo = $false }
        foreach ($s in $r) {
            if ($s.err -or $s.blockTime -lt $desde) { continue }
            if ($firmadas -ge $MaxTx -or $leidas -ge $MaxLeer) { $sigo = $false; break }
            if ($leidas -ge $SinFirmaCorte -and -not $firmadas) { $ruido = $true; $sigo = $false; break }
            $t = Rpc 'getTransaction' @($s.signature, @{ encoding = 'jsonParsed'; maxSupportedTransactionVersion = 1 }); if ($fallo) { $mal = $true; break }
            $leidas++; if (-not $t -or -not $t.meta) { $nulas++; continue }
            $keys = @($t.transaction.message.accountKeys); $i = -1
            for ($k = 0; $k -lt $keys.Count; $k++) { if ($keys[$k].pubkey -eq $dir) { $i = $k; break } }
            if ($i -lt 0 -or -not $keys[$i].signer) { continue }; $firmadas++   # solo lo que firmo ella
            $sol = ([double]$t.meta.postBalances[$i] - [double]$t.meta.preBalances[$i]) / 1e9
            $d = @{}
            foreach ($b in @($t.meta.preTokenBalances)) { if ($b -and $b.owner -eq $dir) { $d[$b.mint] = [double]$d[$b.mint] - [double]$b.uiTokenAmount.uiAmountString } }
            foreach ($b in @($t.meta.postTokenBalances)) { if ($b -and $b.owner -eq $dir) { $d[$b.mint] = [double]$d[$b.mint] + [double]$b.uiTokenAmount.uiAmountString } }
            if ($d.ContainsKey($WSOL)) { $sol += $d[$WSOL]; $d.Remove($WSOL) }
            $m = @($d.Keys | Where-Object { [Math]::Abs($d[$_]) -gt 0 }); if ($m.Count -ne 1 -or $m[0] -in $ESTABLES) { continue }
            $m = $m[0]; $q = $d[$m]; if ($Detalle) { Add-Content $Detalle ("{0},{1},{2},{3},{4}" -f $dir, $s.signature, $m, $sol.ToString('R', $inv), $q.ToString('R', $inv)) }
            if (-not $tok[$m]) { $tok[$m] = @{ t0 = [long]::MaxValue; tUltVenta = 0; puesto = 0.0; sacado = 0.0; comprado = 0.0; vendido = 0.0; maxCompra = 0.0 } }
            $x = $tok[$m]
            if ($q -gt 0 -and $sol -lt -0.005) { $x.puesto += -$sol; $x.comprado += $q; if ($s.blockTime -lt $x.t0) { $x.t0 = $s.blockTime }; if (-$sol -gt $x.maxCompra) { $x.maxCompra = -$sol } }
            elseif ($q -lt 0 -and $sol -gt 0) { $x.sacado += $sol; $x.vendido += -$q; if ($s.blockTime -gt $x.tUltVenta) { $x.tUltVenta = $s.blockTime } }
        }
        if ($mal) { break }
    }
    $lleno = $firmadas -ge $MaxTx -or $leidas -ge $MaxLeer -or $pag -gt $MaxPaginas
    if ($mal -and $parar) { $completo = $false; break }   # se corto por cupo o tope: esta billetera ni se anota, se mide otro dia
    $estado = if ($mal -or ($leidas -and $nulas -gt 0.1 * $leidas)) { 'sin_medir' } elseif ($ruido) { 'ruido' } elseif (-not $firmadas) { 'sin_firmas' } else { 'medida' }
    if ($estado -eq 'sin_medir') { $tok = @{} }
    # 2) por token, resultado
    $incompletas = @($tok.Keys | Where-Object { $tok[$_].comprado -gt 0 -and $tok[$_].vendido -gt 1.1 * $tok[$_].comprado })   # 16/12: vendio mas de lo que se ve comprar: compro antes de la ventana y la ganancia seria falsa
    $res = @(foreach ($m in $tok.Keys) { if ($m -in $incompletas) { continue }; $x = $tok[$m]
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
    $pasa = $estado -eq 'medida' -and $m1.Count -ge 4 -and $m2.Count -ge 4 -and (S $m1) -gt 0 -and (S $m2) -gt 0 -and (P $m1) -gt 0 -and (P $m2) -gt 0 -and $null -ne $hold -and $hold -ge 2
    $fila = [pscustomobject]@{ nombre = $nom; billetera = $dir; estado = $estado; tx_leidas = $leidas; tx_firmadas = $firmadas; tope_tx = $lleno; tokens = $(if ($estado -in 'sin_medir', 'ruido') { '' } else { $res.Count })
        ganados = @($res | Where-Object { $_.sol -gt 0 }).Count; sol_total = [Math]::Round((S $res), 3); sol_mitad1 = [Math]::Round((S $m1), 3); sol_mitad2 = [Math]::Round((S $m2), 3)
        pct_mitad1 = [Math]::Round((P $m1), 1); pct_mitad2 = [Math]::Round((P $m2), 1); tokens_mitad1 = $m1.Count; tokens_mitad2 = $m2.Count
        hold_mediana_min = $(if ($null -ne $hold) { [Math]::Round($hold, 1) } else { '' })
        tokens_1sol = $gr.Count; sol_1sol = [Math]::Round((S $gr), 3); pasa = $pasa
        tokens_incompletos = $incompletas.Count; pedidos_fallidos = $script:fallidos - $fall0; medida = (Get-Date).ToString('yyyy-MM-dd HH:mm', $inv) }
    if ($estado -in 'sin_medir', 'ruido') { foreach ($c in 'ganados', 'sol_total', 'sol_mitad1', 'sol_mitad2', 'pct_mitad1', 'pct_mitad2', 'tokens_mitad1', 'tokens_mitad2', 'tokens_1sol', 'sol_1sol') { $fila.$c = '' } }   # sin dato, no cero
    $filas.Add($fila); if ($Parcial) { $fila | Export-Csv $Parcial -Append -NoTypeInformation -Encoding UTF8 }
    GuardarUso
    if ($n % 25 -eq 0) { Write-Host ("  {0} billeteras revisadas ({1} pasan, {2} pedidos)" -f $n, @($filas | Where-Object pasa).Count, $pedidos) }
}
GuardarUso
$sinM = @($filas | Where-Object { $_.estado -eq 'sin_medir' }).Count; $faltaReint = 0
if ($Parcial -and (Test-Path $Parcial)) { $cu = @{}; foreach ($x in (Import-Csv $Parcial)) { $cu[$x.billetera] = 1 + [int]$cu[$x.billetera] }; $faltaReint = @($filas | Where-Object { $_.estado -eq 'sin_medir' -and $cu[$_.billetera] -lt $MaxIntentos }).Count }
if ($faltaReint) { $completo = $false }
if (-not $completo) { "INCOMPLETO: {0} billeteras medidas en el ciclo, {1} sin medir, {2} en la lista. Pedidos: {3}, fallidos: {4}.{5} Sigue en la proxima corrida." -f ($filas.Count - $sinM), $sinM, @($todas).Count, $pedidos, $script:fallidos, $(if ($parar) { " Pare: $parar." } else { '' }); return }
if (-not $DirSalida) { $DirSalida = Join-Path $base 'datos' }
$fPnl = Join-Path $DirSalida "billeteras_pnl$Sufijo.csv"
$filas | Sort-Object { $_.estado -eq 'sin_medir' }, { -[double]$_.sol_total } | Export-Csv $fPnl -NoTypeInformation -Encoding UTF8
$nuevas = @($filas | Where-Object pasa | Sort-Object { -([Math]::Min([double]$_.sol_mitad1, [double]$_.sol_mitad2)) })
$nuevas | ForEach-Object { [pscustomobject]@{ nombre = $_.nombre; billetera = $_.billetera; tx_24h = $_.tx_leidas; ultima = ''; leida = 'True'; propias_24h = [Math]::Max(1, $_.tokens) } } |
    Export-Csv (Join-Path $DirSalida "billeteras_nuevas$Sufijo.csv") -NoTypeInformation -Encoding UTF8
"Listo: {0} billeteras medidas, {1} sin medir, {2} tapadas por ruido, {3} con tokens contables, {4} PASAN (ganan en las 2 mitades). Pedidos: {5}. Detalle: datos\billeteras_pnl.csv" -f ($filas.Count - $sinM), $sinM, @($filas | Where-Object { $_.estado -eq 'ruido' }).Count, @($filas | Where-Object { $_.tokens -ne '' -and [int]$_.tokens -gt 0 }).Count, $nuevas.Count, $pedidos
