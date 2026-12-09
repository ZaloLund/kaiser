# kaiser_termometro_min.ps1 - TERMOMETRO DE MEMECOINS minuto a minuto, para que Zeta (bot de BTC) lo mida en sombra (8/12).
# Una fila por minuto, SOLO numeros agregados (nada de billeteras ni tokens): se publica en la rama «termometro» del repo
# publico ZaloLund/kaiser, en termometro/termometro_kaiser.csv. Plata de MENTIRA: no compra nada.
# termometro 0-100: compras de la ultima hora contra el promedio por hora de las ultimas 24 h (50 = normal, 100 = el doble o mas).
# estado: frio (<35), tibio (35-65), caliente (>65).
param([int]$MaxMinutos = 60, [string]$Radar = '', [string]$Salida = '')
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$base = Split-Path $PSScriptRoot -Parent
if (-not $Radar) { $Radar = Join-Path $base 'registros\kaiser_radar.csv' }
if (-not $Salida) { $Salida = Join-Path $base 'registros\termometro_kaiser.csv' }
$CAB = 'hora_utc,termometro,estado,compras_5m,billeteras_5m,sol_cambio_15m_pct,compras_60m,compras_prom_hora_24h,sol_comprado_60m,ventas_60m'
$dir = Split-Path $Salida -Parent; if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
if (-not (Test-Path $Salida)) { Set-Content $Salida $CAB -Encoding Ascii }
function Unix([string]$h) { [DateTimeOffset]::new([datetime]::ParseExact($h, 'yyyy-MM-dd HH:mm:ss', $inv)).ToUnixTimeSeconds() }
$ev = [Collections.Generic.List[object]]::new(); $leidas = 0; $hdr = $null
function Leer {
    try { $fs = [IO.FileStream]::new($Radar, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs, [Text.Encoding]::UTF8)
        $todas = @($sr.ReadToEnd() -split "`r?`n" | Where-Object { $_ }); $sr.Close() } catch { return }
    if (-not $todas.Count) { return }
    if (-not $script:hdr) { $script:hdr = $todas[0].Trim([char]0xFEFF) -split ','; $script:leidas = 1 }
    for ($i = $script:leidas; $i -lt $todas.Count; $i++) {
        $v = $todas[$i] -split ','; if ($v.Count -lt 11) { continue }
        $r = @{}; for ($k = 0; $k -lt $script:hdr.Count; $k++) { $r[$script:hdr[$k]] = $v[$k] }
        try { $ev.Add([pscustomobject]@{ t = (Unix $r.hora_tx); tipo = $r.tipo; w = $r.billetera; sol = [double]::Parse($r.sol, $inv) }) } catch {}
    }
    $script:leidas = $todas.Count
}
function SolCambio15 {
    try { $f = [DateTimeOffset]::UtcNow
        $v = @(Invoke-RestMethod "https://api.exchange.coinbase.com/products/SOL-USD/candles?granularity=60&start=$($f.AddMinutes(-20).ToString('yyyy-MM-ddTHH:mm:ssZ'))&end=$($f.ToString('yyyy-MM-ddTHH:mm:ssZ'))" -Headers @{ 'User-Agent' = 'kaiser' } -TimeoutSec 8)
        if ($v.Count -eq 1) { $v = @($v[0]) }
        if ($v.Count -ge 16) { return [Math]::Round(100 * ([double]$v[0][4] / [double]$v[15][4] - 1), 3) } } catch {}
    ''
}
"KAISER TERMOMETRO (por minuto, solo numeros agregados) -> $Salida"
$fin = (Get-Date).AddMinutes($MaxMinutos)
while ((Get-Date) -lt $fin) {
    $ahora = [DateTimeOffset]::UtcNow; $t = $ahora.ToUnixTimeSeconds()
    Leer
    $ev.RemoveAll({ param($e) $e.t -lt $t - 86400 }) | Out-Null
    $c5 = @($ev | Where-Object { $_.tipo -eq 'COMPRA' -and $_.t -ge $t - 300 })
    $c60 = @($ev | Where-Object { $_.tipo -eq 'COMPRA' -and $_.t -ge $t - 3600 })
    $c24 = @($ev | Where-Object { $_.tipo -eq 'COMPRA' }).Count
    $horas = [Math]::Max(1, [Math]::Min(24, ($t - (($ev | Measure-Object t -Minimum).Minimum)) / 3600))
    $prom = $c24 / $horas
    $termo = if ($prom -gt 0) { [Math]::Min(100, [Math]::Round(50 * $c60.Count / $prom)) } else { 0 }
    $estado = if ($termo -gt 65) { 'caliente' } elseif ($termo -ge 35) { 'tibio' } else { 'frio' }
    $sol60 = ($c60 | ForEach-Object { $_.sol } | Measure-Object -Sum).Sum; if ($null -eq $sol60) { $sol60 = 0 }
    $fila = @($ahora.ToString('yyyy-MM-ddTHH:mm:00Z', $inv), $termo, $estado, $c5.Count, @($c5 | Select-Object -Unique w).Count, (SolCambio15),
        $c60.Count, [Math]::Round($prom, 2), [Math]::Round($sol60, 3), @($ev | Where-Object { $_.tipo -eq 'VENTA' -and $_.t -ge $t - 3600 }).Count) | ForEach-Object { [string]::Format($inv, '{0}', $_) }
    for ($i = 0; $i -lt 5; $i++) { try { Add-Content $Salida ($fila -join ',') -Encoding Ascii; break } catch { Start-Sleep -Milliseconds 200 } }
    $espera = 60 - [DateTimeOffset]::UtcNow.Second   # al minuto siguiente
    Start-Sleep -Seconds ([Math]::Max(1, $espera))
}
