# kaiser_trader_resumen.ps1 - Resumen del TRADER PROPIO de Kaiser (plata de mentira), por estrategia:
# trades, ganados/perdidos, neto en $, promedio +- margen (95 %), peor caida y RIESGO DE RUINA por Monte Carlo
# (se sortean los resultados reales: -Caminos caminos de -Trades trades desde $40; ruina = la banca baja de $10).
# Veredicto: 50+ trades, neto positivo y mejor que el control E (azar).
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'), [double]$Banca = 40, [int]$Caminos = 2000, [int]$Trades = 200, [double]$Ruina = 10, [double]$CostoPct = 2)
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$f = Join-Path $Carpeta 'trader.csv'; $fe = Join-Path $Carpeta 'trader_estado.json'
$ab = @{}; if (Test-Path $fe) { foreach ($x in ((Get-Content $fe -Raw | ConvertFrom-Json).abiertas | ForEach-Object { $_ } | Where-Object { $_ })) { $ab[$x.estrategia] = 1 + [int]$ab[$x.estrategia] } }
$c = if (Test-Path $f) { $fs = [IO.FileStream]::new($f, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $t = $sr.ReadToEnd(); $sr.Close(); @($t | ConvertFrom-Csv) } else { @() }
$nombres = @{ A = 'momentum'; B = 'narrativa'; C = 'consenso'; D = 'rebote'; E = 'comparacion'; F = 'graduado'; G = 'sobrevive'; H = 'billetera+arr'; I = 'spring'; J = 'rebote+zona'; K = 'FVG' }
# 9/12: variantes del motor que aprende solo (trader_variantes.json) y COSTO EXTRA: «estres» = resultado - $CostoPct % del monto por trade
$ids = @('A', 'B', 'C', 'D', 'F', 'G', 'H', 'I', 'J', 'K') + @($c | ForEach-Object { $_.estrategia } | Where-Object { $_ -match '^[A-K]\d+$' } | Sort-Object -Unique) + @('E')
$fv = Join-Path $Carpeta 'trader_variantes.json'; $retir = @(); if (Test-Path $fv) { $jv = Get-Content $fv -Raw | ConvertFrom-Json; $retir = @($jv.retiradas); foreach ($v in @($jv.variantes | Where-Object { $_ })) { $nombres[$v.id] = "var $($v.base) tp$($v.tp)/sl$($v.sl)/$($v.h)h/tr$($v.tr)" } }
function Estres($fila) { [double]::Parse($fila.resultado_usd, $inv) - $CostoPct / 100 * [double]::Parse($fila.usd, $inv) }
"KAISER TRADER (plata de mentira, `$40 por estrategia): {0} trades cerrados" -f @($c | Where-Object { $_.estrategia -ne 'E' }).Count   # 18/12: la comparacion (E) va aparte y no suma
$rnd = [Random]::new(7); $netoE = $null
$netoEs = $null
. (Join-Path $PSScriptRoot 'kaiser_correcciones.ps1'); $corr = LeerCorrecciones $Carpeta
function DosNumeros($e) {   # 19/12: ventas sin cotizacion: ademas del -100 %, el promedio con el ultimo precio visto
    $g = @($c | Where-Object estrategia -eq $e); $k = @($g | Where-Object { $_.id -and $corr.ContainsKey($_.id) }).Count; if (-not $k) { return '' }
    $p1 = ($g | ForEach-Object { [double]::Parse($_.resultado_pct, $inv) } | Measure-Object -Average).Average
    $p2 = ($g | ForEach-Object { if ($_.id -and $corr.ContainsKey($_.id)) { $corr[$_.id].pct } else { [double]::Parse($_.resultado_pct, $inv) } } | Measure-Object -Average).Average
    " | {0} sin cotizacion: prom {1:+0.0;-0.0} % con -100 %, {2:+0.0;-0.0} % con el ultimo precio visto" -f $k, $p1, $p2 }
$filas = foreach ($e in $ids) {
    $dos = DosNumeros $e
    $xs = @($c | Where-Object estrategia -eq $e | ForEach-Object { [double]::Parse($_.resultado_usd, $inv) })
    $es = (@($c | Where-Object estrategia -eq $e | ForEach-Object { Estres $_ }) | Measure-Object -Sum).Sum
    $n = $xs.Count
    if (-not $n) { if ($e -match '^[A-K]$' -or $ab[$e]) { "  {0} {1,-12} 0 trades ({2} abiertas)" -f $e, $nombres[$e], [int]$ab[$e] }; continue }
    $sum = ($xs | Measure-Object -Sum).Sum; $m = $sum / $n
    $sd = if ($n -gt 1) { [Math]::Sqrt((($xs | ForEach-Object { ($_ - $m) * ($_ - $m) }) | Measure-Object -Sum).Sum / ($n - 1)) } else { 0 }
    $acc = $Banca; $pico = $Banca; $caida = 0; foreach ($x in $xs) { $acc += $x; if ($acc -gt $pico) { $pico = $acc }; if ($pico - $acc -gt $caida) { $caida = $pico - $acc } }
    $ruin = 0
    for ($k = 0; $k -lt $Caminos; $k++) { $b = $Banca; for ($i = 0; $i -lt $Trades; $i++) { $b += $xs[$rnd.Next($n)]; if ($b -lt $Ruina) { $ruin++; break } } }
    if ($e -eq 'E') { $netoE = $m; $netoEs = $es / $n }
    $(if ($e -eq 'E') { "  --- aparte, no es una estrategia ni suma a Kaiser ---`n" }) + "  {0} {1,-12} {2,3} trades ({3} abiertas) ganaron {4} perdieron {5} | neto {6:+0.00;-0.00} $ | prom {7:+0.00;-0.00} +-{8:0.00} | estres -{11}% {12:+0.00;-0.00} $ | peor caida {9:0.00} $ | ruina {10:0}%{13}" -f $e, $nombres[$e], $n, [int]$ab[$e], @($xs | Where-Object { $_ -gt 0 }).Count, @($xs | Where-Object { $_ -le 0 }).Count, $sum, $m, (2 * $sd / [Math]::Sqrt($n)), $caida, (100 * $ruin / $Caminos), $CostoPct, $es, $(if ($e -in $retir) { ' RETIRADA' } else { '' })
    if ($dos) { "     $dos" }
}
$filas
# 9/12: GATE ANTI-SOBREAJUSTE. Para creerle a una estrategia tiene que pasar las 4:
#  1) 50+ trades  2) FUERA DE MUESTRA: la 2.a mitad (en orden de tiempo) tambien gana, no solo la 1.a
#  3) le gana al control al azar por trade (los resultados ya traen costos: impacto, comisiones y red)
#  4) ESTABLE: partida en 4 bloques de tiempo, gana en 3 o mas
$ok = @(); $gate = foreach ($e in @($ids | Where-Object { $_ -ne 'E' })) {
    $xs = @($c | Where-Object estrategia -eq $e | Sort-Object hora_entrada | ForEach-Object { Estres $_ })   # 9/12: el gate se mide YA con el costo extra
    if ($xs.Count -lt 10) { continue }
    $n = $xs.Count; $h = [int][Math]::Floor($n / 2)
    $fuera = ($xs[$h..($n - 1)] | Measure-Object -Sum).Sum; $dentro = ($xs[0..($h - 1)] | Measure-Object -Sum).Sum
    $bloq = 0; for ($b = 0; $b -lt 4; $b++) { $i0 = [int][Math]::Floor($b * $n / 4); $i1 = [int][Math]::Floor(($b + 1) * $n / 4) - 1; if ($i1 -ge $i0 -and ($xs[$i0..$i1] | Measure-Object -Sum).Sum -gt 0) { $bloq++ } }
    $m = ($xs | Measure-Object -Average).Average
    $c1 = $n -ge 50; $c2 = $dentro -gt 0 -and $fuera -gt 0; $c3 = ($null -eq $netoEs -or $m -gt $netoEs) -and $m -gt 0; $c4 = $bloq -ge 3
    if ($c1 -and $c2 -and $c3 -and $c4) { $ok += $e }
    $si = { param($v) if ($v) { 'si' } else { 'no' } }
    "    {0}: 50+ {1} | fuera de muestra {2} ({3:+0.00;-0.00} / {4:+0.00;-0.00} $) | le gana a la comparacion {5} | bloques ganadores {6}/4" -f $e, (& $si $c1), (& $si $c2), $dentro, $fuera, (& $si $c3), $bloq
}
"  veredicto: " + $(if ($ok.Count) { "PASAN " + ($ok -join ', ') + " el gate anti-sobreajuste" } else { 'ninguna todavia (gate: 50+ trades, gana fuera de muestra, le gana a la comparacion y estable en 3 de 4 bloques)' })
$gate
# 18/12: comparacion emparejada (solo lee)
& (Join-Path $PSScriptRoot 'kaiser_parejas.ps1') -Carpeta $Carpeta
# 18/12: filtro de liquidez en sombra (solo lee)
& (Join-Path $PSScriptRoot 'kaiser_liquidez_sombra.ps1') -Carpeta $Carpeta
# 16/12: autonomia (solo lee, no guarda)
& (Join-Path $PSScriptRoot 'kaiser_trader_activa.ps1') -Carpeta $Carpeta -SoloVer
