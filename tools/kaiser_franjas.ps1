# kaiser_franjas.ps1 - LA HORA COMO VARIABLE de Kaiser (9/12, pedido de Zalo: «que sepa hacer su propio trenching»). Plata de MENTIRA.
# Parte el dia (hora de LA) en 8 franjas de 3 h y, con los resultados que ya tiene, marca cada franja:
#   buena = gana en las 2 mitades de tiempo (6+ trades en cada una) | mala = pierde en las 2 | neutra = lo demas | sin_datos
# Se recalcula solo con cada dato nuevo. Lo usan kaiser_real.ps1 (copia en vivo) y kaiser_trader.ps1:
#   anotan en cada compra la franja y su estado (SOMBRA). Con -UsarFranjas (apagado) compran a la mitad en las franjas malas.
# Corrido solo, imprime la tabla y la prueba en sombra: ¿las compras hechas en franja «mala» rindieron peor que el resto?
#   kaiser_franjas.ps1 [-Carpeta registros]
# (sin param: se carga con «. kaiser_franjas.ps1» desde otros scripts; corrido solo toma la carpeta como 1er argumento)
$FRANJAS = @('12-3am', '3-6am', '6-9am', '9am-12', '12-3pm', '3-6pm', '6-9pm', '9pm-12')
function Franja([datetime]$t) { $FRANJAS[[int][Math]::Floor($t.Hour / 3)] }   # $t en hora de LA (la nube corre con TZ=America/Los_Angeles)
function LeerCsv([string]$f) { if (-not (Test-Path $f)) { return @() }; $fs = [IO.FileStream]::new($f, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $x = $sr.ReadToEnd(); $sr.Close(); @($x | ConvertFrom-Csv) }
function TablaFranjas($filas, [string]$colHora, [string]$colRes, [int]$MinMitad = 6) {
    # $filas: trades cerrados (hora de entrada 'yyyy-MM-dd HH:mm:ss' y resultado en $). Devuelve franja -> @{ estado; n; m1; m2 }
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $f = @($filas | Where-Object { $_.$colHora -and "$($_.$colRes)" -ne '' } | Sort-Object $colHora)
    $tab = @{}; foreach ($k in $FRANJAS) { $tab[$k] = @{ estado = 'sin_datos'; n = 0; m1 = 0.0; m2 = 0.0 } }
    if ($f.Count -lt 2) { return $tab }
    $corte = $f[[int]($f.Count / 2)].$colHora
    foreach ($k in $FRANJAS) {
        $g = @($f | Where-Object { (Franja ([datetime]::ParseExact($_.$colHora, 'yyyy-MM-dd HH:mm:ss', $ci))) -eq $k })
        $a = @($g | Where-Object { $_.$colHora -lt $corte } | ForEach-Object { [double]::Parse($_.$colRes, $ci) })
        $b = @($g | Where-Object { $_.$colHora -ge $corte } | ForEach-Object { [double]::Parse($_.$colRes, $ci) })
        $m1 = if ($a.Count) { ($a | Measure-Object -Average).Average } else { 0 }; $m2 = if ($b.Count) { ($b | Measure-Object -Average).Average } else { 0 }
        $est = if ($a.Count -lt $MinMitad -or $b.Count -lt $MinMitad) { 'sin_datos' } elseif ($m1 -gt 0 -and $m2 -gt 0) { 'buena' } elseif ($m1 -lt 0 -and $m2 -lt 0) { 'mala' } else { 'neutra' }
        $tab[$k] = @{ estado = $est; n = $g.Count; m1 = $m1; m2 = $m2 }
    }
    $tab
}
if ($MyInvocation.InvocationName -ne '.') {
    $Carpeta = if ($args.Count) { $args[0] } else { Join-Path (Split-Path $PSScriptRoot -Parent) 'registros' }
    $inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
    $real = @(LeerCsv (Join-Path $Carpeta 'kaiser_real.csv') | Where-Object { $_.estado -eq 'cerrada' })
    $tra = @(LeerCsv (Join-Path $Carpeta 'trader.csv') | Where-Object { $_.estrategia -ne 'E' })
    "FRANJAS HORARIAS (hora LA; buena/mala = gana/pierde en las 2 mitades con 6+ trades en cada una)"
    foreach ($par in @(@('copia en vivo', $real, 'hora_entrada'), @('trader (sin el azar)', $tra, 'hora_entrada'))) {
        $t = TablaFranjas $par[1] $par[2] 'resultado_usd'
        "  {0}: " -f $par[0] + (($FRANJAS | ForEach-Object { "{0} {1}({2})" -f $_, $t[$_].estado, $t[$_].n }) -join ' | ')
        $s = @($par[1] | Where-Object { $_.franja_estado })
        if ($s.Count) {
            $ma = @($s | Where-Object franja_estado -eq 'mala' | ForEach-Object { [double]::Parse($_.resultado_usd, $inv) })
            $re = @($s | Where-Object franja_estado -ne 'mala' | ForEach-Object { [double]::Parse($_.resultado_usd, $inv) })
            "    sombra: compras en franja mala {0} (neto {1:+0.00;-0.00} $) vs resto {2} (neto {3:+0.00;-0.00} $)" -f $ma.Count, ($ma | Measure-Object -Sum).Sum, $re.Count, ($re | Measure-Object -Sum).Sum
        }
    }
}
