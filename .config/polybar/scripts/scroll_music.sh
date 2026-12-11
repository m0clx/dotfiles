#!/bin/bash

CACHE_FILE='/tmp/polybar_music_scroll_cache'
MAX_LENGTH=35

# Obtener canción actual
song=$(playerctl metadata --format "{{ artist }} - {{ title }}" 2>/dev/null || echo "")

# Si no hay canción, salir
[ -z "$song" ] && exit 0

# Leer caché: línea 1 = canción guardada, línea 2 = offset
if [ -f "$CACHE_FILE" ]; then
  saved_song=$(sed -n '1p' "$CACHE_FILE")
  offset=$(sed -n '2p' "$CACHE_FILE")
else
  saved_song=""
  offset=0
fi

# Si la canción cambió, resetear offset
if [ "$song" != "$saved_song" ]; then
  offset=0
fi

# Si la canción es corta, mostrarla completa
if [ ${#song} -le $MAX_LENGTH ]; then
  echo "$song"
  # Guardar en caché
  echo "$song" >"$CACHE_FILE"
  echo "0" >>"$CACHE_FILE"
  exit 0
fi

# Scroll circular: extraer substring de MAX_LENGTH empezando desde offset
# Usamos fold para manejar caracteres UTF-8 correctamente
text=$(echo -n "$song" | fold -w1 | tail -n +$((offset + 1)) | head -n $MAX_LENGTH | tr -d '\n')

# Si el texto es más corto, significa que llegamos al final, continuamos desde el inicio
if [ ${#text} -lt $MAX_LENGTH ]; then
  text_full=$(echo -n "$song" | fold -w1 | head -n $MAX_LENGTH | tr -d '\n')
  text=$(echo -n "$song$song" | fold -w1 | tail -n +$((offset + 1)) | head -n $MAX_LENGTH | tr -d '\n')
fi

echo "$text"

# Incrementar offset (circular)
offset=$(((offset + 1) % ${#song}))

# Guardar en caché
echo "$song" >"$CACHE_FILE"
echo "$offset" >>"$CACHE_FILE"
