#!/usr/bin/env fish

# Usamos pamixer que es más ligero que pulsemixer
while true
    set VOLUME (pamixer --get-volume 2>/dev/null)
    if test -n "$VOLUME"
        echo "$VOLUME"
    end
    
    # Aumentamos el intervalo a 0.5 segundos (2Hz en lugar de 10Hz)
    sleep 0.5
end | dzen2 -p -w 50 -h 30 -x 1684 -y 35 -bg '#000004' -fg '#787c99' -fn 'SpaceMono Nerd Font Propo:size=9:bold'