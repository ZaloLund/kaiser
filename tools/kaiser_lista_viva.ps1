# kaiser_lista_viva.ps1 - LISTA VIVA de billeteras, «Kaiser como Fomo» (9/12, pedido de Zalo vía Z). Plata de MENTIRA: solo LEE.
# Arma su propio «feed» de los mejores traders y lo renueva solo:
#   candidatas = las del server (billeteras_kimchi.json) + los rankings PUBLICOS de kolscan (se acumulan; si la pagina no
#   responde se usan las que ya habia). GMGN y Fomo no dejan leer sin navegador/cuenta: no se usan.
#   1) mide cada candidata con kaiser_billeteras_pnl.ps1 (sus propias compras y ventas de los ultimos 7 dias, 2 mitades)
#   2) ENTRAN las que ganan en las 2 mitades y aguantan 2+ min (las que venden en segundos no se pueden copiar)
#      SIGUEN las que ya estaban si en 7 dias van en positivo; SALEN las que se enfrian (7 dias en negativo o sin operar)
#   3) orden: la peor de sus 2 mitades (la mas pareja primero); maximo -Max
# Diario: mide la lista actual + kolscan. Domingo (o -Todo): mide tambien las 518 del server.
# Archivos (en -Carpeta, repo privado): candidatas_kolscan.json, billeteras_pnl.csv, billeteras_vivas.csv (formato del radar),
# lista_cambios.csv (quien entro y quien salio, con sus numeros).
param([string]$Carpeta = '', [int]$Max = 100, [switch]$Todo, [int]$MaxTx = 150, [switch]$Helius, [switch]$SinKolscan, [double]$MaxMin = 0, [double]$CicloHoras = 20, [int]$TopeDia = 0, [string]$Freno = '', [int64]$UnCiclo = 0, [switch]$SoloMedir, [switch]$SoloActivas, [string]$Primero = '')   # 16/12: tope de pedidos por dia (lista_uso.json); «sin_medir» no entra ni sale
# 15/12: POR TANDAS. Medir todas no entra en las 5 h de la nube (7 corridas cortadas sin guardar nada). Un CICLO (lista_ciclo.json)
# fija las candidatas; cada billetera medida queda en billeteras_pnl_parcial.csv y la corrida siguiente sigue donde quedo. La lista viva
# cambia solo cuando el ciclo esta completo. No arranca un ciclo nuevo hasta -CicloHoras despues del inicio del anterior (salvo -Todo).
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture; [Threading.Thread]::CurrentThread.CurrentCulture = $inv
$base = Split-Path $PSScriptRoot -Parent
if (-not $Carpeta) { $Carpeta = Join-Path $base 'datos' }
$fKim = Join-Path $Carpeta 'billeteras_kimchi.json'; $fKol = Join-Path $Carpeta 'candidatas_kolscan.json'
$fViva = Join-Path $Carpeta 'billeteras_vivas.csv'; $fCamb = Join-Path $Carpeta 'lista_cambios.csv'
function Json($f) { if (Test-Path $f) { @((Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ } | Where-Object { $_.trackedWalletAddress }) } else { @() } }
$fCiclo = Join-Path $Carpeta 'lista_ciclo.json'; $fParc = Join-Path $Carpeta 'billeteras_pnl_parcial.csv'; $fCand = Join-Path $Carpeta 'candidatas_hoy.json'
$ciclo = if (Test-Path $fCiclo) { Get-Content $fCiclo -Raw | ConvertFrom-Json } else { $null }
$ahoraU = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
# 16/12 (Z): -UnCiclo <unix>: un solo ciclo, el que empiece despues de esa hora; cuando se completa no arranca otro. -SoloMedir: no toca la lista
# del radar; deja la propuesta en billeteras_propuestas.csv para que Zalo la vea.
if ($UnCiclo -and $ciclo -and $ciclo.completo -and [int64]$ciclo.inicio -ge $UnCiclo) { "CICLO PEDIDO TERMINADO: no se mide mas hasta que alguien lo pida"; return }
$sigueCiclo = $ciclo -and -not $ciclo.completo -and (Test-Path $fCand)
if (-not $UnCiclo -and $ciclo -and $ciclo.completo -and -not $Todo -and $ahoraU - [int64]$ciclo.inicio -lt $CicloHoras * 3600) { "el ciclo ya esta completo; el proximo arranca a las {0} h del inicio del anterior" -f $CicloHoras; return }
$viva = if (Test-Path $fViva) { @(Import-Csv $fViva) } else { @() }
if ($sigueCiclo) { "sigue el ciclo empezado el $($ciclo.fecha)" } else {
# --- 1) candidatas de kolscan (pagina publica) ---
$kol = @{}; foreach ($x in (Json $fKol)) { $kol[$x.trackedWalletAddress] = $x }
if ($SinKolscan) { "kolscan: salteado (prueba)" } else { try {
    $html = (Invoke-WebRequest 'https://kolscan.io/leaderboard' -UseBasicParsing -TimeoutSec 30 -Headers @{ 'User-Agent' = 'Mozilla/5.0' }).Content
    $nuevasKol = 0
    foreach ($m in [regex]::Matches($html, '\\"wallet_address\\":\\"([1-9A-HJ-NP-Za-km-z]{32,44})\\",\\"name\\":\\"([^\\"]{0,40})\\"[^{}]{0,400}?\\"profit\\"')) {
        $w = $m.Groups[1].Value; if (-not $kol.ContainsKey($w)) { $nuevasKol++ }
        $kol[$w] = [pscustomobject]@{ name = ('kol ' + ($m.Groups[2].Value -replace '[,"]', ' ')).Trim(); trackedWalletAddress = $w }
    }
    "kolscan: {0} en el ranking acumulado ({1} nuevas hoy)" -f $kol.Count, $nuevasKol
} catch { "kolscan no respondio ($($_.Exception.Message)); sigo con las {0} que ya tenia" -f $kol.Count } }
@($kol.Values) | ConvertTo-Json | Set-Content $fKol -Encoding UTF8
# --- 2) a quien medir ---
$cand = @{}
foreach ($x in $kol.Values) { $cand[$x.trackedWalletAddress] = $x }
foreach ($x in $viva) { $cand[$x.billetera] = [pscustomobject]@{ name = $x.nombre; trackedWalletAddress = $x.billetera } }
if ($Todo -or (Get-Date).DayOfWeek -eq 'Sunday' -or -not $viva.Count) { foreach ($x in (Json $fKim)) { if (-not $cand.ContainsKey($x.trackedWalletAddress)) { $cand[$x.trackedWalletAddress] = $x } } }
@($cand.Values) | ConvertTo-Json | Set-Content $fCand -Encoding UTF8
if (Test-Path $fParc) { Move-Item $fParc (Join-Path $Carpeta 'billeteras_pnl_parcial_anterior.csv') -Force }
$ciclo = [pscustomobject]@{ inicio = $ahoraU; fecha = (Get-Date).ToString('yyyy-MM-dd HH:mm', $inv); candidatas = $cand.Count; completo = $false }
$ciclo | ConvertTo-Json | Set-Content $fCiclo -Encoding UTF8 }
"midiendo {0} candidatas (lista actual {1})..." -f $ciclo.candidatas, $viva.Count
$arg = @{ Lista = $fCand; DirSalida = $Carpeta; MaxTx = $MaxTx; Parcial = $fParc; MaxMin = $MaxMin; TopeDia = $TopeDia; Uso = (Join-Path $Carpeta 'lista_uso.json'); Freno = $Freno; Primero = $Primero }; if ($SoloActivas) { $arg.Actividad = Join-Path $Carpeta 'billeteras_actividad.csv' }; if ($Helius) { $arg.Helius = $true }
$sal1 = @(& (Join-Path $PSScriptRoot 'kaiser_billeteras_pnl.ps1') @arg); $sal1
if (@($sal1 | Where-Object { "$_" -like 'INCOMPLETO*' }).Count -or -not @($sal1 | Where-Object { "$_" -like 'Listo:*' }).Count) { return }
# --- 3) quien entra, quien sigue, quien sale ---
$pnl = @{}; foreach ($x in (Import-Csv (Join-Path $Carpeta 'billeteras_pnl.csv'))) { $pnl[$x.billetera] = $x }
$antes = @{}; foreach ($x in $viva) { $antes[$x.billetera] = 1 }
$elegidas = @(foreach ($k in $pnl.Keys) { $x = $pnl[$k]
    $entra = $x.pasa -eq 'True'
    if ($antes.ContainsKey($k) -and $x.estado -in 'sin_medir', 'ruido', 'robot') { $x; continue }   # no se pudo medir: se queda como estaba
    $sigue = $antes.ContainsKey($k) -and $x.estado -eq 'medida' -and [double]$x.sol_total -gt 0 -and [int]$x.tokens -ge 4 -and $x.hold_mediana_min -ne '' -and [double]$x.hold_mediana_min -ge 2
    if ($entra -or $sigue) { $x } }) | Sort-Object { -[Math]::Min([double]$_.sol_mitad1, [double]$_.sol_mitad2) } | Select-Object -First $Max
