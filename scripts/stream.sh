#!/bin/bash
# ─────────────────────────────────────────────
#  RTSP Live Stream - Ultra Low Latency
#  Transmite desde /dev/video0 → MediaMTX → Clientes
# ─────────────────────────────────────────────

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

RTSP_PORT=8554
WEB_PORT=8080
STREAM_NAME="live"
VIDEO_DEVICE="/dev/video0"
RESOLUTION="1280x720"
FRAMERATE=30
BITRATE="2000k"

log() { echo -e "${CYAN}[STREAM]${NC} $1"; }
ok()  { echo -e "${GREEN}[OK]${NC} $1"; }
err() { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }
warn(){ echo -e "${YELLOW}[WARN]${NC} $1"; }

detect_camera_format() {
    log "Detectando formato de cámara en $VIDEO_DEVICE..."
    if ffmpeg -f v4l2 -list_formats all -i "$VIDEO_DEVICE" 2>&1 | grep -q "mjpeg\|MJPEG"; then
        echo "mjpeg"
    else
        echo "yuyv422"
    fi
}

detect_best_resolution() {
    local fmt=$1
    local supported
    supported=$(ffmpeg -f v4l2 -input_format "$fmt" -list_formats all -i "$VIDEO_DEVICE" 2>&1)
    if echo "$supported" | grep -q "1280x720"; then
        echo "1280x720"
    elif echo "$supported" | grep -q "640x480"; then
        echo "640x480"
    else
        echo "1280x720"  # fallback
    fi
}

check_dependencies() {
    log "Verificando dependencias..."
    command -v ffmpeg  >/dev/null 2>&1 || err "FFmpeg no instalado. Ejecuta: sudo apt install ffmpeg"
    command -v docker  >/dev/null 2>&1 || err "Docker no instalado. Ver: https://docs.docker.com/engine/install/ubuntu/"
    [ -e "$VIDEO_DEVICE" ]             || err "Cámara no encontrada en $VIDEO_DEVICE"
    ok "Todas las dependencias OK"
}

start_mediamtx() {
    log "Iniciando servidor MediaMTX..."

    # Detener instancia previa si existe
    docker rm -f mediamtx 2>/dev/null && warn "Instancia previa de mediamtx eliminada"

    docker run -d \
        --name mediamtx \
        --network host \
        -e MTX_LOGLEVEL=warn \
        bluenviron/mediamtx:latest

    sleep 2
    docker ps | grep mediamtx >/dev/null 2>&1 || err "MediaMTX no pudo iniciar"
    ok "MediaMTX corriendo en puerto $RTSP_PORT"
}

start_web_server() {
    log "Iniciando servidor web en puerto $WEB_PORT..."
    
    # Servir archivos estáticos de la carpeta web/
    WEB_DIR="$(cd "$(dirname "$0")/../web" && pwd)"
    
    # Intentar con Python3 primero
    if command -v python3 >/dev/null 2>&1; then
        cd "$WEB_DIR" && python3 -m http.server $WEB_PORT --bind 0.0.0.0 >/tmp/web.log 2>&1 &
        echo $! > /tmp/webserver.pid
        ok "Web server corriendo (Python3) → http://$(get_local_ip):$WEB_PORT"
    else
        warn "Python3 no disponible, solo RTSP disponible"
    fi
}

start_ffmpeg_stream() {
    local fmt
    fmt=$(detect_camera_format)
    ok "Formato detectado: $fmt"

    log "Iniciando FFmpeg → RTSP (latencia ultra-baja)..."
    log "Resolución: $RESOLUTION @ ${FRAMERATE}fps | Bitrate: $BITRATE"

    # Parámetros clave para mínima latencia:
    # -tune zerolatency    → desactiva lookahead y buffering de x264
    # -preset ultrafast    → encoding más rápido, menos compresión
    # -fflags nobuffer     → no buffering en input
    # -probesize 32        → analiza menos datos al inicio
    # -analyzeduration 0   → sin análisis de duración
    # -g = framerate       → keyframe cada 1 segundo
    # -muxdelay 0          → sin delay en mux RTSP

    ffmpeg \
        -fflags nobuffer \
        -flags low_delay \
        -strict experimental \
        -f v4l2 \
        -input_format "$fmt" \
        -video_size "$RESOLUTION" \
        -framerate "$FRAMERATE" \
        -i "$VIDEO_DEVICE" \
        -vf "format=yuv420p" \
        -c:v libx264 \
        -preset ultrafast \
        -tune zerolatency \
        -b:v "$BITRATE" \
        -maxrate "$BITRATE" \
        -bufsize "$(echo $BITRATE | sed 's/k//')k" \
        -g "$FRAMERATE" \
        -keyint_min "$FRAMERATE" \
        -sc_threshold 0 \
        -f rtsp \
        -rtsp_transport tcp \
        -muxdelay 0 \
        -muxpreload 0 \
        "rtsp://localhost:$RTSP_PORT/$STREAM_NAME"
}

get_local_ip() {
    hostname -I | awk '{print $1}'
}

print_access_info() {
    local ip
    ip=$(get_local_ip)
    echo ""
    echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${GREEN}  STREAM EN VIVO ACTIVO${NC}"
    echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "  ${CYAN}Web (navegador):${NC}  http://$ip:$WEB_PORT"
    echo -e "  ${CYAN}RTSP directo:${NC}     rtsp://$ip:$RTSP_PORT/$STREAM_NAME"
    echo -e "  ${CYAN}VLC:${NC}              rtsp://$ip:$RTSP_PORT/$STREAM_NAME"
    echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
}

cleanup() {
    echo ""
    log "Deteniendo servicios..."
    docker rm -f mediamtx 2>/dev/null
    [ -f /tmp/webserver.pid ] && kill "$(cat /tmp/webserver.pid)" 2>/dev/null
    log "Limpieza completa."
}

trap cleanup EXIT INT TERM

# ── MAIN ──────────────────────────────────────
check_dependencies
start_mediamtx
start_web_server
print_access_info
start_ffmpeg_stream  # blocking — mantiene el stream vivo
