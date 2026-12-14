#!/usr/bin/env bash
# Ejecuta en orden todas las pruebas y simulaciones y genera las evidencias.
# Se lanza en segundo plano: si se corta la sesión SSH, sigue ejecutándose.
#   sudo sd-todo            lanza la batería y muestra el progreso
#   sudo sd-todo --ver      vuelve a mostrar el progreso
# Duración aproximada: 35-40 minutos.
source "$(dirname "$(readlink -f "$0")")/common.sh"; need_root
DIR=$(dirname "$(readlink -f "$0")")
LOG=/var/log/servicedesk/ejecutar_todo.log
PIDF=/run/servicedesk-todo.pid

if [[ ${1:-} == --ver ]]; then exec tail -n 50 -f "$LOG"; fi

if [[ ${1:-} != --interno ]]; then
  if [[ -f $PIDF ]] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
    echo "Ya hay una ejecución en marcha. Progreso:"; exec tail -n 50 -f "$LOG"
  fi
  : > "$LOG"
  setsid nohup "$0" --interno >> "$LOG" 2>&1 < /dev/null &
  echo $! > "$PIDF"
  echo "Batería lanzada en segundo plano (unos 40 min). Ctrl+C solo deja de mostrar el progreso."
  echo "Para volver a verlo: sudo sd-todo --ver"
  sleep 1; exec tail -n 50 -f "$LOG"
fi

paso() { echo; echo "################ $(ts)  $* ################"; }
T0=$(now)
paso "1/9 Estado inicial";              "$DIR/healthcheck.sh"
paso "2/9 Pruebas Parte 1";             "$DIR/pruebas_parte1.sh"
paso "3/9 Prueba de carga";             "$DIR/loadtest.sh"
paso "4/9 Prueba de recuperación";      "$DIR/prueba_recuperacion.sh"
for i in 1 2 3 4; do
  paso "$((4+i))/9 Incidente $i";       "$DIR/incidente.sh" "$i"
  sleep 60   # margen para que se resuelvan las alertas y se distinga en Grafana
done
paso "Estado final";                    "$DIR/healthcheck.sh"
paso "FIN en $(( ($(now) - T0) / 60 )) min. Ahora: sudo reboot, y al volver: sudo sd-reinicio y sudo sd-resumen"
rm -f "$PIDF"
