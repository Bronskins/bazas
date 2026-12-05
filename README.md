# Servidor online de Bazas

Servidor de las salas online del juego. Es Godot 4.7.2 corriendo sin pantalla: usa las mismas reglas que el juego (`scripts/core`) y se comunica con los jugadores por WebSocket (`scripts/net`).

Esta carpeta es una copia reducida del proyecto `juego_bazas`. Si cambian las reglas o la red, hay que volver a copiar `scripts/core`, `scripts/ai` y `scripts/net`.

## Probarlo en la compu

```
godot --headless --path . --import
godot --headless --path . --script res://scripts/net/server_main.gd
```

Escucha en el puerto 9080. Se puede cambiar con la variable de entorno `PORT`.

## Publicarlo en Render (gratis)

1. Subir esta carpeta a un repositorio de GitHub.
2. En render.com, ir a **New > Blueprint** y elegir ese repositorio. Render lee `render.yaml` y arma el servidor con el `Dockerfile`.
3. La dirección del servidor es `wss://<nombre>.onrender.com`. Esa dirección va en `PRODUCTION_URL`, en `scripts/net/net_client.gd` del juego.

En el plan gratis, el servidor se duerme después de 15 minutos sin uso. La primera conexión después de eso tarda hasta un minuto.
