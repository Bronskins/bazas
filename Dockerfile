# Servidor online de Bazas: Godot sin pantalla con scripts/net/server_main.gd.
# Lo usa Render (ver render.yaml). Escucha en el puerto de la variable PORT.

FROM debian:bookworm-slim

ARG GODOT_VERSION=4.7.2
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates wget unzip libfontconfig1 \
 && wget -q "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip" -O /tmp/godot.zip \
 && unzip -q /tmp/godot.zip -d /opt \
 && mv "/opt/Godot_v${GODOT_VERSION}-stable_linux.x86_64" /usr/local/bin/godot \
 && chmod +x /usr/local/bin/godot \
 && rm /tmp/godot.zip \
 && apt-get purge -y wget unzip && apt-get autoremove -y && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY . /app

# Registra las clases (class_name) del proyecto. Si se omite, el servidor no las encuentra.
RUN godot --headless --path /app --import || true

ENV PORT=9080
EXPOSE 9080
CMD ["godot", "--headless", "--path", "/app", "--script", "res://scripts/net/server_main.gd"]
