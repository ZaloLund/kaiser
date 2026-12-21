# kaiser_trader_evolucion.ps1 - MOTOR QUE APRENDE SOLO del trader de Kaiser (9/12, pedido de Zalo: «que su propio trader haga ganancias»).
# Plata de MENTIRA. Corre solo al arrancar el trader, como mucho 1 vez cada 7 dias (o con -Forzar). Con trader.csv:
#  1) Neto ESTRESADO por trade = resultado - 2 % del monto (costo extra de prioridad/slippage que la cotizacion no ve;
#     la cotizacion de Jupiter ya incluye la comision de 1.25 % de pump.fun y el impacto).
#  2) RETIRA (deja de abrir) toda estrategia o variante con 20+ trades cuyo promedio estresado es negativo Y peor que el azar (E).
#     E nunca se retira: es la vara. 19/12 (Z): tiene que quedar peor con los DOS numeros de las ventas sin cotizacion (-100 % y ultimo
#     precio visto, kaiser_correcciones.ps1). Si no coinciden, sigue en prueba. Lo mismo para crear variantes.
#  3) De la MEJOR (20+ trades, promedio estresado > 0 y > E, y positiva en las 2 mitades) crea 2 VARIANTES: cada una cambia
#     un solo parametro de salida (tp, sl, h o trailing) x0.7 o x1.4. Maximo 12 variantes activas.
# Las variantes entran con la misma senal que su base, con banca propia de $40, y pasan por el mismo gate que todas.
# Registro: trader_variantes.json (variantes, retiradas, ultima corrida) y trader_evolucion.csv (que hizo cada semana).
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'), [switch]$Forzar, [int]$MinTrades = 20, [double]$CostoPct = 2)
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$fVar = Join-Path $Carpeta 'trader_variantes.json'; $fLog = Join-Path $Carpeta 'trader_evolucion.csv'; $fT = Join-Path $Carpeta 'trader.csv'
$BASE = @{ A = @{ tp = 50; sl = 30; h = 6; tr = 0 }; B = @{ tp = 50; sl = 30; h = 6; tr = 0 }; C = @{ tp = 50; sl = 30; h = 24; tr = 0 }; D = @{ tp = 30; sl = 20; h = 6; tr = 0 }
    F = @{ tp = 50; sl = 25; h = 2; tr = 15 }; G = @{ tp = 40; sl = 20; h = 24; tr = 15 }; H = @{ tp = 50; sl = 30; h = 6; tr = 15 }
    I = @{ tp = 40; sl = 20; h = 12; tr = 15 }; J = @{ tp = 30; sl = 20; h = 6; tr = 0 }; K = @{ tp = 40; sl = 20; h = 12; tr = 0 } }
