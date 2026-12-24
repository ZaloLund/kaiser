# kaiser_sombra_1r.ps1 - stop que persigue a 1R, anotado en sombra (reglas en estudio-manejo-1R.md, fijadas el 23/12). Plata de MENTIRA.
# Hasta tener 1.500 operaciones de estrategias y 600 de E, solo dice cuantas van: el resultado no se mira antes.
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot) 'registros'), [int]$MinEst = 1500, [int]$MinE = 600)
$ic = [Globalization.CultureInfo]::InvariantCulture; $f = Join-Path $Carpeta 'trader_sombra_1r.csv'
if (-not (Test-Path $f)) { 'SOMBRA 1R: todavia no hay operaciones anotadas.'; return }
$filas = @(Import-Csv $f | Where-Object { $_.completa -eq '1' })
$est = @($filas | Where-Object { $_.estrategia -ne 'E' }); $azar = @($filas | Where-Object { $_.estrategia -eq 'E' })
"SOMBRA 1R (plata de MENTIRA, no cambia las ventas): $($est.Count) de $MinEst operaciones de estrategias y $($azar.Count) de $MinE de E (azar)."
if ($est.Count -lt $MinEst -or $azar.Count -lt $MinE) { '  Todavia no se mira el resultado (regla fijada el 23/12).'; return }
function Media($xs) { if (-not $xs.Count) { return 0 } ($xs | Measure-Object -Average).Average }
function Grupo($nombre, $xs) {
    $xs = @($xs | Sort-Object hora_entrada); $r = @($xs | ForEach-Object { [double]::Parse($_.real_pct, $ic) }); $s = @($xs | ForEach-Object { [double]::Parse($_.sombra_pct, $ic) })
    $d = @(for ($i = 0; $i -lt $xs.Count; $i++) { $s[$i] - $r[$i] }); $m = [int]($xs.Count / 2)
    $dias = @{}; for ($i = 0; $i -lt $xs.Count; $i++) { $k = $xs[$i].hora_entrada.Substring(0, 10); if (-not $dias[$k]) { $dias[$k] = [Collections.Generic.List[double]]::new() }; $dias[$k].Add($d[$i]) }
    $ks = @($dias.Keys); $rnd = [Random]::new(9); $bs = [Collections.Generic.List[double]]::new()
    for ($b = 0; $b -lt 2000; $b++) { $t = 0.0; $n = 0; for ($j = 0; $j -lt $ks.Count; $j++) { foreach ($v in $dias[$ks[$rnd.Next($ks.Count)]]) { $t += $v; $n++ } }; $bs.Add($t / $n) }
    $bs.Sort(); $lo = $bs[50]; $hi = $bs[1949]; $m1 = Media $d[0..($m - 1)]; $m2 = Media $d[$m..($d.Count - 1)]; $dm = Media $d
    "  {0}: {1} operaciones, {2} dias | salida actual {3:+0.00;-0.00} % por op | sombra 1R {4:+0.00;-0.00} %" -f $nombre, $xs.Count, $ks.Count, (Media $r), (Media $s)
    "    diferencia {0:+0.00;-0.00} [{1:+0.00;-0.00} a {2:+0.00;-0.00}] | mitades {3:+0.00;-0.00} / {4:+0.00;-0.00} | la sombra cerro antes en {5}" -f $dm, $lo, $hi, $m1, $m2, @($xs | Where-Object { $_.sombra_cerro -eq '1' }).Count
    $v = if ($lo -gt 0 -and $m1 -gt 0 -and $m2 -gt 0) { 'PASA' } elseif ($dm -lt 0) { 'NO PASA' } else { 'NO CONCLUYENTE' }
    "    veredicto: $v. Total: sigue " + $(if ((Media $s) -lt 0) { 'PERDIENDO' } else { 'ganando' }) + ' con la sombra.'
}
Grupo 'Estrategias (todas menos E)' $est
Grupo 'E (azar)' $azar
