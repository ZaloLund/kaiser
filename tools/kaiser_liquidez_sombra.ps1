# kaiser_liquidez_sombra.ps1 - FILTRO DE LIQUIDEZ EN SOMBRA (18/12, pedido de Z). Plata de MENTIRA, solo lee: NO filtra ninguna compra.
# Que habria pasado comprando solo con $30k+ o solo con $100k+ de liquidez. Cuenta SOLO operaciones que entraron desde $Desde
# (los datos viejos fueron los que dieron la idea: no sirven para probarla). K (FVG) va aparte porque ya exige $30k.
# Se compara con el azar E con el MISMO filtro: si el azar mejora igual, lo que ayuda es la liquidez y no la senal.
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'), [string]$Desde = '2026-12-18 17:30:00', [int]$Minimo = 50)
$ic = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $ic
function Num($x) { $v = 0.0; [void][double]::TryParse("$x", 'Float', $ic, [ref]$v); $v }
function Linea($g, [string]$col) {
    $partes = foreach ($min in 0, 30000, 100000) {
        $p = @($g | Where-Object { (Num $_.$col) -ge $min } | ForEach-Object { Num $_.resultado_pct })
        $n = if ($min) { '$' + ($min / 1000) + 'k+' } else { 'todas' }
        if ($p.Count) { "{0}: {1} op, ganaron {2}, prom {3:+0.0;-0.0} %" -f $n, $p.Count, @($p | Where-Object { $_ -gt 0 }).Count, ($p | Measure-Object -Average).Average } else { "${n}: 0 op" }
    }
    $partes -join ' | '
}
function Filas([string]$f) {
    $r = Join-Path $Carpeta $f; if (-not (Test-Path $r)) { return }
    $fs = [IO.FileStream]::new($r, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $x = $sr.ReadToEnd(); $sr.Close(); $x | ConvertFrom-Csv
}
$t = @(Filas 'trader.csv' | Where-Object { $_.hora_entrada -ge $Desde })
$c = @(Filas 'kaiser_real.csv' | Where-Object { $_.estado -eq 'cerrada' -and $_.hora_entrada -ge $Desde })
$sen = @($t | Where-Object { $_.estrategia -ne 'E' -and $_.estrategia -notlike 'K*' })
"LIQUIDEZ EN SOMBRA (solo casos nuevos desde $Desde; no filtra nada)"
"  trader sin azar ni K  " + (Linea $sen 'liq_usd')
"  azar (control E)      " + (Linea @($t | Where-Object { $_.estrategia -eq 'E' }) 'liq_usd')
"  copias de billeteras  " + (Linea $c 'tok_liq_usd')
$n100 = @($sen | Where-Object { (Num $_.liq_usd) -ge 100000 }).Count
if ($n100 -lt $Minimo) { "  no alcanza para decidir: $n100 de $Minimo operaciones con 100k+ de liquidez" }
