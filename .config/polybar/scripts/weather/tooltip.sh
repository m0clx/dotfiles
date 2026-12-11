#!/usr/bin/env fish

# Archivo de caché para evitar múltiples llamadas HTTP
set CACHE_FILE "/tmp/polybar_weather_cache"
set CACHE_DURATION 300  # 5 minutos en segundos

if test -f "$CACHE_FILE"
    set CACHE_AGE (math (date +%s) - (stat -c %Y "$CACHE_FILE" 2>/dev/null || echo "0"))
    if test $CACHE_AGE -lt $CACHE_DURATION
        set TEMPERATURE (cat "$CACHE_FILE")
        echo "º$TEMPERATURE" | dzen2 -p 500 -w 50 -h 30 -x 1684 -y 35 -bg '#000004' -fg '#787c99' -fn 'SpaceMono Nerd Font Propo:size=9:bold'
        exit 0
    end
end

set TEMPERATURE (curl -s --connect-timeout 5 --max-time 10 "wttr.in/PuertoOrdaz?format=j1" | jq -r '.current_condition[0].temp_C' 2>/dev/null)

if test -n "$TEMPERATURE" -a "$TEMPERATURE" != "null"
    echo "$TEMPERATURE" > "$CACHE_FILE"
    echo "º$TEMPERATURE" | dzen2 -p 500 -w 50 -h 30 -x 1684 -y 35 -bg '#000004' -fg '#787c99' -fn 'SpaceMono Nerd Font Propo:size=9:bold'
else
    echo "º--" | dzen2 -p 500 -w 50 -h 30 -x 1684 -y 35 -bg '#000004' -fg '#787c99' -fn 'SpaceMono Nerd Font Propo:size=9:bold'
end
