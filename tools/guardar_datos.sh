#!/bin/bash
# guardar_datos.sh <clon> <carpeta> <mensaje> - sube al repo de datos SIN tocar los archivos que Kaiser esta escribiendo.
# 18/12: antes era «git pull --rebase»; si otro trabajo habia guardado primero, fallaba («unstaged changes») y se caia la corrida entera.
# Ahora une los cambios dentro de git (merge-tree) y los archivos en uso quedan como estan. Siempre termina bien: si no pudo, reintenta en el proximo guardado.
d=$1; c=$2; m=$3; g() { git -C "$d" "$@"; }
g add -A -- "$c" || exit 0
g commit -q -m "$m"
rama=$(g symbolic-ref --short HEAD)
for i in 1 2 3 4 5; do
  g push -q origin "HEAD:refs/heads/$rama" 2>/dev/null && exit 0
  g fetch -q origin "$rama" || { sleep 3; continue; }
  base=$(g merge-base HEAD FETCH_HEAD) || { echo "guardar: sin historia en comun, no subo"; exit 0; }
  [ "$base" = "$(g rev-parse HEAD)" ] && [ "$base" = "$(g rev-parse FETCH_HEAD)" ] && exit 0
  arbol=$(g merge-tree --write-tree -X ours HEAD FETCH_HEAD | head -1)
  g cat-file -e "$arbol^{tree}" 2>/dev/null || { echo "guardar: no pude unir, reintento despues"; exit 0; }
  nuevo=$(g commit-tree "$arbol" -p FETCH_HEAD -m "$m") || exit 0
  mios=$(g diff --name-only "$base" HEAD); suyos=$(g diff --name-only "$base" FETCH_HEAD)
  g update-ref "refs/heads/$rama" "$nuevo" && g read-tree "$nuevo"
  # lo que cambio SOLO el otro trabajo se trae a la carpeta; lo que escribe Kaiser no se toca
  while IFS= read -r f; do [ -z "$f" ] && continue; grep -qxF -- "$f" <<< "$mios" && continue
    if g cat-file -e "$nuevo:$f" 2>/dev/null; then g checkout -q -- "$f"; else rm -f -- "$d/$f"; fi; done <<< "$suyos"
done
echo "guardar: no pude subir, reintento en el proximo guardado"; exit 0
