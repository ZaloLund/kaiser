# kaiser_real.ps1 - KAISER «COMO SI FUERA DE VERDAD» (7/12, pedido de Zalo). Plata de MENTIRA: nunca billetera, nunca firma,
# nunca manda una orden. Solo PIDE COTIZACIONES a Jupiter (lo mismo que haria un bot real justo antes de comprar).
# - Revisa el radar cada 1 s. Cuando una billetera compra: cotiza SOL->token con Jupiter (precio REAL de ese momento, con el
#   impacto de NUESTRO monto y las comisiones del pool) y anota la compra a ESE precio, en vivo.
#   El atraso NO se inventa: se mide (compra de la billetera -> radar -> cotizacion). Con -Aterrizaje N se puede simular N s mas.
# - Salida sl_tp: cotiza la VENTA real de nuestros tokens (cada posicion cada ~5 s). SL -30 % / TP +50 % / 24 h. La venta
#   vale la cotizacion del momento del aviso.
# - Banca fija ($40, tope $4 por copia), costo de red por transaccion, y deja de copiar billeteras que van en negativo
#   con 5+ copias cerradas.
# - Mide los tiempos reales: compra de la billetera -> radar la ve -> Kaiser la lee -> orden «entra». Igual al vender.
# Registro: kaiser_real.csv (una fila por compra hecha, no llenada o salteada) y kaiser_real_estado.json (banca y abiertas).
param([int]$MaxMinutos = 60, [string]$Carpeta = '', [double]$Banca = 40, [double]$Tope = 4, [double]$Tolerancia = 15,
    [double]$StopLoss = 30, [double]$TakeProfit = 50, [double]$MaxHoras = 24, [double]$RedSol = 0.0005,
    [double]$Aterrizaje = 0, [int]$CadaPos = 5, [int]$MaxCotizMin = 50,
    [double]$MinSolBilletera = 0, [int]$MaxPorBilletera = 0, [switch]$UsarFranjas, [switch]$PausarEntradas,   # 20/12 PausarEntradas: no abre copias nuevas (estado "pausada"); las abiertas cierran con sus reglas
   
    [int]$TrabadaMin = 10, [int]$MinIntentos = 5, [double]$MinSinRutaMin = 30, [double]$SaludMin = 5, [double]$MaxAtraso = 10)   # 15/12: ver VIGILANCIA. # 7/12 Zalo dijo SI: en la nube van 1 SOL y 2 (ver kaiser.yml)
$ErrorActionPreference = 'Stop'
Set-Variable -Name TOPE_FIJO -Value $Tope -Option Constant   # 16/12: copia intocable del tope por copia; si algo pisa $Tope, la compra no sale
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$base = Split-Path $PSScriptRoot -Parent
$reg = if ($Carpeta) { $Carpeta } else { Join-Path $base 'registros' }
$fRadar = Join-Path $reg 'kaiser_radar.csv'; $fOut = Join-Path $reg 'kaiser_real.csv'; $fEstado = Join-Path $reg 'kaiser_real_estado.json'; $fTray = Join-Path $reg 'kaiser_real_trayecto.csv'
# 9/12: TRAYECTO en sombra: cada cotizacion de venta de una abierta (id, segundos desde la entrada, %). Sirve para medir offline
# otras salidas (stop corto, take parcial, por tiempo, cuando la billetera vende) sin tocar la salida real.
if (-not (Test-Path $fTray)) { Add-Content $fTray 'id,seg,pct' -Encoding Ascii }
function Tray([string]$id, [double]$seg, [double]$pct) { for ($i = 0; $i -lt 3; $i++) { try { Add-Content $fTray ('{0},{1},{2}' -f $id, [Math]::Round($seg, 1), [Math]::Round($pct, 2)) -Encoding Ascii; return } catch { Start-Sleep -Milliseconds 100 } } }
# 9/12: contexto del token al entrar (en sombra): cuanto subio en 5 min / 1 h, liquidez y edad (DexScreener, 1 pedido)
function Contexto([string]$m) { try { $ps = @(Invoke-RestMethod "https://api.dexscreener.com/tokens/v1/solana/$m" -TimeoutSec 4 -Headers @{ 'User-Agent' = 'kaiser' } | ForEach-Object { $_ })
    $p = $ps | Sort-Object { [double]$_.liquidity.usd } -Descending | Select-Object -First 1; if (-not $p) { return $null }
    @{ m5 = [double]$p.priceChange.m5; h1 = [double]$p.priceChange.h1; liq = [Math]::Round([double]$p.liquidity.usd); edad = $(if ($p.pairCreatedAt) { [Math]::Round(((AhoraS) * 1000 - [double]$p.pairCreatedAt) / 3600000, 2) } else { '' }) } } catch { $null } }
