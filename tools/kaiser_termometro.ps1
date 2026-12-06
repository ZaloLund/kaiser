# kaiser_termometro.ps1 - TERMOMETRO de memecoins para el bot de BTC (5/12, pedido de Zalo: que los dos bots se ayuden).
# Lee kaiser_radar.csv y escribe SOLO numeros agregados (sin billeteras ni tokens):
#   termometro.json      -> el ultimo dato
#   termometro_hist.csv  -> una fila por corrida (hora_utc,compras_1h,billeteras_1h,sol_comprado_1h,compras_prom_24h,ventas_1h)
# Las horas del radar estan en hora de Los Angeles (TZ del workflow / la PC). Plata de MENTIRA: no compra nada.
param([string]$Carpeta = (Join-Path (Split-Path $PSScriptRoot -Parent) 'registros'))
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$radar = Join-Path $Carpeta 'kaiser_radar.csv'
if (-not (Test-Path $radar)) { "Sin radar todavia"; return }
# Leer compartido: el radar puede estar escribiendo al mismo tiempo
$fs = [IO.File]::Open($radar, 'Open', 'Read', 'ReadWrite')
try { $txt = (New-Object IO.StreamReader($fs)).ReadToEnd() } finally { $fs.Close() }
$filas = @($txt | ConvertFrom-Csv)
$ahora = Get-Date
$h1 = $ahora.AddHours(-1).ToString('yyyy-MM-dd HH:mm:ss', $inv)
$h24 = $ahora.AddHours(-24).ToString('yyyy-MM-dd HH:mm:ss', $inv)
$ult1 = @($filas | Where-Object { $_.hora_tx -ge $h1 })
$c1 = @($ult1 | Where-Object { $_.tipo -eq 'COMPRA' })
$c24 = @($filas | Where-Object { $_.hora_tx -ge $h24 -and $_.tipo -eq 'COMPRA' })
$sol = ($c1 | ForEach-Object { [double]::Parse("$($_.sol)", $inv) } | Measure-Object -Sum).Sum
if ($null -eq $sol) { $sol = 0 }
$o = [ordered]@{
    hora_utc         = $ahora.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $inv)
    compras_1h       = $c1.Count
    billeteras_1h    = @($c1 | Select-Object -Unique billetera).Count
    sol_comprado_1h  = [Math]::Round($sol, 3)
    compras_prom_24h = [Math]::Round($c24.Count / 24, 2)
    ventas_1h        = @($ult1 | Where-Object { $_.tipo -eq 'VENTA' }).Count
}
$o | ConvertTo-Json | Set-Content (Join-Path $Carpeta 'termometro.json') -Encoding UTF8
$hist = Join-Path $Carpeta 'termometro_hist.csv'
if (-not (Test-Path $hist)) { Set-Content $hist ($o.Keys -join ',') -Encoding UTF8 }
Add-Content $hist ((@($o.Values) | ForEach-Object { [string]::Format($inv, '{0}', $_) }) -join ',') -Encoding UTF8
"Termometro: " + (($o.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ')
