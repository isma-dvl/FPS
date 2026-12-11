FROM debian:bookworm-slim

RUN apt-get update \
	&& apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 nginx gettext-base \
	&& rm -rf /var/lib/apt/lists/*

ARG GODOT_VERSION=4.7.2
ENV GODOT_VERSION=${GODOT_VERSION}
RUN curl -fL "https://github.com/godotengine/godot-builds/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip" -o /tmp/godot.zip \
	&& unzip -q /tmp/godot.zip -d /opt/godot \
	&& rm /tmp/godot.zip \
	&& chmod +x /opt/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64

WORKDIR /app
COPY nouvelle/ .

ENV RENDER=true

COPY nginx.conf.template /etc/nginx/templates/default.conf.template
COPY start-server.sh /app/start-server.sh
RUN chmod +x /app/start-server.sh

CMD ["/app/start-server.sh"]
