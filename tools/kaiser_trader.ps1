# kaiser_trader.ps1 - KAISER TRADER PROPIO (8/12, OK de Zalo). Plata de MENTIRA: nunca billetera, nunca firma, nunca manda
# una orden. Kaiser decide SOLO que comprar y cuando vender, con 5 estrategias en paralelo, cada una con su banca de $40:
#   A momentum   par de 30-120 min, liq >= $10k, ARRANCA (+3 a +15 % en 5 min, h1 <= +100 %) con mas compras que ventas y volumen en aumento
#   B narrativa  token del radar de narrativa con liq >= $5k, subiendo en 5 min y con mas compras que ventas
#   C consenso   2+ billeteras de las que seguimos compraron el mismo token en 30 min
#   D rebote     par de 2 h+, liq >= $20k, cayo 30 %+ en 1 h y vuelve a tener compras (sube en 5 min)
#   F graduado   (9/12) token de pump.fun que se GRADUO a PumpSwap hace <= 30 min (ya tiene liquidez real), con compras >= ventas
#   G sobrevive  (9/12) token de 1-7 dias que sigue vivo: liq >= $30k, vol 24 h >= $100k, sube en 6 h, 1 h y 5 min, mas compras que ventas en 1 h
#   H billetera  (9/12) una billetera de la lista compro 3+ SOL en los ultimos 3 min Y el token esta en ARRANQUE (+3 a +15 % en 5 min)
#   I spring     (9/12, idea de los TikToks) token de 1-7 dias que arma un RANGO, rompe el piso y vuelve a entrar rapido (spring
#                de Wyckoff, velas de 5 min de GeckoTerminal). Stop propio bajo la mecha que rompio.
#   J rebote+zona (9/12) la senal de D, pero solo si en la zona aparecen compradores: mecha larga abajo o velas rojas que se achican
#   K FVG        (18/12, pedido de Z) token de 24 h+ con liq >= $30k: hueco alcista en velas de 5 min y PRIMER regreso al borde de arriba
#                dentro de 4 h. Stop bajo el hueco (8 a 35 %), objetivo 2 x stop, maximo 12 h. Reglas y prueba: kaiser_fvg.ps1, prueba_fvg.ps1
#   E comparacion (no es una estrategia) token al AZAR del mismo universo (liq >= $5k), ~1 cada 2 h (18/12; antes 30 min), siempre $4 aunque no tenga banca: para saber si las senales le ganan a la suerte
#   parejas      (18/12) cada compra de una estrategia abre a la vez un token al azar de la misma liquidez y edad, con la misma salida:
#                trader_parejas.csv, aparte, sin banca. Reglas del juicio: kaiser_parejas.ps1
# Antes de comprar: RugCheck (sin mint/freeze, sin riesgos «danger», top 10 <= 30 %). Compra $4 con cotizacion REAL de
# Jupiter al momento de la senal (atraso medido) y vende con cotizaciones reales de venta (TP/SL/tiempo por estrategia).
# Universo: tokens recientes de DexScreener (perfiles y boosts), los del radar de narrativa y los que compran las billeteras.
# Registro: trader.csv (una fila por trade cerrado) y trader_estado.json (bancas y abiertas). Resumen: kaiser_trader_resumen.ps1
param([int]$MaxMinutos = 60, [string]$Carpeta = '', [double]$Banca = 40, [double]$Tope = 4, [int]$MaxCotizMin = 48, [switch]$UsarFranjas,
    [int]$CadaPos = 10, [double]$RedSol = 0.0005)
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$base = Split-Path $PSScriptRoot -Parent
$reg = if ($Carpeta) { $Carpeta } else { Join-Path $base 'registros' }
$fOut = Join-Path $reg 'trader.csv'; $fEst = Join-Path $reg 'trader_estado.json'
$fRadar = Join-Path $reg 'kaiser_radar.csv'; $fNarr = Join-Path $reg 'narrativa_seguimiento.json'
$WSOL = 'So11111111111111111111111111111111111111112'
$REGLAS = @{ A = @{ tp = 50; sl = 30; h = 6; tr = 0 }; B = @{ tp = 50; sl = 30; h = 6; tr = 0 }; C = @{ tp = 50; sl = 30; h = 24; tr = 0 }; D = @{ tp = 30; sl = 20; h = 6; tr = 0 }; E = @{ tp = 50; sl = 30; h = 6; tr = 0 }
    F = @{ tp = 50; sl = 25; h = 2; tr = 15 }; G = @{ tp = 40; sl = 20; h = 24; tr = 15 }; H = @{ tp = 50; sl = 30; h = 6; tr = 15 }
    I = @{ tp = 40; sl = 20; h = 12; tr = 15 }; J = @{ tp = 30; sl = 20; h = 6; tr = 0 }
    K = @{ tp = 40; sl = 20; h = 12; tr = 0 } }   # K: tp y sl de cada operacion salen del hueco (tp_pos, sl_pos)
# tr = TRAILING (9/12): cuando ya gano +20 %, vende si cae tr puntos desde el pico (0 = apagado).
# 9/12: MOTOR QUE APRENDE SOLO (kaiser_trader_evolucion.ps1, 1 vez por semana): retira las que pierden contra el azar y crea
# variantes de la mejor (otro tp/sl/h/tr). Las variantes (ej. «G1») entran con la misma senal que su base y tienen su banca.
. (Join-Path $PSScriptRoot 'kaiser_fvg.ps1')
$fVar = Join-Path $reg 'trader_variantes.json'
. (Join-Path $PSScriptRoot 'kaiser_correcciones.ps1')
try { CorregirViejas $reg | Out-Host } catch { "  correcciones: error (sigo) $($_.Exception.Message)" | Out-Host }
& (Join-Path $PSScriptRoot 'kaiser_trader_evolucion.ps1') -Carpeta $reg | Out-Host
# 16/12: AUTONOMIA en sombra: decide sola que estrategia + salida queda ACTIVA (trader_activa.json). Si falla, el trader sigue igual.
try { & (Join-Path $PSScriptRoot 'kaiser_trader_activa.ps1') -Carpeta $reg | Out-Host } catch { "  autonomia: error (sigo) $($_.Exception.Message)" | Out-Host }
$VAR = @(); $RETIRADAS = @()
if (Test-Path $fVar) { $jv = Get-Content $fVar -Raw | ConvertFrom-Json; $RETIRADAS = @($jv.retiradas | Where-Object { $_ })
    foreach ($v in @($jv.variantes | Where-Object { $_ })) { $REGLAS[$v.id] = @{ tp = [double]$v.tp; sl = [double]$v.sl; h = [double]$v.h; tr = [double]$v.tr }; if ($v.activa) { $VAR += $v } } }
