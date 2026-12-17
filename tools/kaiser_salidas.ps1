# kaiser_salidas.ps1 - SALIDAS EN SOMBRA del trader (16/12). Se carga con «. kaiser_salidas.ps1». No compra ni vende nada.
# Recalcula cada trade cerrado con otra salida usando su trayecto (trader_trayecto.csv: un punto por minuto o cada 2 puntos).
# El trayecto termina donde el trade cerro de verdad: por eso SOLO se prueban salidas que venden ANTES o igual que la real.
# Las 3 ideas se fijaron el 16/12 antes de ver un resultado. Agregar ideas = mas chances de elegir una por suerte: no sumar sin decirlo.
#   base      la salida real            mitad20   vende la mitad en +20 %, el resto sale como siempre (paga una venta mas de red)
#   trail10   tras +20 %, vende si cae 10 puntos desde el pico      empate20  tras +20 %, vende todo si vuelve a 0 %
# Se vende al precio del punto donde se VE el cruce (no al nivel exacto). Costo extra: $CostoPct % del monto por trade.
$SALIDAS = @('base', 'mitad20', 'trail10', 'empate20')
function LeerCompartido([string]$f) { if (-not (Test-Path $f)) { return @() }; $fs = [IO.FileStream]::new($f, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $x = $sr.ReadToEnd(); $sr.Close(); $x }
function Trayectos([string]$f) {   # id -> lista de puntos (seg, pct) en orden
    $r = @{}; $ic = [Globalization.CultureInfo]::InvariantCulture
    foreach ($l in ((LeerCompartido $f) -split "`n")) { $v = $l.Trim() -split ','; $s = 0.0; $p = 0.0
        if ($v.Count -ne 3 -or -not [double]::TryParse($v[1], 'Float', $ic, [ref]$s) -or -not [double]::TryParse($v[2], 'Float', $ic, [ref]$p)) { continue }
        if (-not $r.ContainsKey($v[0])) { $r[$v[0]] = [Collections.Generic.List[double[]]]::new() }; $r[$v[0]].Add([double[]]@($s, $p)) }
    $r }
function TradesConTrayecto([string]$carpeta, [double]$CostoPct = 2, [double]$RedSol = 0.0005) {
    # Solo trades con trayecto desde el principio (primer punto antes de 2 min). Devuelve el neto en $ YA con el costo extra, por salida.
    $ic = [Globalization.CultureInfo]::InvariantCulture; $tr = Trayectos (Join-Path $carpeta 'trader_trayecto.csv')
    foreach ($x in @((LeerCompartido (Join-Path $carpeta 'trader.csv')) | ConvertFrom-Csv)) {
        if (-not $x.id -or -not $tr.ContainsKey($x.id)) { continue }; $pts = $tr[$x.id]; if ($pts[0][0] -gt 120) { continue }
        $usd = [double]::Parse($x.usd, $ic); $base = [double]::Parse($x.resultado_usd, $ic); $su = [double]::Parse($x.sol_usd, $ic); $mon = [double]::Parse($x.sol_in, $ic) * $su
        $pico = 0.0; $m20 = $null; $t10 = $null; $e20 = $null
        foreach ($p in $pts) { $v = $p[1]; if ($v -gt $pico) { $pico = $v }
            if ($pico -ge 20) { if ($null -eq $m20) { $m20 = $v }; if ($null -eq $t10 -and $v -le $pico - 10) { $t10 = $v }; if ($null -eq $e20 -and $v -le 0) { $e20 = $v } } }
        $c = $CostoPct / 100 * $usd; $n = @{ base = $base - $c }
        $n.mitad20 = if ($null -ne $m20) { $m20 / 200 * $mon + $base / 2 - $RedSol * $su - $c } else { $n.base }
        $n.trail10 = if ($null -ne $t10) { $t10 / 100 * $mon - $c } else { $n.base }
        $n.empate20 = if ($null -ne $e20) { $e20 / 100 * $mon - $c } else { $n.base }
        $pc = 0.0; [void][double]::TryParse($x.pico_pct, 'Float', $ic, [ref]$pc)
        [pscustomobject]@{ e = $x.estrategia; id = $x.id; hora = $x.hora_entrada; salida = $x.hora_salida; motivo = $x.motivo; res = $base; pico = [Math]::Max($pico, $pc); n = $n; cambia = @{ mitad20 = $null -ne $m20; trail10 = $null -ne $t10; empate20 = $null -ne $e20 } } } }
function Suma($z) { if (@($z).Count) { [double](@($z) | Measure-Object -Sum).Sum } else { 0.0 } }
