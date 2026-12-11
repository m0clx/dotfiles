#!/usr/bin/env fish

set KILL 0

while true
    # Usamos xdotool de forma más eficiente
    set MOUSE_POS (xdotool getmouselocation 2>/dev/null)
    if test -z "$MOUSE_POS"
        sleep 1
        continue
    end
    
    set MOUSE_X (string match -r 'x:\K\d+' $MOUSE_POS)
    set MOUSE_Y (string match -r 'y:\K\d+' $MOUSE_POS)

    if test $MOUSE_X -gt 1670 -a $MOUSE_X -lt 1690 -a $MOUSE_Y -gt 5 -a $MOUSE_Y -lt 25
        if test $KILL -eq 0
            ~/.config/polybar/scripts/weather/tooltip.sh &
            set KILL 1
        end
    else if test $KILL -eq 1
        killall dzen2 2>/dev/null
        set KILL 0
    end

    sleep 1
end
