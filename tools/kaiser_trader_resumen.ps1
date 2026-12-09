# kaiser_trader_resumen.ps1 - Resumen del TRADER PROPIO de Kaiser (plata de mentira), por estrategia:
# trades, ganados/perdidos, neto en $, promedio +- margen (95 %), peor caida y RIESGO DE RUINA por Monte Carlo
# (se sortean los resultados reales: -Caminos caminos de -Trades trades desde $40; ruina = la banca baja de $10).
# Veredicto: 50+ trades, neto positivo y mejor que el control E (azar).
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'), [double]$Banca = 40, [int]$Caminos = 2000, [int]$Trades = 200, [double]$Ruina = 10)
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$f = Join-Path $Carpeta 'trader.csv'; $fe = Join-Path $Carpeta 'trader_estado.json'
$ab = @{}; if (Test-Path $fe) { foreach ($x in ((Get-Content $fe -Raw | ConvertFrom-Json).abiertas | ForEach-Object { $_ } | Where-Object { $_ })) { $ab[$x.estrategia] = 1 + [int]$ab[$x.estrategia] } }
$c = if (Test-Path $f) { $fs = [IO.FileStream]::new($f, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $t = $sr.ReadToEnd(); $sr.Close(); @($t | ConvertFrom-Csv) } else { @() }
$nombres = @{ A = 'momentum'; B = 'narrativa'; C = 'consenso'; D = 'rebote'; E = 'control azar' }
"KAISER TRADER (plata de mentira, `$40 por estrategia): {0} trades cerrados" -f $c.Count
$rnd = [Random]::new(7); $netoE = $null
$filas = foreach ($e in 'A', 'B', 'C', 'D', 'E') {
    $xs = @($c | Where-Object estrategia -eq $e | ForEach-Object { [double]::Parse($_.resultado_usd, $inv) })
    $n = $xs.Count
    if (-not $n) { "  {0} {1,-12} 0 trades ({2} abiertas)" -f $e, $nombres[$e], [int]$ab[$e]; continue }
    $sum = ($xs | Measure-Object -Sum).Sum; $m = $sum / $n
    $sd = if ($n -gt 1) { [Math]::Sqrt((($xs | ForEach-Object { ($_ - $m) * ($_ - $m) }) | Measure-Object -Sum).Sum / ($n - 1)) } else { 0 }
    $acc = $Banca; $pico = $Banca; $caida = 0; foreach ($x in $xs) { $acc += $x; if ($acc -gt $pico) { $pico = $acc }; if ($pico - $acc -gt $caida) { $caida = $pico - $acc } }
    $ruin = 0
    for ($k = 0; $k -lt $Caminos; $k++) { $b = $Banca; for ($i = 0; $i -lt $Trades; $i++) { $b += $xs[$rnd.Next($n)]; if ($b -lt $Ruina) { $ruin++; break } } }
    if ($e -eq 'E') { $netoE = $m }
    "  {0} {1,-12} {2,3} trades ({3} abiertas) ganaron {4} perdieron {5} | neto {6:+0.00;-0.00} $ | prom {7:+0.00;-0.00} +-{8:0.00} | peor caida {9:0.00} $ | ruina {10:0}%" -f $e, $nombres[$e], $n, [int]$ab[$e], @($xs | Where-Object { $_ -gt 0 }).Count, @($xs | Where-Object { $_ -le 0 }).Count, $sum, $m, (2 * $sd / [Math]::Sqrt($n)), $caida, (100 * $ruin / $Caminos)
}
$filas
$ok = foreach ($e in 'A', 'B', 'C', 'D') {
    $xs = @($c | Where-Object estrategia -eq $e | ForEach-Object { [double]::Parse($_.resultado_usd, $inv) })
    if ($xs.Count -ge 50 -and ($xs | Measure-Object -Sum).Sum -gt 0 -and ($null -eq $netoE -or ($xs | Measure-Object -Average).Average -gt $netoE)) { $e }
}
"  veredicto: " + $(if ($ok) { "PASAN " + ($ok -join ', ') + " (50+ trades, neto positivo y mejor que el azar)" } else { 'ninguna todavia (hace falta 50+ trades, neto positivo y ganarle al azar)' })
