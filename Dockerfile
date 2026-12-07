FROM debian:bookworm-slim

RUN apt-get update \
	&& apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 \
	&& rm -rf /var/lib/apt/lists/*

ARG GODOT_VERSION=4.7.2
ENV GODOT_VERSION=${GODOT_VERSION}
RUN curl -fL "https://github.com/godotengine/godot-builds/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip" -o /tmp/godot.zip \
	&& unzip -q /tmp/godot.zip -d /opt/godot \
	&& rm /tmp/godot.zip \
	&& chmod +x /opt/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64

WORKDIR /app
COPY . .

ENV RENDER=true

CMD ["/bin/sh", "-c", "exec /opt/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64 --headless --render-server --path /app"]
