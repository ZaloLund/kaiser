# kaiser_copia.ps1 - KAISER fase 2: COPIAR CON PLATA DE MENTIRA (2/12). Nunca compra de verdad, nunca toca una billetera.
# Lee lo que anota el radar (registros\kaiser_radar.csv). Por cada COMPRA de una billetera "compra" 1 SOL de mentira del mismo
# token en 3 velocidades (rapido ~2 s, normal ~10 s, humano ~60 s despues de la compra real) y con 2 maneras de salir:
#   billetera = vende cuando la billetera vende (con la misma demora)   |   sl_tp = stop loss / take profit
# Si nada pasa, cierra a las -MaxHoras. Cobra comision (1% por lado), deslizamiento segun liquidez (1-5%) y la red.
# Precio en vivo: DexScreener (gratis). Las copias abiertas se guardan y siguen en la proxima corrida.
# Uso (con el radar corriendo al lado):
#   powershell -ExecutionPolicy Bypass -File kaiser\tools\kaiser_copia.ps1 [-MaxMinutos 60] [-StopLoss 30] [-TakeProfit 50]
param([int]$MaxMinutos = 60, [double]$StopLoss = 30, [double]$TakeProfit = 50, [double]$MaxHoras = 24,
      [double]$Tamano = 1, [double]$Comision = 1, [int]$Segundos = 3, [string]$Carpeta = '')   # -Carpeta: otra carpeta de registros (pruebas o la nube)
# En la nube: variable NTFY_TOPIC = canal de ntfy para avisar copias de +50% (nunca se imprime)
$avisados = [Collections.Generic.HashSet[string]]::new()
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$base = Split-Path $PSScriptRoot -Parent
$reg = if ($Carpeta) { $Carpeta } else { Join-Path $base 'registros' }
$fRadar = Join-Path $reg 'kaiser_radar.csv'
$fOut = Join-Path $reg 'kaiser_copias.csv'
$fEstado = Join-Path $reg 'kaiser_copias_abiertas.json'
# Columnas: las de la fase 2 + (fase 4, 3/12) seguridad de RugCheck, liquidez/edad del par y consenso de billeteras
$CAB = 'id,nombre,billetera,token,velocidad,salida,hora_compra_billetera,hora_entrada,demora_entrada_s,precio_entrada,desliz_entrada_pct,hora_salida,motivo,precio_salida,desliz_salida_pct,maximo_pct,resultado_sol,resultado_pct,rc_riesgo,rc_peligros,mint_freeze,top10_pct,insiders,creador_vendio,holders,liq_usd,edad_min,consenso'
if (-not (Test-Path $fOut)) { Add-Content $fOut $CAB -Encoding UTF8 }
else { $lin = [IO.File]::ReadAllLines($fOut); if ($lin.Count -and $lin[0].Trim([char]0xFEFF) -ne $CAB) { $lin[0] = $CAB; [IO.File]::WriteAllLines($fOut, $lin, [Text.UTF8Encoding]::new($false)) } }   # las filas viejas quedan con esas columnas vacias
$WSOL = 'So11111111111111111111111111111111111111112'
$DEMORAS = [ordered]@{ rapido = 2; normal = 10 }   # 6/12 (Zalo): «humano» (60 s) se apago, perdia con las 2 salidas
$DEM_TODAS = @{ rapido = 2; normal = 10; humano = 60 }   # para terminar bien las copias humano que quedaron abiertas
$RED = 0.00005   # comision de la red + prioridad por transaccion, en SOL (aprox.)

