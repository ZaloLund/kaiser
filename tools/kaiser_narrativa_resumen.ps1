# kaiser_narrativa_resumen.ps1 - Resumen del RADAR DE NARRATIVA (en sombra, plata de mentira).
# Para los tokens con 24 h de seguimiento: cuanto subieron a 1/3/6/24 h, y que convenia: salir a esa hora o con +50 %/-30 %.
# Resta ~4 % de costos de ida y vuelta (como Kaiser), para que se parezca a operar de verdad.
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'), [double]$Costo = 4)
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$f = Join-Path $Carpeta 'narrativa.csv'; $fe = Join-Path $Carpeta 'narrativa_seguimiento.json'
$enSeg = 0; if (Test-Path $fe) { $enSeg = @((Get-Content $fe -Raw | ConvertFrom-Json).PSObject.Properties).Count }
$c = if (Test-Path $f) { @(Import-Csv $f) } else { @() }
"NARRATIVA (en sombra): {0} tokens con 24 h medidas, {1} en seguimiento." -f $c.Count, $enSeg
if (-not $c.Count) { return }
function D($x) { if ("$x" -eq '') { $null } else { [double]::Parse("$x", $inv) } }
function Med($xs) { $o = @($xs | Where-Object { $null -ne $_ } | Sort-Object); if (-not $o.Count) { return $null }; $o[[int][Math]::Floor($o.Count / 2)] }
$lin = foreach ($k in 'pct_1h', 'pct_3h', 'pct_6h', 'pct_24h') {
    $v = @($c | ForEach-Object { D $_.$k } | Where-Object { $null -ne $_ } | ForEach-Object { $_ - $Costo })
    if ($v.Count) { "{0}: med {1:+0;-0}% suben {2:0}%" -f ($k -replace 'pct_', 'salir a '), (Med $v), (100 * @($v | Where-Object { $_ -gt 0 }).Count / $v.Count) }
}
"  " + ($lin -join ' | ')
# Salir con +50 % / -30 % (lo que toque primero); si no toca nada, a las 24 h
$tp = foreach ($x in $c) {
    $a = D $x.min_hasta_tp50; $b = D $x.min_hasta_sl30
    if ($null -ne $a -and ($null -eq $b -or $a -le $b)) { 50 - $Costo } elseif ($null -ne $b) { -30 - $Costo } else { (D $x.pct_24h) - $Costo }
}
$tp = @($tp | Where-Object { $null -ne $_ })
"  salir con +50/-30: prom {0:+0.0;-0.0}% por token, ganan {1:0}% | max mediano {2:+0;-0}%" -f ($tp | Measure-Object -Average).Average, (100 * @($tp | Where-Object { $_ -gt 0 }).Count / [Math]::Max(1, $tp.Count)), (Med ($c | ForEach-Object { D $_.max_pct }))
$porPal = $c | Group-Object palabra | Sort-Object Count -Descending | Select-Object -First 5 | ForEach-Object { "{0} {1} (24 h med {2:+0;-0}%)" -f $_.Name, $_.Count, (Med ($_.Group | ForEach-Object { D $_.pct_24h })) }
"  por palabra: " + ($porPal -join ' | ')
