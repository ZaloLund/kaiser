# kaiser_radar_alerta.ps1 - AVISO si el radar esta CIEGO (16/12). Lee kaiser_radar_estado.json y distingue:
#   «no hubo compras» (oye y puede leer: todo bien, no avisa)  de  «no pude leer» (2 h sin oir el websocket o sin una lectura buena).
# La nube lo corre cada 15 min desde afuera del radar: si el radar se cae, los tiempos quedan viejos y avisa igual.
# Avisa 1 vez por corte y repite cada 24 h si sigue (kaiser_radar_aviso.json). Canal: variable NTFY_TOPIC, nunca se imprime.
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'), [double]$Horas = 2, [switch]$SoloVer)
$f = Join-Path $Carpeta 'kaiser_radar_estado.json'; $fa = Join-Path $Carpeta 'kaiser_radar_aviso.json'
if (-not (Test-Path $f)) { '  radar: todavia sin estado'; return }
$e = Get-Content $f -Raw | ConvertFrom-Json; $ah = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$so = ($ah - [int64]$e.t_oye) / 3600; $sl = ($ah - [int64]$e.t_lee) / 3600; $tot = [int]$e.lecturas_ok + [int]$e.lecturas_mal
$parte = $tot -ge 20 -and [int]$e.lecturas_mal -ge 0.3 * $tot   # lee, pero se le escapa 30 % o mas (16/12: transacciones version 1)
$ciego = $so -ge $Horas -or $sl -ge $Horas -or $parte
$sw = if ([int64]$e.t_swap) { 'ultima operacion vista hace {0:0.0} h' -f (($ah - [int64]$e.t_swap) / 3600) } else { 'ninguna operacion vista todavia' }
if ($ciego) { $que = if ($so -ge $Horas) { 'no recibe avisos de la red hace {0:0.0} h' -f $so } elseif ($sl -lt $Horas) { 'no pudo leer {0} de {1} operaciones en esta corrida ({2} de un formato que no conoce)' -f $e.lecturas_mal, $tot, [int]$e.version_desconocida } else { 'no puede leer las operaciones hace {0:0.0} h ({1} fallas seguidas)' -f $sl, $e.fallas }
    "  radar CIEGO: $que; $sw" } elseif ([int]$e.fallas) { "  radar con {0} lecturas fallidas seguidas, la ultima buena hace {1:0.0} h; {2}" -f $e.fallas, $sl, $sw } else { "  radar bien: oye y lee (fuente $($e.fuente)); $sw" }
if ($SoloVer) { return }
$ult = if (Test-Path $fa) { [int64](Get-Content $fa -Raw | ConvertFrom-Json).t } else { 0 }
if (-not $ciego) { if ($ult) { @{ t = 0 } | ConvertTo-Json | Set-Content $fa -Encoding Ascii }; return }
if ($ult -and $ah - $ult -lt 86400) { return }
if ($env:NTFY_TOPIC) { try {
    Invoke-RestMethod "https://ntfy.sh/$($env:NTFY_TOPIC)" -Method Post -TimeoutSec 10 -Headers @{ Title = 'KAISER: radar ciego'; Priority = 'high' } -Body "El radar $que. No es que no haya compras: no las ve todas. Avisale a Z en el chat Kaiser." | Out-Null
    @{ t = $ah } | ConvertTo-Json | Set-Content $fa -Encoding Ascii; '  aviso mandado' } catch { '  no pude mandar el aviso (se reintenta en 15 min)' } }
