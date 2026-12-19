# kaiser_trader_activa.ps1 - AUTONOMIA del trader (16/12, pedido de Zalo: «que puedan operar por si mismos»). Plata de MENTIRA, en SOMBRA:
# decide sola que estrategia + salida queda ACTIVA (la que se informa a Zalo). No cambia montos, SL/TP ni filtros de lo que corre.
#  1) Por estrategia elige la salida (kaiser_salidas.ps1) que mejor promedio da en la PRIMERA mitad de sus trades. Solo esa va al gate.
#  2) GATE (el mismo del resumen, con 2 % de costo extra): 50+ trades; gana en las 2 mitades; promedio > 0 y mejor que el azar E con
#     LA MISMA salida; gana en 3 de 4 bloques de tiempo. Si pasa queda ACTIVA, con esa salida fija.
#  3) ACTIVA se revisa cada 30 operaciones nuevas (entradas posteriores a activarse). Si esas 30 pierden, vuelve sola a prueba, y para
#     activarse otra vez necesita pasar el gate entero con trades POSTERIORES a la caida (los de antes ya fallaron).
#  4) Si ninguna pasa, dice cual esta mas cerca y que le falta. Las retiradas por la evolucion no pueden activarse.
# Estado: trader_activa.json. Cambios: trader_activa_hist.csv. Corre al arrancar el trader (cada ~6 h). -SoloVer no guarda nada.
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'), [switch]$SoloVer, [int]$Bloque = 30)
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
. (Join-Path $PSScriptRoot 'kaiser_salidas.ps1')
$fA = Join-Path $Carpeta 'trader_activa.json'; $fH = Join-Path $Carpeta 'trader_activa_hist.csv'; $fV = Join-Path $Carpeta 'trader_variantes.json'
$DESDE = @{ A = '2026-12-09 12:00:00' }   # igual que la evolucion: A cambio de reglas ese dia
$fecha = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv)
function Texto($v) { if ($v -is [datetime]) { $v.ToString('yyyy-MM-dd HH:mm:ss', $inv) } else { [string]$v } }   # pwsh 7 convierte fechas al leer JSON
$act = [Collections.ArrayList]::new(); $caidas = @{}
if (Test-Path $fA) { $j = Get-Content $fA -Raw | ConvertFrom-Json
    foreach ($a in @($j.activas | Where-Object { $_ })) { [void]$act.Add([pscustomobject]@{ id = $a.id; salida = $a.salida; desde = (Texto $a.desde); revisadas = [int]$a.revisadas }) }
    if ($j.caidas) { foreach ($p in $j.caidas.PSObject.Properties) { $caidas[$p.Name] = Texto $p.Value } } }
$ret = @(); if (Test-Path $fV) { $ret = @((Get-Content $fV -Raw | ConvertFrom-Json).retiradas | Where-Object { $_ }) }
$t = @(TradesConTrayecto $Carpeta | Sort-Object hora); $azar = @($t | Where-Object { $_.e -eq 'E' })
$avisos = [Collections.ArrayList]::new()
function Anota([string]$accion, [string]$id, [string]$salida, [string]$det) {
    [void]$avisos.Add("  $accion $id ($salida): $det")
    if (-not $SoloVer) { if (-not (Test-Path $fH)) { Add-Content $fH 'fecha,accion,id,salida,detalle' -Encoding UTF8 }; Add-Content $fH ("$fecha,$accion,$id,$salida," + ($det -replace ',', ';')) -Encoding UTF8 } }
# --- revisar las activas, de a bloques completos de $Bloque operaciones ---
foreach ($a in @($act)) {
    $nuevos = @($t | Where-Object { $_.e -eq $a.id -and $_.hora -gt $a.desde } | ForEach-Object { $_.n[$a.salida] })
    while ($nuevos.Count -ge $a.revisadas + $Bloque) {
        $s = Suma $nuevos[$a.revisadas..($a.revisadas + $Bloque - 1)]; $a.revisadas += $Bloque
        if ($s -lt 0) { Anota 'VUELVE_A_PRUEBA' $a.id $a.salida ("perdio {0:0.00} en {1} operaciones" -f $s, $Bloque); $caidas[$a.id] = $fecha; [void]$act.Remove($a); break }
        Anota 'SIGUE_ACTIVA' $a.id $a.salida ("gano {0:0.00} en {1} operaciones" -f $s, $Bloque) } }
