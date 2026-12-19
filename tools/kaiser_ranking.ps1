# kaiser_ranking.ps1 - KAISER fase 3: RANKING DE BILLETERAS (3/12). Solo lee los registros, plata de MENTIRA.
# Junta lo que vio el radar (registros\kaiser_radar.csv) y lo que dieron las copias (registros\kaiser_copias.csv) y dice,
# por billetera:
#   - cuanto le fue A ELLA (precio promedio de venta vs. de compra, en los tokens donde la vimos comprar Y vender)
#   - cuanto nos fue A NOSOTROS copiandola (cada velocidad y salida; la "mejor" y la "normal"; humano se apago el 6/12)
#   - EXIT LIQUIDITY: tokens donde ella gano y la copia perdio (nos usa de salida), y cuanto tarda en vender
#   - veredicto: COPIAR / MIRAR / EVITAR / POCOS DATOS
# Guarda la tabla en registros\kaiser_ranking.csv.
# Uso: powershell -ExecutionPolicy Bypass -File kaiser\tools\kaiser_ranking.ps1 [-MinTokens 5]
param([int]$MinTokens = 5, [double]$Costo = 4, [string]$Carpeta = '')
$inv = [Globalization.CultureInfo]::InvariantCulture
$base = Split-Path $PSScriptRoot -Parent
$reg = if ($Carpeta) { $Carpeta } else { Join-Path $base 'registros' }
function D($x) { [double]::Parse("$x", $inv) }
function Prom($xs) { $a = @($xs); if ($a.Count) { ($a | Measure-Object -Average).Average } else { $null } }
function F($x, [string]$f = '+0.0;-0.0') { if ($null -eq $x) { '-' } else { ([double]$x).ToString($f, $inv) } }

$radar = @(Import-Csv (Join-Path $reg 'kaiser_radar.csv'))
$fc = Join-Path $reg 'kaiser_copias.csv'
$copias = if (Test-Path $fc) { @(. (Join-Path $PSScriptRoot 'kaiser_copias_validas.ps1'); CopiasValidas $fc | Where-Object { $_.velocidad -ne 'humano' }) } else { @() }
if (-not $radar.Count) { 'El radar todavia no anoto nada.'; return }