$WSOL = 'So11111111111111111111111111111111111111112'
$CAB = 'id,nombre,billetera,token,hora_compra_billetera,hora_radar,hora_vista,hora_entrada,atraso_radar_s,atraso_entrada_s,usd,sol_in,impacto_pct,estado,hora_salida,motivo,atraso_salida_s,sol_out,resultado_usd,resultado_pct,sol_usd,banca_libre,btc_15m_pct,btc_1h_pct,sol_billetera,tok_m5_pct,tok_h1_pct,tok_liq_usd,tok_edad_h,franja,franja_estado'
if (-not (Test-Path $fOut)) { Add-Content $fOut $CAB -Encoding UTF8 }
else { $lin = [IO.File]::ReadAllLines($fOut); if ($lin.Count -and $lin[0].Trim([char]0xFEFF) -ne $CAB) { $lin[0] = $CAB; [IO.File]::WriteAllLines($fOut, $lin, [Text.UTF8Encoding]::new($false)) } }
function Unix([string]$h) { [DateTimeOffset]::new([datetime]::ParseExact($h, 'yyyy-MM-dd HH:mm:ss', $inv)).ToUnixTimeSeconds() }
function AhoraS { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0 }
function Hora([double]$s) { [DateTimeOffset]::FromUnixTimeMilliseconds([int64]($s * 1000)).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss', $inv) }
function Linea($o) {
    $vals = foreach ($k in ($CAB -split ',')) { $x = $o[$k]; if ($x -is [double] -or $x -is [decimal]) { [Math]::Round([double]$x, 6).ToString($inv) } else { "$x" -replace ',', ' ' } }
    for ($i = 0; $i -lt 5; $i++) { try { Add-Content $fOut ($vals -join ',') -Encoding UTF8; return } catch { Start-Sleep -Milliseconds 200 } }
}
# --- limite de cotizaciones (Jupiter gratis) ---
# 15/12 VIGILANCIA (OK de Zalo): del 9/12 al 15/12 el contador solo se vaciaba al pedir otra cotizacion; al llegar a 42 Kaiser dejaba de
# mirar las abiertas por horas. Ahora: 1) se vacia solo antes de cada chequeo; 2) las cotizaciones de las abiertas se reparten parejas en
# el minuto (sin rafagas); 3) primero la posicion que hace mas que no se mira; 4) las TRABADAS (3 «sin ruta» seguidos de Jupiter) se
# reintentan 1 vez cada -TrabadaMin min; 5) si pasan -MaxHoras y sigue sin ruta en -MinIntentos intentos
# repartidos en -MinSinRutaMin min, se cierra en $0 con motivo «sin_ruta» (no es un stop). Un 429 o un corte NO cuenta como sin ruta.
# kaiser_real_salud.csv: cada -SaludMin min, cuantas cotizaciones y cuanto fue lo maximo sin mirar una viva.
# kaiser_real_limpio.json: desde cuando los datos no tienen huecos por este error (contar solo ENTRADAS posteriores).
$cotiz = [Collections.Generic.Queue[double]]::new(); $ultErr = ""
$salud = @{ ok = 0; sin_ruta = 0; e429 = 0; otro = 0; local = 0; maxMin = 0; maxEspera = 0.0 }
function Vaciar { $t = AhoraS; while ($cotiz.Count -and $cotiz.Peek() -lt $t - 60) { [void]$cotiz.Dequeue() } }
function Cotizar([string]$in, [string]$out, [string]$monto, [int]$bps) {
    Vaciar; $script:ultErr = ""
    if ($cotiz.Count -ge $MaxCotizMin) { $script:ultErr = "local"; $salud.local++; return $null }
    $cotiz.Enqueue((AhoraS)); if ($cotiz.Count -gt $salud.maxMin) { $salud.maxMin = $cotiz.Count }
    try {
        $q = Invoke-RestMethod "https://lite-api.jup.ag/swap/v1/quote?inputMint=$in&outputMint=$out&amount=$monto&slippageBps=$bps" -TimeoutSec 8 -Headers @{ 'User-Agent' = 'kaiser-practica' }
        if ($q.outAmount) { $salud.ok++; return $q }
        $script:ultErr = "otro"; $salud.otro++
    } catch {
        $msg = "$($_.ErrorDetails.Message) $($_.Exception.Message)"
        $script:ultErr = if ($msg -match "NO_ROUTES_FOUND|No routes found|COULD_NOT_FIND_ANY_ROUTE|TOKEN_NOT_TRADABLE") { "sin_ruta" } elseif ($msg -match "429|Too Many|Rate limit") { "e429" } else { "otro" }
        $salud[$script:ultErr]++
    }
    $null
}
$solUsd = 0; $tSol = 0
function SolUsd { if ((AhoraS) - $script:tSol -gt 60 -or -not $script:solUsd) { try { $script:solUsd = [double](Invoke-RestMethod 'https://api.exchange.coinbase.com/products/SOL-USD/ticker' -Headers @{ 'User-Agent' = 'kaiser' } -TimeoutSec 8).price; $script:tSol = AhoraS } catch {} }; $script:solUsd }
# 8/12: BTC en SOMBRA (no pausa nada): cuanto cambio BTC en 15 min y 1 h al entrar, para medir si conviene pausar (Fed, miedo)
$btcV = $null; $tBtc = 0
function Btc { if ((AhoraS) - $script:tBtc -gt 60) { try { $f = [DateTimeOffset]::UtcNow; $u = "https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=60&start=$($f.AddMinutes(-70).ToString('yyyy-MM-ddTHH:mm:ssZ'))&end=$($f.ToString('yyyy-MM-ddTHH:mm:ssZ'))"
    $v = @(Invoke-RestMethod $u -Headers @{ 'User-Agent' = 'kaiser' } -TimeoutSec 8); if ($v.Count -eq 1) { $v = @($v[0]) }   # Coinbase: la mas nueva primero
    if ($v.Count -ge 61) { $a = [double]$v[0][4]; $script:btcV = @{ m15 = [Math]::Round(100 * ($a / [double]$v[15][4] - 1), 3); h1 = [Math]::Round(100 * ($a / [double]$v[60][4] - 1), 3) }; $script:tBtc = AhoraS } } catch {} }; $script:btcV }
# 9/12: la HORA como variable (kaiser_franjas.ps1). Sombra: anota franja y estado; -UsarFranjas compra a la mitad en las malas.
. (Join-Path $PSScriptRoot 'kaiser_franjas.ps1')
$tabF = $null; $tTabF = 0
function EstadoFranja { if (-not $script:tabF -or (AhoraS) - $script:tTabF -gt 3600) { $script:tabF = TablaFranjas @(LeerCsv $fOut | Where-Object estado -eq 'cerrada') 'hora_entrada' 'resultado_usd'; $script:tTabF = AhoraS }
    $k = Franja (Get-Date); @{ franja = $k; estado = $script:tabF[$k].estado } }
# --- estado ---
$est = @{ libre = $Banca; abiertas = @(); billeteras = @{}; ajustes = @() }
if (Test-Path $fEstado) {
    $j = Get-Content $fEstado -Raw | ConvertFrom-Json
    $est.libre = [double]$j.libre
    $est.ajustes = @($j.ajustes | ForEach-Object { $_ } | Where-Object { $_ })
    $est.abiertas = @($j.abiertas | ForEach-Object { $_ } | Where-Object { $_ })
    foreach ($x in $est.abiertas) { foreach ($k in "sin_ruta_n", "t_sin_ruta", "t_ok") { if (-not $x.PSObject.Properties[$k]) { $x | Add-Member -NotePropertyName $k -NotePropertyValue 0 } } }
    if ($j.billeteras) { foreach ($p in $j.billeteras.PSObject.Properties) { $est.billeteras[$p.Name] = @{ n = [int]$p.Value.n; usd = [double]$p.Value.usd } } }
}
# 16/12 AJUSTE DE BANCA (OK de Zalo): el error del tope desparejo los montos. kaiser_real_ajuste_banca.json {id, desde, base, nota}: UNA sola vez
# (queda anotado en el estado y en kaiser_real_ajustes.csv) la banca pasa a ser base + lo que habrian dado con montos de $Tope las copias cerradas con
# entrada desde «desde», menos lo que hay puesto en las abiertas. Para «billetera_mala», las copias de ese tramo con otro monto cuentan como de $Tope.
# El libro (kaiser_real.csv) no se toca.
function N($x) { [double]::Parse("$x", $inv) }
function Parejo($r) { $Tope * (N $r.resultado_pct) / 100 }
function ResCuenta($r) { foreach ($a in $est.ajustes) { if ($r.hora_entrada -ge "$($a.desde)" -and $r.hora_salida -le "$($a.hasta)" -and [Math]::Abs((N $r.usd) - $Tope) -gt 0.01) { return (Parejo $r) } }; N $r.resultado_usd }
$fAj = Join-Path $reg 'kaiser_real_ajuste_banca.json'; $fAjL = Join-Path $reg 'kaiser_real_ajustes.csv'
if (Test-Path $fAj) { $aj = Get-Content $fAj -Raw | ConvertFrom-Json
    $yaAj = @($est.ajustes | Where-Object { $_.id -eq $aj.id }).Count -or ((Test-Path $fAjL) -and @(Import-Csv $fAjL | Where-Object { $_.id -eq $aj.id }).Count)
    if (-not $yaAj) {
        $dAj = if ($aj.desde -is [datetime]) { $aj.desde.ToString('yyyy-MM-dd HH:mm:ss', $inv) } else { [string]$aj.desde }; $hAj = Hora (AhoraS)
        $cAj = @(LeerCsv $fOut | Where-Object { $_.estado -eq 'cerrada' -and $_.hora_entrada -ge $dAj }); $sAj = 0.0; foreach ($r in $cAj) { $sAj += Parejo $r }
        $pAj = 0.0; if (@($est.abiertas).Count) { $suAj = SolUsd; foreach ($p in $est.abiertas) { $pAj += [double]$p.usd + $RedSol * $suAj } }
        $antesAj = $est.libre; $est.libre = [double]$aj.base + $sAj - $pAj
        $est.ajustes = @($est.ajustes) + [pscustomobject]@{ id = [string]$aj.id; desde = $dAj; hasta = $hAj; antes = $antesAj; despues = $est.libre }
        foreach ($r in $cAj) { $w = $est.billeteras[$r.billetera]; if ($w -and "$($r.atraso_entrada_s)" -ne '' -and (N $r.atraso_entrada_s) -le $MaxAtraso) { $w.usd += (ResCuenta $r) - (N $r.resultado_usd) } }
        $est | ConvertTo-Json -Depth 5 | Set-Content $fEstado -Encoding UTF8
        if (-not (Test-Path $fAjL)) { Set-Content $fAjL 'id,fecha,banca_antes,banca_despues,monto,copias,resultado_parejo,nota' -Encoding UTF8 }
        Add-Content $fAjL ('{0},{1},{2:0.0000},{3:0.0000},{4:0.0000},{5},{6:0.0000},{7}' -f $aj.id, $hAj, $antesAj, $est.libre, ($est.libre - $antesAj), $cAj.Count, $sAj, ("$($aj.nota)" -replace '[,\r\n]', ' ')) -Encoding UTF8
        "AJUSTE DE BANCA {0}: {1:0.00} -> {2:0.00} USD ({3} copias parejas: {4:+0.00;-0.00;0.00}; puesto en abiertas {5:0.00})" -f $aj.id, $antesAj, $est.libre, $cAj.Count, $sAj, $pAj
    } }
# 16/12 (OK de Zalo): las billeteras de kaiser_real_desbloqueo.json (billetera -> fecha) cuentan para «billetera_mala» solo las copias con
# ENTRADA desde esa fecha. Se recalcula del libro en cada arranque; el libro no se toca. La regla (5+ cerradas y neto negativo) es la misma.
$fDes = Join-Path $reg 'kaiser_real_desbloqueo.json'
if (Test-Path $fDes) {
    $cer = @(LeerCsv $fOut | Where-Object estado -eq 'cerrada')
    foreach ($x in @((Get-Content $fDes -Raw | ConvertFrom-Json).billeteras | Where-Object { $_.billetera })) {
        $dsd = if ($x.desde -is [datetime]) { $x.desde.ToString('yyyy-MM-dd HH:mm:ss', $inv) } else { [string]$x.desde }
        $g = @($cer | Where-Object { $_.billetera -eq $x.billetera -and $_.hora_entrada -ge $dsd -and "$($_.atraso_entrada_s)" -ne '' -and [double]::Parse($_.atraso_entrada_s, $inv) -le $MaxAtraso } | ForEach-Object { ResCuenta $_ })
        $est.billeteras[$x.billetera] = @{ n = $g.Count; usd = [double](($g | Measure-Object -Sum).Sum) }
        "  {0}: cuenta desde {1} -> {2} cerradas, {3:+0.00;-0.00;0.00} $" -f $x.nombre, $dsd, $g.Count, $est.billeteras[$x.billetera].usd
    }
}
# 16/12: TARDIAS = entraron mas de -MaxAtraso s despues que la billetera (pasa cuando el radar lee con el RPC publico). Se copian y se anotan
# igual, pero no cuentan para «billetera_mala» ni para el veredicto: no miden lo mismo que una copia a 1-2 s.
function Tardia($x) { "$($x.atraso_entrada_s)" -ne '' -and [double]::Parse("$($x.atraso_entrada_s)", $inv) -gt $MaxAtraso }
function Guardar { $est | ConvertTo-Json -Depth 5 | Set-Content $fEstado -Encoding UTF8 }
function Cerrar($p, [string]$motivo, [double]$tAviso, $qAviso) {
    # Vende al precio de la cotizacion del momento del aviso (en vivo). Con -Aterrizaje > 0 espera y vuelve a cotizar.
    $q2 = $qAviso
    if ($motivo -eq "sin_ruta") { $q2 = [pscustomobject]@{ outAmount = 0 } }   # nadie la compra: vale $0 y no hay venta que pagar
    elseif ($Aterrizaje -gt 0 -or -not $q2) { $esp = $tAviso + $Aterrizaje - (AhoraS); if ($esp -gt 0) { Start-Sleep -Milliseconds ([int]($esp * 1000)) }
        $q = Cotizar $p.token $WSOL $p.tokens_raw 3000; if ($q) { $q2 = $q } }
    if (-not $q2) { return $false }    # sin cotizacion: se reintenta en la proxima vuelta
    $tFin = AhoraS
    $solOut = if ($motivo -eq "sin_ruta") { 0.0 } else { [double]$q2.outAmount / 1e9 - $RedSol }
    $su = SolUsd
    $resUsd = ($solOut - $p.sol_in - $RedSol) * $su
    $est.libre += $solOut * $su
    $w = $est.billeteras[$p.billetera]; if (-not $w) { $w = @{ n = 0; usd = 0.0 }; $est.billeteras[$p.billetera] = $w }
    if (-not (Tardia $p)) { $w.n++; $w.usd += $resUsd }
    Linea @{ id = $p.id; nombre = $p.nombre; billetera = $p.billetera; token = $p.token; hora_compra_billetera = $p.hora_compra_billetera
        hora_radar = $p.hora_radar; hora_vista = $p.hora_vista; hora_entrada = $p.hora_entrada; atraso_radar_s = $p.atraso_radar_s; atraso_entrada_s = $p.atraso_entrada_s
        usd = $p.usd; sol_in = $p.sol_in; impacto_pct = $p.impacto_pct; estado = 'cerrada'; hora_salida = (Hora $tFin); motivo = $motivo
        atraso_salida_s = [Math]::Round($tFin - $tAviso, 2); sol_out = $solOut; resultado_usd = $resUsd
        resultado_pct = 100 * (($solOut - $RedSol) / $p.sol_in - 1); sol_usd = $su; banca_libre = $est.libre; btc_15m_pct = $p.btc_15m_pct; btc_1h_pct = $p.btc_1h_pct
        sol_billetera = $p.sol_billetera; tok_m5_pct = $p.tok_m5_pct; tok_h1_pct = $p.tok_h1_pct; tok_liq_usd = $p.tok_liq_usd; tok_edad_h = $p.tok_edad_h; franja = $p.franja; franja_estado = $p.franja_estado }
    "{0}  CIERRA {1,-12} {2,-11} {3,7:+0.0;-0.0}%  {4,6:+0.00;-0.00} $   banca libre {5:0.00} $" -f (Get-Date).ToString('h:mm:ss tt', $inv), $p.nombre, $motivo, (100 * (($solOut - $RedSol) / $p.sol_in - 1)), $resUsd, $est.libre
    $true
}
# --- arranque: leer el radar desde el final (solo lo nuevo) ---
$leidas = @(Get-Content $fRadar -Encoding UTF8).Count
"KAISER REAL (plata de MENTIRA, solo cotizaciones): banca libre {0:0.00} $ de {1} $, tope {2} $, {3} abiertas, tolerancia {4}%." -f $est.libre, $Banca, $Tope, $est.abiertas.Count, $Tolerancia
$finT = (Get-Date).AddMinutes($MaxMinutos); $ultGuardar = Get-Date
$tIni = AhoraS; $tCred = $tIni; $cred = 1.0; $tSalud = $tIni
$fSalud = Join-Path $reg "kaiser_real_salud.csv"; if (-not (Test-Path $fSalud)) { Add-Content $fSalud "hora,vivas,trabadas,max_cotiz_por_min,ok,sin_ruta,e429,otro,limite_local,max_s_sin_precio_viva" -Encoding Ascii }
$fLimpio = Join-Path $reg "kaiser_real_limpio.json"; if (-not (Test-Path $fLimpio)) { @{ desde = (Hora $tIni); nota = "Contar solo entradas posteriores. Del 2026-12-09 al arreglo (15/12) hubo huecos de vigilancia de hasta 5 h 46 min." } | ConvertTo-Json | Set-Content $fLimpio -Encoding UTF8 }
while ((Get-Date) -lt $finT) {
    $t0 = Get-Date
    try { $fs = [IO.FileStream]::new($fRadar, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs, [Text.Encoding]::UTF8)
        $todas = @($sr.ReadToEnd() -split "`r?`n" | Where-Object { $_ }); $sr.Close() } catch { $todas = @() }
    if ($todas.Count -gt $leidas) {
        $hdr = $todas[0].Trim([char]0xFEFF) -split ','
        $nuevas = $todas[$leidas..($todas.Count - 1)]; $leidas = $todas.Count
        foreach ($l in $nuevas) {
            $v = $l -split ','; if ($v.Count -lt 11) { continue }
            $r = @{}; for ($k = 0; $k -lt $hdr.Count; $k++) { $r[$hdr[$k]] = $v[$k] }
            if ($r.tipo -ne 'COMPRA') { continue }
            $tVista = AhoraS
            $tx = Unix $r.hora_tx; $tRadar = Unix $r.hora_vista
            $id = "{0}-{1}" -f $tx, $r.token.Substring(0, 6)
            $base1 = @{ id = $id; nombre = $r.nombre; billetera = $r.billetera; token = $r.token; hora_compra_billetera = $r.hora_tx; hora_radar = $r.hora_vista
                hora_vista = (Hora $tVista); atraso_radar_s = $tRadar - $tx }
            if (@($est.abiertas | Where-Object { $_.billetera -eq $r.billetera -and $_.token -eq $r.token }).Count) { continue }
            if ($MinSolBilletera -gt 0 -and [double]::Parse($r.sol, $inv) -lt $MinSolBilletera) { $base1.estado = 'compra_chica'; Linea $base1; continue }
            if ($MaxPorBilletera -gt 0 -and @($est.abiertas | Where-Object { $_.billetera -eq $r.billetera }).Count -ge $MaxPorBilletera) { $base1.estado = 'tope_billetera'; Linea $base1; continue }
            $w = $est.billeteras[$r.billetera]
            if ($w -and $w.n -ge 5 -and $w.usd -lt 0) { $base1.estado = 'billetera_mala'; Linea $base1; continue }
            if ($PausarEntradas) { $base1.estado = 'pausada'; Linea $base1; continue }   # 20/12: sin plata; el resultado de cada compra lo sigue midiendo kaiser_copia.ps1
            $su = SolUsd; if (-not $su) { continue }
            $usd = [Math]::Min($Tope, $est.libre - 2 * $RedSol * $su)
            $fr = EstadoFranja; if ($UsarFranjas -and $fr.estado -eq 'mala') { $usd = [Math]::Min($usd, $Tope / 2) }
            if ($usd -lt 1) { $base1.estado = 'sin_plata'; $base1.banca_libre = $est.libre; Linea $base1; continue }
            if ($usd -gt $TOPE_FIJO + 0.01) { $base1.estado = 'error_tope'; $base1.usd = $usd; Linea $base1; "  ERROR: iba a entrar con {0:0.00} USD y el tope es {1} USD; no compra" -f $usd, $TOPE_FIJO; continue }
            $lam = [string][int64]($usd / $su * 1e9)
            $q1 = Cotizar $WSOL $r.token $lam ([int]($Tolerancia * 100))
            if (-not $q1) { $base1.estado = 'sin_cotizacion'; Linea $base1; continue }
            $q2 = $q1   # entra al precio de la cotizacion EN VIVO del momento en que la ve
            if ($Aterrizaje -gt 0) { $esp = $tVista + $Aterrizaje - (AhoraS); if ($esp -gt 0) { Start-Sleep -Milliseconds ([int]($esp * 1000)) }
                $q = Cotizar $WSOL $r.token $lam ([int]($Tolerancia * 100)); if ($q) { $q2 = $q } }
            $tEnt = AhoraS
            $base1.hora_entrada = Hora $tEnt; $base1.atraso_entrada_s = [Math]::Round($tEnt - $tx, 2); $base1.usd = $usd; $base1.sol_usd = $su
            $b = Btc; if ($b) { $base1.btc_15m_pct = $b.m15; $base1.btc_1h_pct = $b.h1 }
            $base1.impacto_pct = [Math]::Round(100 * [double]$q2.priceImpactPct, 3)
            if ([decimal]$q2.outAmount -lt [decimal]$q1.otherAmountThreshold) {
                $est.libre -= $RedSol * $su; $base1.estado = 'no_lleno'; $base1.banca_libre = $est.libre; Linea $base1
                "{0}  NO SE LLENA {1,-12} (el precio se fue mas de {2}% en ~{3} s)" -f (Get-Date).ToString('h:mm:ss tt', $inv), $r.nombre, $Tolerancia, $Aterrizaje; continue }
            $solIn = [double]$lam / 1e9
            $est.libre -= ($usd + $RedSol * $su)
            $p = [pscustomobject]@{ id = $id; nombre = $r.nombre; billetera = $r.billetera; token = $r.token; hora_compra_billetera = $r.hora_tx
                hora_radar = $r.hora_vista; hora_vista = $base1.hora_vista; hora_entrada = $base1.hora_entrada; t_in = $tEnt
                atraso_radar_s = $base1.atraso_radar_s; atraso_entrada_s = $base1.atraso_entrada_s; usd = $usd; sol_in = $solIn
                tokens_raw = [string]$q2.outAmount; impacto_pct = $base1.impacto_pct; t_check = 0; sin_ruta_n = 0; t_sin_ruta = 0; t_ok = $tEnt; btc_15m_pct = $base1.btc_15m_pct; btc_1h_pct = $base1.btc_1h_pct
                sol_billetera = $r.sol; tok_m5_pct = ''; tok_h1_pct = ''; tok_liq_usd = ''; tok_edad_h = ''; franja = $fr.franja; franja_estado = $fr.estado }
            $cx = Contexto $r.token   # despues de entrar: no suma atraso a la entrada
            if ($cx) { $p.tok_m5_pct = $cx.m5; $p.tok_h1_pct = $cx.h1; $p.tok_liq_usd = $cx.liq; $p.tok_edad_h = $cx.edad }
            Tray $id 0 0
            $est.abiertas = @($est.abiertas) + $p
            "{0}  COMPRA {1,-12} {2:0.00} $ de {3}...  atraso {4} s (radar {5} s)  impacto {6}%" -f (Get-Date).ToString('h:mm:ss tt', $inv), $r.nombre, $usd, $r.token.Substring(0, 6), $base1.atraso_entrada_s, $base1.atraso_radar_s, $base1.impacto_pct
        }
    }
    # Salidas (15/12, ver VIGILANCIA arriba): una posicion por vuelta. Si a una trabada le toca su reintento (1 cada -TrabadaMin min), va
    # ella; todo lo demas es para las vivas, la que hace mas que no se mira primero. El credito reparte las cotizaciones parejas y deja 8 por minuto para entrar.
    $ahora = AhoraS; $topeCotiz = $MaxCotizMin - 8   # 16/12: se llamaba $tope y pisaba $Tope (los $4 por copia): PowerShell no distingue mayusculas
    $cred = [Math]::Min(2.0, $cred + ($ahora - $tCred) * $topeCotiz / 60.0); $tCred = $ahora
    foreach ($x in $est.abiertas) { if ([int]$x.sin_ruta_n -lt 3) { $e = $ahora - [Math]::Max([double]$x.t_ok, $tIni); if ($e -gt $salud.maxEspera) { $salud.maxEspera = $e } } }
    Vaciar
    if (@($est.abiertas).Count -and $cred -ge 1 -and $cotiz.Count -lt $topeCotiz) {
        $p = @($est.abiertas | Where-Object { [int]$_.sin_ruta_n -ge 3 -and $ahora - [double]$_.t_check -ge $TrabadaMin * 60 } | Sort-Object { [double]$_.t_check })[0]
        if (-not $p) { $p = @($est.abiertas | Where-Object { [int]$_.sin_ruta_n -lt 3 -and $ahora - [double]$_.t_check -ge $CadaPos } | Sort-Object { [double]$_.t_check })[0] }
        if ($p) {
            $p.t_check = $ahora; $cred -= 1; $motivo = $null; $vieja = $ahora - [double]$p.t_in -ge $MaxHoras * 3600
            $q = Cotizar $p.token $WSOL $p.tokens_raw 3000
            if ($q) {
                $p.sin_ruta_n = 0; $p.t_sin_ruta = 0; $p.t_ok = AhoraS
                $pct = 100 * (([double]$q.outAmount / 1e9 - 2 * $RedSol) / [double]$p.sol_in - 1); Tray $p.id ($ahora - [double]$p.t_in) $pct
                if ($vieja) { $motivo = 'tiempo' } elseif ($pct -le -$StopLoss) { $motivo = 'stop_loss' } elseif ($pct -ge $TakeProfit) { $motivo = 'take_profit' }
            } elseif ($ultErr -eq 'sin_ruta') {
                if ([int]$p.sin_ruta_n -eq 0) { $p.t_sin_ruta = $ahora }
                $p.sin_ruta_n = [int]$p.sin_ruta_n + 1
                if ($p.sin_ruta_n -eq 3) { "{0}  TRABADA {1} {2}...: Jupiter no le encuentra ruta; se reintenta cada {3} min" -f (Get-Date).ToString('h:mm:ss tt', $inv), $p.nombre, $p.token.Substring(0, 6), $TrabadaMin }
                if ($vieja -and $p.sin_ruta_n -ge $MinIntentos -and $ahora - [double]$p.t_sin_ruta -ge $MinSinRutaMin * 60) { $motivo = 'sin_ruta' }
            }
            if ($motivo -and (Cerrar $p $motivo $ahora $q)) { $est.abiertas = @($est.abiertas | Where-Object { $_.id -ne $p.id }); Guardar }
        }
    }
    if ($ahora - $tSalud -ge $SaludMin * 60) {
        $tr = @($est.abiertas | Where-Object { [int]$_.sin_ruta_n -ge 3 }).Count; $vi = @($est.abiertas).Count - $tr
        $ls = "{0},{1},{2},{3},{4},{5},{6},{7},{8},{9:0.0}" -f (Hora $ahora), $vi, $tr, $salud.maxMin, $salud.ok, $salud.sin_ruta, $salud.e429, $salud.otro, $salud.local, $salud.maxEspera
        try { Add-Content $fSalud $ls -Encoding Ascii } catch {}
        "  salud: $ls"
        foreach ($k in @($salud.Keys)) { $salud[$k] = 0 }; $tSalud = $ahora
    }
    if (((Get-Date) - $ultGuardar).TotalSeconds -ge 30) { Guardar; $ultGuardar = Get-Date }
    $resto = 1000 - ((Get-Date) - $t0).TotalMilliseconds; if ($resto -gt 0) { Start-Sleep -Milliseconds ([int]$resto) }
}
Guardar
$en = ($est.abiertas | ForEach-Object { [double]$_.usd } | Measure-Object -Sum).Sum
"Fin. Banca libre {0:0.00} $ + {1:0.00} $ en {2} abiertas (a costo)." -f $est.libre, $en, @($est.abiertas).Count
