#!/bin/bash
# ─────────────────────────────────────────────────────────────
#  start.sh — Arranca TODO el sistema de streaming
#
#  Orden:
#    1. MediaMTX (servidor RTSP)       → Docker
#    2. FFmpeg captura → push RTSP     → background
#    3. WebSocket bridge               → background
#    4. Servidor web (visor HTML)      → background
# ─────────────────────────────────────────────────────────────

set -e

CYAN='\033[0;36m'
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VIDEO_DEVICE="/dev/video0"
RTSP_PORT=8554
WS_PORT=9999
WEB_PORT=8080

log() { echo -e "${CYAN}[START]${NC} $1"; }
ok()  { echo -e "${GREEN}  ✓${NC} $1"; }
err() { echo -e "${RED}  ✗ ERROR:${NC} $1"; exit 1; }
warn(){ echo -e "${YELLOW}  ⚠${NC} $1"; }
sep() { echo -e "${CYAN}────────────────────────────────────────${NC}"; }

get_ip() { hostname -I | awk '{print $1}'; }

# ─────────────────────────────────────────
#  Banner
# ─────────────────────────────────────────
echo ""
echo -e "${CYAN}  ██████╗ ████████╗███████╗██████╗ ${NC}"
echo -e "${CYAN}  ██╔══██╗╚══██╔══╝██╔════╝██╔══██╗${NC}"
echo -e "${CYAN}  ██████╔╝   ██║   ███████╗██████╔╝${NC}"
echo -e "${CYAN}  ██╔══██╗   ██║   ╚════██║██╔═══╝ ${NC}"
echo -e "${CYAN}  ██║  ██║   ██║   ███████║██║     ${NC}"
echo -e "${CYAN}  ╚═╝  ╚═╝   ╚═╝   ╚══════╝╚═╝  live${NC}"
echo ""
sep

# ─────────────────────────────────────────
#  1. Verificaciones previas
# ─────────────────────────────────────────
log "Verificando sistema..."

command -v ffmpeg >/dev/null 2>&1  || err "FFmpeg no instalado → sudo apt install ffmpeg"
command -v docker >/dev/null 2>&1  || err "Docker no instalado → https://docs.docker.com/engine/install/ubuntu/"
command -v node   >/dev/null 2>&1  || err "Node.js no instalado → curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash - && sudo apt install -y nodejs"
[ -e "$VIDEO_DEVICE" ]             || err "Cámara no encontrada en $VIDEO_DEVICE"

ok "FFmpeg disponible"
ok "Docker disponible"
ok "Node.js disponible"
ok "Cámara detectada en $VIDEO_DEVICE"

# Verificar grupo video
groups | grep -q video || warn "Usuario no está en grupo 'video'. Si hay error: sudo usermod -aG video \$USER && newgrp video"

sep

# ─────────────────────────────────────────
#  2. Detener instancias previas
# ─────────────────────────────────────────
log "Limpiando instancias previas..."

docker rm -f mediamtx 2>/dev/null && echo "  ↳ MediaMTX anterior detenido" || true
pkill -f "rtsp://localhost:$RTSP_PORT" 2>/dev/null && echo "  ↳ FFmpeg anterior detenido" || true
pkill -f "ws-relay/relay.js"           2>/dev/null && echo "  ↳ WS Bridge anterior detenido" || true
[ -f /tmp/webserver.pid ] && kill "$(cat /tmp/webserver.pid)" 2>/dev/null && echo "  ↳ Web server anterior detenido" || true

sleep 1
sep

# ─────────────────────────────────────────
#  3. MediaMTX
# ─────────────────────────────────────────
log "Iniciando MediaMTX (servidor RTSP)..."

docker run -d \
    --name mediamtx \
    --network host \
    -e MTX_LOGLEVEL=warn \
    bluenviron/mediamtx:latest > /dev/null

sleep 2
docker ps | grep mediamtx > /dev/null 2>&1 || err "MediaMTX no pudo arrancar"
ok "MediaMTX corriendo en :$RTSP_PORT"

# ─────────────────────────────────────────
#  4. Detectar formato de cámara
# ─────────────────────────────────────────
log "Detectando formato de cámara..."

FMT="yuyv422"
if ffmpeg -f v4l2 -list_formats all -i "$VIDEO_DEVICE" 2>&1 | grep -qi "mjpeg"; then
    FMT="mjpeg"
fi

RES="1280x720"
FRAMERATE=30
ok "Formato: $FMT | Resolución: $RES | FPS: $FRAMERATE"

sep

# ─────────────────────────────────────────
#  5. FFmpeg → RTSP (proceso principal)
# ─────────────────────────────────────────
log "Iniciando captura de cámara → RTSP..."

