# kaiser_radar.ps1 - KAISER fase 1: EL RADAR (v2, 3/12: websocket). Solo MIRA la blockchain: nunca compra, nunca se conecta a una billetera.
# Se suscribe por WEBSOCKET (gratis, RPC publico de Solana) a las N billeteras mas activas: Solana avisa al instante cada
# transaccion donde aparece cada una. Solo esas se leen (getTransaction) con Helius si hay clave (dentro del cupo gratis),
# si no con el RPC publico. Si es un intercambio SOL <-> token firmado por la billetera, se anota COMPRA o VENTA en
# <Carpeta>\kaiser_radar.csv: que billetera, que token, cuanto SOL, a que precio y con cuantos segundos de demora la vimos.
# Clave de Helius: variable HELIUS_API_KEY o archivo %USERPROFILE%\.kaiser\helius_key.txt. NUNCA se imprime.
# Uso: powershell -ExecutionPolicy Bypass -File kaiser\tools\kaiser_radar.ps1 [-Top 25] [-MaxMinutos 60] [-Carpeta ...] [-Billeteras ...]
param([int]$Top = 25, [int]$MaxMinutos = 60, [string]$Carpeta = '', [string]$Billeteras = '', [int]$TopeHeliusDia = 30000,
      [string]$WsUrl = 'wss://api.mainnet-beta.solana.com', [string]$RpcPublico = 'https://api.mainnet-beta.solana.com')
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$base = Split-Path $PSScriptRoot -Parent
$regDir = if ($Carpeta) { $Carpeta } else { Join-Path $base 'registros' }; New-Item -ItemType Directory -Force $regDir | Out-Null
if (-not $Billeteras) { $Billeteras = Join-Path $base 'datos\billeteras_activas.csv' }
$fo = Join-Path $regDir 'kaiser_radar.csv'
if (-not (Test-Path $fo)) { Add-Content $fo 'hora_vista,hora_tx,demora_s,nombre,billetera,tipo,token,sol,tokens,precio_sol,firma' -Encoding UTF8 }
$WSOL = 'So11111111111111111111111111111111111111112'
$ESTABLES = @('EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v', 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB')

# Clave de Helius (sin imprimirla nunca)
$clave = "$env:HELIUS_API_KEY".Trim()
$casa = if ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME }   # Windows o Linux (la nube)
$fk = Join-Path (Join-Path $casa '.kaiser') 'helius_key.txt'
if (-not $clave -and (Test-Path $fk)) { $clave = ([IO.File]::ReadAllText($fk)).Trim() }
$RpcHelius = if ($clave) { "https://mainnet.helius-rpc.com/?api-key=$clave" } else { $null }
# Contador diario de pedidos a Helius (cupo gratis: 1M creditos/mes ~ 33k/dia)
$fUso = Join-Path $regDir 'helius_uso.json'
$uso = @{ fecha = (Get-Date).ToString('yyyy-MM-dd'); n = 0 }
if (Test-Path $fUso) { try { $u = Get-Content $fUso -Raw | ConvertFrom-Json; if ($u.fecha -eq $uso.fecha) { $uso.n = [int]$u.n } } catch {} }

# 16/12: si Helius dice «max usage reached» (cupo del mes agotado), se lee con el RPC publico y se vuelve a probar Helius cada 60 min.
$script:heliusHasta = [datetime]::MinValue
function Pedir([string]$metodo, $params) {
    $body = @{ jsonrpc = '2.0'; id = 1; method = $metodo; params = $params } | ConvertTo-Json -Depth 6 -Compress
    $hoy = (Get-Date).ToString('yyyy-MM-dd'); if ($uso.fecha -ne $hoy) { $uso.fecha = $hoy; $uso.n = 0 }
    $url = if ($RpcHelius -and $uso.n -lt $TopeHeliusDia -and (Get-Date) -ge $script:heliusHasta) { $RpcHelius } else { $RpcPublico }
    for ($k = 0; $k -lt 4; $k++) {
        try {
            if ($url -eq $RpcHelius) { $uso.n++ }
            $r = Invoke-RestMethod $url -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 15
            if ($r.error -and $r.error.code -eq -32015) { $rad.version++; $script:noReintentar = $true }   # 16/12: formato de transaccion mas nuevo que el que pedimos (paso con la version 1: se perdian compras sin avisar)
            return $r.result
        } catch {
            if ($url -eq $RpcHelius -and "$($_.ErrorDetails.Message)" -match 'max usage') {
                $script:heliusHasta = (Get-Date).AddMinutes(60); $url = $RpcPublico
                Write-Host "$(Get-Date -Format 'h:mm:ss tt')  Helius sin cupo: leo con el RPC publico (pruebo Helius de nuevo en 60 min)"; continue
            }
            Start-Sleep -Milliseconds (700 * ($k + 1)) }   # 429 = limite; el mensaje de error no se imprime (podria tener la clave)
    }
    $null
}