$filas = foreach ($g in ($radar | Group-Object billetera)) {
    $mov = $g.Group; $nombre = $mov[0].nombre
    $compras = @($mov | Where-Object tipo -eq 'COMPRA'); $ventas = @($mov | Where-Object tipo -eq 'VENTA')
    # 1) Como le fue a ella, token por token (solo donde la vimos comprar y vender)
    $propio = @{}; $tenencia = @()
    foreach ($t in ($compras | Group-Object token)) {
        $vs = @($ventas | Where-Object token -eq $t.Name); if (-not $vs.Count) { continue }
        $pc = ($t.Group | ForEach-Object { D $_.sol } | Measure-Object -Sum).Sum / ($t.Group | ForEach-Object { D $_.tokens } | Measure-Object -Sum).Sum
        $pv = ($vs | ForEach-Object { D $_.sol } | Measure-Object -Sum).Sum / ($vs | ForEach-Object { D $_.tokens } | Measure-Object -Sum).Sum
        $propio[$t.Name] = 100 * ($pv / $pc - 1)
        $t1 = [datetime]::ParseExact(($t.Group | Sort-Object hora_tx)[0].hora_tx, 'yyyy-MM-dd HH:mm:ss', $inv)
        $t2 = [datetime]::ParseExact(($vs | Sort-Object hora_tx)[0].hora_tx, 'yyyy-MM-dd HH:mm:ss', $inv)
        if ($t2 -ge $t1) { $tenencia += ($t2 - $t1).TotalSeconds }
    }
    # 2) Como nos fue copiandola
    $mias = @($copias | Where-Object billetera -eq $g.Name)
    $eventos = @($mias | Group-Object id).Count
    $combos = foreach ($k in ($mias | Group-Object velocidad, salida)) {
        [pscustomobject]@{ Combo = ($k.Name -replace ', ', '/'); N = $k.Count; Prom = Prom ($k.Group | ForEach-Object { D $_.resultado_pct })
                           Gana = 100 * @($k.Group | Where-Object { (D $_.resultado_pct) -gt 0 }).Count / $k.Count }
    }
    $mejor = $combos | Sort-Object Prom -Descending | Select-Object -First 1
    $humano = Prom ($mias | Where-Object { $_.velocidad -eq 'normal' } | ForEach-Object { D $_.resultado_pct })
    # 3) Exit liquidity: ella gano y la copia humana (salida billetera) perdio en el mismo token
    $usados = 0; $comparables = 0
    foreach ($tok in $propio.Keys) {
        $ch = @($mias | Where-Object { $_.token -eq $tok -and $_.velocidad -eq 'normal' -and $_.salida -eq 'billetera' })
        if (-not $ch.Count) { continue }
        $comparables++
        if ($propio[$tok] -gt 0 -and (D $ch[0].resultado_pct) -lt 0) { $usados++ }
    }
    $flips = @($tenencia | Where-Object { $_ -lt 120 }).Count
    # 4) Veredicto
    $ver = if ($eventos -lt $MinTokens) { 'POCOS DATOS' }
           elseif ($comparables -ge 2 -and $usados / $comparables -ge 0.5) { 'EVITAR (exit liquidity)' }
           elseif ($mejor -and $mejor.Prom -gt $Costo -and $mejor.Gana -ge 40) { 'COPIAR' }
           elseif ($mejor -and $mejor.Prom -lt -10) { 'EVITAR (perdemos)' }
           else { 'MIRAR' }
    [pscustomobject]@{
        nombre = $nombre; billetera = $g.Name; compras = $compras.Count; ventas = $ventas.Count
        tokens = @($compras | Select-Object -Unique token).Count; demora_radar_s = [Math]::Round((Prom ($mov | ForEach-Object { D $_.demora_s })), 0)
        ella_pct = Prom $propio.Values; ella_tokens = $propio.Count
        tenencia_s = if ($tenencia.Count) { [Math]::Round((Prom $tenencia), 0) } else { $null }; flips_2min = $flips
        copiados = $eventos; copia_humano_pct = $humano
        mejor_combo = if ($mejor) { $mejor.Combo } else { '' }; mejor_pct = if ($mejor) { $mejor.Prom } else { $null }; mejor_gana_pct = if ($mejor) { $mejor.Gana } else { $null }
        nos_uso_de_salida = "$usados/$comparables"; veredicto = $ver
    }
}
$orden = @{ 'COPIAR' = 0; 'MIRAR' = 1; 'POCOS DATOS' = 2; 'EVITAR (perdemos)' = 3; 'EVITAR (exit liquidity)' = 4 }
$filas = @($filas | Sort-Object @{ e = { $orden[$_.veredicto] } }, @{ e = { if ($null -eq $_.mejor_pct) { -999 } else { $_.mejor_pct } }; Descending = $true })

"KAISER RANKING - plata de MENTIRA. Radar: $($radar.Count) movimientos. Copias cerradas: $($copias.Count)."
"Ella% = como le fue a la billetera. Copia% = como nos fue copiandola (ya con ~$Costo% de costos). 'Nos uso' = ella gano y la copia normal perdio."
''
"{0,-14} {1,4} {2,4} {3,7} {4,7} {5,6} {6,5} {7,8} {9,-18} {8,7} {10,7} {11}" -f 'billetera', 'comp', 'vent', 'ella%', 'tiene_s', 'flips', 'copia', 'normal%', 'mejor%', 'mejor combo', 'nos uso', 'veredicto'
foreach ($f in $filas) {
    "{0,-14} {1,4} {2,4} {3,7} {4,7} {5,6} {6,5} {7,8} {9,-18} {8,7} {10,7} {11}" -f $f.nombre, $f.compras, $f.ventas, (F $f.ella_pct), (F $f.tenencia_s '0'),
        $f.flips_2min, $f.copiados, (F $f.copia_humano_pct), (F $f.mejor_pct), $f.mejor_combo, $f.nos_uso_de_salida, $f.veredicto
}
$filas | Export-Csv (Join-Path $reg 'kaiser_ranking.csv') -NoTypeInformation -Encoding UTF8
''
$dem = Prom ($radar | ForEach-Object { D $_.demora_s })
"Demora promedio del radar: $([Math]::Round($dem)) s (con el RPC gratis se atrasa; con Helius seria ~2-5 s)."
if ($copias.Count -lt 100) { "Ojo: con $($copias.Count) copias es poco. Un veredicto sirve recien con $MinTokens+ tokens copiados por billetera, y mejor 20+." }
