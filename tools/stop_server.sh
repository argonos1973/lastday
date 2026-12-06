#!/bin/bash
# Detiene el servidor dedicado de forma limpia: escribe el guardado final y cierra el proceso.
# El mundo PERSISTE entre reinicios; para un mundo nuevo borra server_savegame.json con el servidor parado.
# Uso: ./stop_server.sh
# El flag lleva el PID del server a parar (un PID por línea) para que una
# instancia nueva nunca se coma la petición de parada de otra.
#   macOS: ~/Library/Application Support/Godot/app_userdata/Un dia mas
#   Linux: ~/.local/share/godot/app_userdata/Un dia mas
if [ "$(uname)" = "Darwin" ]; then
	FLAG="$HOME/Library/Application Support/Godot/app_userdata/Un dia mas/stop_server.flag"
else
	FLAG="$HOME/.local/share/godot/app_userdata/Un dia mas/stop_server.flag"
fi
PIDS="$(pgrep -fi 'LastDayServerCore|LastDayServer\.x86_64|LastDayServer\.exe|godot.*--server|Un dia mas.*--headless|Last Day.*--headless' 2>/dev/null | tr '\n' ' ')"
if [ -z "${PIDS// /}" ]; then
	echo "No hay servidor en ejecución."
	rm -f "$FLAG"
	exit 0
fi
mkdir -p "$(dirname "$FLAG")"
printf '%s\n' $PIDS > "$FLAG"
echo "Parada solicitada (PID $PIDS): el servidor guardará el mundo y terminará en unos segundos."
