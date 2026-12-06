# kaiser_resumen.ps1 - Resumen de las copias de mentira de KAISER (fase 2). Solo lee registros\kaiser_copias.csv.
# Muestra, por velocidad y manera de salir, cuantas copias, cuantas ganaron y cuanto SOL de mentira se gano o perdio.
# Uso: powershell -ExecutionPolicy Bypass -File kaiser\tools\kaiser_resumen.ps1
param([string]$Carpeta = '')   # -Carpeta: solo para pruebas
$inv = [Globalization.CultureInfo]::InvariantCulture
$base = Split-Path $PSScriptRoot -Parent
$reg = if ($Carpeta) { $Carpeta } else { Join-Path $base 'registros' }
$f = Join-Path $reg 'kaiser_copias.csv'
if (-not (Test-Path $f)) { 'Todavia no hay copias cerradas.'; return }
$c = @(Import-Csv $f | Where-Object { $_.velocidad -ne 'humano' })   # 6/12 (Zalo): la velocidad humano se apago y no se muestra
if (-not $c.Count) { 'Todavia no hay copias cerradas.'; return }
$abiertas = 0; $fe = Join-Path $reg 'kaiser_copias_abiertas.json'
if (Test-Path $fe) { $raw = Get-Content $fe -Raw; if ($raw -and $raw.Trim()) { $abiertas = @(($raw | ConvertFrom-Json) | ForEach-Object { $_ } | Where-Object { $_ }).Count } }
function Fila($g, [string]$nombre) {
    $n = $g.Count; $gan = @($g | Where-Object { [double]::Parse($_.resultado_sol, $inv) -gt 0 }).Count
    $sum = ($g | ForEach-Object { [double]::Parse($_.resultado_sol, $inv) } | Measure-Object -Sum).Sum
    $prom = ($g | ForEach-Object { [double]::Parse($_.resultado_pct, $inv) } | Measure-Object -Average).Average
    "{0,-26} {1,5} {2,8}% {3,12} {4,9}%" -f $nombre, $n, [Math]::Round(100 * $gan / $n), $sum.ToString('+0.000;-0.000', $inv), $prom.ToString('+0.0;-0.0', $inv)
}
"KAISER - copias de MENTIRA cerradas: $($c.Count)  (abiertas o esperando: $abiertas)"
"{0,-26} {1,5} {2,9} {3,12} {4,10}" -f 'velocidad / salida', 'n', 'ganadas', 'SOL total', 'promedio'
foreach ($g in ($c | Group-Object velocidad, salida | Sort-Object Name)) { Fila @($g.Group) ($g.Name -replace ', ', ' / ') }
''
'Por billetera (rapido y normal):'
foreach ($g in ($c | Group-Object nombre | Sort-Object Count -Descending)) { Fila @($g.Group) $g.Name }
''
'Por motivo de salida:'
foreach ($g in ($c | Group-Object motivo)) { Fila @($g.Group) $g.Name }
if ($c.Count -lt 100) { ''; "Ojo: con $($c.Count) copias todavia es poco para sacar conclusiones (juntar 100+ por fila)." }