if ($SoloMedir) { $nm = @($pnl.Values | Where-Object { $_.estado -eq 'medida' })
    Set-Content (Join-Path $Carpeta 'billeteras_propuestas.csv') '"nombre","billetera","tokens","sol_total","sol_mitad1","sol_mitad2","hold_mediana_min"' -Encoding UTF8
    if (@($elegidas).Count) { $elegidas | Select-Object nombre, billetera, tokens, sol_total, sol_mitad1, sol_mitad2, hold_mediana_min | Export-Csv (Join-Path $Carpeta 'billeteras_propuestas.csv') -NoTypeInformation -Encoding UTF8 }
    $ciclo.completo = $true; $ciclo | ConvertTo-Json | Set-Content $fCiclo -Encoding UTF8
    "PROPUESTA: {0} billeteras pasan de {1} medidas ({2} candidatas). La lista del radar NO cambio: decide Zalo." -f @($elegidas).Count, $nm.Count, $pnl.Count; return }
$hoy = (Get-Date).ToString('yyyy-MM-dd HH:mm')
if (-not (Test-Path $fCamb)) { Add-Content $fCamb 'fecha,cambio,nombre,billetera,tokens,sol_total,sol_mitad1,sol_mitad2,hold_mediana_min' -Encoding UTF8 }
$ahora = @{}; foreach ($x in $elegidas) { $ahora[$x.billetera] = 1 }
$ent = 0; $sal = 0
foreach ($x in $elegidas) { if (-not $antes.ContainsKey($x.billetera)) { $ent++; Add-Content $fCamb ("$hoy,entra,{0},{1},{2},{3},{4},{5},{6}" -f $x.nombre, $x.billetera, $x.tokens, $x.sol_total, $x.sol_mitad1, $x.sol_mitad2, $x.hold_mediana_min) -Encoding UTF8 } }
foreach ($x in $viva) { if (-not $ahora.ContainsKey($x.billetera)) { $sal++; $p = $pnl[$x.billetera]
    Add-Content $fCamb ("$hoy,sale,{0},{1},{2},{3},{4},{5},{6}" -f $x.nombre, $x.billetera, $p.tokens, $p.sol_total, $p.sol_mitad1, $p.sol_mitad2, $p.hold_mediana_min) -Encoding UTF8 } }
if ($elegidas.Count) {
    $elegidas | ForEach-Object { [pscustomobject]@{ nombre = $_.nombre; billetera = $_.billetera; tx_24h = $_.tx_leidas; ultima = $hoy; leida = 'True'; propias_24h = [Math]::Max(1, [int]$_.tokens)
        sol_total = $_.sol_total; sol_mitad1 = $_.sol_mitad1; sol_mitad2 = $_.sol_mitad2; hold_mediana_min = $_.hold_mediana_min } } | Export-Csv $fViva -NoTypeInformation -Encoding UTF8
}
if (-not $elegidas.Count) { Set-Content $fViva '"nombre","billetera","tx_24h","ultima","leida","propias_24h"' -Encoding UTF8 }
"LISTA VIVA: {0} billeteras ({1} entran, {2} salen). Si quedan menos de 10, el radar sigue con la lista del Secret." -f $elegidas.Count, $ent, $sal
$ciclo.completo = $true; $ciclo | ConvertTo-Json | Set-Content $fCiclo -Encoding UTF8