# 16/12: ESTADO del radar (kaiser_radar_estado.json, cada minuto; sobrevive entre corridas). t_oye = ultimo mensaje del websocket; t_lee = ultima
# lectura buena. Si no hay compras que leer, cada 10 min prueba con getSlot; pero si la ultima lectura de verdad fallo, la prueba no alcanza:
# solo otra lectura buena lo arregla. kaiser_radar_alerta.ps1 avisa si pasan 2 h. Asi «no hubo compras» no se confunde con «no pude leer».
function AhoraU { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
$fEstR = Join-Path $regDir 'kaiser_radar_estado.json'
$rad = @{ t_oye = (AhoraU); t_lee = (AhoraU); fallas = 0; ok = 0; mal = 0; t_swap = 0; version = 0; tPrueba = (AhoraU) }
if (Test-Path $fEstR) { try { $je = Get-Content $fEstR -Raw | ConvertFrom-Json; $rad.t_oye = [int64]$je.t_oye; $rad.t_lee = [int64]$je.t_lee; $rad.fallas = [int]$je.fallas; $rad.t_swap = [int64]$je.t_swap } catch {} }
$miIp = ''; try { $ipx = "$(Invoke-RestMethod 'https://checkip.amazonaws.com' -TimeoutSec 8)".Trim(); $miIp = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($ipx))).Replace('-', '').Substring(0, 12) } catch {}   # huella de la IP: la medicion se frena si sale por la misma
function GuardarEstado { [ordered]@{ hora = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv); t_oye = $rad.t_oye; t_lee = $rad.t_lee; fallas = $rad.fallas; lecturas_ok = $rad.ok; lecturas_mal = $rad.mal; version_desconocida = $rad.version; t_swap = $rad.t_swap
        ip = $miIp; fuente = $(if ($RpcHelius -and (Get-Date) -ge $script:heliusHasta -and $uso.n -lt $TopeHeliusDia) { 'helius' } else { 'publico' }) } | ConvertTo-Json | Set-Content $fEstR -Encoding Ascii }

# Lee una transaccion y dice si fue COMPRA o VENTA de un token contra SOL, desde el punto de vista de la billetera
function Leer-Swap([string]$firma, [string]$dir) {
    $tx = $null; $script:noReintentar = $false
    for ($k = 0; $k -lt 4 -and -not $tx -and -not $script:noReintentar; $k++) {   # recien confirmada puede tardar un poquito en estar disponible
        $tx = Pedir 'getTransaction' @($firma, @{ encoding = 'jsonParsed'; maxSupportedTransactionVersion = 1; commitment = 'confirmed' })
        if (-not $tx) { Start-Sleep -Milliseconds 600 }
    }
    if ($tx) { $rad.ok++; $rad.fallas = 0; $rad.t_lee = AhoraU } else { $rad.mal++; $rad.fallas++ }
    if (-not $tx -or $tx.meta.err) { return $null }
    $keys = @($tx.transaction.message.accountKeys | ForEach-Object { $_.pubkey })
    $i = [array]::IndexOf($keys, $dir); if ($i -lt 0) { return $null }
    # Solo transacciones que FIRMO la billetera: si no, es otro operando un token donde ella aparece (ej. el creador)
    if (-not $tx.transaction.message.accountKeys[$i].signer) { return $null }
    $sol = ($tx.meta.postBalances[$i] - $tx.meta.preBalances[$i]) / 1e9
    if ($i -eq 0) { $sol += $tx.meta.fee / 1e9 }   # la comision de la red no es parte del precio
    $delta = @{}
    foreach ($b in @($tx.meta.preTokenBalances)) { if ($b.owner -eq $dir) { $delta[$b.mint] = [double]$delta[$b.mint] - [double]$b.uiTokenAmount.uiAmount } }
    foreach ($b in @($tx.meta.postTokenBalances)) { if ($b.owner -eq $dir) { $delta[$b.mint] = [double]$delta[$b.mint] + [double]$b.uiTokenAmount.uiAmount } }
    if ($delta.ContainsKey($WSOL)) { $sol += $delta[$WSOL]; $delta.Remove($WSOL) }
    $toks = @($delta.Keys | Where-Object { [Math]::Abs($delta[$_]) -gt 0 -and $_ -notin $ESTABLES })
    if ($toks.Count -ne 1 -or [Math]::Abs($sol) -lt 0.001) { return $null }
    $m = $toks[0]; $d = $delta[$m]
    $tipo = if ($d -gt 0 -and $sol -lt 0) { 'COMPRA' } elseif ($d -lt 0 -and $sol -gt 0) { 'VENTA' } else { return $null }
    [pscustomobject]@{ Tipo = $tipo; Token = $m; Sol = [Math]::Abs($sol); Tokens = [Math]::Abs($d); Precio = [Math]::Abs($sol) / [Math]::Abs($d); T = $tx.blockTime }
}

