#!/bin/bash
# prueba_guardar.sh - dos trabajos guardan a la vez en el mismo repo mientras uno sigue escribiendo. No se pierde nada ni se cae.
aqui=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); cd "$t" || exit 1; mal=0; ok() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FALLA $1: esperaba «$2», salio «$3»"; mal=1; fi; }
git init -q --bare -b main r.git; git clone -q r.git s 2>/dev/null; cd s; git config user.name t; git config user.email t@t; git checkout -q -b main 2>/dev/null
mkdir registros listas; echo 1 > registros/a.csv; echo x > registros/viejo; echo 1 > listas/l.csv; git add -A; git commit -qm ini; git push -q origin HEAD:main; cd ..
for k in kaiser lista; do git clone -q --depth 1 "file://$t/r.git" $k; git -C $k config user.name $k; git -C $k config user.email k@k; done
echo 2 >> listaX; echo 2 >> lista/listas/l.csv; echo ajuste > lista/registros/nuevo.json; rm lista/registros/viejo
git -C lista add -A; git -C lista commit -qm lista; git -C lista push -q origin HEAD:main
echo 2 >> kaiser/registros/a.csv; git -C kaiser add -A registros; git -C kaiser commit -qm previo; echo 3 >> kaiser/registros/a.csv
( set -e; bash "$aqui/guardar_datos.sh" kaiser registros "k1" ); ok "no se cae" 0 $?
echo 4 >> kaiser/registros/a.csv   # sigue escribiendo
leer() { git -C r.git show "main:$1" 2>/dev/null | tr '\n' ' '; }
ok "sube lo de Kaiser" "1 2 3 " "$(leer registros/a.csv)"; ok "conserva lo del otro" "1 2 " "$(leer listas/l.csv)"
ok "trae el archivo nuevo del otro" ajuste "$(cat kaiser/registros/nuevo.json)"; ok "borra lo que borro el otro" "" "$(ls kaiser/registros | grep viejo)"
ok "lo que se estaba escribiendo sigue" 4 "$(tail -1 kaiser/registros/a.csv)"
bash "$aqui/guardar_datos.sh" kaiser registros "k2"; ok "segundo guardado" "1 2 3 4 " "$(leer registros/a.csv)"; ok "no revierte al otro" "1 2 " "$(leer listas/l.csv)"
echo 3 >> lista/listas/l.csv; bash "$aqui/guardar_datos.sh" lista listas "l2"; ok "el otro tambien guarda" "1 2 3 " "$(leer listas/l.csv)"; ok "sin pisar a Kaiser" "1 2 3 4 " "$(leer registros/a.csv)"
bash "$aqui/guardar_datos.sh" lista listas "nada"; ok "sin cambios no falla" 0 $?
rm -rf "$t"; exit $mal
