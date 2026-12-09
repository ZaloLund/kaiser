# kaiser_btc_analista.ps1 - KAISER ANALISTA DE BTC para Zeta (8/12, pedido de Zalo). Plata de MENTIRA: no opera nada.
# Cada minuto lee las velas publicas de Coinbase (1 m, 5 m, 15 m, 1 h) y sugiere para la ventana de 15 min de Kalshi
# «Up», «Down» o «esperar», con confianza (50-95) y el motivo. ZETA DECIDE: esto es una opinion mas, que Zeta mide en sombra.
# Que mira: tendencia (EMA 9/21 en cada marco), estructura de 15 m (maximos/minimos mas altos o mas bajos), ruptura (BOS)
# o cambio de caracter (CHoCH) en 15 m y 5 m, vela fuerte o mecha de rechazo en 5 m con su volumen, si el precio esta
# dentro de un FVG (hueco) de 5 m o 15 m, zonas (maximos/minimos de 15 m y 1 h) y si es la PRIMERA visita, donde esta el
# precio contra la apertura de la ventana de 15 min, y el contexto (contexto_btc.txt: Fed, noticias -> «esperar»).
# Es autonomo (sin claves): Zeta tambien lo puede correr en su propia corrida con -UnaVez.
# Uso: kaiser_btc_analista.ps1 [-MaxMinutos 60] [-Salida btc\analista_btc.csv] [-Json btc\analista_btc.json] [-Contexto contexto_btc.txt] [-UnaVez]
param([int]$MaxMinutos = 60, [string]$Salida = '', [string]$Json = '', [string]$Contexto = '', [switch]$UnaVez, [double]$Umbral = 3)
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$base = Split-Path $PSScriptRoot -Parent
if (-not $Salida) { $Salida = Join-Path $base 'registros\analista_btc.csv' }
if (-not $Json) { $Json = [IO.Path]::ChangeExtension($Salida, '.json') }
if (-not $Contexto) { $Contexto = Join-Path $base 'contexto_btc.txt' }
$CAB = 'hora_utc,btc,sugerencia,confianza,puntaje,ventana_inicio_utc,ventana_apertura,dist_apertura_pct,min_en_ventana,tend_1h,tend_15m,tend_5m,tend_1m,estructura_15m,ruptura_15m,ruptura_5m,vela_5m,vol_5m_x,fvg,zona,contexto,motivo'
$dir = Split-Path $Salida -Parent; if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
if (-not (Test-Path $Salida)) { Set-Content $Salida $CAB -Encoding Ascii }

