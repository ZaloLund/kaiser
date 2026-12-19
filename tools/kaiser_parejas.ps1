# kaiser_parejas.ps1 - COMPARACION EMPAREJADA (18/12). Plata de MENTIRA, solo lee. No es una estrategia y no suma a los resultados de Kaiser.
# Cada vez que una estrategia compra, kaiser_trader.ps1 compra a la vez otro token elegido al azar con LIQUIDEZ parecida (entre la mitad y
# el doble) y la misma franja de EDAD, con el mismo monto, los mismos costos, la misma salida y la misma frecuencia de control.
# Diferencia = resultado de la estrategia - resultado de su pareja. Reglas fijadas el 18/12 antes de ver un dato:
#   se juzga UNA vez, con las primeras 50 parejas cerradas de cada estrategia (200 en el total). Pasa solo si la diferencia promedio menos su
#   margen de error (95 %) es mayor que 0. Si no, fracasa. Antes de llegar a ese numero no hay veredicto.
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'), [int]$Minimo = 50, [int]$MinimoTotal = 200)
$ic = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $ic
function Filas([string]$f) {
    $r = Join-Path $Carpeta $f; if (-not (Test-Path $r)) { return }
    $fs = [IO.FileStream]::new($r, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $x = $sr.ReadToEnd(); $sr.Close(); $x | ConvertFrom-Csv
}
function Juicio([string]$nombre, $d, [int]$min) {
    $d = @($d); $n = $d.Count
    if ($n -lt $min) { $pr = if ($n) { ", va {0:+0.0;-0.0} puntos" -f ($d | Measure-Object -Average).Average } else { '' }; return "  {0,-6} {1} de {2} parejas{3}: todavia sin veredicto" -f $nombre, $n, $min, $pr }
    $d = @($d[0..($min - 1)]); $m = ($d | Measure-Object -Average).Average
    $sd = [Math]::Sqrt((($d | ForEach-Object { ($_ - $m) * ($_ - $m) }) | Measure-Object -Sum).Sum / ($min - 1)); $er = 1.96 * $sd / [Math]::Sqrt($min)
    "  {0,-6} {1} parejas: {2:+0.0;-0.0} puntos +-{3:0.0} -> {4}" -f $nombre, $min, $m, $er, $(if ($m - $er -gt 0) { 'PASA' } else { 'FRACASA' })
}
$par = @(Filas 'trader_parejas.csv')
"COMPARACION EMPAREJADA (aparte, no suma a Kaiser; misma liquidez, edad, hora, costos y salida)"
if (-not $par.Count) { '  todavia sin datos'; return }
$res = @{}; foreach ($x in (Filas 'trader.csv')) { if ($x.id) { $res[$x.id] = $x } }
$dif = @(foreach ($p in $par) {
        if ($p.estado -ne 'cerrada' -or -not $res.ContainsKey($p.par)) { continue }
        [pscustomobject]@{ e = $p.estrategia; hora = $p.hora_entrada; d = [double]::Parse($res[$p.par].resultado_pct, $ic) - [double]::Parse($p.resultado_pct, $ic) }
    }) | Sort-Object hora
Juicio 'todas' @($dif | ForEach-Object { $_.d }) $MinimoTotal
foreach ($g in ($dif | Group-Object e | Sort-Object Name)) { Juicio $g.Name @($g.Group | ForEach-Object { $_.d }) $Minimo }
$sin = @($par | Where-Object { $_.estado -ne 'cerrada' }); if ($sin.Count) { "  compras que quedaron sin pareja: " + (($sin | Group-Object estado | ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', ') }
