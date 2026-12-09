# kaiser_narrativa.ps1 - RADAR DE NARRATIVA de Kaiser (8/12, OK de Zalo). EN SOMBRA: plata de mentira, nunca compra nada.
# Cada -CadaMin minutos busca en DexScreener cada palabra de narrativas.txt y anota los tokens NUEVOS de Solana (par creado
# hace menos de -EdadMaxH horas) cuyo nombre o simbolo la contiene. Desde que lo ve, sigue su precio 24 h: cuanto subio
# a 1 h, 3 h, 6 h y 24 h, su maximo y minimo, y cuando toco por primera vez +50 % y -30 % (para comparar «salir el mismo dia»
# contra aguantar). Al cumplir 24 h escribe una fila en narrativa.csv. Estado: narrativa_seguimiento.json.
# Nota: la busqueda de DexScreener devuelve los 30 pares mas relevantes por palabra; un token nuevo que nadie opera puede no
# aparecer. Para una narrativa caliente alcanza (justo los que se mueven son los que aparecen).
param([int]$MaxMinutos = 60, [string]$Carpeta = '', [int]$CadaMin = 5, [double]$EdadMaxH = 24, [string]$Palabras = '')
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$base = Split-Path $PSScriptRoot -Parent
$reg = if ($Carpeta) { $Carpeta } else { Join-Path $base 'registros' }
if (-not $Palabras) { $Palabras = Join-Path $base 'narrativas.txt' }
$fOut = Join-Path $reg 'narrativa.csv'; $fEst = Join-Path $reg 'narrativa_seguimiento.json'
$CAB = 'token,simbolo,nombre,palabra,hora_vista,edad_par_h,precio_0,liq_usd_0,fdv_0,pct_1h,pct_3h,pct_6h,pct_24h,max_pct,min_pct,min_hasta_tp50,min_hasta_sl30,hora_max'
if (-not (Test-Path $fOut)) { Add-Content $fOut $CAB -Encoding UTF8 }
$H = @{ 'User-Agent' = 'kaiser-narrativa' }
function AhoraS { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
function Hora([double]$s) { [DateTimeOffset]::FromUnixTimeSeconds([int64]$s).ToLocalTime().ToString('yyyy-MM-dd HH:mm', $inv) }
function Leer-Palabras { @(Get-Content $Palabras -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') -and $_.Length -ge 2 } | Select-Object -Unique) }
function Coincide([string]$txt, [string]$p) { $txt -match ('(?i)(^|[^a-z0-9])' + [regex]::Escape($p).Replace('\ ', '[\s_-]*') + '([^a-z0-9]|$)') }
$seg = @{}
if (Test-Path $fEst) { $j = Get-Content $fEst -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $seg[$p.Name] = $p.Value } }
function Guardar { $seg | ConvertTo-Json -Depth 4 | Set-Content $fEst -Encoding UTF8 }
function Precios([string[]]$mints) {
    $r = @{}
    for ($i = 0; $i -lt $mints.Count; $i += 30) {
        $lote = $mints[$i..([Math]::Min($i + 29, $mints.Count - 1))] -join ','
        try { $pares = Invoke-RestMethod "https://api.dexscreener.com/tokens/v1/solana/$lote" -Headers $H -TimeoutSec 15 } catch { continue }
        foreach ($p in ($pares | ForEach-Object { $_ })) {
            $m = $p.baseToken.address; if (-not $p.priceUsd) { continue }
            $liq = if ($p.liquidity) { [double]$p.liquidity.usd } else { 0 }
            if (-not $r.ContainsKey($m) -or $liq -gt $r[$m].liq) { $r[$m] = @{ precio = [double]$p.priceUsd; liq = $liq } }
        }
        Start-Sleep -Milliseconds 300
    }
    $r
}
function Pct($a, $b) { [Math]::Round(100 * ([double]$a / [double]$b - 1), 2) }
"KAISER NARRATIVA (en sombra, nunca compra): {0} palabras, {1} tokens en seguimiento." -f (Leer-Palabras).Count, $seg.Count
$fin = (Get-Date).AddMinutes($MaxMinutos)
while ((Get-Date) -lt $fin) {
    $t0 = Get-Date; $ahora = AhoraS; $nuevos = 0
    # 1) Buscar tokens nuevos por palabra
    foreach ($pal in (Leer-Palabras)) {
        try { $res = Invoke-RestMethod ("https://api.dexscreener.com/latest/dex/search?q=" + [uri]::EscapeDataString($pal)) -Headers $H -TimeoutSec 15 } catch { continue }
        foreach ($p in @($res.pairs | ForEach-Object { $_ } | Where-Object { $_.chainId -eq 'solana' -and $_.pairCreatedAt -and $_.priceUsd })) {
            $m = $p.baseToken.address
            if ($seg.ContainsKey($m) -or $m -eq 'So11111111111111111111111111111111111111112') { continue }
            $edad = ($ahora * 1000 - [double]$p.pairCreatedAt) / 3600000
            if ($edad -gt $EdadMaxH) { continue }
            if (-not ((Coincide $p.baseToken.name $pal) -or (Coincide $p.baseToken.symbol $pal))) { continue }
            $seg[$m] = [pscustomobject]@{ token = $m; simbolo = ($p.baseToken.symbol -replace '[,\r\n]', ' '); nombre = ($p.baseToken.name -replace '[,\r\n]', ' '); palabra = $pal
                t0 = $ahora; edad_par_h = [Math]::Round($edad, 2); precio_0 = [double]$p.priceUsd
                liq_usd_0 = $(if ($p.liquidity) { [double]$p.liquidity.usd } else { 0 }); fdv_0 = $(if ($p.fdv) { [double]$p.fdv } else { 0 })
                pct_1h = $null; pct_3h = $null; pct_6h = $null; pct_24h = $null; max_pct = 0; min_pct = 0; t_tp50 = $null; t_sl30 = $null; t_max = $ahora }
            $nuevos++
            "{0}  NUEVO «{1}»: {2} ({3}) par de {4:0.0} h, liq `${5:0}" -f (Get-Date).ToString('h:mm tt', $inv), $pal, $seg[$m].simbolo, $seg[$m].nombre, $edad, $seg[$m].liq_usd_0
        }
        Start-Sleep -Milliseconds 400
    }
    # 2) Seguir precios de los que ya estan
    if ($seg.Count) {
        $pr = Precios @($seg.Keys)
        foreach ($m in @($seg.Keys)) {
            $s = $seg[$m]; if (-not $pr.ContainsKey($m)) { continue }
            $pct = Pct $pr[$m].precio $s.precio_0; $dt = ($ahora - [double]$s.t0) / 3600
            if ($pct -gt [double]$s.max_pct) { $s.max_pct = $pct; $s.t_max = $ahora }
            if ($pct -lt [double]$s.min_pct) { $s.min_pct = $pct }
            if ($pct -ge 50 -and $null -eq $s.t_tp50) { $s.t_tp50 = $ahora }
            if ($pct -le -30 -and $null -eq $s.t_sl30) { $s.t_sl30 = $ahora }
            foreach ($h in 1, 3, 6, 24) { $k = "pct_${h}h"; if ($dt -ge $h -and $null -eq $s.$k) { $s.$k = $pct } }
            if ($dt -ge 24) {
                $min = { param($t) if ($null -eq $t) { '' } else { [Math]::Round(([double]$t - [double]$s.t0) / 60) } }
                $fila = @($s.token, $s.simbolo, $s.nombre, $s.palabra, (Hora $s.t0), $s.edad_par_h, $s.precio_0, $s.liq_usd_0, $s.fdv_0,
                    $s.pct_1h, $s.pct_3h, $s.pct_6h, $s.pct_24h, $s.max_pct, $s.min_pct, (& $min $s.t_tp50), (& $min $s.t_sl30), (Hora $s.t_max)) | ForEach-Object { [string]::Format($inv, '{0}', $_) }
                Add-Content $fOut ($fila -join ',') -Encoding UTF8
                $seg.Remove($m)
            }
        }
    }
    Guardar
    if ($nuevos) { "  -> {0} nuevos, {1} en seguimiento" -f $nuevos, $seg.Count }
    $resto = $CadaMin * 60 - ((Get-Date) - $t0).TotalSeconds
    $resto = [Math]::Min($resto, ($fin - (Get-Date)).TotalSeconds + 1)
    if ($resto -gt 0) { Start-Sleep -Seconds ([int][Math]::Ceiling($resto)) }
}
Guardar
"Fin. {0} tokens en seguimiento." -f $seg.Count
