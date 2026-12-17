# kaiser_radar_freno.ps1 - EL RADAR PRIMERO (16/12): dice si la medicion de billeteras tiene que frenarse. Solo lee los datos que el radar guarda
# cada 15 min. Escribe «ok» o «FRENO: motivo». Frena si, desde que empezo la medicion (-Desde, hora LA): el radar perdio alguna lectura, tiene
# fallas seguidas, 2+ operaciones le llegaron con mas de 10 s, no guarda datos hace 45 min, o las dos corridas salen por la misma IP (mismo limite).
param([Parameter(Mandatory)][string]$Carpeta, [string]$Desde = '', [int]$MalBase = 0, [string]$MiIp = '', [double]$MaxDemora = 10, [int]$MaxViejoMin = 45)
$inv = [Globalization.CultureInfo]::InvariantCulture; $f = Join-Path $Carpeta 'kaiser_radar_estado.json'
if (-not (Test-Path $f)) { 'FRENO: el radar no tiene estado'; return }
$e = Get-Content $f -Raw | ConvertFrom-Json; $viejo = ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [int64]$e.t_oye) / 60
if ($viejo -ge $MaxViejoMin) { 'FRENO: el radar no da senales hace {0:0} min' -f $viejo; return }
if ([int]$e.fallas -gt 0) { "FRENO: el radar lleva $($e.fallas) lecturas fallidas seguidas"; return }
$mal = [int]$e.lecturas_mal; if ($mal -gt $MalBase) { "FRENO: el radar perdio $mal lecturas (antes $MalBase)"; return }   # el contador vuelve a 0 en cada corrida del radar
if ($MiIp -and "$($e.ip)" -eq $MiIp) { 'FRENO: la medicion sale por la misma IP que el radar'; return }
if ($Desde) { $fs = [IO.FileStream]::new((Join-Path $Carpeta 'kaiser_radar.csv'), 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs); $l = @($sr.ReadToEnd() -split "`r?`n"); $sr.Close()
    $n = 0; $max = 0; foreach ($x in $l) { $v = $x -split ','; $d = 0; if ($v.Count -ge 11 -and $v[0] -ge $Desde -and [int]::TryParse($v[2], [ref]$d) -and $d -gt $MaxDemora) { $n++; if ($d -gt $max) { $max = $d } } }
    if ($n -ge 2) { "FRENO: $n operaciones le llegaron al radar con mas de $MaxDemora s (la peor, $max s)"; return } }
'ok'
