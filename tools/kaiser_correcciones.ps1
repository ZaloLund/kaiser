# kaiser_correcciones.ps1 - VENTAS SIN COTIZACION (19/12, decision de Z). Se carga con ". kaiser_correcciones.ps1". Plata de MENTIRA.
# Si al vender no hay cotizacion, trader.csv anota -100 % y ESO NO SE PISA. Aca va aparte el resultado con el ultimo precio visto, con marca:
#   vieja  antes del 19/12 el bot no reintentaba: casi todas fueron una falla de la consulta
#   nueva  se reintento 10 min y nunca aparecio una cotizacion (motivo "sin_cotizacion"): puede ser una perdida real
# Por eso se muestran siempre los DOS numeros y nunca se usa solo el ultimo precio. Archivo: trader_correcciones.csv
$CAB_CORR = 'id,origen,marca,resultado_pct_original,resultado_pct_visto,resultado_usd_visto,hora_salida'
function FilasCsv([string]$r) {
    if (-not (Test-Path $r)) { return }
    $fs = [IO.FileStream]::new($r, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $x = $sr.ReadToEnd(); $sr.Close(); $x | ConvertFrom-Csv
}
function LeerCorrecciones([string]$carpeta) {   # id -> @{ pct; usd }. Las parejas llevan el id "P|<id de la estrategia>"
    $ic = [Globalization.CultureInfo]::InvariantCulture; $r = @{}
    foreach ($x in (FilasCsv (Join-Path $carpeta 'trader_correcciones.csv'))) { $r[$x.id] = @{ pct = [double]::Parse($x.resultado_pct_visto, $ic); usd = [double]::Parse($x.resultado_usd_visto, $ic) } }
    $r
}
function AnotarCorreccion([string]$carpeta, [string]$id, [string]$origen, [string]$marca, [double]$original, [double]$visto, [double]$usd, [string]$hora) {
    $ic = [Globalization.CultureInfo]::InvariantCulture; $f = Join-Path $carpeta 'trader_correcciones.csv'
    if (-not (Test-Path $f)) { Add-Content $f $CAB_CORR -Encoding UTF8 }
    Add-Content $f ((@($id, $origen, $marca, $original.ToString('0.####', $ic), $visto.ToString('0.####', $ic), $usd.ToString('0.######', $ic), $hora)) -join ',') -Encoding UTF8
}
function CorregirViejas([string]$carpeta) {   # agrega las que falten (ventas en cero sin correccion). Se puede correr siempre: no repite
    $ic = [Globalization.CultureInfo]::InvariantCulture; $ya = LeerCorrecciones $carpeta
    $cero = @(FilasCsv (Join-Path $carpeta 'trader.csv') | Where-Object { $_.id -and $_.motivo -eq 'tiempo' -and "$($_.sol_out)" -ne '' -and [double]::Parse($_.sol_out, $ic) -eq 0 -and -not $ya.ContainsKey($_.id) })
    if (-not $cero.Count) { return }
    $q = @{}; foreach ($x in $cero) { $q[$x.id] = $null }
    foreach ($l in ([IO.File]::ReadLines((Join-Path $carpeta 'trader_trayecto.csv')))) { $v = $l -split ','; if ($v.Count -eq 3 -and $q.ContainsKey($v[0])) { $q[$v[0]] = $v[2].Trim() } }
    foreach ($x in $cero) {
        if ($null -eq $q[$x.id]) { continue }
        $p = [double]::Parse($q[$x.id], $ic); $u = $p / 100 * [double]::Parse($x.sol_in, $ic) * [double]::Parse($x.sol_usd, $ic)
        AnotarCorreccion $carpeta $x.id 'trader' 'vieja' ([double]::Parse($x.resultado_pct, $ic)) $p $u $x.hora_salida
        "  correccion: $($x.id) figura $($x.resultado_pct) %, ultimo precio visto $($q[$x.id]) %"
    }
}