$ahora = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$st = if (Test-Path $fVar) { Get-Content $fVar -Raw | ConvertFrom-Json } else { $null }
$var = [Collections.ArrayList]::new(); $ret = [Collections.ArrayList]::new(); $ult = 0
if ($st) { foreach ($v in @($st.variantes | Where-Object { $_ })) { [void]$var.Add($v) }; foreach ($r in @($st.retiradas | Where-Object { $_ })) { [void]$ret.Add([string]$r) }; $ult = [int64]$st.ultima }
function Guardar { [ordered]@{ ultima = $script:ult; variantes = @($var); retiradas = @($ret) } | ConvertTo-Json -Depth 5 | Set-Content $fVar -Encoding UTF8 }
if (-not $st) { $ult = $ahora; Guardar; "EVOLUCION: arranca el reloj (primera revision en 7 dias)"; return }
if (-not $Forzar -and $ahora - $ult -lt 7 * 86400) { return }
if (-not (Test-Path $fLog)) { Add-Content $fLog 'fecha,accion,id,base,detalle' -Encoding UTF8 }
$fecha = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv)
$c = if (Test-Path $fT) { $fs = [IO.FileStream]::new($fT, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $x = $sr.ReadToEnd(); $sr.Close(); @($x | ConvertFrom-Csv) } else { @() }
$DESDE = @{ A = '2026-12-09 12:00:00' }   # A cambio de reglas el 9/12 (e0eab0d): no se la juzga por sus trades viejos
. (Join-Path $PSScriptRoot 'kaiser_correcciones.ps1'); $corr = LeerCorrecciones $Carpeta
function Est($id, [switch]$Visto) {
    $xs = @($c | Where-Object { $_.estrategia -eq $id -and (-not $DESDE[$id] -or $_.hora_entrada -ge $DESDE[$id]) } | Sort-Object hora_entrada | ForEach-Object { $(if ($Visto -and $_.id -and $corr.ContainsKey($_.id)) { $corr[$_.id].usd } else { [double]::Parse($_.resultado_usd, $inv) }) - $CostoPct / 100 * [double]::Parse($_.usd, $inv) })
    $n = $xs.Count; if (-not $n) { return @{ n = 0; m = 0; m1 = 0; m2 = 0 } }
    $h = [int][Math]::Floor($n / 2)
    @{ n = $n; m = ($xs | Measure-Object -Average).Average; m1 = $(if ($h) { ($xs[0..($h - 1)] | Measure-Object -Sum).Sum } else { 0 }); m2 = ($xs[$h..($n - 1)] | Measure-Object -Sum).Sum }
}
$e = Est 'E'; $eV = Est 'E' -Visto
$ids = @($BASE.Keys) + @($var | Where-Object { $_.activa } | ForEach-Object { $_.id })
$tabla = @{}; $tablaV = @{}; foreach ($id in $ids) { $tabla[$id] = Est $id; $tablaV[$id] = Est $id -Visto }
"EVOLUCION SEMANAL (estresado: -{0} % por trade). Azar E: {1} trades, prom {2:+0.00;-0.00} $ (con el ultimo precio visto {3:+0.00;-0.00} $)" -f $CostoPct, $e.n, $e.m, $eV.m
# 1) retirar
foreach ($id in $ids) { $s = $tabla[$id]; $sV = $tablaV[$id]
    $p1 = $s.m -lt 0 -and $s.m -lt $e.m; $p2 = $sV.m -lt 0 -and $sV.m -lt $eV.m
    if ($id -notin $ret -and $s.n -ge $MinTrades -and $p1 -ne $p2) { "  {0} sigue en prueba: los dos numeros no coinciden ({1:+0.00;-0.00} contra {2:+0.00;-0.00} | con el ultimo precio visto {3:+0.00;-0.00} contra {4:+0.00;-0.00})" -f $id, $s.m, $e.m, $sV.m, $eV.m }
    if ($id -notin $ret -and $s.n -ge $MinTrades -and $p1 -and $p2) {
        [void]$ret.Add($id); foreach ($v in $var) { if ($v.id -eq $id) { $v.activa = $false } }
        Add-Content $fLog ("{0},retira,{1},,{2} trades prom {3:0.00} vs azar {4:0.00}" -f $fecha, $id, $s.n, $s.m, $e.m) -Encoding UTF8
        "  RETIRA {0}: {1} trades, prom {2:+0.00;-0.00} $ (azar {3:+0.00;-0.00})" -f $id, $s.n, $s.m, $e.m } }
# 2) variantes de la mejor
$mejor = $ids | Where-Object { $_ -notin $ret -and $tabla[$_].n -ge $MinTrades -and $tabla[$_].m -gt 0 -and $tabla[$_].m -gt $e.m -and $tabla[$_].m1 -gt 0 -and $tabla[$_].m2 -gt 0 -and $tablaV[$_].m -gt $eV.m } | Sort-Object { $tabla[$_].m } -Descending | Select-Object -First 1
if ($mejor -and @($var | Where-Object { $_.activa }).Count -le 10) {
    $pm = $BASE[$mejor]; $b = $mejor; $padre = $var | Where-Object { $_.id -eq $mejor } | Select-Object -First 1
    if ($padre) { $pm = @{ tp = [double]$padre.tp; sl = [double]$padre.sl; h = [double]$padre.h; tr = [double]$padre.tr }; $b = $padre.base }
    $rnd = [Random]::new([int]($ahora % 100000)); $usados = @{}
    for ($k = 0; $k -lt 2; $k++) {
        do { $par = @('tp', 'sl', 'h', 'tr')[$rnd.Next(4)]; $fac = @(0.7, 1.4)[$rnd.Next(2)] } while ($usados["$par$fac"]); $usados["$par$fac"] = 1
        $nv = @{ tp = $pm.tp; sl = $pm.sl; h = $pm.h; tr = $pm.tr }
        $nv[$par] = if ($par -eq 'tr' -and $pm.tr -eq 0) { 15 } else { [Math]::Round($pm[$par] * $fac, 1) }
        $n = 1; while (@($var | Where-Object { $_.id -eq "$b$n" }).Count) { $n++ }
        $v = [pscustomobject]@{ id = "$b$n"; base = $b; padre = $mejor; tp = $nv.tp; sl = $nv.sl; h = $nv.h; tr = $nv.tr; activa = $true; creada = $fecha }
        [void]$var.Add($v)
        Add-Content $fLog ("{0},crea,{1},{2},hija de {3}: {4} {5} -> {6}" -f $fecha, $v.id, $b, $mejor, $par, $pm[$par], $nv[$par]) -Encoding UTF8
        "  CREA {0} (hija de {1}): {2} {3} -> {4}" -f $v.id, $mejor, $par, $pm[$par], $nv[$par]
    }
} elseif (-not $mejor) { "  ninguna le gana al azar en las 2 mitades con {0}+ trades: no se crean variantes" -f $MinTrades }
$ult = $ahora; Guardar
