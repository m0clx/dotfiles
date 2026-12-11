#!/usr/bin/env bash

dir="$HOME/.config/rofi/scripts/powermenu"
uptime=$(uptime -p | sed -e 's/up //g')

shutdown="󰐥 Shutdown"
reboot="󰜉 Restart"
lock="󰌾 Lock"
suspend="󰒲 Sleep"
logout="󰍃 Logout"

options="$shutdown\n$reboot\n$lock\n$suspend\n$logout"

chosen="$(echo -e "$options" | rofi -no-config -theme "$dir/ui.rasi" -x 100 -y 100 -dmenu -p "Uptime: $uptime")"

case $chosen in
    $shutdown)
        systemctl poweroff
        ;;
    $reboot)
        systemctl reboot
        ;;
    $lock)
        #betterlockscreen -l
        ;;
    $suspend)
        systemctl suspend
        ;;
    $logout)
        # loginctl kill-user $USER
        ;;
esac
