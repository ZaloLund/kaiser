# prueba_tope.ps1 - FALLA (exit 1) si kaiser_real.ps1 compra con mas de -Tope. Nacio del error del 15/12: una variable piso los $4 y entro una copia
# de $21.71. Corre en GitHub en cada cambio (pruebas.yml) sin red: precios y radar inventados. Tambien prueba que un cambio a USDT no sea COMPRA.
param([string]$Script = (Join-Path $PSScriptRoot 'kaiser_real.ps1'), [double]$Maximo = 4)
$ErrorActionPreference = 'Stop'; $inv = [Globalization.CultureInfo]::InvariantCulture
$dirP = Join-Path ([IO.Path]::GetTempPath()) "tope_$PID"; New-Item -ItemType Directory -Force $dirP | Out-Null; $global:radarP = Join-Path $dirP 'kaiser_radar.csv'
Set-Content $radarP 'hora_vista,hora_tx,demora_s,nombre,billetera,tipo,token,sol,tokens,precio_sol,firma'
'{"libre":40,"billeteras":{},"abiertas":[]}' | Set-Content (Join-Path $dirP 'kaiser_real_estado.json'); $global:vueltaP = 0
function global:Invoke-RestMethod { param([Parameter(Position = 0)]$Uri, $TimeoutSec, $Headers)
    if ($Uri -match 'SOL-USD') { return [pscustomobject]@{ price = '55' } }; if ($Uri -match 'quote') { return [pscustomobject]@{ outAmount = '70000000'; otherAmountThreshold = '1'; priceImpactPct = '0' } }; $null }
function global:Start-Sleep { param($Seconds, $Milliseconds) $global:vueltaP++; if ($vueltaP -in 3, 6, 9) { $h = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
        Add-Content $radarP "$h,$h,0,prueba,BILL$vueltaP,COMPRA,Token$($vueltaP)xxxxxxx,2,1,1,x" }; Microsoft.PowerShell.Utility\Start-Sleep -Milliseconds 300 }
& $Script -MaxMinutos 1 -Carpeta $dirP -Tope $Maximo -MinSolBilletera 1 -MaxPorBilletera 2 | Out-Host
$ab = @((Get-Content (Join-Path $dirP 'kaiser_real_estado.json') -Raw | ConvertFrom-Json).abiertas | Where-Object { $_ })
$mon = @($ab | ForEach-Object { [double]$_.usd }); $mal = @($mon | Where-Object { $_ -gt $Maximo + 0.01 })
"copias: $($mon.Count), montos: $(($mon | ForEach-Object { $_.ToString('0.00', $inv) }) -join ' / ')"; $falla = $false
if ($mon.Count -ne 3) { 'FALLA: tenian que entrar 3 copias'; $falla = $true }; if ($mal.Count) { "FALLA: $($mal.Count) copias con mas de `$$Maximo"; $falla = $true }
# --- USDT/USDC: un cambio a dolares no es compra de memecoin
$src = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'kaiser_radar.ps1')); $src = $src.Substring(0, $src.IndexOf('# Websocket: conectar')).Replace('Split-Path $PSScriptRoot -Parent', "'$dirP'")
. ([scriptblock]::Create($src)) -Carpeta $dirP
function Pedir($m, $p) { $k = [pscustomobject]@{ pubkey = 'YO'; signer = $true }; $tk = [pscustomobject]@{ owner = 'YO'; mint = $global:mintP; uiTokenAmount = [pscustomobject]@{ uiAmount = 100.0 } }
    [pscustomobject]@{ blockTime = 1; transaction = [pscustomobject]@{ message = [pscustomobject]@{ accountKeys = @($k) } }; meta = [pscustomobject]@{ err = $null; fee = 5000; preBalances = @(3000000000); postBalances = @(1000000000); preTokenBalances = @(); postTokenBalances = @($tk) } } }
foreach ($c in @(@('USDT', 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB', $false), @('USDC', 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v', $false), @('memecoin', 'Memecoin1111', $true))) {
    $global:mintP = $c[1]; $x = Leer-Swap 'firma' 'YO'; $compra = $null -ne $x -and $x.Tipo -eq 'COMPRA'; "$($c[0]): $(if ($compra) { 'COMPRA' } else { 'no se anota' })"; if ($compra -ne $c[2]) { "FALLA con $($c[0])"; $falla = $true } }
if ($falla) { 'PRUEBA: FALLO'; exit 1 }; 'PRUEBA: bien'; exit 0