ffmpeg \
    -fflags nobuffer \
    -flags low_delay \
    -strict experimental \
    -f v4l2 \
    -input_format "$FMT" \
    -video_size "$RES" \
    -framerate "$FRAMERATE" \
    -i "$VIDEO_DEVICE" \
    -vf "format=yuv420p" \
    -c:v libx264 \
    -preset ultrafast \
    -tune zerolatency \
    -b:v 2000k \
    -maxrate 2000k \
    -bufsize 2000k \
    -g "$FRAMERATE" \
    -keyint_min "$FRAMERATE" \
    -sc_threshold 0 \
    -f rtsp \
    -rtsp_transport tcp \
    -muxdelay 0 \
    -muxpreload 0 \
    "rtsp://localhost:$RTSP_PORT/live" \
    -loglevel warning &

FFMPEG_PID=$!
echo "$FFMPEG_PID" > /tmp/ffmpeg.pid

sleep 3
kill -0 $FFMPEG_PID 2>/dev/null || err "FFmpeg falló al iniciar. Ejecuta scripts/diagnose.sh"
ok "FFmpeg capturando → rtsp://localhost:$RTSP_PORT/live (PID $FFMPEG_PID)"

# ─────────────────────────────────────────
#  6. WebSocket Bridge
# ─────────────────────────────────────────
log "Iniciando WebSocket bridge (RTSP → Browser)..."
bash "$SCRIPT_DIR/ws_bridge.sh" > /tmp/ws_bridge.log 2>&1 &
WS_PID=$!
echo "$WS_PID" > /tmp/ws_bridge.pid

sleep 3
kill -0 $WS_PID 2>/dev/null || err "WS Bridge falló. Ver /tmp/ws_bridge.log"
ok "WebSocket bridge corriendo en :$WS_PORT (PID $WS_PID)"

# ─────────────────────────────────────────
#  7. Servidor Web
# ─────────────────────────────────────────
log "Iniciando servidor web..."
WEB_DIR="$SCRIPT_DIR/../web"
cd "$WEB_DIR" && python3 -m http.server "$WEB_PORT" --bind 0.0.0.0 > /tmp/web.log 2>&1 &
echo $! > /tmp/webserver.pid
ok "Servidor web en :$WEB_PORT (PID $(cat /tmp/webserver.pid))"

sep

# ─────────────────────────────────────────
#  Info de acceso
# ─────────────────────────────────────────
IP=$(get_ip)
echo ""
echo -e "${GREEN}  ┌─────────────────────────────────────────────┐${NC}"
echo -e "${GREEN}  │         SISTEMA DE STREAMING ACTIVO         │${NC}"
echo -e "${GREEN}  ├─────────────────────────────────────────────┤${NC}"
echo -e "${GREEN}  │${NC}  ${CYAN}Visor web:${NC}   http://${IP}:${WEB_PORT}           ${GREEN}│${NC}"
echo -e "${GREEN}  │${NC}  ${CYAN}RTSP directo:${NC} rtsp://${IP}:${RTSP_PORT}/live   ${GREEN}│${NC}"
echo -e "${GREEN}  │${NC}  ${CYAN}VLC:${NC}         rtsp://${IP}:${RTSP_PORT}/live   ${GREEN}│${NC}"
echo -e "${GREEN}  ├─────────────────────────────────────────────┤${NC}"
echo -e "${GREEN}  │${NC}  Comparte la URL web con los estudiantes     ${GREEN}│${NC}"
echo -e "${GREEN}  │${NC}  Ctrl+C para detener todo                    ${GREEN}│${NC}"
echo -e "${GREEN}  └─────────────────────────────────────────────┘${NC}"
echo ""

# ─────────────────────────────────────────
#  Cleanup al salir
# ─────────────────────────────────────────
cleanup() {
    echo ""
    log "Deteniendo sistema..."
    kill "$(cat /tmp/ffmpeg.pid 2>/dev/null)"    2>/dev/null
    kill "$(cat /tmp/ws_bridge.pid 2>/dev/null)" 2>/dev/null
    kill "$(cat /tmp/webserver.pid 2>/dev/null)" 2>/dev/null
    docker rm -f mediamtx                         2>/dev/null
    echo -e "${GREEN}[OK]${NC} Sistema detenido."
}

trap cleanup EXIT INT TERM

# Mantener vivo — monitorear FFmpeg
while true; do
    if ! kill -0 "$(cat /tmp/ffmpeg.pid 2>/dev/null)" 2>/dev/null; then
        warn "FFmpeg se cayó, reiniciando..."
        bash "$0" &  # relanzar todo
        exit
    fi
    sleep 5
done
