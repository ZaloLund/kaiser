# kaiser_radar_freno.ps1 - EL RADAR PRIMERO (16/12; regla nueva de Z el 17/12). Dice si la medicion de billeteras tiene que frenarse.
# Solo lee lo que el radar guarda. Las billeteras de -Excluir (sus rafagas ensucian la cuenta) no entran en la comparacion; se anotan aparte.
#  -Base: mide las 2 h antes de -Ahora (parte con mas de -MaxDemora s, mediana y p90) y escribe el JSON de la base.
#  sin -Base: compara los ultimos -VentanaMin min (desde -Desde) contra -BaseJson y escribe «ok» o «FRENO: motivo».
#  Frena si: la parte tardia es mas del doble de la base y hay -MinTardias o mas; la mediana sube mas de -MaxSubeMed s; el radar pierde una
#  lectura o tiene fallas seguidas; no da senales hace -MaxViejoMin min; o la medicion sale por la misma IP que el radar.
param([Parameter(Mandatory)][string]$Carpeta, [switch]$Base, [string]$BaseJson = '', [string]$Desde = '', [string]$Ahora = '',
    [string]$LectPrev = '', [int]$MaxPerdidas = 3, [double]$MaxPerdidasPct = 1, [string]$MiIp = '', [string[]]$Excluir = @(), [double]$MaxDemora = 10, [int]$VentanaMin = 30, [int]$BaseMin = 120,
    [int]$MinTardias = 5, [double]$MaxSubeMed = 3, [int]$MaxViejoMin = 45, [int]$MinMediana = 10, [switch]$SinEstado)
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$tAhora = if ($Ahora) { [datetime]::ParseExact($Ahora, 'yyyy-MM-dd HH:mm:ss', $inv) } else { Get-Date }
function Tramo([datetime]$a, [datetime]$b) {
    $fs = [IO.FileStream]::new((Join-Path $Carpeta 'kaiser_radar.csv'), 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $l = @($sr.ReadToEnd() -split "`r?`n"); $sr.Close()
    $sa = $a.ToString('yyyy-MM-dd HH:mm:ss', $inv); $sb = $b.ToString('yyyy-MM-dd HH:mm:ss', $inv); $d = [Collections.Generic.List[double]]::new(); $fuera = 0; $fueraT = 0
    foreach ($x in $l) { $v = $x -split ','; $n = 0; if ($v.Count -lt 11 -or $v[0] -lt $sa -or $v[0] -ge $sb -or -not [double]::TryParse($v[2], [Globalization.NumberStyles]::Float, $inv, [ref]$n)) { continue }
        if ($v[3] -in $Excluir) { $fuera++; if ($n -gt $MaxDemora) { $fueraT++ }; continue }; $d.Add($n) }
    $o = @($d | Sort-Object); $t = @($o | Where-Object { $_ -gt $MaxDemora }).Count
    [pscustomobject]@{ desde = $sa; hasta = $sb; n = $o.Count; tardias = $t; parte = $(if ($o.Count) { [Math]::Round($t / $o.Count, 4) } else { 0 })
        mediana = $(if ($o.Count) { $o[[int][Math]::Floor(($o.Count - 1) / 2)] } else { 0 }); p90 = $(if ($o.Count) { $o[[int][Math]::Floor(0.9 * ($o.Count - 1))] } else { 0 })
        aparte_n = $fuera; aparte_tardias = $fueraT } }
if ($Base) { Tramo $tAhora.AddMinutes(-$BaseMin) $tAhora | ConvertTo-Json -Compress; return }
if (-not $SinEstado) { $f = Join-Path $Carpeta 'kaiser_radar_estado.json'
    if (-not (Test-Path $f)) { 'FRENO: el radar no tiene estado'; return }
    $e = Get-Content $f -Raw | ConvertFrom-Json; $viejo = ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [int64]$e.t_oye) / 60
    if ($viejo -ge $MaxViejoMin) { 'FRENO: el radar no da senales hace {0:0} min' -f $viejo; return }
    if ([int]$e.fallas -ge $MaxPerdidas) { "FRENO: el radar lleva $($e.fallas) lecturas fallidas seguidas"; return }
    # 18/12 (Z): lecturas perdidas DESDE el control anterior (-LectPrev guarda los contadores): frena con 3 o mas, o con mas del 1 %. Una sola no
    # frena nunca (con pocas lecturas, 1 ya pasa del 1 %). Los contadores vuelven a 0 en cada corrida del radar.
    if ($LectPrev) { $ok1 = [int]$e.lecturas_ok; $mal1 = [int]$e.lecturas_mal; $a = if (Test-Path $LectPrev) { Get-Content $LectPrev -Raw | ConvertFrom-Json } else { [pscustomobject]@{ ok = $ok1; mal = $mal1 } }
        $dOk = $ok1 - [int]$a.ok; $dMal = $mal1 - [int]$a.mal; if ($dOk -lt 0 -or $dMal -lt 0) { $dOk = $ok1; $dMal = $mal1 }
        @{ ok = $ok1; mal = $mal1 } | ConvertTo-Json -Compress | Set-Content $LectPrev -Encoding Ascii
        if ($dMal -ge $MaxPerdidas -or ($dMal -ge 2 -and 100 * $dMal / ($dOk + $dMal) -gt $MaxPerdidasPct)) { "FRENO: el radar perdio $dMal de $($dOk + $dMal) lecturas desde el control anterior"; return } }
    if ($MiIp -and "$($e.ip)" -eq $MiIp) { 'FRENO: la medicion sale por la misma IP que el radar'; return } }
if ($BaseJson) { $b = Get-Content $BaseJson -Raw | ConvertFrom-Json
    $ini = $tAhora.AddMinutes(-$VentanaMin); if ($Desde) { $d0 = [datetime]::ParseExact($Desde, 'yyyy-MM-dd HH:mm:ss', $inv); if ($d0 -gt $ini) { $ini = $d0 } }
    $v = Tramo $ini $tAhora; $info = "tardias {0} de {1} ({2:0.0}%, base {3:0.0}%), mediana {4} s (base {5}); aparte {6} con {7} tardias" -f $v.tardias, $v.n, (100 * $v.parte), (100 * [double]$b.parte), $v.mediana, $b.mediana, $v.aparte_n, $v.aparte_tardias
    if ($v.tardias -ge $MinTardias -and $v.parte -gt 2 * [double]$b.parte) { "FRENO: llegan tarde mas del doble que antes: $info"; return }
    if ($v.n -ge $MinMediana -and [double]$v.mediana -gt [double]$b.mediana + $MaxSubeMed) { "FRENO: la demora tipica subio mas de $MaxSubeMed s: $info"; return }
    "ok: $info"; return }
'ok'
