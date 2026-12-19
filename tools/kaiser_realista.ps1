# kaiser_realista.ps1 - MODO REALISTA de Kaiser (6/12, pedido de Zalo). Plata de MENTIRA: nunca billetera, nunca firma.
# Toma las copias que ya hizo kaiser_copia.ps1 (que ya traen el atraso, el slippage segun la liquidez, el 1 % de
# comision por lado y la red) y las pasa por una BANCA de verdad:
#   - presupuesto fijo en dolares; si no hay plata libre, la copia NO se hace (sin_plata)
#   - tope por copia en dolares
#   - una sola velocidad y salida (la que usaria un bot: normal = ~10 s de atraso, sl_tp por defecto)
#   - orden que no se llena: si cuando llegamos el precio ya subio mas que la tolerancia de slippage, la compra
#     falla y solo se paga la red (no_lleno)
#   - costo fijo de red/prioridad por operacion (pesa mas con montos chicos)
#   - billeteras: se dejan de copiar las que, con 5+ copias cerradas ANTES de ese momento, van en negativo
#     (aprende sobre la marcha, sin mirar el futuro)
# Uso: kaiser_realista.ps1 -Carpeta <registros> [-Banca 40] [-Tope 4] [-Velocidad normal] [-Salida sl_tp] [-Tolerancia 15]
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'),
    [double]$Banca = 40, [double]$Tope = 4, [string]$Velocidad = 'normal', [string]$Salida = 'sl_tp',
    [double]$Tolerancia = 15, [double]$RedSol = 0.0005, [double]$SolUsd = 0, [switch]$Detalle)
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
function D($x) { if ("$x" -eq '') { 0 } else { [double]::Parse("$x", $inv) } }
if ($SolUsd -le 0) {
    $SolUsd = [double](Invoke-RestMethod 'https://api.exchange.coinbase.com/products/SOL-USD/ticker' -Headers @{ 'User-Agent' = 'kaiser' } -TimeoutSec 15).price
}
$red = $RedSol * $SolUsd                      # costo fijo en $ por operacion (compra o venta)
. (Join-Path $PSScriptRoot 'kaiser_copias_validas.ps1')
$copias = @(CopiasValidas (Join-Path $Carpeta 'kaiser_copias.csv') | Where-Object { $_.velocidad -eq $Velocidad -and $_.salida -eq $Salida -and $_.resultado_pct -ne '' })
# precio al que compro la billetera (radar), para ver si nuestra orden se hubiera llenado
$radar = @{}
foreach ($r in (Import-Csv (Join-Path $Carpeta 'kaiser_radar.csv'))) { if ($r.tipo -eq 'COMPRA') { $radar["$($r.billetera)|$($r.token)|$($r.hora_tx)"] = D $r.precio_sol } }
# eventos en orden: entradas y salidas
$ev = foreach ($c in $copias) {
    [pscustomobject]@{ t = $c.hora_entrada; tipo = 1; c = $c }
    [pscustomobject]@{ t = $c.hora_salida; tipo = 0; c = $c }   # tipo 0 = salida (va primero si empatan: libera plata)
}
$ev = @($ev | Sort-Object t, tipo)
$libre = $Banca; $abiertas = @{}; $histW = @{}
$n = [ordered]@{ hechas = 0; ganadas = 0; sin_plata = 0; no_lleno = 0; billetera_mala = 0 }
$minLibre = $Banca; $pico = $Banca; $maxCaida = 0; $mejor = $null; $peor = $null
foreach ($e in $ev) {
    $c = $e.c
    if ($e.tipo -eq 1) {
        $h = $histW[$c.billetera]
        if ($h -and $h.n -ge 5 -and $h.sum -lt 0) { $n.billetera_mala++; continue }
        $pw = $radar["$($c.billetera)|$($c.token)|$($c.hora_compra_billetera)"]
        if ($pw -and (D $c.precio_entrada) -gt $pw * (1 + $Tolerancia / 100)) { $n.no_lleno++; $libre -= $red; continue }
        $monto = [Math]::Min($Tope, $libre - 2 * $red)
        if ($monto -lt 1) { $n.sin_plata++; continue }
        $libre -= ($monto + $red)
        $abiertas[$c.id] = $monto
        $n.hechas++
    } else {
        if (-not $abiertas.ContainsKey($c.id)) { continue }
        $monto = $abiertas[$c.id]; $abiertas.Remove($c.id)
        $pct = D $c.resultado_pct
        $vuelve = $monto * (1 + $pct / 100) - $red
        $libre += $vuelve
        $g = $vuelve - $monto - $red
        if ($g -gt 0) { $n.ganadas++ }
        if (-not $histW[$c.billetera]) { $histW[$c.billetera] = @{ n = 0; sum = 0.0 } }
        $histW[$c.billetera].n++; $histW[$c.billetera].sum += $g
        if (-not $mejor -or $g -gt $mejor.g) { $mejor = @{ g = $g; who = $c.nombre; pct = $pct } }
        if (-not $peor -or $g -lt $peor.g) { $peor = @{ g = $g; who = $c.nombre; pct = $pct } }
        if ($Detalle) { "{0} {1,-12} {2,7:+0.0;-0.0}%  {3,7:+0.00;-0.00} $  banca libre {4:0.00}" -f $c.hora_salida, $c.nombre, $pct, $g, $libre }
    }
    $total = $libre + (($abiertas.Values | Measure-Object -Sum).Sum)
    if ($total -gt $pico) { $pico = $total }
    if ($pico - $total -gt $maxCaida) { $maxCaida = $pico - $total }
    if ($libre -lt $minLibre) { $minLibre = $libre }
}
$final = $libre + (($abiertas.Values | Measure-Object -Sum).Sum)
"KAISER REALISTA (plata de mentira) | $Velocidad/$Salida | banca `${0} | tope `${1} por copia | SOL `${2:0.00} | tolerancia {3}%" -f $Banca, $Tope, $SolUsd, $Tolerancia
"  copias hechas {0} (ganaron {1}) | sin plata {2} | no se llenaron {3} | billetera mala {4}" -f $n.hechas, $n.ganadas, $n.sin_plata, $n.no_lleno, $n.billetera_mala
"  banca final `${0:0.00} ({1:+0.0;-0.0}%) | peor caida desde el pico `${2:0.00} | plata libre minima `${3:0.00}" -f $final, (100 * ($final / $Banca - 1)), $maxCaida, $minLibre
if ($mejor) { "  mejor {0:+0.00} $ ({1}, {2}%) | peor {3:+0.00;-0.00} $ ({4}, {5}%)" -f $mejor.g, $mejor.who, $mejor.pct, $peor.g, $peor.who, $peor.pct }
