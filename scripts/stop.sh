#!/bin/bash
# Para todo el sistema de streaming

CYAN='\033[0;36m'
GREEN='\033[0;32m'
NC='\033[0m'

echo -e "${CYAN}[STREAM]${NC} Deteniendo todos los servicios..."

# Matar FFmpeg
pkill -f "rtsp://localhost:8554" 2>/dev/null && echo -e "${GREEN}[OK]${NC} FFmpeg detenido"

# Matar web server
[ -f /tmp/webserver.pid ] && kill "$(cat /tmp/webserver.pid)" 2>/dev/null && rm /tmp/webserver.pid
echo -e "${GREEN}[OK]${NC} Web server detenido"

# Detener MediaMTX
docker rm -f mediamtx 2>/dev/null && echo -e "${GREEN}[OK]${NC} MediaMTX detenido"

echo -e "${GREEN}[OK]${NC} Sistema detenido completamente."
