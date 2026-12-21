# prueba_correcciones.ps1 - la evolucion retira SOLO si la estrategia queda peor que la comparacion con los DOS numeros, y trader.csv no se pisa.
$mal = 0
function Revisar([string]$n, $esp, $sal) { if ("$esp" -eq "$sal") { "ok    $n" } else { "FALLA ${n}: esperaba $esp, salio $sal"; $script:mal++ } }
$d = Join-Path ([IO.Path]::GetTempPath()) ("kcorr" + [guid]::NewGuid().ToString('N').Substring(0, 8)); [void](New-Item -ItemType Directory $d)
$f = [Collections.Generic.List[string]]::new(); $f.Add('estrategia,token,hora_entrada,hora_salida,motivo,usd,sol_in,sol_out,resultado_usd,resultado_pct,sol_usd,id')
$tr = [Collections.Generic.List[string]]::new(); $tr.Add('id,seg,pct')
function Fila($e, $i, $pct) { $f.Add("$e,t,2026-12-15 10:00:$('{0:00}' -f $i),2026-12-15 12:00:00,$(if ($pct -le -100) { 'tiempo' } else { 'stop_loss' }),4,0.05,$(if ($pct -le -100) { 0 } else { 0.04 }),$(4 * $pct / 100),$pct,80,$e-$i") }
for ($i = 0; $i -lt 30; $i++) {
    if ($i -lt 6) { Fila 'E' $i -100; $tr.Add("E-$i,60,-1"); $tr.Add("E-$i,120,0") } else { Fila 'E' $i -5 }   # E: -24 anotado, -4 con el ultimo precio visto
    Fila 'D' $i -10                                                                                          # D: peor solo con uno de los dos: sigue
    Fila 'F' $i -40                                                                                          # F: peor con los dos: se retira
}
[IO.File]::WriteAllLines((Join-Path $d 'trader.csv'), $f); [IO.File]::WriteAllLines((Join-Path $d 'trader_trayecto.csv'), $tr)
'{ "ultima": 1, "variantes": [], "retiradas": [] }' | Set-Content (Join-Path $d 'trader_variantes.json') -Encoding UTF8
$antes = (Get-FileHash (Join-Path $d 'trader.csv')).Hash
. (Join-Path $PSScriptRoot 'kaiser_correcciones.ps1')
Revisar 'corrige las 6 viejas' 6 @(CorregirViejas $d).Count
Revisar 'no repite' 0 @(CorregirViejas $d).Count
$c = LeerCorrecciones $d; Revisar 'usa el ultimo punto visto' 0 $c['E-0'].pct
$sal = & (Join-Path $PSScriptRoot 'kaiser_trader_evolucion.ps1') -Carpeta $d -Forzar; $sal
$ret = @((Get-Content (Join-Path $d 'trader_variantes.json') -Raw | ConvertFrom-Json).retiradas | Where-Object { $_ })
Revisar 'retira solo la peor con los dos numeros' 'F' ($ret -join ' ')
Revisar 'avisa que no coinciden' 1 @($sal | Where-Object { $_ -match 'no coinciden' }).Count
Revisar 'trader.csv no se pisa' $antes (Get-FileHash (Join-Path $d 'trader.csv')).Hash
if ($mal) { exit 1 }
