# kaiser_salidas_sombra.ps1 - SALIDAS EN SOMBRA del modo en vivo (9/12, pedido de Zalo vía Z). Plata de MENTIRA.
# Con el trayecto real de cada copia (kaiser_real_trayecto.csv: cada cotizacion de venta de Jupiter, cada ~2-5 s) calcula que
# habria dado salir de otra forma, SIN tocar la salida real. Cada regla vende al % de la PRIMERA cotizacion que la dispara
# (asi el «se cae en segundos» queda medido: si el precio salta de -10 % a -45 %, el stop corto vende a -45 %).
# Reglas: real (SL -30/TP +50/24 h) | SL -15 y SL -20 (TP +50) | mitad a +30 % y el resto como la real | salida a 30 min y a 2 h
# (o antes por SL/TP) | cuando la billetera VENDE (primera venta suya del token despues de entrar, o antes por SL/TP).
# Tambien parte el resultado real por cuanto venia subiendo el token al entrar (tok_m5_pct): «copiar solo en el arranque».
# Uso: kaiser_salidas_sombra.ps1 [-Carpeta registros]
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'))
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
function D($x) { if ("$x" -eq '') { return $null }; [double]::Parse("$x", $inv) }
function Leer($f) { if (-not (Test-Path $f)) { return @() }; $fs = [IO.FileStream]::new($f, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $t = $sr.ReadToEnd(); $sr.Close(); @($t | ConvertFrom-Csv) }
function Unix([string]$h) { [DateTimeOffset]::new([datetime]::ParseExact($h, 'yyyy-MM-dd HH:mm:ss', $inv)).ToUnixTimeSeconds() }
$real = @(Leer (Join-Path $Carpeta 'kaiser_real.csv') | Where-Object { $_.estado -eq 'cerrada' })
$tray = @{}; foreach ($t in (Leer (Join-Path $Carpeta 'kaiser_real_trayecto.csv'))) { if (-not $tray[$t.id]) { $tray[$t.id] = [Collections.ArrayList]::new() }; [void]$tray[$t.id].Add(@{ s = (D $t.seg); p = (D $t.pct) }) }
$ventas = @{}; foreach ($r in (Leer (Join-Path $Carpeta 'kaiser_radar.csv'))) { if ($r.tipo -eq 'VENTA') { $k = "$($r.billetera)|$($r.token)"; if (-not $ventas[$k]) { $ventas[$k] = [Collections.ArrayList]::new() }; [void]$ventas[$k].Add((Unix $r.hora_tx)) } }
function Regla($pts, $realPct, [double]$sl, [double]$tp, [double]$tMax) {   # primer punto que dispara; si nada dispara, la salida real
    foreach ($x in $pts) { if ($x.s -le 0) { continue }; if ($x.p -le -$sl -or $x.p -ge $tp -or $x.s -ge $tMax) { return $x.p } }
    $realPct
}
$res = [ordered]@{ 'real (SL30 TP50 24h)' = @(); 'SL15 TP50' = @(); 'SL20 TP50' = @(); 'mitad a +30, resto real' = @(); 'salir a 30 min' = @(); 'salir a 2 h' = @(); 'salir cuando la billetera vende' = @() }
$n = 0
foreach ($c in $real) {
    $pts = $tray[$c.id]; if (-not $pts -or $pts.Count -lt 3) { continue }
    $n++; $u = D $c.usd; $rp = D $c.resultado_pct
    $pts = @($pts | Sort-Object { $_.s })
    $res['real (SL30 TP50 24h)'] += $u * $rp / 100
    $res['SL15 TP50'] += $u * (Regla $pts $rp 15 50 86400) / 100
    $res['SL20 TP50'] += $u * (Regla $pts $rp 20 50 86400) / 100
    $m = $pts | Where-Object { $_.p -ge 30 } | Select-Object -First 1
    $fs = $pts | Where-Object { $_.p -le -30 } | Select-Object -First 1   # el stop real
    $res['mitad a +30, resto real'] += $u * $(if ($m -and (-not $fs -or $m.s -lt $fs.s)) { 0.5 * $m.p + 0.5 * $rp } else { $rp }) / 100
    $res['salir a 30 min'] += $u * (Regla $pts $rp 30 50 1800) / 100
    $res['salir a 2 h'] += $u * (Regla $pts $rp 30 50 7200) / 100
    $tIn = Unix $c.hora_entrada; $v = @($ventas["$($c.billetera)|$($c.token)"] | Where-Object { $_ -gt $tIn } | Sort-Object)
    $res['salir cuando la billetera vende'] += $u * $(if ($v.Count) { Regla $pts $rp 30 50 ($v[0] - $tIn) } else { $rp }) / 100
}
"SALIDAS EN SOMBRA (modo en vivo, plata de mentira): {0} copias cerradas con trayecto" -f $n
foreach ($k in $res.Keys) { $x = @($res[$k]); if (-not $x.Count) { continue }; $s = ($x | Measure-Object -Sum).Sum; $o = @($x | Sort-Object)
    "  {0,-32} neto {1,7:+0.00;-0.00} $ | ganan {2,3} de {3} | sin la mejor {4,7:+0.00;-0.00} $" -f $k, $s, @($x | Where-Object { $_ -gt 0 }).Count, $x.Count, ($s - $o[-1]) }
$cx = @($real | Where-Object { $_.tok_m5_pct -ne '' -and $null -ne $_.tok_m5_pct })
if ($cx.Count) {
    "  por cuanto venia subiendo el token en 5 min al entrar (resultado real):"
    foreach ($b in @(@('cae o plano (<= +3 %)', -1e9, 3), @('arranque (+3 a +15 %)', 3, 15), @('ya salto (> +15 %)', 15, 1e9))) {
        $g = @($cx | Where-Object { (D $_.tok_m5_pct) -gt $b[1] -and (D $_.tok_m5_pct) -le $b[2] })
        if ($g.Count) { "    {0,-24} {1,3} copias  neto {2,7:+0.00;-0.00} $" -f $b[0], $g.Count, (($g | ForEach-Object { D $_.resultado_usd }) | Measure-Object -Sum).Sum } }
}
# 9/12: lo mismo para el TRADER PROPIO (trader_trayecto.csv, cada cotizacion que mueve 2+ puntos o 1 por minuto), por estrategia.
# Suma la regla TRAILING: despues de +20 %, vender si cae 15 puntos desde el pico. Neto con -2 % de costo extra por trade.
function Trailing($pts, $realPct, [double]$sl, [double]$tp, [double]$tr) { $pico = -1e9
    foreach ($x in $pts) { if ($x.s -le 0) { continue }; if ($x.p -gt $pico) { $pico = $x.p }; if ($x.p -le -$sl -or $x.p -ge $tp -or ($pico -ge 20 -and $x.p -le $pico - $tr)) { return $x.p } }
    $realPct }
$tt = @{}; foreach ($t in (Leer (Join-Path $Carpeta 'trader_trayecto.csv'))) { if (-not $tt[$t.id]) { $tt[$t.id] = [Collections.ArrayList]::new() }; [void]$tt[$t.id].Add(@{ s = (D $t.seg); p = (D $t.pct) }) }
$tc = @(Leer (Join-Path $Carpeta 'trader.csv') | Where-Object { $_.id -and $tt[$_.id] -and $tt[$_.id].Count -ge 3 })
if ($tc.Count) {
    "SALIDAS EN SOMBRA del TRADER (neto con -2 % de costo): {0} trades con trayecto" -f $tc.Count
    foreach ($g in ($tc | Group-Object estrategia | Sort-Object Name)) {
        $r = [ordered]@{ real = 0.0; SL15 = 0.0; SL20 = 0.0; 'mitad+30' = 0.0; trailing15 = 0.0; '30min' = 0.0; '2h' = 0.0 }
        foreach ($c in $g.Group) { $u = D $c.usd; $rp = D $c.resultado_pct; $pts = @($tt[$c.id] | Sort-Object { $_.s }); $k = 0.02 * $u
            $r.real += $u * $rp / 100 - $k; $r.SL15 += $u * (Regla $pts $rp 15 50 86400) / 100 - $k; $r.SL20 += $u * (Regla $pts $rp 20 50 86400) / 100 - $k
            $m = $pts | Where-Object { $_.p -ge 30 } | Select-Object -First 1; $r['mitad+30'] += $u * $(if ($m) { 0.5 * $m.p + 0.5 * $rp } else { $rp }) / 100 - $k
            $r.trailing15 += $u * (Trailing $pts $rp 30 50 15) / 100 - $k; $r['30min'] += $u * (Regla $pts $rp 30 50 1800) / 100 - $k; $r['2h'] += $u * (Regla $pts $rp 30 50 7200) / 100 - $k }
        "  {0} ({1}): " -f $g.Name, $g.Count + (($r.Keys | ForEach-Object { "{0} {1:+0.00;-0.00}" -f $_, $r[$_] }) -join ' | ')
    }
}