$fTray = Join-Path $reg 'trader_trayecto.csv'; if (-not (Test-Path $fTray)) { Add-Content $fTray 'id,seg,pct' -Encoding UTF8 }
$fSom = Join-Path $reg 'trader_sombra_1r.csv'; if (-not (Test-Path $fSom)) { Add-Content $fSom 'id,estrategia,hora_entrada,hora_salida,motivo,real_pct,sombra_pct,sombra_cerro,completa' -Encoding UTF8 }   # 23/12: stop que persigue a 1R, SOLO anotado (no vende)
$CAB = 'estrategia,token,simbolo,motivo_entrada,hora_senal,hora_entrada,atraso_s,usd,sol_in,impacto_pct,liq_usd,edad_h,hora_salida,motivo,sol_out,resultado_usd,resultado_pct,sol_usd,banca_libre,franja,franja_estado,id,pico_pct'
if (-not (Test-Path $fOut)) { Add-Content $fOut $CAB -Encoding UTF8 }
else { $lin = [IO.File]::ReadAllLines($fOut); if ($lin.Count -and $lin[0].Trim([char]0xFEFF) -ne $CAB) { $lin[0] = $CAB; [IO.File]::WriteAllLines($fOut, $lin, [Text.UTF8Encoding]::new($false)) } }
# 9/12: la HORA como variable (kaiser_franjas.ps1), por estrategia. Sombra: cada compra anota franja y estado; con
# -UsarFranjas (apagado) compra a la mitad en las franjas malas de esa estrategia.
. (Join-Path $PSScriptRoot 'kaiser_franjas.ps1')
$tabsF = @{}; $tTabsF = 0
function EstadoFranja([string]$e) {
    if ((AhoraS) - $script:tTabsF -gt 3600) { $todo = @(LeerCsv $fOut); $script:tabsF = @{}; foreach ($k in @($REGLAS.Keys)) { $script:tabsF[$k] = TablaFranjas @($todo | Where-Object estrategia -eq $k) 'hora_entrada' 'resultado_usd' }; $script:tTabsF = AhoraS }
    $k = Franja (Get-Date); @{ franja = $k; estado = $script:tabsF[$e][$k].estado } }
