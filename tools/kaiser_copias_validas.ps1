# kaiser_copias_validas.ps1 - saca del CALCULO las copias simuladas con precio malo (18/12). No borra nada de kaiser_copias.csv.
# Se carga con ". kaiser_copias_validas.ps1". Motivos, fijados mirando la causa y no el resultado:
#   tarde  entro mas de 120 s despues de la compra de la billetera (la simulacion se trabo del 10/12 al 18/12 y entraba dias tarde)
#   hueco  cerro despues de un corte de precios (motivo "hueco") o estuvo abierta mas de las 24 h permitidas + 30 min
#   salto  take profit de +50 % que figura con mas de +200 %: el precio cambio de golpe entre 2 miradas; nadie vende ahi
function MotivoCopiaMala($x) {
    $ic = [Globalization.CultureInfo]::InvariantCulture; $f = 'yyyy-MM-dd HH:mm:ss'
    if ("$($x.resultado_pct)" -eq '' -or "$($x.demora_entrada_s)" -eq '') { return 'vacia' }
    if ([double]::Parse($x.demora_entrada_s, $ic) -gt 120) { return 'tarde' }
    if ($x.motivo -eq 'hueco' -or ([datetime]::ParseExact($x.hora_salida, $f, $ic) - [datetime]::ParseExact($x.hora_entrada, $f, $ic)).TotalHours -gt 24.5) { return 'hueco' }
    if ($x.salida -eq 'sl_tp' -and [double]::Parse($x.resultado_pct, $ic) -gt 200) { return 'salto' }
    ''
}
function CopiasValidas([string]$f) { Import-Csv $f | Where-Object { -not (MotivoCopiaMala $_) } }