# Websocket: conectar y suscribirse a cada billetera (logsSubscribe con mentions)
function Enviar($ws, [string]$txt) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($txt)
    $ws.SendAsync([ArraySegment[byte]]::new($bytes), 'Text', $true, [Threading.CancellationToken]::None).Wait(10000) | Out-Null
}
function Conectar {
    $ws = [Net.WebSockets.ClientWebSocket]::new()
    $ws.Options.KeepAliveInterval = [TimeSpan]::FromSeconds(20)
    if (-not $ws.ConnectAsync([uri]$WsUrl, [Threading.CancellationToken]::None).Wait(15000)) { throw 'no conecta' }
    $script:porId = @{}; $script:porSub = @{}
    for ($j = 0; $j -lt $lista.Count; $j++) {
        $script:porId[$j + 1] = $lista[$j]
        Enviar $ws ('{"jsonrpc":"2.0","id":' + ($j + 1) + ',"method":"logsSubscribe","params":[{"mentions":["' + $lista[$j].billetera + '"]},{"commitment":"confirmed"}]}')
        Start-Sleep -Milliseconds 50
    }
    $ws
}

$lista = @(Import-Csv $Billeteras | Where-Object { (-not $_.propias_24h -or [int]$_.propias_24h -gt 0) -and $_.nombre -notmatch '(?i)bybit|binance|coinbase|kraken|okx|foundation|exchange' } | Select-Object -First $Top)   # exchanges y fundaciones no son traders
$fuente = if ($RpcHelius) { 'Helius' } else { 'RPC publico' }
"KAISER RADAR v2: escuchando $($lista.Count) billeteras por websocket durante $MaxMinutos min. Lectura de operaciones: $fuente. (Solo mira, nunca compra.)"
$fin = (Get-Date).AddMinutes($MaxMinutos); $nC = 0; $nV = 0; $nAvisos = 0; $nLeidas = 0
$vistas = [Collections.Generic.HashSet[string]]::new()
$ruido = @{}   # avisos por billetera (para detectar las que aparecen en miles de tx ajenas)
$cola = [Collections.Generic.Queue[object]]::new()
$buf = [byte[]]::new(1MB)
$ws = $null; $rx = $null; $msg = [Text.StringBuilder]::new(); $ultimoUso = Get-Date
while ((Get-Date) -lt $fin) {
    try {
        if ($ws -and $ws.State -eq 'Open' -and (AhoraU) - $rad.t_oye -ge 900 -and ((Get-Date) - $tCon).TotalSeconds -ge 900) { "$(Get-Date -Format 'h:mm:ss tt')  15 min sin un solo mensaje: reconecto"; $ws.Abort() }
        if (-not $ws -or $ws.State -ne 'Open') {
            if ($ws) { "$(Get-Date -Format 'h:mm:ss tt')  websocket cortado: reconecto"; $ws.Dispose(); Start-Sleep 3 }
            $ws = Conectar; $rx = $null; [void]$msg.Clear(); $tCon = Get-Date
            "$(Get-Date -Format 'h:mm:ss tt')  conectado: suscripto a $($lista.Count) billeteras."
        }
        # 1) Recibir avisos del websocket (espera hasta 1 s)
        if (-not $rx) { $rx = $ws.ReceiveAsync([ArraySegment[byte]]::new($buf), [Threading.CancellationToken]::None) }
        if ($rx.Wait(1000)) {
            $res = $rx.Result; $rx = $null
            if ($res.MessageType -eq 'Close') { $ws.Abort(); continue }
            $rad.t_oye = AhoraU
            [void]$msg.Append([Text.Encoding]::UTF8.GetString($buf, 0, $res.Count))
            if ($res.EndOfMessage) {
                $txt = $msg.ToString(); [void]$msg.Clear()
                # atajo: la mayoria de los avisos son tx ajenas sin intercambio; no vale la pena ni leer el JSON
                if ($txt -match 'logsNotification' -and $txt -notmatch '(?i)instruction: (buy|sell|swap|route|exact)|swap') { $nAvisos++; continue }
                $j = $txt | ConvertFrom-Json
                if ($null -ne $j.id -and $null -ne $j.result) { $script:porSub["$($j.result)"] = $script:porId[[int]$j.id] }
                elseif ($j.method -eq 'logsNotification') {
                    $v = $j.params.result.value; $w = $script:porSub["$($j.params.subscription)"]
                    $nAvisos++; if ($w) { $ruido[$w.nombre] = 1 + [int]$ruido[$w.nombre] }
                    if ($w -and -not $v.err -and $vistas.Add($v.signature)) {
                        # filtro barato: solo lo que parece un intercambio (los logs dicen swap/buy/sell/route)
                        $logs = ($v.logs -join ' ')
                        if ($logs -match '(?i)instruction: (buy|sell|swap|route|exact)|swap') { $cola.Enqueue([pscustomobject]@{ Firma = $v.signature; W = $w }) }
                    }
                }
            }
        }
        # 2) Leer las transacciones en cola
        while ($cola.Count -gt 0) {
            $q = $cola.Dequeue(); $nLeidas++
            $x = Leer-Swap $q.Firma $q.W.billetera; if (-not $x) { continue }
            $ahora = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); $dem = $ahora - [int64]$x.T
            $hv = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $inv); $ht = [DateTimeOffset]::FromUnixTimeSeconds($x.T).LocalDateTime.ToString('yyyy-MM-dd HH:mm:ss', $inv)
            $linea = '{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10}' -f $hv, $ht, $dem, $q.W.nombre, $q.W.billetera, $x.Tipo, $x.Token, $x.Sol.ToString('0.####', $inv), $x.Tokens.ToString('0.##', $inv), $x.Precio.ToString('0.############', $inv), $q.Firma
            for ($k = 0; $k -lt 10; $k++) { try { Add-Content $fo $linea -Encoding UTF8 -ErrorAction Stop; break } catch { Start-Sleep -Milliseconds 300 } }   # la copia puede estar leyendo el archivo
            $rad.t_swap = AhoraU; if ($x.Tipo -eq 'COMPRA') { $nC++ } else { $nV++ }
            Write-Output ("{0}  {1,-16} {2,-6} {3,8} SOL  token {4}...  (la vimos {5} s despues)" -f (Get-Date).ToString('h:mm:ss tt', $inv), $q.W.nombre, $x.Tipo, $x.Sol.ToString('0.###', $inv), $x.Token.Substring(0, 6), $dem)
        }
        if ($vistas.Count -gt 50000) { $vistas.Clear() }
        if ((AhoraU) - $rad.t_lee -ge 600 -and $rad.fallas -eq 0 -and (AhoraU) - $rad.tPrueba -ge 600) { $rad.tPrueba = AhoraU; if (Pedir 'getSlot' @()) { $rad.t_lee = AhoraU } }
        if (((Get-Date) - $ultimoUso).TotalSeconds -ge 60) { GuardarEstado; $uso | ConvertTo-Json -Compress | Set-Content $fUso -Encoding UTF8; $ultimoUso = Get-Date }
    } catch {
        $m = $_.Exception.Message; if ($clave) { $m = $m.Replace($clave, '***') }   # nunca mostrar la clave
        "$(Get-Date -Format 'h:mm:ss tt')  error (sigo): $m (linea $($_.InvocationInfo.ScriptLineNumber))"; Start-Sleep 3
        if ($ws) { try { $ws.Abort() } catch {} }
    }
}
$uso | ConvertTo-Json -Compress | Set-Content $fUso -Encoding UTF8; GuardarEstado
if ($ws) { try { $ws.Abort() } catch {} }
"Billeteras con mas avisos: " + (($ruido.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 5 | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', ')
"KAISER RADAR terminado: $nC compras y $nV ventas. Avisos recibidos: $nAvisos, transacciones leidas: $nLeidas, pedidos a Helius hoy: $($uso.n)."