foreach ($a in @($act)) { if ($a.id -in $ret) { Anota 'VUELVE_A_PRUEBA' $a.id $a.salida 'la retiro la evolucion'; $caidas[$a.id] = $fecha; [void]$act.Remove($a) } }
# --- gate de las demas ---
$cand = foreach ($id in @($t | ForEach-Object { $_.e } | Where-Object { $_ -ne 'E' } | Sort-Object -Unique)) {
    if ($id -in $ret -or @($act | Where-Object { $_.id -eq $id }).Count) { continue }
    $g = @($t | Where-Object { $_.e -eq $id -and (-not $DESDE[$id] -or $_.hora -ge $DESDE[$id]) -and (-not $caidas[$id] -or $_.hora -gt $caidas[$id]) }); $n = $g.Count; if ($n -lt 2) { continue }
    $h = [int][Math]::Floor($n / 2); $mejor = 'base'; $mv = [double]::NegativeInfinity
    foreach ($s in $SALIDAS) { $v = Suma ($g[0..($h - 1)] | ForEach-Object { $_.n[$s] }); if ($v -gt $mv + 1e-9) { $mv = $v; $mejor = $s } }   # empate: gana la base
    $x = @($g | ForEach-Object { $_.n[$mejor] }); $m2 = Suma $x[$h..($n - 1)]; $m = (Suma $x) / $n
    $va = if ($azar.Count) { (Suma ($azar | ForEach-Object { $_.n[$mejor] })) / $azar.Count } else { $null }
    $bq = 0; for ($b = 0; $b -lt 4; $b++) { $i0 = [int][Math]::Floor($b * $n / 4); $i1 = [int][Math]::Floor(($b + 1) * $n / 4) - 1; if ($i1 -ge $i0 -and (Suma $x[$i0..$i1]) -gt 0) { $bq++ } }
    $f = @(); if ($n -lt 50) { $f += "faltan $(50 - $n) operaciones" }; if ($mv -le 0 -or $m2 -le 0) { $f += ("no gana en las 2 mitades ({0:+0.00;-0.00} / {1:+0.00;-0.00} $)" -f $mv, $m2) }
    if ($m -le 0 -or $null -eq $va -or $m -le $va) { $f += ("promedio {0:+0.00;-0.00} $ por operacion (comparacion {1:+0.00;-0.00})" -f $m, $va) }; if ($bq -lt 3) { $f += "gana en $bq de 4 bloques" }
    [pscustomobject]@{ id = $id; salida = $mejor; n = $n; prom = $m; falta = $f } }
foreach ($x in @($cand | Where-Object { $_.falta.Count -eq 0 })) {
    [void]$act.Add([pscustomobject]@{ id = $x.id; salida = $x.salida; desde = $fecha; revisadas = 0 }); Anota 'ACTIVA' $x.id $x.salida ("paso el gate con {0} operaciones y promedio {1:0.00}" -f $x.n, $x.prom) }
# --- informe ---
"AUTONOMIA (sombra, plata de mentira): " + $(if ($act.Count) { 'ACTIVA ' + (($act | ForEach-Object { "$($_.id) con salida $($_.salida) desde $($_.desde)" }) -join ' | ') } else { 'ninguna activa, todas a prueba' })
$avisos
$resto = @($cand | Where-Object { $_.falta.Count } | Sort-Object { $_.falta.Count }, { -$_.prom })   # menos requisitos pendientes; empate: mejor promedio. Con menos de 10 operaciones no se nombra
$cerca = @($resto | Where-Object { $_.n -ge 10 }) | Select-Object -First 1
if ($cerca) { "  la mas cerca: {0} (salida {1}, {2} operaciones). Le falta: {3}" -f $cerca.id, $cerca.salida, $cerca.n, ($cerca.falta -join '; ') }
if ($resto.Count) {
    foreach ($x in $resto) { "    {0,-4} {1,-9} {2,3} op, prom {3:+0.00;-0.00} $, {4} requisitos pendientes" -f $x.id, $x.salida, $x.n, $x.prom, $x.falta.Count } }
if (-not $SoloVer) { $cj = [ordered]@{}; foreach ($k in $caidas.Keys) { $cj[$k] = $caidas[$k] }
    [ordered]@{ fecha = $fecha; activas = @($act); caidas = $cj; mas_cerca = $(if ($cerca) { [ordered]@{ id = $cerca.id; salida = $cerca.salida; operaciones = $cerca.n; falta = @($cerca.falta) } } else { $null }) } | ConvertTo-Json -Depth 5 | Set-Content $fA -Encoding UTF8 }
