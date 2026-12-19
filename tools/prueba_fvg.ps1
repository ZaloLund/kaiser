# prueba_fvg.ps1 - prueba la estrategia K con velas inventadas. Falla en rojo si cambia una regla fija.
. (Join-Path $PSScriptRoot 'kaiser_fvg.ps1')
$script:mal = 0
function Revisar([string]$n, $esp, $sal) { if ("$esp" -eq "$sal") { "ok    $n" } else { "FALLA ${n}: esperaba $esp, salio $sal"; $script:mal++ } }
function Vela($t, $o, $h, $l, $c, $cer = $true) { @{ t = $t * 300; o = $o; h = $h; l = $l; c = $c; cerrada = $cer } }
function Huecos($extra, $ahora) {   # 15 velas quietas (rango 2 cada una) + las del caso
    $v = @(for ($k = 0; $k -lt 15; $k++) { Vela $k 100 101 99 100 }) + @($extra)
    @(HuecosFVG $v $ahora)
}
$a = 17 * 300
$x = @((Vela 15 100 110 100 110), (Vela 16 110 112 106 111))   # hueco: 101 -> 106
$g = @(Huecos $x $a)
Revisar 'encuentra el hueco' 1 $g.Count
Revisar 'bordes' '101 106' "$($g[0].abajo) $($g[0].arriba)"
Revisar 'arriba del borde no entra' 'False' (TocaFVG $g[0] 106.5)
Revisar 'en el borde entra' 'True' (TocaFVG $g[0] 106)
Revisar 'debajo del hueco no vale' 'False' (TocaFVG $g[0] 100)
Revisar 'stop minimo 8' 8 (StopFVG $g[0] 106)
Revisar 'stop maximo 35' 35 (StopFVG @{ abajo = 50 } 100)
Revisar 'stop en el borde de abajo' 20 (StopFVG @{ abajo = 80 } 100)
Revisar 'el segundo regreso no cuenta' 0 @(Huecos ($x + @(Vela 17 111 112 105 111)) (18 * 300)).Count
Revisar 'la vela en curso todavia cuenta' 1 @(Huecos ($x + @(Vela 17 111 112 105 105 $false)) (17 * 300 + 60)).Count
Revisar 'vela sin cerrar no arma hueco' 0 @(Huecos @((Vela 15 100 110 100 110), (Vela 16 110 112 106 111 $false)) $a).Count
Revisar 'vence pasadas las 4 h' 0 @(Huecos $x ($a + 4 * 3600 + 1)).Count
Revisar 'a las 4 h justas vale' 1 @(Huecos $x ($a + 4 * 3600)).Count
Revisar 'hueco chico no cuenta' 0 @(Huecos @((Vela 15 100 110 100 110), (Vela 16 110 112 101.5 111)) $a).Count
Revisar 'hueco bajista no cuenta' 0 @(Huecos @((Vela 15 100 100 90 90), (Vela 16 90 94 88 89)) $a).Count
Revisar 'velas salteadas no cuentan' 0 @(Huecos @((Vela 16 100 110 100 110), (Vela 18 110 112 106 111)) (19 * 300)).Count
if ($script:mal) { exit 1 }