$H = @{ 'User-Agent' = 'kaiser-trader' }
function AhoraS { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0 }
function Hora([double]$s) { [DateTimeOffset]::FromUnixTimeMilliseconds([int64]($s * 1000)).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss', $inv) }
function Unix([string]$h) { [DateTimeOffset]::new([datetime]::ParseExact($h, 'yyyy-MM-dd HH:mm:ss', $inv)).ToUnixTimeSeconds() }
function Limpio($x) { if ($x -is [double] -or $x -is [decimal]) { [Math]::Round([double]$x, 6).ToString($inv) } else { "$x" -replace '[,\r\n]', ' ' } }
# --- cotizaciones Jupiter con limite ---
$cotiz = [Collections.Generic.Queue[double]]::new()
# 19/12: 48 por minuto entre cotizaciones y precios en lote (antes 40). Medido: 50 por minuto sin un solo rechazo. -Urgente (venta vencida): hasta 4 mas
$saludT = @{ max_por_min = 0; limite = 0; fallas = 0; fallas_venta = 0; max_s_sin_mirar = 0.0 }
function Cotizar([string]$in, [string]$out, [string]$monto, [int]$bps, [switch]$Urgente) {
    $t = AhoraS; while ($cotiz.Count -and $cotiz.Peek() -lt $t - 60) { [void]$cotiz.Dequeue() }
    if ($cotiz.Count -ge $MaxCotizMin + $(if ($Urgente) { 4 } else { 0 })) { $saludT.limite++; return $null }
    $cotiz.Enqueue($t); $saludT.max_por_min = [Math]::Max($saludT.max_por_min, $cotiz.Count)
    try { $q = Invoke-RestMethod "https://lite-api.jup.ag/swap/v1/quote?inputMint=$in&outputMint=$out&amount=$monto&slippageBps=$bps" -TimeoutSec 8 -Headers $H; if ($q.outAmount) { return $q } } catch {}
    $saludT.fallas++; $null
}
# --- 19/12: PRECIO EN LOTE (Jupiter price v3): 1 pedido cada 6 s mira TODAS las posiciones. Solo sirve para saber si hace falta cotizar:
# toda venta se decide con una cotizacion real. Medido contra cotizaciones: diferencia mediana 0.04 puntos, 90 % bajo 1.5, maximo 5.4.
$pxLote = @{}; $tPx = 0; $tPxOk = 0; $tArranque = AhoraS
function Poner($ob, [string]$k, $v) { $ob | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force }
function PreciosLote($pos) {
    $t = AhoraS; if ($t - $script:tPx -lt 6) { return }; $script:tPx = $t
    while ($cotiz.Count -and $cotiz.Peek() -lt $t - 60) { [void]$cotiz.Dequeue() }; $cotiz.Enqueue($t)
    try { $ids = @($pos | ForEach-Object { $_.token } | Select-Object -Unique | Select-Object -First 49) + $WSOL
        $r = Invoke-RestMethod ("https://lite-api.jup.ag/price/v3?ids=" + ($ids -join ',')) -TimeoutSec 6 -Headers $H; $ps = [double]$r.$WSOL.usdPrice
        if ($ps -gt 0) { $n = @{}; foreach ($m in $ids) { if ($r.$m.usdPrice) { $n[$m] = [double]$r.$m.usdPrice / $ps } }; $script:pxLote = $n; $script:tPxOk = $t } } catch {} }
function LejosDeVender($x, [double]$slx, [double]$tpx, [double]$trx, [double]$ahora) {   # $true = no hace falta gastar una cotizacion ahora
    if (-not $x.q_t -or $ahora - [double]$x.q_t -ge 90 -or $ahora - $tPxOk -gt 15 -or -not $pxLote[$x.token] -or -not [double]$x.q_px) { return $false }
    $ac = (100 + [double]$x.q_pct) * $pxLote[$x.token] / [double]$x.q_px - 100
    if ([Math]::Abs($ac - [double]$x.q_pct) -ge 2) { return $false }
    if ($trx -gt 0 -and [Math]::Max([double]$x.pico, $ac) -ge 20 -and $ac -le [double]$x.pico - $trx + [Math]::Min(5, $trx / 2)) { return $false }   # cerca del trailing
    $ac -gt -$slx + [Math]::Min(8, $slx / 2) -and $ac -lt $tpx - [Math]::Min(8, $tpx / 2) }
function SoloRutina($x, [double]$slx, [double]$tpx, [double]$trx, [double]$ahora) {   # vencio el repaso de 90 s pero el precio en lote dice que esta lejos
    if (-not $x.q_t -or $ahora - [double]$x.q_t -ge 150) { return $false }
    $g = $x.q_t; Poner $x "q_t" $ahora; $r = LejosDeVender $x $slx $tpx $trx $ahora; Poner $x "q_t" $g; $r }
# salud cada 15 min: cuantos pedidos, cuantas veces falto cupo y cuanto fue lo maximo sin una cotizacion real de una posicion
$fSaludT = Join-Path $reg 'trader_salud.csv'; $tSaludT = AhoraS
if (-not (Test-Path $fSaludT)) { Add-Content $fSaludT 'hora,abiertas,parejas,max_pedidos_por_min,veces_sin_cupo,fallas,fallas_al_vencer,max_s_sin_mirar' -Encoding UTF8 }
function SaludTrader {
    $script:tSaludT = AhoraS; $s = $saludT
    try { Add-Content $fSaludT ("{0},{1},{2},{3},{4},{5},{6},{7:0}" -f (Hora (AhoraS)), @($est.abiertas).Count, @($est.parejas).Count, $s.max_por_min, $s.limite, $s.fallas, $s.fallas_venta, $s.max_s_sin_mirar) -Encoding UTF8 } catch {}
    foreach ($k in @($s.Keys)) { $s[$k] = 0 } }
$solUsd = 0; $tSol = 0
function SolUsd { if ((AhoraS) - $script:tSol -gt 60 -or -not $script:solUsd) { try { $script:solUsd = [double](Invoke-RestMethod 'https://api.exchange.coinbase.com/products/SOL-USD/ticker' -Headers $H -TimeoutSec 8).price; $script:tSol = AhoraS } catch {} }; $script:solUsd }
# --- RugCheck con cache ---
$rc = @{}
function Seguro([string]$m) {
    if ($rc.ContainsKey($m) -and (AhoraS) - $rc[$m].t -lt 1800) { return $rc[$m].ok }
    $ok = $false
    try {
        $r = Invoke-RestMethod "https://api.rugcheck.xyz/v1/tokens/$m/report" -TimeoutSec 15 -Headers $H
        $pools = @($r.markets | ForEach-Object { $_.pubkey }) + @($r.knownAccounts.PSObject.Properties.Name)
        $top = (@($r.topHolders | Where-Object { $_.owner -notin $pools -and $_.address -notin $pools } | Select-Object -First 10) | Measure-Object pct -Sum).Sum
        $ok = (-not $r.mintAuthority) -and (-not $r.freezeAuthority) -and (-not @($r.risks | Where-Object { $_.level -eq 'danger' }).Count) -and ($top -le 30)
    } catch { $ok = $false }
    $rc[$m] = @{ t = (AhoraS); ok = $ok }; $ok
}
# --- estado ---
$est = @{ bancas = @{}; abiertas = @(); vistos = @{}; parejas = @() }
foreach ($k in $REGLAS.Keys) { $est.bancas[$k] = $Banca }
if (Test-Path $fEst) {
    $j = Get-Content $fEst -Raw | ConvertFrom-Json
    foreach ($p in $j.bancas.PSObject.Properties) { $est.bancas[$p.Name] = [double]$p.Value }
    $est.abiertas = @($j.abiertas | ForEach-Object { $_ } | Where-Object { $_ })
    foreach ($x in $est.abiertas) { foreach ($kv in @{ id = "{0}-{1}" -f $x.estrategia, [int64][double]$x.t_in; pico = 0.0; t_tray = 0; p_tray = -999; sl_pos = 0; tp_pos = 0 }.GetEnumerator()) { if (-not $x.PSObject.Properties[$kv.Key]) { $x | Add-Member -NotePropertyName $kv.Key -NotePropertyValue $kv.Value } } }
    $est.parejas = @($j.parejas | ForEach-Object { $_ } | Where-Object { $_ })
    if ($j.vistos) { foreach ($p in $j.vistos.PSObject.Properties) { $est.vistos[$p.Name] = [double]$p.Value } }
}
# 9/12: la banca se rehace con el libro (trader.csv + abiertas). Antes se perdian posiciones entre corridas y la banca quedaba corrida.
$libro = @(Import-Csv $fOut)
# 9/12: FRENOS por estrategia (no el control E): 3 perdidas seguidas = pausa 6 h; tope por dia (hora LA): 12 compras o -$8 de perdida
function DiaLA([double]$s) { [TimeZoneInfo]::ConvertTime([DateTimeOffset]::FromUnixTimeMilliseconds([int64]($s * 1000)), [TimeZoneInfo]::FindSystemTimeZoneById($(if ($IsLinux) { 'America/Los_Angeles' } else { 'Pacific Standard Time' }))).ToString('yyyy-MM-dd') }
function SegLocal([string]$h) { [DateTimeOffset]::new([datetime]::ParseExact($h, 'yyyy-MM-dd HH:mm:ss', $inv)).ToUnixTimeMilliseconds() / 1000.0 }
$cierres = @{}; foreach ($k in @($REGLAS.Keys)) { $cierres[$k] = [Collections.ArrayList]::new() }
foreach ($x in $libro) { if ($cierres.ContainsKey($x.estrategia)) { [void]$cierres[$x.estrategia].Add(@{ t = (SegLocal $x.hora_salida); r = [double]::Parse($x.resultado_usd, $inv); dia = (DiaLA (SegLocal $x.hora_salida)); diaIn = (DiaLA (SegLocal $x.hora_entrada)) }) } }
$frenoAviso = @{}
function Frenado([string]$e) {
    if ($e -eq 'E') { return $false }
    $c = @($cierres[$e]); $ahora = AhoraS
    if ($c.Count -ge 3 -and @($c[-3..-1] | Where-Object { $_.r -lt 0 }).Count -eq 3 -and $ahora - $c[-1].t -lt 6 * 3600) { $why = '3 perdidas seguidas (pausa 6 h)' }
    else {
        $hoy = DiaLA $ahora
        $nHoy = @($c | Where-Object { $_.diaIn -eq $hoy }).Count + @($est.abiertas | Where-Object { $_.estrategia -eq $e -and (DiaLA ([double]$_.t_in)) -eq $hoy }).Count
        $pHoy = ($c | Where-Object { $_.dia -eq $hoy } | ForEach-Object { $_.r } | Measure-Object -Sum).Sum
        if ($nHoy -ge 12) { $why = 'tope de 12 compras hoy' } elseif ($pHoy -le -8) { $why = 'tope de perdida del dia (-$8)' } else { return $false }
    }
    if ($frenoAviso[$e] -ne $why) { $frenoAviso[$e] = $why; "{0}  [{1}] FRENADA: {2}" -f (Get-Date).ToString('h:mm:ss tt', $inv), $e, $why | Out-Host }
    $true
}
foreach ($k in @($REGLAS.Keys)) {
    $cer = ($libro | Where-Object estrategia -eq $k | ForEach-Object { [double]::Parse($_.resultado_usd, $inv) } | Measure-Object -Sum).Sum
    $abi = (@($est.abiertas | Where-Object estrategia -eq $k) | ForEach-Object { [double]$_.usd + 0.05 } | Measure-Object -Sum).Sum
    $esp = $Banca + [double]$cer - [double]$abi
    if ([Math]::Abs($esp - $est.bancas[$k]) -gt 0.5) { "  banca {0}: guardada {1:0.00} $ -> segun el libro {2:0.00} $" -f $k, $est.bancas[$k], $esp }
    $est.bancas[$k] = $esp
}
function Guardar { $est | ConvertTo-Json -Depth 5 | Set-Content $fEst -Encoding UTF8 }
# --- universo ---
function Universo {
    $u = @{}   # mint -> origen
    foreach ($url in 'https://api.dexscreener.com/token-profiles/latest/v1', 'https://api.dexscreener.com/token-boosts/latest/v1', 'https://api.dexscreener.com/token-boosts/top/v1') {
        try { foreach ($x in (Invoke-RestMethod $url -Headers $H -TimeoutSec 15 | ForEach-Object { $_ })) { if ($x.chainId -eq 'solana' -and $x.tokenAddress) { $u[$x.tokenAddress] = 'dex' } } } catch {}
    }
    if (Test-Path $fNarr) { try { foreach ($p in (Get-Content $fNarr -Raw | ConvertFrom-Json).PSObject.Properties) { $u[$p.Name] = 'narrativa' } } catch {} }
    # 9/12: pares de PumpSwap activos (graduados recientes y sobrevivientes de dias) y lo que compraron las billeteras en 2 h
    foreach ($q in 'pumpswap', 'pump') { try { foreach ($x in @((Invoke-RestMethod "https://api.dexscreener.com/latest/dex/search?q=$q" -Headers $H -TimeoutSec 15).pairs)) { if ($x.chainId -eq 'solana' -and -not $u.ContainsKey($x.baseToken.address)) { $u[$x.baseToken.address] = 'busqueda' } } } catch {} }
    foreach ($k in $script:radar.recientes.Keys) { if (-not $u.ContainsKey($k)) { $u[$k] = 'radar' } }
    $u
}
$radar = @{ recientes = @{}; grandes = @{} }
function Consenso {   # mint -> billeteras distintas que compraron en 30 min. Tambien llena $radar: compras de 2 h y las de 3+ SOL en 3 min
    $r = @{}; $script:radar = @{ recientes = @{}; grandes = @{} }
    try { $fs = [IO.FileStream]::new($fRadar, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $l = @($sr.ReadToEnd() -split "`r?`n" | Where-Object { $_ }); $sr.Close() } catch { return $r }
    if ($l.Count -lt 2) { return $r }
    $t0 = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - 1800; $w = @{}
    foreach ($x in $l[([Math]::Max(1, $l.Count - 1500))..($l.Count - 1)]) {
        $v = $x -split ','; if ($v.Count -lt 11 -or $v[5] -ne 'COMPRA') { continue }
        try { $tx = Unix $v[1] } catch { continue }
        if ($tx -ge $t0 - 5400) { $script:radar.recientes[$v[6]] = 1 }
        $sv = 0.0; if ([double]::TryParse($v[7], [Globalization.NumberStyles]::Float, $inv, [ref]$sv) -and $sv -ge 3 -and $tx -ge $t0 + 1620) { $script:radar.grandes[$v[6]] = [Math]::Max($sv, [double]$script:radar.grandes[$v[6]]) }
        if ($tx -lt $t0) { continue }
        if (-not $w[$v[6]]) { $w[$v[6]] = @{} }; $w[$v[6]][$v[4]] = 1
    }
    foreach ($k in $w.Keys) { $r[$k] = $w[$k].Count }
    $r
}
function Pares([string[]]$mints) {
    $r = @{}
    for ($i = 0; $i -lt $mints.Count; $i += 30) {
        $lote = $mints[$i..([Math]::Min($i + 29, $mints.Count - 1))] -join ','
        try { $ps = Invoke-RestMethod "https://api.dexscreener.com/tokens/v1/solana/$lote" -Headers $H -TimeoutSec 15 } catch { continue }
        foreach ($p in ($ps | ForEach-Object { $_ })) {
            $m = $p.baseToken.address; if (-not $p.priceUsd -or $p.quoteToken.address -ne $WSOL) { continue }
            $liq = if ($p.liquidity) { [double]$p.liquidity.usd } else { 0 }
            if (-not $r.ContainsKey($m) -or $liq -gt $r[$m].liq) {
                $r[$m] = [pscustomobject]@{ usd = [double]$p.priceUsd; simbolo = $p.baseToken.symbol; liq = $liq; dex = $p.dexId; pool = $p.pairAddress; h6 = [double]$p.priceChange.h6; vh24 = [double]$p.volume.h24
                    bh1 = [int]$p.txns.h1.buys; sh1 = [int]$p.txns.h1.sells
                    edad_h = $(if ($p.pairCreatedAt) { ((AhoraS) * 1000 - [double]$p.pairCreatedAt) / 3600000 } else { 999 })
                    m5 = [double]$p.priceChange.m5; h1 = [double]$p.priceChange.h1
                    b5 = [int]$p.txns.m5.buys; s5 = [int]$p.txns.m5.sells; v5 = [double]$p.volume.m5; vh1 = [double]$p.volume.h1 }
            }
        }
        Start-Sleep -Milliseconds 250
    }
    $r
}
# --- 9/12: FILTRO DE NOTICIAS: no abrir (salvo el control E) de 30 min antes a 30 min despues de un evento de contexto_btc.txt ---
$fCtx = Join-Path $base 'contexto_btc.txt'
function Noticia { if (-not (Test-Path $fCtx)) { return '' }
    $tl = [TimeZoneInfo]::ConvertTime((Get-Date), [TimeZoneInfo]::FindSystemTimeZoneById($(if ($IsLinux) { 'America/Los_Angeles' } else { 'Pacific Standard Time' })))
    foreach ($l in (Get-Content $fCtx -Encoding UTF8)) { if ($l -match '^\s*(\d{4}-\d{2}-\d{2} \d{2}:\d{2})\s*\|\s*(.+)$') {
        $dm = ($tl - [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm', $inv)).TotalMinutes; if ($dm -ge -30 -and $dm -le 30) { return $Matches[2].Trim() } } }
    '' }
# --- 9/12: VELAS de 5 min (GeckoTerminal, publico, sin clave), con cache de 10 min y tope de 20 pedidos por minuto ---
$velasC = @{}; $velasQ = [Collections.Generic.Queue[double]]::new()
function Velas([string]$pool) {   # devuelve velas viejas -> nuevas: @{ o; h; l; c }
    if ($velasC.ContainsKey($pool) -and (AhoraS) - $velasC[$pool].t -lt 600) { return $velasC[$pool].v }
    $t = AhoraS; while ($velasQ.Count -and $velasQ.Peek() -lt $t - 60) { [void]$velasQ.Dequeue() }; if ($velasQ.Count -ge 20) { return $null }; $velasQ.Enqueue($t)
    $v = $null; try { $r = Invoke-RestMethod "https://api.geckoterminal.com/api/v2/networks/solana/pools/$pool/ohlcv/minute?aggregate=5&limit=70" -Headers $H -TimeoutSec 10
        $v = @($r.data.attributes.ohlcv_list | Sort-Object { $_[0] } | ForEach-Object { @{ t = [double]$_[0]; cerrada = ([double]$_[0] + 300 -le $t); o = [double]$_[1]; h = [double]$_[2]; l = [double]$_[3]; c = [double]$_[4] } }) } catch {}
    $velasC[$pool] = @{ t = $t; v = $v }; $v }
function Spring($v) {   # rango de las velas -48..-7; en las ultimas 6 una mecha rompe el piso 2 %+ y la ultima vela cierra verde DENTRO del rango
    if (-not $v -or $v.Count -lt 30) { return $null }; if ($v.Count -gt 48) { $v = $v[-48..-1] }   # 18/12: ahora se piden 70 (por K); I sigue mirando 48
    $rg = $v[0..($v.Count - 7)]; $piso = ($rg | ForEach-Object { $_.l } | Measure-Object -Minimum).Minimum; $techo = ($rg | ForEach-Object { $_.h } | Measure-Object -Maximum).Maximum
    if ($piso -le 0 -or ($techo - $piso) / $piso -gt 0.6) { return $null }
    $ult = $v[($v.Count - 6)..($v.Count - 1)]; $mecha = ($ult | ForEach-Object { $_.l } | Measure-Object -Minimum).Minimum; $z = $v[-1]
    if ($mecha -lt 0.98 * $piso -and $z.c -gt $piso -and $z.c -gt $z.o -and $z.c -lt $techo) { return @{ piso = $piso; mecha = $mecha; sl = [Math]::Min(35, [Math]::Max(8, 100 * ($z.c - $mecha) / $z.c + 3)) } }
    $null }
function ZonaCompradores($v) {   # mecha de abajo >= 2x el cuerpo en la ultima vela, o 3 velas rojas que se achican
    if (-not $v -or $v.Count -lt 3) { return $false }; $a = $v[-3]; $b = $v[-2]; $z = $v[-1]
    $cuerpo = [Math]::Abs($z.c - $z.o); $mAbajo = [Math]::Min($z.o, $z.c) - $z.l
    if ($mAbajo -ge 2 * $cuerpo -and $mAbajo -gt 0) { return $true }
    ($a.c -lt $a.o -and $b.c -lt $b.o -and $z.c -le $z.o -and ($a.o - $a.c) -gt ($b.o - $b.c) -and ($b.o - $b.c) -gt ($z.o - $z.c)) }
# 18/12: K usa las mismas velas con cupo propio: 3 pedidos nuevos por minuto (GeckoTerminal corta rapido) y solo si I y J dejan lugar.
# Si un pedido de K falla no se guarda el vacio, para no dejar a I o J sin velas de ese token.
$velasKQ = [Collections.Generic.Queue[double]]::new()
function VelasK([string]$pool) {
    $t = AhoraS; while ($velasQ.Count -and $velasQ.Peek() -lt $t - 60) { [void]$velasQ.Dequeue() }
    $hay = $velasC.ContainsKey($pool) -and $t - $velasC[$pool].t -lt 600
    if ($hay) { return $velasC[$pool].v }
    while ($velasKQ.Count -and $velasKQ.Peek() -lt $t - 60) { [void]$velasKQ.Dequeue() }
    if ($velasQ.Count -ge 14 -or $velasKQ.Count -ge 3) { return $null }
    $velasKQ.Enqueue($t); $v = Velas $pool
    if (-not $v) { $velasC.Remove($pool) }; $v }
$fvgUsado = @{}
function BuscarFVG([string]$m, $p) {   # primer regreso a un hueco: cada hueco se usa una sola vez, se haya podido comprar o no
    $vel = @(VelasK $p.pool); if ($vel.Count -lt 17) { return }
    $rel = $p.usd / $vel[-1].c; if ($rel -gt 3 -or $rel -lt 0.33) { return }   # velas de la otra moneda del par: no sirven
    foreach ($hu in @(HuecosFVG $vel (AhoraS) | Sort-Object arriba -Descending)) {
        $cl = "$m|$($hu.t)"; if ($fvgUsado[$cl]) { continue }
        if (TocaFVG $hu $p.usd) { $fvgUsado[$cl] = 1
            $script:slPos = StopFVG $hu $p.usd; $script:tpPos = 2 * $script:slPos
            Senal 'K' $m $p ("FVG {0:0.0}% de alto hace {1:0} min; stop {2}% objetivo {3}%" -f (100 * ($hu.arriba - $hu.abajo) / $hu.abajo), (((AhoraS) - $hu.t - 300) / 60), $script:slPos, $script:tpPos)
            $script:slPos = 0; $script:tpPos = 0; return }
        if ($p.usd -le $hu.abajo -or (-not $vel[-1].cerrada -and $vel[-1].t -gt $hu.t -and $vel[-1].l -le $hu.arriba)) { $fvgUsado[$cl] = 1 } } }   # lo atraveso, o volvio entre 2 miradas
$slPos = 0; $tpPos = 0; $avisoNoticia = ''
function Senal([string]$b, [string]$m, $p, [string]$por) {   # 9/12: la senal de una base abre la base y sus variantes activas (no las retiradas)
    $nt = Noticia; if ($nt) { if ($script:avisoNoticia -ne $nt) { $script:avisoNoticia = $nt; "{0}  NOTICIAS: no se abre nada hasta 30 min despues de «{1}»" -f (Get-Date).ToString('h:mm:ss tt', $inv), $nt | Out-Host }; return }
    foreach ($id in @($b) + @($VAR | Where-Object { $_.base -eq $b } | ForEach-Object { $_.id })) { if ($id -notin $RETIRADAS -and $REGLAS.ContainsKey($id)) { Abrir $id $m $p $por } } }
function Abrir([string]$e, [string]$m, $p, [string]$por) {
    if (-not $est.bancas.ContainsKey($e)) { $est.bancas[$e] = $Banca }; if (-not $cierres.ContainsKey($e)) { $cierres[$e] = [Collections.ArrayList]::new() }
    if (@($est.abiertas | Where-Object { $_.estrategia -eq $e -and $_.token -eq $m }).Count) { return }
    if ($est.vistos.ContainsKey("$e|$m") -and (AhoraS) - $est.vistos["$e|$m"] -lt 6 * 3600) { return }   # 9/12: no volver a entrar al mismo token en 6 h
    $tSen = AhoraS; $su = SolUsd; if (-not $su) { return }
    $usd = if ($e -eq 'E') { $Tope } else { [Math]::Min($Tope, $est.bancas[$e] - 2 * $RedSol * $su) }; if ($usd -lt 1) { return }   # E (control) mide siempre con $4, aunque su banca no alcance
    if (Frenado $e) { return }
    $fr = EstadoFranja $e; if ($UsarFranjas -and $fr.estado -eq 'mala' -and $e -ne 'E') { $usd = [Math]::Min($usd, $Tope / 2) }
    if (-not (Seguro $m)) { return }
    $lam = [string][int64]($usd / $su * 1e9)
    $q = Cotizar $WSOL $m $lam 1500; if (-not $q) { return }
    $tEnt = AhoraS; $slE = $script:slPos; $tpE = $script:tpPos
    if ($e -like 'K?*') { $slE = $slE * $REGLAS[$e].sl / $REGLAS.K.sl; $tpE = $tpE * $REGLAS[$e].tp / $REGLAS.K.tp }   # variantes de K: escalan el stop y el objetivo del hueco
    $est.bancas[$e] -= ($usd + $RedSol * $su)
    $est.abiertas = @($est.abiertas) + [pscustomobject]@{ estrategia = $e; token = $m; simbolo = $p.simbolo; motivo_entrada = $por; t_senal = $tSen; t_in = $tEnt
        atraso_s = [Math]::Round($tEnt - $tSen, 2); usd = $usd; sol_in = [double]$lam / 1e9; tokens_raw = [string]$q.outAmount
        impacto_pct = [Math]::Round(100 * [double]$q.priceImpactPct, 3); liq = $p.liq; edad_h = [Math]::Round($p.edad_h, 2); t_check = 0; franja = $fr.franja; franja_estado = $fr.estado; id = ("{0}-{1}" -f $e, [int64]$tEnt); sl_pos = $slE; tp_pos = $tpE; pico = 0.0; t_tray = 0; p_tray = -999; s_ini = 1 }
    if ($e -ne 'E') { [void]$porParejar.Add(@($est.abiertas)[-1]) }
    "{0}  [{1}] COMPRA {2,-10} {3:0.00} $  ({4})  atraso {5} s" -f (Get-Date).ToString('h:mm:ss tt', $inv), $e, $p.simbolo, $usd, $por, [Math]::Round($tEnt - $tSen, 2)
}
# --- 18/12: COMPARACION EMPAREJADA ---
$fPar = Join-Path $reg 'trader_parejas.csv'
if (-not (Test-Path $fPar)) { Add-Content $fPar 'par,estrategia,estado,token,simbolo,liq_usd,edad_h,hora_entrada,hora_salida,motivo,resultado_pct,impacto_pct,liq_estrategia,edad_estrategia' -Encoding UTF8 }
$CUPO = 30   # 19/12: posiciones abiertas en total para aceptar una pareja (antes 12). Historia de cambios: trader_parejas_cupo.csv
$fCupo = Join-Path $reg 'trader_parejas_cupo.csv'; if (-not (Test-Path $fCupo)) { Add-Content $fCupo 'fecha,cupo_viejo,cupo_nuevo' -Encoding UTF8 }
$cupoAnt = @(Import-Csv $fCupo | Select-Object -Last 1).cupo_nuevo; if (-not $cupoAnt) { $cupoAnt = 12 }; if ([int]$cupoAnt -ne $CUPO) { Add-Content $fCupo ("{0},{1},{2}" -f (Hora (AhoraS)), $cupoAnt, $CUPO) -Encoding UTF8 }
$porParejar = [Collections.ArrayList]::new()
function FranjaEdad([double]$hs) { if ($hs -le 0.5) { 0 } elseif ($hs -le 2) { 1 } elseif ($hs -le 24) { 2 } elseif ($hs -le 168) { 3 } else { 4 } }
function MismaFranja([double]$l1, [double]$e1, [double]$l2, [double]$e2) {   # liquidez entre la mitad y el doble (o las 2 en la curva, < $1k) y misma franja de edad
    (FranjaEdad $e1) -eq (FranjaEdad $e2) -and (($l1 -lt 1000 -and $l2 -lt 1000) -or ($l1 -ge 1000 -and $l2 -ge $l1 / 2 -and $l2 -le 2 * $l1)) }
function AnotarPareja($z, [string]$estado, [string]$hs, [string]$motivo, $pct) {
    $fila = @($z.par, $z.estrategia, $estado, $z.token, $z.simbolo, $z.liq, $z.edad_h, (Hora $z.t_in), $hs, $motivo, $pct, $z.impacto_pct, $z.liq_est, $z.edad_est) | ForEach-Object { Limpio $_ }
    for ($i = 0; $i -lt 5; $i++) { try { Add-Content $fPar ($fila -join ',') -Encoding UTF8; break } catch { Start-Sleep -Milliseconds 200 } } }
function AbrirPareja($x, $pares) {
    $z = [pscustomobject]@{ par = $x.id; estrategia = $x.estrategia; token = ''; simbolo = ''; liq = ''; edad_h = ''; t_in = (AhoraS); sol_in = $x.sol_in; tokens_raw = ''; impacto_pct = ''
        liq_est = $x.liq; edad_est = $x.edad_h; sl_pos = $x.sl_pos; tp_pos = $x.tp_pos; pico = 0.0; t_check = 0; t_tray = 0; p_tray = -999 }
    if (@($est.abiertas).Count + @($est.parejas).Count -ge $CUPO) { AnotarPareja $z 'sin_cupo' '' '' ''; return }   # las cotizaciones son un cupo compartido
    $otros = @($est.abiertas | Where-Object { $_.estrategia -eq $x.estrategia }) + @($est.parejas | Where-Object { $_.estrategia -eq $x.estrategia }) | ForEach-Object { $_.token }
    $cand = @($pares.Keys | Where-Object { $_ -notin $otros -and -not $est.vistos.ContainsKey("$($x.estrategia)|$_") -and (MismaFranja $x.liq $x.edad_h $pares[$_].liq $pares[$_].edad_h) } | Sort-Object { $rnd.Next() } | Select-Object -First 3)
    foreach ($m in $cand) {
        if (-not (Seguro $m)) { continue }
        $q = Cotizar $WSOL $m ([string][int64]([double]$x.sol_in * 1e9)) 1500; if (-not $q) { continue }
        $z.token = $m; $z.simbolo = $pares[$m].simbolo; $z.liq = $pares[$m].liq; $z.edad_h = [Math]::Round($pares[$m].edad_h, 2); $z.t_in = AhoraS
        $z.tokens_raw = [string]$q.outAmount; $z.impacto_pct = [Math]::Round(100 * [double]$q.priceImpactPct, 3)
        $est.parejas = @($est.parejas) + $z
        "{0}  comparacion: pareja de {1} = {2}" -f (Get-Date).ToString('h:mm:ss tt', $inv), $x.id, $z.simbolo | Out-Host
        return }
    AnotarPareja $z 'sin_pareja' '' '' '' }   # nadie seguro en la misma franja
function Cerrar($x, [string]$motivo, $q) {
    if ($x.par) {   # pareja: misma cuenta que una estrategia, sin banca
        if (-not $q -and $motivo -ne 'sin_cotizacion') { $q = Cotizar $x.token $WSOL $x.tokens_raw 3000 }
        if (-not $q -and $motivo -ne 'sin_cotizacion') { return $false }
        if (-not $q) { $vi = [double]$x.q_pct; AnotarCorreccion $reg "P|$($x.par)" 'pareja' 'nueva' (100 * ((0 - $RedSol) / [double]$x.sol_in - 1)) $vi ($vi / 100 * [double]$x.sol_in * (SolUsd)) (Hora (AhoraS)) }
        $so = if ($q) { [double]$q.outAmount / 1e9 - $RedSol } else { 0 }
        AnotarPareja $x 'cerrada' (Hora (AhoraS)) $motivo (100 * (($so - $RedSol) / [double]$x.sol_in - 1)); return $true }
    if (-not $q -and $motivo -ne 'sin_cotizacion') { $q = Cotizar $x.token $WSOL $x.tokens_raw 3000 }
    $su = SolUsd
    $solOut = if ($q) { [double]$q.outAmount / 1e9 - $RedSol } else { 0 }   # sin cotizacion = no se pudo vender (rug): vale 0
    if (-not $q -and $motivo -ne 'sin_cotizacion') { return $false }
    if (-not $q) { $vi = [double]$x.q_pct; AnotarCorreccion $reg $x.id 'trader' 'nueva' (100 * ((0 - $RedSol) / [double]$x.sol_in - 1)) $vi ($vi / 100 * [double]$x.sol_in * $su) (Hora (AhoraS)) }   # 19/12: el -100 % queda y el ultimo precio visto va aparte
    $resUsd = ($solOut - [double]$x.sol_in - $RedSol) * $su
    $est.bancas[$x.estrategia] += $solOut * $su
    $est.vistos["$($x.estrategia)|$($x.token)"] = AhoraS
    foreach ($kv in @($est.vistos.Keys)) { if ((AhoraS) - $est.vistos[$kv] -gt 6 * 3600) { $est.vistos.Remove($kv) } }
    $fila = @($x.estrategia, $x.token, $x.simbolo, $x.motivo_entrada, (Hora $x.t_senal), (Hora $x.t_in), $x.atraso_s, $x.usd, $x.sol_in, $x.impacto_pct, $x.liq, $x.edad_h,
        (Hora (AhoraS)), $motivo, $solOut, $resUsd, (100 * (($solOut - $RedSol) / [double]$x.sol_in - 1)), $su, $est.bancas[$x.estrategia], $x.franja, $x.franja_estado, $x.id, $x.pico) | ForEach-Object { Limpio $_ }
    for ($i = 0; $i -lt 5; $i++) { try { Add-Content $fOut ($fila -join ',') -Encoding UTF8; break } catch { Start-Sleep -Milliseconds 200 } }
    try { $rp = 100 * (($solOut - $RedSol) / [double]$x.sol_in - 1); $sc = $null -ne $x.s_pct; $sp = if ($sc) { [double]$x.s_pct } else { $rp }
        Add-Content $fSom ((@($x.id, $x.estrategia, (Hora $x.t_in), (Hora (AhoraS)), $motivo, [Math]::Round($rp, 4), [Math]::Round($sp, 4), [int]$sc, [int][bool]$x.s_ini) | ForEach-Object { Limpio $_ }) -join ',') -Encoding UTF8 } catch {}   # 23/12: sombra 1R
    $tf = AhoraS; [void]$cierres[$x.estrategia].Add(@{ t = $tf; r = $resUsd; dia = (DiaLA $tf); diaIn = (DiaLA ([double]$x.t_in)) })
    "{0}  [{1}] CIERRA {2,-10} {3,-11} {4,6:+0.00;-0.00} $  banca {5:0.00} $" -f (Get-Date).ToString('h:mm:ss tt', $inv), $x.estrategia, $x.simbolo, $motivo, $resUsd, $est.bancas[$x.estrategia]
    $true
}
"KAISER TRADER (plata de MENTIRA, solo cotizaciones): bancas " + (($est.bancas.GetEnumerator() | Sort-Object Name | ForEach-Object { "{0} `${1:0.00}" -f $_.Name, $_.Value }) -join ' | ') + " | $(@($est.abiertas).Count) abiertas"
$fin = (Get-Date).AddMinutes($MaxMinutos); $tUni = 0; $tE = 0; $iPos = 0; $rnd = [Random]::new()
while ((Get-Date) -lt $fin) {
    $t0 = Get-Date
    # 1) Cada minuto: universo, senales y entradas
    if ((AhoraS) - $tUni -ge 60) {
        $tUni = AhoraS
        $cons = Consenso; $u = Universo
        foreach ($k in $cons.Keys) { if ($cons[$k] -ge 2) { $u[$k] = 'consenso' } }
        $pares = if ($u.Count) { Pares @($u.Keys) } else { @{} }
        foreach ($m in $pares.Keys) {
            $p = $pares[$m]
            # A (9/12): antes compraba DESPUES del salto (m5 +18 a +97 %) y caia al SL. Ahora solo el arranque: m5 +3 a +15 %, h1 no parabolico.
            if ($p.edad_h -ge 0.5 -and $p.edad_h -le 2 -and $p.liq -ge 10000 -and $p.m5 -ge 3 -and $p.m5 -le 15 -and $p.h1 -le 100 -and $p.b5 -gt 1.2 * $p.s5 -and $p.v5 -ge 1.5 * $p.vh1 / 12) { Senal 'A' $m $p ("m5 +{0}% h1 {1}% compras {2}/{3}" -f $p.m5, $p.h1, $p.b5, $p.s5) }
            # B (9/12): los tokens de narrativa siguen en la curva de pump.fun (DexScreener da liq $0); se acepta liq 0 si mueve $10k+ por hora
            if ($u[$m] -eq 'narrativa' -and ($p.liq -ge 5000 -or $p.vh1 -ge 10000) -and $p.m5 -gt 0 -and $p.b5 -gt $p.s5) { Senal 'B' $m $p ("narrativa m5 +{0}% vol1h {1:0}" -f $p.m5, $p.vh1) }
            if ($cons[$m] -ge 2) { Senal 'C' $m $p ("{0} billeteras en 30 min" -f $cons[$m]) }
            if ($p.edad_h -ge 2 -and $p.liq -ge 20000 -and $p.h1 -le -30 -and $p.m5 -gt 0 -and $p.b5 -gt $p.s5) { Senal 'D' $m $p ("h1 {0}% y rebota m5 +{1}%" -f $p.h1, $p.m5)
                if (ZonaCompradores (Velas $p.pool)) { Senal 'J' $m $p ("h1 {0}% rebota con compradores en la zona" -f $p.h1) } }
            # I (9/12): spring de Wyckoff en sobrevivientes de 1-7 dias; el stop va bajo la mecha que rompio el piso
            if ($p.edad_h -ge 24 -and $p.edad_h -le 168 -and $p.liq -ge 30000 -and $p.vh24 -ge 50000 -and $p.pool) { $sp = Spring (Velas $p.pool)
                if ($sp) { $slPos = [Math]::Round($sp.sl, 1); Senal 'I' $m $p ("spring: rompio el piso {0:0.0}% y volvio, stop {1}%" -f (100 * (1 - $sp.mecha / $sp.piso)), $slPos); $slPos = 0 } }
            # F (9/12): graduado hace <= 30 min de la curva de pump.fun a PumpSwap; filtra por supervivencia (solo ~1 de 58 se gradua)
            if ($p.dex -eq 'pumpswap' -and $m.EndsWith('pump') -and $p.edad_h -le 0.5 -and $p.liq -ge 10000 -and $p.b5 -ge $p.s5 -and $p.m5 -ge -15 -and $p.m5 -le 30) { Senal 'F' $m $p ("graduado hace {0:0} min, liq {1:0}" -f (60 * $p.edad_h), $p.liq) }
            # G (9/12): sobreviviente de 1-7 dias con segunda ola (sube en 6 h, 1 h y 5 min, volumen y compras)
            if ($p.edad_h -ge 24 -and $p.edad_h -le 168 -and $p.liq -ge 30000 -and $p.vh24 -ge 100000 -and $p.h6 -gt 0 -and $p.h1 -gt 0 -and $p.m5 -ge 0 -and $p.bh1 -gt $p.sh1) { Senal 'G' $m $p ("{0:0} h de vida, h6 +{1}% h1 +{2}%" -f $p.edad_h, $p.h6, $p.h1) }
            # H (9/12): compra grande (3+ SOL) de una billetera de la lista en 3 min + token en arranque (lo unico que aguanto las 2 mitades)
            if ($radar.grandes[$m] -ge 3 -and $p.m5 -ge 3 -and $p.m5 -le 15) { Senal 'H' $m $p ("billetera {0:0.0} SOL y m5 +{1}%" -f $radar.grandes[$m], $p.m5) }
        }
        # K (18/12): FVG, despues de las demas para no quitarles velas
        foreach ($m in @($pares.Keys)) { $p = $pares[$m]; if ($p.edad_h -ge 24 -and $p.edad_h -ne 999 -and $p.liq -ge 30000 -and $p.pool -and $p.usd -gt 0) { BuscarFVG $m $p } }
        foreach ($x in @($porParejar)) { try { AbrirPareja $x $pares } catch { "  pareja: error (sigo) $($_.Exception.Message)" } }; $porParejar.Clear()
        if ((AhoraS) - $tE -ge 7200) {   # 18/12: cada 2 h (antes 30 min): ya tiene 275 y ese cupo lo usan las parejas
            $cand = @($pares.Keys | Where-Object { $pares[$_].liq -ge 5000 })
            if ($cand.Count) { $tE = AhoraS; $m = $cand[$rnd.Next($cand.Count)]; Abrir 'E' $m $pares[$m] 'azar' }
        }
        Guardar
    }
    # 2) Salidas: cada posicion se mira con el precio en lote; se cotiza de a una por vuelta, la que lo necesite, como mucho cada $CadaPos s
    $ab = @($est.abiertas) + @($est.parejas)
    if ($ab.Count) { PreciosLote $ab }
    # 20/12 TURNOS: primero las vencidas, despues las que estan cerca de vender y al final el repaso de rutina (cada 90 s, dejando 8 pedidos
    # libres). Dentro de cada grupo, la que hace mas que no se cotiza. Sin cupo nadie pierde su turno (antes quedaba al azar: hasta 264 s).
    $ahora = AhoraS; while ($cotiz.Count -and $cotiz.Peek() -lt $ahora - 60) { [void]$cotiz.Dequeue() }
    $cola = @(foreach ($x in $ab) {
            $R = $REGLAS[$x.estrategia]; $vence = $ahora - [double]$x.t_in -ge $R.h * 3600; $g = 0
            if ($cotiz.Count -ge $MaxCotizMin + $(if ($vence) { 4 } else { 0 })) { continue }
            if (-not $vence) { $slx = if ([double]$x.sl_pos -gt 0) { [double]$x.sl_pos } else { $R.sl }; $tpx = if ([double]$x.tp_pos -gt 0) { [double]$x.tp_pos } else { $R.tp }
                if (LejosDeVender $x $slx $tpx $R.tr $ahora) { continue }
                $g = if (SoloRutina $x $slx $tpx $R.tr $ahora) { 2 } else { 1 }
                if ($g -eq 2 -and $cotiz.Count -ge $MaxCotizMin - 8) { continue } }
            [pscustomobject]@{ g = $g; q = [double]$x.q_t; x = $x }
        }) | Sort-Object g, q
    foreach ($cc in $cola) {
        $x = $cc.x; $ahora = AhoraS
        if ($ahora - [double]$x.t_check -lt $(if ($x.estrategia -like 'K*') { 2 * $CadaPos } else { $CadaPos })) { continue }   # K cada 20 s
        $R = $REGLAS[$x.estrategia]; $motivo = $null; $q = $null
        if ($ahora - [double]$x.t_in -ge $R.h * 3600) {   # 19/12: se acabo el tiempo: vende con la PRIMERA cotizacion real; reintenta 10 min antes de darla por perdida
            $x.t_check = $ahora; $q = Cotizar $x.token $WSOL $x.tokens_raw 3000 -Urgente
            if ($q) { $motivo = 'tiempo' }
            else {
                if (-not $x.t_sinq) { Poner $x 't_sinq' $ahora; Poner $x 'n_sinq' 0 }
                $x.n_sinq = [int]$x.n_sinq + 1; $saludT.fallas_venta++
                if ($ahora - [double]$x.t_sinq -ge 600 -and $x.n_sinq -ge 10) { $motivo = 'sin_cotizacion' }
            }
        }
        else {
            $slx = if ([double]$x.sl_pos -gt 0) { [double]$x.sl_pos } else { $R.sl }; $tpx = if ([double]$x.tp_pos -gt 0) { [double]$x.tp_pos } else { $R.tp }
            $x.t_check = $ahora; $q = Cotizar $x.token $WSOL $x.tokens_raw 3000
            if ($q) { $pct = 100 * (([double]$q.outAmount / 1e9 - 2 * $RedSol) / [double]$x.sol_in - 1)
                if ([double]$x.q_t -ge $tArranque) { $saludT.max_s_sin_mirar = [Math]::Max($saludT.max_s_sin_mirar, $ahora - [double]$x.q_t) }
                Poner $x 'q_t' $ahora; Poner $x 'q_pct' ([Math]::Round($pct, 4)); Poner $x 'q_px' ([double]$pxLote[$x.token])
                if ($pct -gt [double]$x.pico) { $x.pico = [Math]::Round($pct, 2) }
                if ($x.par) {} elseif ($ahora - [double]$x.t_tray -ge 60 -or [Math]::Abs($pct - [double]$x.p_tray) -ge 2) { $x.t_tray = $ahora; $x.p_tray = $pct; try { Add-Content $fTray ("{0},{1},{2}" -f $x.id, [int]($ahora - [double]$x.t_in), [Math]::Round($pct, 2)) -Encoding UTF8 } catch {} }
                if (-not $x.par -and $x.s_ini -and $null -eq $x.s_pct -and $pct -le [Math]::Max([double]$x.pico, 0) - $slx) { Poner $x 's_pct' ([Math]::Round($pct, 4)) }   # 23/12: sombra 1R, solo se anota
                if ($pct -le -$slx) { $motivo = 'stop_loss' } elseif ($pct -ge $tpx) { $motivo = 'take_profit' }
                elseif ($R.tr -gt 0 -and [double]$x.pico -ge 20 -and $pct -le [double]$x.pico - $R.tr) { $motivo = 'trailing' } }
        }
        if ($motivo -and (Cerrar $x $motivo $q)) { if ($x.par) { $est.parejas = @($est.parejas | Where-Object { $_.par -ne $x.par }) } else { $est.abiertas = @($est.abiertas | Where-Object { -not ($_.estrategia -eq $x.estrategia -and $_.token -eq $x.token) }) }; Guardar }
        break
    }
    if ((AhoraS) - $tSaludT -ge 900) { SaludTrader }
    $resto = 1000 - ((Get-Date) - $t0).TotalMilliseconds; if ($resto -gt 0) { Start-Sleep -Milliseconds ([int]$resto) }
}
Guardar
"Fin. Bancas: " + (($est.bancas.GetEnumerator() | Sort-Object Name | ForEach-Object { "{0} `${1:0.00}" -f $_.Name, $_.Value }) -join ' | ') + " | $(@($est.abiertas).Count) abiertas"
