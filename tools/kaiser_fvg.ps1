# kaiser_fvg.ps1 - ESTRATEGIA K: FVG alcista (18/12, pedido de Z). Reglas fijadas ANTES de ver un resultado: no ajustar despues de mirar.
# Velas de 5 min CERRADAS y seguidas. Hueco: minimo de la vela i > maximo de la vela i-2, de 0.25 x ATR(14) o mas (ATR = promedio simple
# del rango verdadero de las 14 velas que terminan en i). Vale 4 h desde que cierra i, y solo el PRIMER regreso al borde de arriba.
# Velas: @{ t = inicio (unix); o; h; l; c; cerrada }, viejas -> nuevas.
function HuecosFVG($v, [double]$ahora, [double]$MinAtr = 0.25, [double]$MaxHoras = 4) {
    $n = @($v).Count
    for ($i = 14; $i -lt $n; $i++) {
        if (-not $v[$i].cerrada -or $v[$i].t - $v[$i - 2].t -ne 600 -or $ahora - ($v[$i].t + 300) -gt $MaxHoras * 3600) { continue }
        $abajo = $v[$i - 2].h; $arriba = $v[$i].l
        if ($arriba -le $abajo) { continue }
        $s = 0.0
        for ($k = $i - 13; $k -le $i; $k++) {
            $p = $v[$k - 1].c
            $s += [Math]::Max($v[$k].h - $v[$k].l, [Math]::Max([Math]::Abs($v[$k].h - $p), [Math]::Abs($v[$k].l - $p)))
        }
        $atr = $s / 14
        if ($atr -le 0 -or ($arriba - $abajo) -lt $MinAtr * $atr) { continue }
        # ya volvio en una vela cerrada = el primer regreso paso. En la vela en curso todavia es el primero, si el precio sigue ahi (TocaFVG)
        $paso = $false
        for ($k = $i + 1; $k -lt $n; $k++) { if ($v[$k].cerrada -and $v[$k].l -le $arriba) { $paso = $true; break } }
        if (-not $paso) { [pscustomobject]@{ t = $v[$i].t; arriba = $arriba; abajo = $abajo; atr = $atr } }
    }
}
function TocaFVG($h, [double]$precio) { $precio -gt $h.abajo -and $precio -le $h.arriba }   # por debajo del hueco entero ya no vale
function StopFVG($h, [double]$precio) { [Math]::Round([Math]::Min(35, [Math]::Max(8, 100 * ($precio - $h.abajo) / $precio)), 1) }   # objetivo = 2 x stop