function Unix([string]$horaLocal) { [DateTimeOffset]::new([datetime]::ParseExact($horaLocal, 'yyyy-MM-dd HH:mm:ss', $inv)).ToUnixTimeSeconds() }
function Ahora { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
function Hora([int64]$u) { [DateTimeOffset]::FromUnixTimeSeconds($u).LocalDateTime.ToString('yyyy-MM-dd HH:mm:ss', $inv) }
function N([double]$x, [string]$f = '0.############') { $x.ToString($f, $inv) }

# Precio en SOL y liquidez (USD) de varios tokens: DexScreener, hasta 30 por pedido
$solUsd = 0
function Precios([string[]]$tokens) {
    $res = @{}
    $lista = @($tokens | Select-Object -Unique) + $WSOL | Select-Object -Unique
    for ($i = 0; $i -lt $lista.Count; $i += 30) {
        $grupo = $lista[$i..([Math]::Min($i + 29, $lista.Count - 1))] -join ','
        try { $pares = Invoke-RestMethod "https://api.dexscreener.com/tokens/v1/solana/$grupo" -TimeoutSec 10 } catch { continue }
        foreach ($p in ($pares | ForEach-Object { $_ })) {   # PS 5.1 devuelve el arreglo entero como 1 objeto
            if (-not $p.baseToken) { continue }
            $m = $p.baseToken.address; $liq = [double]$p.liquidity.usd
            if (-not "$($p.priceNative)" -or -not "$($p.priceUsd)") { continue }   # 18/12: UN par sin precio hacia fallar la vuelta entera (trabada desde el 10/12)
            if ($res.ContainsKey($m) -and $res[$m].Liq -ge $liq) { continue }   # el par con mas liquidez
            $res[$m] = [pscustomobject]@{ Nat = [double]::Parse($p.priceNative, $inv); Usd = [double]::Parse("$($p.priceUsd)", $inv); Quote = $p.quoteToken.address; Liq = $liq; Creado = [double]$p.pairCreatedAt }
        }
    }
    if ($res[$WSOL]) { $script:solUsd = $res[$WSOL].Usd }
    $out = @{}
    foreach ($m in $res.Keys) {
        if ($m -eq $WSOL) { continue }
        $x = $res[$m]
        $sol = if ($x.Quote -eq $WSOL) { $x.Nat } elseif ($script:solUsd -gt 0) { $x.Usd / $script:solUsd } else { 0 }
        if ($sol -gt 0) { $out[$m] = [pscustomobject]@{ Sol = $sol; Liq = $x.Liq; Creado = $x.Creado } }
    }
    $out
}
# Deslizamiento: impacto de 1 operacion contra la mitad de la liquidez del par, entre 1% y 5%
function Desliz([double]$liqUsd) {
    if ($liqUsd -le 0 -or $script:solUsd -le 0) { return 5 }
    [Math]::Min(5, [Math]::Max(1, 100 * ($Tamano * $script:solUsd) / ($liqUsd / 2)))
}

# FASE 4 - Seguridad del token (RugCheck, gratis), 1 vez por token:
#   mint/freeze = el creador todavia puede crear mas tokens o congelar los tuyos | top10 = % de los 10 que mas tienen (sin el pool)
#   insiders = billeteras conectadas entre si (bundles) | creador_vendio = el creador ya no tiene nada | rc_riesgo = 0-100 (mas = peor)
$seg = @{}
function Seguridad([string]$m) {
    try { $r = Invoke-RestMethod "https://api.rugcheck.xyz/v1/tokens/$m/report" -TimeoutSec 15 } catch { return $null }
    $pools = @($r.markets | ForEach-Object { $_.pubkey }) + @($r.knownAccounts.PSObject.Properties.Name)
    $top = @($r.topHolders | Where-Object { $_.owner -notin $pools -and $_.address -notin $pools } | Select-Object -First 10)
    [pscustomobject]@{
        rc_riesgo = [int]$r.score_normalised
        rc_peligros = @($r.risks | Where-Object { $_.level -eq 'danger' }).Count
        mint_freeze = if ($r.mintAuthority -or $r.freezeAuthority) { 'si' } else { 'no' }
        top10_pct = [Math]::Round(($top | Measure-Object pct -Sum).Sum, 1)
        insiders = [int]$r.graphInsidersDetected
        creador_vendio = if ($r.creator -and [double]$r.creatorBalance -le 0) { 'si' } else { 'no' }
        holders = [int]$r.totalHolders
    }
}
function Poner($o, [string]$k, $v) { $o | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force }
# Consenso: cuantas billeteras DISTINTAS del radar compraron el mismo token en los ultimos 30 min (incluida esta)
$comprasTok = @{}
function Consenso([string]$tok, [string]$w, [int64]$t) {
    if (-not $comprasTok[$tok]) { $comprasTok[$tok] = [Collections.ArrayList]::new() }
    [void]$comprasTok[$tok].Add([pscustomobject]@{ W = $w; T = $t })
    @($comprasTok[$tok] | Where-Object { $_.T -ge $t - 1800 -and $_.T -le $t } | Select-Object -Unique -ExpandProperty W).Count
}

# Estado: copias abiertas o esperando entrar. Sobrevive entre corridas.
$copias = [System.Collections.ArrayList]::new()
if (Test-Path $fEstado) { $raw = Get-Content $fEstado -Raw; if ($raw -and $raw.Trim()) { foreach ($c in (($raw | ConvertFrom-Json) | ForEach-Object { $_ })) { if ($c) { [void]$copias.Add($c) } } } }
function Guardar { if ($copias.Count) { ConvertTo-Json -InputObject @($copias) -Depth 4 | Set-Content $fEstado -Encoding UTF8 } else { Set-Content $fEstado '[]' -Encoding UTF8 } }

function Cerrar($c, [int64]$t, [double]$precio, [double]$liq, [string]$motivo) {
    $dOut = Desliz $liq
    $fi = (1 - $c.desliz_in / 100) * (1 - $Comision / 100)   # lo que llega al token al comprar
    $fo = (1 - $dOut / 100) * (1 - $Comision / 100)          # lo que vuelve al vender
    $final = ($Tamano - $RED) * $fi * ($precio / $c.precio_in) * $fo - $RED
    $gan = $final - $Tamano
    $s = $seg[$c.token]
    $extra = if ($s) { '{0},{1},{2},{3},{4},{5},{6}' -f $s.rc_riesgo, $s.rc_peligros, $s.mint_freeze, (N $s.top10_pct '0.#'), $s.insiders, $s.creador_vendio, $s.holders } else { ',,,,,,' }
    $linea = '{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10},{11},{12},{13},{14},{15},{16},{17},{18},{19},{20},{21}' -f $c.id, $c.nombre, $c.billetera, $c.token, $c.vel, $c.salida,
        (Hora $c.t_compra), (Hora $c.t_in), ($c.t_in - $c.t_compra), (N $c.precio_in), (N $c.desliz_in '0.##'), (Hora $t), $motivo, (N $precio), (N $dOut '0.##'),
        (N (100 * ($c.max / $c.precio_in - 1)) '0.#'), (N $gan '0.####'), (N (100 * $gan / $Tamano) '0.#'),
        $extra, $(if ($null -ne $c.liq_in) { N $c.liq_in '0' } else { '' }), $(if ($null -ne $c.edad_in) { N $c.edad_in '0' } else { '' }), $c.consenso
    Add-Content $fOut $linea -Encoding UTF8
    $c.estado = 'cerrada'
    Write-Output ("{0}  CIERRA {1,-12} {2,-7} {3,-9} {4,-14} {5}%" -f (Get-Date).ToString('h:mm:ss tt', $inv), $c.nombre, $c.vel, $c.salida, $motivo, (N (100 * $gan / $Tamano) '+0.#;-0.#'))
    # Aviso al celular (ntfy) si una copia de mentira gana +50% (1 por compra copiada, no 6)
    if ($env:NTFY_TOPIC -and $motivo -ne 'hueco' -and $c.vel -ne 'humano' -and (100 * $gan / $Tamano) -ge 50 -and $script:avisados.Add($c.id)) {
        try { Invoke-RestMethod "https://ntfy.sh/$($env:NTFY_TOPIC)" -Method Post -TimeoutSec 10 -Headers @{ Title = 'KAISER: copia +50% (plata de mentira)' } `
              -Body ([Text.Encoding]::UTF8.GetBytes(("{0}: {1} {2} cerro {3}% ({4})" -f $c.nombre, $c.vel, $c.salida, (N (100 * $gan / $Tamano) '+0'), $motivo))) | Out-Null } catch {}
    }
}

# Arranca leyendo desde el final del registro del radar: solo copia lo nuevo (pero recuerda las compras para el consenso)
$previas = @(Get-Content $fRadar -Encoding UTF8)
$leidas = $previas.Count
if ($previas.Count -gt 1) { foreach ($l in $previas[1..($previas.Count - 1)]) { $v = $l -split ','; if ($v.Count -ge 11 -and $v[5] -eq 'COMPRA') { try { [void](Consenso $v[6] $v[4] (Unix $v[1])) } catch {} } } }
"KAISER COPIA: plata de MENTIRA. $Tamano SOL por copia, 3 velocidades x 2 salidas (billetera / SL -$StopLoss% TP +$TakeProfit%). $($copias.Count) copias de antes."
$fin = (Get-Date).AddMinutes($MaxMinutos); $nuevas = 0; $ultimoGuardado = Get-Date
while ((Get-Date) -lt $fin) {
    $t0 = Get-Date
    # 1) Lineas nuevas del radar
    # leer sin bloquear al radar (FileShare ReadWrite)
    try { $fs = [IO.FileStream]::new($fRadar, 'Open', 'Read', 'ReadWrite'); $sr = [IO.StreamReader]::new($fs, [Text.Encoding]::UTF8)
          $todas = @($sr.ReadToEnd() -split "`r?`n" | Where-Object { $_ }); $sr.Close() } catch { $todas = @() }
    if ($todas.Count -gt $leidas) {
        $hdr = $todas[0] -split ','
        foreach ($l in $todas[$leidas..($todas.Count - 1)]) {
            $v = $l -split ','; if ($v.Count -lt 11) { continue }
            $r = @{}; for ($k = 0; $k -lt $hdr.Count; $k++) { $r[$hdr[$k]] = $v[$k] }
            $tx = Unix $r.hora_tx
            if ($r.tipo -eq 'COMPRA') {
                $cons = Consenso $r.token $r.billetera $tx
                # Una copia por billetera y token mientras este abierta (las compras repetidas no suman)
                if (@($copias | Where-Object { $_.billetera -eq $r.billetera -and $_.token -eq $r.token -and $_.estado -ne 'cerrada' }).Count) { continue }
                $id = "{0}-{1}" -f $tx, $r.token.Substring(0, 6)
                foreach ($v in $DEMORAS.Keys) { foreach ($sal in 'billetera', 'sl_tp') {
                    [void]$copias.Add([pscustomobject]@{ id = $id; nombre = $r.nombre; billetera = $r.billetera; token = $r.token; vel = $v; salida = $sal
                        t_compra = $tx; t_entrar = $tx + $DEMORAS[$v]; t_in = 0; precio_in = 0; desliz_in = 0; max = 0; t_vender = 0; estado = 'esperando'; consenso = $cons; liq_in = $null; edad_in = $null }) } }
                $nuevas++
                Write-Output ("{0}  COPIA  {1,-12} compro {2} SOL de {3}... -> 4 copias de mentira" -f (Get-Date).ToString('h:mm:ss tt', $inv), $r.nombre, $r.sol, $r.token.Substring(0, 6))
            } elseif ($r.tipo -eq 'VENTA') {
                foreach ($c in @($copias | Where-Object { $_.billetera -eq $r.billetera -and $_.token -eq $r.token -and $_.salida -eq 'billetera' -and $_.estado -ne 'cerrada' -and $_.t_vender -eq 0 })) {
                    $c.t_vender = $tx + $DEM_TODAS[$c.vel]
                }
            }
        }
        $leidas = $todas.Count
    }
    # 2) Precios de todo lo que esta vivo
    $vivas = @($copias | Where-Object { $_.estado -ne 'cerrada' })
    if ($vivas.Count) { try {
        $px = Precios @($vivas | ForEach-Object { $_.token })
        $ya = Ahora; $tarde = 0
        foreach ($c in $vivas) {
            $p = $px[$c.token]
            if ($c.estado -eq 'esperando') {
                if ($ya -lt $c.t_entrar) { continue }
                if ($ya - $c.t_entrar -gt 300) { $c.estado = 'cerrada'; $tarde++; continue }   # 18/12: entrar 5 min tarde (o sin precio) no es una copia: se descarta
                if (-not $p) { continue }
                $c.t_in = $ya; $c.precio_in = $p.Sol; $c.max = $p.Sol; $c.desliz_in = Desliz $p.Liq; $c.estado = 'abierta'
                Poner $c 'liq_in' $p.Liq; Poner $c 'edad_in' $(if ($p.Creado -gt 0) { ($ya - $p.Creado / 1000) / 60 } else { $null })
                continue
            }
            if (-not $p) { continue }
            # 18/12: mas de 15 min sin mirar el precio (corte): esa salida no es real. Queda anotada como «hueco», fuera del calculo
            $ult = if ($c.t_vista) { [int64]$c.t_vista } else { [int64]$c.t_in }; Poner $c 't_vista' $ya
            if ($ya - $ult -gt 900) { Cerrar $c $ya $p.Sol $p.Liq 'hueco'; continue }
            if ($p.Sol -gt $c.max) { $c.max = $p.Sol }
            $cambio = 100 * ($p.Sol / $c.precio_in - 1)
            if ($c.salida -eq 'billetera' -and $c.t_vender -gt 0 -and $ya -ge $c.t_vender) { Cerrar $c $ya $p.Sol $p.Liq 'vendio_billetera'; continue }
            if ($c.salida -eq 'sl_tp' -and $cambio -le -$StopLoss) { Cerrar $c $ya $p.Sol $p.Liq 'stop_loss'; continue }
            if ($c.salida -eq 'sl_tp' -and $cambio -ge $TakeProfit) { Cerrar $c $ya $p.Sol $p.Liq 'take_profit'; continue }
            if ($ya - $c.t_in -ge $MaxHoras * 3600) { Cerrar $c $ya $p.Sol $p.Liq 'tiempo'; continue }
        }
        # seguridad de los tokens nuevos (RugCheck), hasta 2 por vuelta para no frenar las entradas
        foreach ($tok in @($vivas | ForEach-Object { $_.token } | Select-Object -Unique | Where-Object { -not $seg.ContainsKey($_) } | Select-Object -First 2)) {
            $seg[$tok] = Seguridad $tok
        }
        if ($tarde) { Write-Output "  descarto $tarde copias que no entraron en 5 min" }
        # limpiar las cerradas del estado
        foreach ($c in @($copias | Where-Object { $_.estado -eq 'cerrada' })) { $copias.Remove($c) }
    } catch { Write-Output "  error (sigo): $($_.Exception.Message)" } }
    if (((Get-Date) - $ultimoGuardado).TotalSeconds -ge 15) { Guardar; $ultimoGuardado = Get-Date }
    $vuelta = ((Get-Date) - $t0).TotalSeconds
    if ($vuelta -lt $Segundos) { Start-Sleep -Milliseconds ([int](1000 * ($Segundos - $vuelta))) }
}
Guardar
$ab = @($copias | Where-Object { $_.estado -eq 'abierta' }).Count
"KAISER COPIA terminado: $nuevas compras copiadas. $ab copias siguen abiertas (continuan en la proxima corrida). Resultados en registros\kaiser_copias.csv"
