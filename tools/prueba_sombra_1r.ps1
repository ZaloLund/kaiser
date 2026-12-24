# prueba_sombra_1r.ps1 - 23/12: el informe de la sombra 1R no muestra resultados antes de las cifras fijadas, y despues los cuenta bien.
$d = Join-Path ([IO.Path]::GetTempPath()) ("s1r_" + [guid]::NewGuid().ToString('N')); New-Item -ItemType Directory $d | Out-Null
function Filas($n) { $l = @('id,estrategia,hora_entrada,hora_salida,motivo,real_pct,sombra_pct,sombra_cerro,completa')
    for ($k = 1; $k -le $n; $k++) { $e = if ($k % 3) { 'A' } else { 'E' }; $c = [int]($k % 10 -lt 3); $r = -10.0; $s = if ($c) { -8.0 } else { -10.0 }
        $l += "{0}-{1},{0},2027-01-{2:00} 10:00:00,x,stop_loss,{3},{4},{5},1" -f $e, $k, (1 + $k % 28), $r.ToString([Globalization.CultureInfo]::InvariantCulture), $s.ToString([Globalization.CultureInfo]::InvariantCulture), $c }
    Set-Content (Join-Path $d 'trader_sombra_1r.csv') $l -Encoding UTF8 }
$sc = Join-Path $PSScriptRoot 'kaiser_sombra_1r.ps1'
Filas 300; $a = (& $sc -Carpeta $d) -join "`n"
if ($a -notmatch 'Todavia no se mira' -or $a -match 'veredicto') { throw "con pocas operaciones mostro resultados:`n$a" }
Filas 2400; $b = (& $sc -Carpeta $d) -join "`n"
if ($b -notmatch 'veredicto: PASA' -or $b -notmatch 'PERDIENDO') { throw "con muchas operaciones no dio PASA y PERDIENDO:`n$b" }
Remove-Item $d -Recurse -Force; 'prueba_sombra_1r: ok'
