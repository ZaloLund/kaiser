# kaiser_reglas.ps1 - KAISER fase 4: REGLAS PROPIAS Y FILTROS ANTI RUG (3/12). Solo lee los registros, plata de MENTIRA.
# Para cada regla compara las copias que la CUMPLEN contra las que NO: si filtrar mejora el resultado, la regla sirve.
# No cambia lo que copia Kaiser (copia todo, para poder comparar); solo mide "que hubiera pasado si filtrabamos".
# Uso: powershell -ExecutionPolicy Bypass -File kaiser\tools\kaiser_reglas.ps1 [-Velocidad normal] [-Carpeta ...]
param([string]$Velocidad = 'normal', [string]$Carpeta = '')
$inv = [Globalization.CultureInfo]::InvariantCulture
$base = Split-Path $PSScriptRoot -Parent
$reg = if ($Carpeta) { $Carpeta } else { Join-Path $base 'registros' }
$f = Join-Path $reg 'kaiser_copias.csv'
if (-not (Test-Path $f)) { 'Todavia no hay copias cerradas.'; return }
function D($x) { if ("$x" -eq '') { $null } else { [double]::Parse("$x", $inv) } }
. (Join-Path $PSScriptRoot 'kaiser_copias_validas.ps1')
$todas = @(CopiasValidas $f | Where-Object { $_.velocidad -eq $Velocidad })
$c = @($todas | Where-Object { $_.rc_riesgo -ne '' -and $null -ne $_.rc_riesgo })   # solo las que tienen datos de seguridad

# Reglas (valores iniciales para MEDIR, no son verdad: se ajustan con los datos)
$reglas = [ordered]@{
    'sin mint/freeze'           = { $_.mint_freeze -eq 'no' }
    'top10 <= 30%'              = { (D $_.top10_pct) -le 30 }
    'insiders <= 5 (bundles)'   = { (D $_.insiders) -le 5 }
    'creador NO vendio todo'    = { $_.creador_vendio -eq 'no' }
    'RugCheck sin peligros'     = { (D $_.rc_peligros) -eq 0 }
    'liquidez >= $10k (pool)'   = { (D $_.liq_usd) -ge 10000 }
    'par con 30+ min'           = { (D $_.edad_min) -ge 30 }
    'consenso 2+ billeteras'    = { (D $_.consenso) -ge 2 }
    'SEGURO (1+2+3+5+6)'        = { $_.mint_freeze -eq 'no' -and (D $_.top10_pct) -le 30 -and (D $_.insiders) -le 5 -and (D $_.rc_peligros) -eq 0 -and (D $_.liq_usd) -ge 10000 }
    'SEGURO + consenso 2+'      = { $_.mint_freeze -eq 'no' -and (D $_.top10_pct) -le 30 -and (D $_.insiders) -le 5 -and (D $_.rc_peligros) -eq 0 -and (D $_.liq_usd) -ge 10000 -and (D $_.consenso) -ge 2 }
}
function Stats($g) {
    $g = @($g); if (-not $g.Count) { return '{0,4} {1,8} {2,7}' -f 0, '-', '-' }
    $p = ($g | ForEach-Object { D $_.resultado_pct } | Measure-Object -Average).Average
    $w = 100 * @($g | Where-Object { (D $_.resultado_pct) -gt 0 }).Count / $g.Count
    '{0,4} {1,8} {2,6}%' -f $g.Count, $p.ToString('+0.0;-0.0', $inv), [Math]::Round($w)
}
"KAISER REGLAS - plata de MENTIRA. Velocidad: $Velocidad. Copias con datos de seguridad: $($c.Count) (de $($todas.Count))."
if (-not $c.Count) { 'Todavia no hay copias cerradas con datos de seguridad (empezaron el 3/12). Volver a mirar en unos dias.'; return }
foreach ($sal in 'billetera', 'sl_tp') {
    $g = @($c | Where-Object salida -eq $sal)
    ''
    "Salida: $sal  (todas: $(Stats $g))"
    "{0,-26} | {1,-21} | {2,-21} | {3}" -f 'regla', 'CUMPLEN  n  prom  gana', 'NO cumplen n prom gana', 'sirve?'
    foreach ($k in $reglas.Keys) {
        $si = @($g | Where-Object $reglas[$k]); $no = @($g | Where-Object { -not (& $reglas[$k]) })
        $ps = if ($si.Count) { ($si | ForEach-Object { D $_.resultado_pct } | Measure-Object -Average).Average } else { $null }
        $pn = if ($no.Count) { ($no | ForEach-Object { D $_.resultado_pct } | Measure-Object -Average).Average } else { $null }
        $ver = if ($si.Count -lt 10 -or $no.Count -lt 10) { 'pocos datos' } elseif ($ps - $pn -ge 10) { 'SI (+' + [Math]::Round($ps - $pn) + ' pts)' } elseif ($ps - $pn -le -10) { 'AL REVES' } else { 'no se nota' }
        "{0,-26} | {1,-21} | {2,-21} | {3}" -f $k, (Stats $si), (Stats $no), $ver
    }
}
''
'Una regla "sirve" si las copias que la cumplen ganan 10+ puntos mas en promedio, con 10+ copias de cada lado.'