function Velas([int]$seg, [int]$n) {
    $f = [DateTimeOffset]::UtcNow; $i = $f.AddSeconds(-$seg * $n)
    $r = @(Invoke-RestMethod "https://api.exchange.coinbase.com/products/BTC-USD/candles?granularity=$seg&start=$($i.ToString('yyyy-MM-ddTHH:mm:ssZ'))&end=$($f.ToString('yyyy-MM-ddTHH:mm:ssZ'))" -Headers @{ 'User-Agent' = 'kaiser-analista' } -TimeoutSec 10)
    if ($r.Count -eq 1) { $r = @($r[0]) }
    $o = foreach ($v in $r) { [pscustomobject]@{ t = [long]$v[0]; l = [double]$v[1]; h = [double]$v[2]; o = [double]$v[3]; c = [double]$v[4]; v = [double]$v[5] } }
    @($o | Sort-Object t)
}
function Ema($xs, [int]$n) { $k = 2 / ($n + 1); $e = $xs[0]; foreach ($x in $xs) { $e = $x * $k + $e * (1 - $k) }; $e }
function Tend($vs) {   # +1 / -1 / 0 con la vela cerrada
    $c = @($vs[0..($vs.Count - 2)] | ForEach-Object { $_.c }); $p = $c[-1]; $e9 = Ema $c 9; $e21 = Ema $c 21
    if ($p -gt $e9 -and $e9 -gt $e21) { 1 } elseif ($p -lt $e9 -and $e9 -lt $e21) { -1 } else { 0 }
}
function Pivotes($vs) {   # fractales de 2 velas (solo cerradas)
    $hi = @(); $lo = @()
    for ($i = 2; $i -lt $vs.Count - 3; $i++) {
        $x = $vs[$i]
        if ($x.h -gt $vs[$i - 1].h -and $x.h -gt $vs[$i - 2].h -and $x.h -ge $vs[$i + 1].h -and $x.h -ge $vs[$i + 2].h) { $hi += [pscustomobject]@{ i = $i; p = $x.h } }
        if ($x.l -lt $vs[$i - 1].l -and $x.l -lt $vs[$i - 2].l -and $x.l -le $vs[$i + 1].l -and $x.l -le $vs[$i + 2].l) { $lo += [pscustomobject]@{ i = $i; p = $x.l } }
    }
    @{ hi = $hi; lo = $lo }
}
function Estructura($pv) {
    if ($pv.hi.Count -lt 2 -or $pv.lo.Count -lt 2) { return 0 }
    $hh = $pv.hi[-1].p -gt $pv.hi[-2].p; $hl = $pv.lo[-1].p -gt $pv.lo[-2].p
    if ($hh -and $hl) { 1 } elseif (-not $hh -and -not $hl) { -1 } else { 0 }
}
function Ruptura($vs, $pv, [int]$est) {   # 'BOS+' 'BOS-' 'CHoCH+' 'CHoCH-' o ''
    if (-not $pv.hi.Count -or -not $pv.lo.Count) { return '' }
    $c = $vs[-2].c; $prev = $vs[-3].c
    if ($c -gt $pv.hi[-1].p -and $prev -le $pv.hi[-1].p) { if ($est -lt 0) { 'CHoCH+' } else { 'BOS+' } }
    elseif ($c -lt $pv.lo[-1].p -and $prev -ge $pv.lo[-1].p) { if ($est -gt 0) { 'CHoCH-' } else { 'BOS-' } }
    else { '' }
}
function Fvg($vs, [double]$p) {   # +1 si el precio esta en un hueco alcista sin llenar, -1 bajista
    for ($i = $vs.Count - 2; $i -ge [Math]::Max(2, $vs.Count - 40); $i--) {
        $a = $vs[$i - 2]; $b = $vs[$i]
        if ($b.l -gt $a.h) { $lo = $a.h; $hi = $b.l; $lleno = @($vs[($i + 1)..($vs.Count - 1)] | Where-Object { $_.l -le $lo }).Count
            if (-not $lleno -and $p -ge $lo -and $p -le $hi) { return 1 } }
        if ($b.h -lt $a.l) { $hi = $a.l; $lo = $b.h; $lleno = @($vs[($i + 1)..($vs.Count - 1)] | Where-Object { $_.h -ge $hi }).Count
            if (-not $lleno -and $p -ge $lo -and $p -le $hi) { return -1 } }
    }
    0
}
function Contexto {
    if (-not (Test-Path $Contexto)) { return '' }
    $ahora = Get-Date
    foreach ($l in (Get-Content $Contexto -Encoding UTF8)) {
        if ($l -match '^\s*(\d{4}-\d{2}-\d{2} \d{2}:\d{2})\s*\|\s*(.+)$') {
            $t = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm', $inv)
            $tz = [TimeZoneInfo]::FindSystemTimeZoneById($(if ($IsLinux) { 'America/Los_Angeles' } else { 'Pacific Standard Time' }))
            $tl = [TimeZoneInfo]::ConvertTime($ahora, $tz)
            $dm = ($tl - $t).TotalMinutes
            if ($dm -ge -15 -and $dm -le 30) { return ($Matches[2].Trim() -replace '[,;]', ' ') }
        }
    }
    ''
}
function Analizar {
    $v1 = Velas 60 120; $v5 = Velas 300 120; $v15 = Velas 900 120; $v60 = Velas 3600 120
    $p = $v1[-1].c; $ahora = [DateTimeOffset]::UtcNow; $tu = $ahora.ToUnixTimeSeconds()
    $pts = 0.0; $mot = [Collections.Generic.List[string]]::new()
    function Suma([double]$x, [string]$txt) { $script:pts += $x; if ($x -ne 0) { $mot.Add(("{0}({1:+0.0;-0.0})" -f $txt, $x)) } }
    $t60 = Tend $v60; $t15 = Tend $v15; $t5 = Tend $v5; $t1 = Tend $v1
    $script:pts = 0.0
    Suma (1.0 * $t60) 'tend1h'; Suma (1.0 * $t15) 'tend15m'; Suma (0.5 * $t5) 'tend5m'; Suma (0.5 * $t1) 'tend1m'
    $pv15 = Pivotes $v15; $e15 = Estructura $pv15; Suma (1.0 * $e15) $(if ($e15 -gt 0) { 'estructura15m_alcista' } else { 'estructura15m_bajista' })
    $r15 = Ruptura $v15 $pv15 $e15
    switch ($r15) { 'BOS+' { Suma 1 'BOS15m' } 'BOS-' { Suma -1 'BOS15m' } 'CHoCH+' { Suma 1.5 'CHoCH15m' } 'CHoCH-' { Suma -1.5 'CHoCH15m' } }
    $pv5 = Pivotes $v5; $r5 = Ruptura $v5 $pv5 (Estructura $pv5)
    switch ($r5) { 'BOS+' { Suma 0.5 'BOS5m' } 'BOS-' { Suma -0.5 'BOS5m' } 'CHoCH+' { Suma 1 'CHoCH5m' } 'CHoCH-' { Suma -1 'CHoCH5m' } }
    # Vela de 5 m recien cerrada: fuerte o mecha, con su volumen
    $k = $v5[-2]; $rng = $k.h - $k.l; $prom = ($v5[($v5.Count - 22)..($v5.Count - 3)] | ForEach-Object { $_.h - $_.l } | Measure-Object -Average).Average
    $volx = [Math]::Round($k.v / [Math]::Max(1e-9, ($v5[($v5.Count - 22)..($v5.Count - 3)] | Measure-Object v -Average).Average), 2)
    $vela = ''
    if ($rng -gt 0) {
        $cuerpo = [Math]::Abs($k.c - $k.o) / $rng; $sup = ($k.h - [Math]::Max($k.o, $k.c)) / $rng; $inf = ([Math]::Min($k.o, $k.c) - $k.l) / $rng
        $m = if ($volx -ge 1.5) { 1.5 } else { 1 }
        if ($cuerpo -ge 0.7 -and $rng -ge 1.5 * $prom) { $d = [Math]::Sign($k.c - $k.o); $vela = $(if ($d -gt 0) { 'fuerte_up' } else { 'fuerte_down' }); Suma ($d * $m) 'vela5m_fuerte' }
        elseif ($sup -ge 0.6) { $vela = 'mecha_arriba'; Suma (-0.75 * $m) 'rechazo_arriba5m' }
        elseif ($inf -ge 0.6) { $vela = 'mecha_abajo'; Suma (0.75 * $m) 'rechazo_abajo5m' }
    }
    $f = Fvg $v15 $p; if (-not $f) { $f = Fvg $v5 $p }
    Suma (0.5 * $f) $(if ($f -gt 0) { 'FVG_alcista' } else { 'FVG_bajista' })
    # Zonas: pivotes de 15 m y 1 h; primera visita = nadie la toco despues de formarse
    $zona = ''; $banda = $p * 0.0015
    foreach ($par in @(@($v15, $pv15), @($v60, (Pivotes $v60)))) {
        $vs = $par[0]; $pv = $par[1]
        foreach ($z in @($pv.lo | ForEach-Object { [pscustomobject]@{ i = $_.i; p = $_.p; tipo = 'soporte' } }) + @($pv.hi | ForEach-Object { [pscustomobject]@{ i = $_.i; p = $_.p; tipo = 'resistencia' } })) {
            if ([Math]::Abs($p - $z.p) -le $banda) {
                $tocada = @($vs[($z.i + 3)..($vs.Count - 2)] | Where-Object { $_.l -le $z.p + $banda -and $_.h -ge $z.p - $banda }).Count
                if (-not $tocada) { $zona = "$($z.tipo)_primera_visita"; Suma $(if ($z.tipo -eq 'soporte') { 0.75 } else { -0.75 }) $zona; break }
                elseif (-not $zona) { $zona = "$($z.tipo)_ya_tocada" }
            }
        }
        if ($zona -like '*primera*') { break }
    }
    # Ventana de 15 min de Kalshi: donde esta el precio contra la apertura
    $ini = $tu - ($tu % 900); $ap = ($v1 | Where-Object { $_.t -eq $ini } | Select-Object -First 1)
    $apertura = if ($ap) { $ap.o } else { $p }
    $dist = 100 * ($p / $apertura - 1); $minV = [Math]::Round(($tu - $ini) / 60, 1)
    $atr = 100 * ($v15[($v15.Count - 21)..($v15.Count - 2)] | ForEach-Object { ($_.h - $_.l) / $_.c } | Measure-Object -Average).Average
    $w = [Math]::Max(-2, [Math]::Min(2, 4 * $dist / [Math]::Max(0.01, $atr))) * (0.5 + $minV / 15)
    Suma ([Math]::Round($w, 2)) 'vs_apertura_ventana'
    $ctx = Contexto
    $pt = [Math]::Round($script:pts, 2)
    $sug = if ($ctx) { 'esperar' } elseif ($pt -ge $Umbral) { 'Up' } elseif ($pt -le -$Umbral) { 'Down' } else { 'esperar' }
    $conf = if ($sug -eq 'esperar') { 50 } else { [Math]::Min(95, [Math]::Round(50 + 6 * [Math]::Abs($pt))) }
    if ($ctx) { $mot.Insert(0, "contexto:$ctx") }
    # 9/12 (dato de Zeta): de 0:00 a 6:30 LA (sesion de Europa) la sugerencia perdia (-2.8c). Se sigue publicando, pero con
    # confianza BAJA (max 45) para que Zeta la separe; se revisa cuando haya mas datos.
    $tzLA = [TimeZoneInfo]::FindSystemTimeZoneById($(if ($IsLinux) { 'America/Los_Angeles' } else { 'Pacific Standard Time' }))
    $hLA = [TimeZoneInfo]::ConvertTime($ahora, $tzLA); $minLA = $hLA.Hour * 60 + $hLA.Minute
    if ($sug -ne 'esperar' -and $minLA -lt 390) { $conf = [Math]::Min($conf, 45); $mot.Insert(0, 'franja_europa(baja_confianza)') }
    $fmt = { param($x) switch ($x) { 1 { 'up' } -1 { 'down' } default { 'neutral' } } }
    [ordered]@{
        hora_utc = $ahora.ToString('yyyy-MM-ddTHH:mm:00Z', $inv); btc = $p; sugerencia = $sug; confianza = $conf; puntaje = $pt
        ventana_inicio_utc = [DateTimeOffset]::FromUnixTimeSeconds($ini).ToString('yyyy-MM-ddTHH:mm:00Z', $inv); ventana_apertura = $apertura
        dist_apertura_pct = [Math]::Round($dist, 3); min_en_ventana = $minV
        tend_1h = (& $fmt $t60); tend_15m = (& $fmt $t15); tend_5m = (& $fmt $t5); tend_1m = (& $fmt $t1)
        estructura_15m = $(switch ($e15) { 1 { 'alcista' } -1 { 'bajista' } default { 'rango' } }); ruptura_15m = $r15; ruptura_5m = $r5
        vela_5m = $vela; vol_5m_x = $volx; fvg = $(switch ($f) { 1 { 'alcista' } -1 { 'bajista' } default { '' } }); zona = $zona; contexto = $ctx
        motivo = ($mot -join '; ')
    }
}
$fin = (Get-Date).AddMinutes($MaxMinutos)
do {
    try {
        $a = Analizar
        $fila = foreach ($k in ($CAB -split ',')) { ([string]::Format($inv, '{0}', $a[$k])) -replace ',', ' ' }
        for ($i = 0; $i -lt 5; $i++) { try { Add-Content $Salida ($fila -join ',') -Encoding Ascii; break } catch { Start-Sleep -Milliseconds 200 } }
        $a | ConvertTo-Json | Set-Content $Json -Encoding UTF8
        "{0}  BTC {1}  -> {2} ({3}) puntaje {4}  | {5}" -f $a.hora_utc, $a.btc, $a.sugerencia, $a.confianza, $a.puntaje, $a.motivo
    } catch { "error de analisis: $($_.Exception.Message)" }
    if ($UnaVez) { break }
    Start-Sleep -Seconds ([Math]::Max(1, 61 - [DateTimeOffset]::UtcNow.Second))
} while ((Get-Date) -lt $fin)
