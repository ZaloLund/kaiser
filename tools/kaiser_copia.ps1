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
if (-not (Test-Path $fOut)) { Add-Content $fOut 'id,nombre,billetera,token,velocidad,salida,hora_compra_billetera,hora_entrada,demora_entrada_s,precio_entrada,desliz_entrada_pct,hora_salida,motivo,precio_salida,desliz_salida_pct,maximo_pct,resultado_sol,resultado_pct' -Encoding UTF8 }
$WSOL = 'So11111111111111111111111111111111111111112'
$DEMORAS = [ordered]@{ rapido = 2; normal = 10; humano = 60 }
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
            if ($res.ContainsKey($m) -and $res[$m].Liq -ge $liq) { continue }   # el par con mas liquidez
            $res[$m] = [pscustomobject]@{ Nat = [double]::Parse($p.priceNative, $inv); Usd = [double]::Parse("$($p.priceUsd)", $inv); Quote = $p.quoteToken.address; Liq = $liq }
        }
    }
    if ($res[$WSOL]) { $script:solUsd = $res[$WSOL].Usd }
    $out = @{}
    foreach ($m in $res.Keys) {
        if ($m -eq $WSOL) { continue }
        $x = $res[$m]
        $sol = if ($x.Quote -eq $WSOL) { $x.Nat } elseif ($script:solUsd -gt 0) { $x.Usd / $script:solUsd } else { 0 }
        if ($sol -gt 0) { $out[$m] = [pscustomobject]@{ Sol = $sol; Liq = $x.Liq } }
    }
    $out
}
# Deslizamiento: impacto de 1 operacion contra la mitad de la liquidez del par, entre 1% y 5%
function Desliz([double]$liqUsd) {
    if ($liqUsd -le 0 -or $script:solUsd -le 0) { return 5 }
    [Math]::Min(5, [Math]::Max(1, 100 * ($Tamano * $script:solUsd) / ($liqUsd / 2)))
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
    $linea = '{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10},{11},{12},{13},{14},{15},{16},{17}' -f $c.id, $c.nombre, $c.billetera, $c.token, $c.vel, $c.salida,
        (Hora $c.t_compra), (Hora $c.t_in), ($c.t_in - $c.t_compra), (N $c.precio_in), (N $c.desliz_in '0.##'), (Hora $t), $motivo, (N $precio), (N $dOut '0.##'),
        (N (100 * ($c.max / $c.precio_in - 1)) '0.#'), (N $gan '0.####'), (N (100 * $gan / $Tamano) '0.#')
    Add-Content $fOut $linea -Encoding UTF8
    $c.estado = 'cerrada'
    Write-Output ("{0}  CIERRA {1,-12} {2,-7} {3,-9} {4,-14} {5}%" -f (Get-Date).ToString('h:mm:ss tt', $inv), $c.nombre, $c.vel, $c.salida, $motivo, (N (100 * $gan / $Tamano) '+0.#;-0.#'))
    # Aviso al celular (ntfy) si una copia de mentira gana +50% (1 por compra copiada, no 6)
    if ($env:NTFY_TOPIC -and (100 * $gan / $Tamano) -ge 50 -and $script:avisados.Add($c.id)) {
        try { Invoke-RestMethod "https://ntfy.sh/$($env:NTFY_TOPIC)" -Method Post -TimeoutSec 10 -Headers @{ Title = 'KAISER: copia +50% (plata de mentira)' } `
              -Body ([Text.Encoding]::UTF8.GetBytes(("{0}: {1} {2} cerro {3}% ({4})" -f $c.nombre, $c.vel, $c.salida, (N (100 * $gan / $Tamano) '+0'), $motivo))) | Out-Null } catch {}
    }
}

# Arranca leyendo desde el final del registro del radar: solo copia lo nuevo
$leidas = @(Get-Content $fRadar -Encoding UTF8).Count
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
                # Una copia por billetera y token mientras este abierta (las compras repetidas no suman)
                if (@($copias | Where-Object { $_.billetera -eq $r.billetera -and $_.token -eq $r.token -and $_.estado -ne 'cerrada' }).Count) { continue }
                $id = "{0}-{1}" -f $tx, $r.token.Substring(0, 6)
                foreach ($v in $DEMORAS.Keys) { foreach ($sal in 'billetera', 'sl_tp') {
                    [void]$copias.Add([pscustomobject]@{ id = $id; nombre = $r.nombre; billetera = $r.billetera; token = $r.token; vel = $v; salida = $sal
                        t_compra = $tx; t_entrar = $tx + $DEMORAS[$v]; t_in = 0; precio_in = 0; desliz_in = 0; max = 0; t_vender = 0; estado = 'esperando' }) } }
                $nuevas++
                Write-Output ("{0}  COPIA  {1,-12} compro {2} SOL de {3}... -> 6 copias de mentira" -f (Get-Date).ToString('h:mm:ss tt', $inv), $r.nombre, $r.sol, $r.token.Substring(0, 6))
            } elseif ($r.tipo -eq 'VENTA') {
                foreach ($c in @($copias | Where-Object { $_.billetera -eq $r.billetera -and $_.token -eq $r.token -and $_.salida -eq 'billetera' -and $_.estado -ne 'cerrada' -and $_.t_vender -eq 0 })) {
                    $c.t_vender = $tx + $DEMORAS[$c.vel]
                }
            }
        }
        $leidas = $todas.Count
    }
    # 2) Precios de todo lo que esta vivo
    $vivas = @($copias | Where-Object { $_.estado -ne 'cerrada' })
    if ($vivas.Count) { try {
        $px = Precios @($vivas | ForEach-Object { $_.token })
        $ya = Ahora
        foreach ($c in $vivas) {
            $p = $px[$c.token]
            if ($c.estado -eq 'esperando') {
                if ($ya -lt $c.t_entrar) { continue }
                if (-not $p) { if ($ya - $c.t_entrar -gt 300) { $c.estado = 'cerrada'; Write-Output "  sin precio 5 min: descarto $($c.id) $($c.vel)" }; continue }
                $c.t_in = $ya; $c.precio_in = $p.Sol; $c.max = $p.Sol; $c.desliz_in = Desliz $p.Liq; $c.estado = 'abierta'
                continue
            }
            if (-not $p) { continue }
            if ($p.Sol -gt $c.max) { $c.max = $p.Sol }
            $cambio = 100 * ($p.Sol / $c.precio_in - 1)
            if ($c.salida -eq 'billetera' -and $c.t_vender -gt 0 -and $ya -ge $c.t_vender) { Cerrar $c $ya $p.Sol $p.Liq 'vendio_billetera'; continue }
            if ($c.salida -eq 'sl_tp' -and $cambio -le -$StopLoss) { Cerrar $c $ya $p.Sol $p.Liq 'stop_loss'; continue }
            if ($c.salida -eq 'sl_tp' -and $cambio -ge $TakeProfit) { Cerrar $c $ya $p.Sol $p.Liq 'take_profit'; continue }
            if ($ya - $c.t_in -ge $MaxHoras * 3600) { Cerrar $c $ya $p.Sol $p.Liq 'tiempo'; continue }
        }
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
