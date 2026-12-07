#!/bin/sh
set -eu

export PORT="${PORT:-2456}"

# Render health checks and WebSocket connections share the public PORT.
envsubst '${PORT}' < /etc/nginx/templates/default.conf.template > /etc/nginx/conf.d/default.conf

PORT=2457 /opt/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64 \
	--headless --render-server --port=2457 --path /app &

nginx -g 'daemon off;'
