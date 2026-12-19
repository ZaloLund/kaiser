# kaiser_real_resumen.ps1 - Resumen del modo «como si fuera de verdad» (kaiser_real.ps1). Plata de MENTIRA.
# Banca, ganadas/perdidas, no llenadas, tiempos reales (billetera -> radar -> orden, y al vender) y la diferencia contra
# la copia simulada de siempre (normal/sl_tp con precio de DexScreener) en las MISMAS compras.
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'), [double]$Banca = 40)
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$f = Join-Path $Carpeta 'kaiser_real.csv'
if (-not (Test-Path $f)) { 'KAISER REAL: todavia sin datos.'; return }
function D($x) { [double]::Parse("$x", $inv) }
function Med($xs) { $o = @($xs | Sort-Object); if (-not $o.Count) { return $null }; $o[[int][Math]::Floor($o.Count / 2)] }
$fs = [IO.FileStream]::new($f, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $rows = @($sr.ReadToEnd() | ConvertFrom-Csv); $sr.Close()
$cer = @($rows | Where-Object estado -eq 'cerrada')
$libre = $Banca; $abiertas = 0; $enJuego = 0
$fe = Join-Path $Carpeta 'kaiser_real_estado.json'
if (Test-Path $fe) { $j = Get-Content $fe -Raw | ConvertFrom-Json; $libre = [double]$j.libre; $ab = @($j.abiertas | ForEach-Object { $_ } | Where-Object { $_ }); $abiertas = $ab.Count; $enJuego = ($ab | ForEach-Object { [double]$_.usd } | Measure-Object -Sum).Sum }
$gan = @($cer | Where-Object { (D $_.resultado_usd) -gt 0 }).Count
$tot = ($cer | ForEach-Object { D $_.resultado_usd } | Measure-Object -Sum).Sum
"KAISER REAL (cotizaciones reales de Jupiter, plata de mentira) | banca `${0:0.00} libre + `${1:0.00} en {2} abiertas (empezo con `${3}){4}" -f $libre, $enJuego, $abiertas, $Banca, (@($j.ajustes | Where-Object { $_ } | ForEach-Object { " | ajuste de banca {0}: {1:+0.00;-0.00} `$ (no es ganancia)" -f $_.hasta, ([double]$_.despues - [double]$_.antes) }) -join '')
"  cerradas {0}: ganaron {1}, perdieron {2} | resultado {3:+0.00;-0.00} $ | no se llenaron {4} | sin plata {5} | billetera mala {6}" -f $cer.Count, $gan, ($cer.Count - $gan), $tot, @($rows | Where-Object estado -eq 'no_lleno').Count, @($rows | Where-Object estado -eq 'sin_plata').Count, @($rows | Where-Object estado -eq 'billetera_mala').Count
$con = @($rows | Where-Object { $_.atraso_entrada_s })
if ($con.Count) {
    "  tiempos (mediana): la billetera compra -> radar la ve {0} s -> nuestra orden entra {1} s | al vender: aviso -> venta {2} s" -f (Med ($con | ForEach-Object { D $_.atraso_radar_s })), (Med ($con | ForEach-Object { D $_.atraso_entrada_s })), (Med ($cer | ForEach-Object { D $_.atraso_salida_s }))
    "  impacto de nuestro monto en el precio (mediana): {0}%" -f (Med ($con | ForEach-Object { D $_.impacto_pct }))
}
# 16/12: VEREDICTO solo con datos limpios (entradas desde kaiser_real_limpio.json) y copias a tiempo (<= 10 s); las tardias van aparte
$fl = Join-Path $Carpeta 'kaiser_real_limpio.json'
if (Test-Path $fl) { $dsd = (Get-Content $fl -Raw | ConvertFrom-Json).desde; if ($dsd -is [datetime]) { $dsd = $dsd.ToString('yyyy-MM-dd HH:mm:ss', $inv) }
    $lim = @($cer | Where-Object { $_.hora_entrada -ge $dsd -and "$($_.atraso_entrada_s)" -ne '' })
    foreach ($g in @(@{ n = 'a tiempo (10 s o menos)'; x = @($lim | Where-Object { (D $_.atraso_entrada_s) -le 10 }) }, @{ n = 'tardias (mas de 10 s, no cuentan)'; x = @($lim | Where-Object { (D $_.atraso_entrada_s) -gt 10 }) })) {
        "  limpias desde {0}, {1}: {2} cerradas, ganaron {3}, {4:+0.00;-0.00;0.00} $ (con `$4 parejos por copia: {5:+0.00;-0.00;0.00} $){6}" -f $dsd, $g.n, $g.x.Count, @($g.x | Where-Object { (D $_.resultado_usd) -gt 0 }).Count, [double](($g.x | ForEach-Object { D $_.resultado_usd } | Measure-Object -Sum).Sum), [double](($g.x | ForEach-Object { 0.04 * (D $_.resultado_pct) } | Measure-Object -Sum).Sum), $(if (@($g.x | Where-Object { (D $_.usd) -gt 4.01 }).Count) { " OJO: $(@($g.x | Where-Object { (D $_.usd) -gt 4.01 }).Count) entraron con mas de `$4 (error del 15 al 16/12)" }) } }
$frs = Join-Path $Carpeta 'kaiser_radar_estado.json'
if (Test-Path $frs) { & (Join-Path $PSScriptRoot 'kaiser_radar_alerta.ps1') -Carpeta $Carpeta -SoloVer }
# Mismas compras en la copia simulada (normal / sl_tp, precio de DexScreener)
$fc = Join-Path $Carpeta 'kaiser_copias.csv'
if ($cer.Count -and (Test-Path $fc)) {
    . (Join-Path $PSScriptRoot 'kaiser_copias_validas.ps1')
    $sim = @{}; foreach ($c in (CopiasValidas $fc)) { if ($c.velocidad -eq 'normal' -and $c.salida -eq 'sl_tp' -and $c.resultado_pct -ne '') { $sim[$c.id] = D $c.resultado_pct } }
    $par = @($cer | Where-Object { $sim.ContainsKey($_.id) })
    if ($par.Count) {
        $r = ($par | ForEach-Object { D $_.resultado_pct } | Measure-Object -Average).Average
        $s = ($par | ForEach-Object { $sim[$_.id] } | Measure-Object -Average).Average
        "  vs la simulada en las mismas {0} compras: real {1:+0.0;-0.0}% por copia vs simulada {2:+0.0;-0.0}% (diferencia {3:+0.0;-0.0} pts)" -f $par.Count, $r, $s, ($r - $s)
    }
}
