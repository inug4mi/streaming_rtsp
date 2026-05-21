#!/bin/bash
# ─────────────────────────────────────────────────────────────
#  ws_bridge.sh — Puente FFmpeg → WebSocket para el navegador
#
#  El navegador NO puede consumir RTSP directamente.
#  Este script usa FFmpeg para leer el stream RTSP y enviarlo
#  como MPEG1 sobre WebSocket → JSMpeg lo reproduce.
#
#  Flujo:
#    MediaMTX (RTSP :8554) → FFmpeg → WebSocket :9999 → Browser
#
#  Requiere: ffmpeg, Node.js (para websocket-relay) o
#            alternativa: usar node-based relay
# ─────────────────────────────────────────────────────────────

set -e

CYAN='\033[0;36m'
GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

RTSP_SRC="rtsp://localhost:8554/live"
WS_PORT=9999
WEB_PORT=8080

log() { echo -e "${CYAN}[WS-BRIDGE]${NC} $1"; }
ok()  { echo -e "${GREEN}[OK]${NC} $1"; }
err() { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

# ── Verificar Node.js ─────────────────────────────────────────
if ! command -v node >/dev/null 2>&1; then
    err "Node.js requerido para el WebSocket relay. Instala con:
    curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash -
    sudo apt install -y nodejs"
fi

# ── Instalar jsmpeg relay si no existe ───────────────────────
RELAY_DIR="/tmp/ws-relay"
if [ ! -f "$RELAY_DIR/relay.js" ]; then
    log "Instalando WebSocket relay..."
    mkdir -p "$RELAY_DIR"
    npm install --prefix "$RELAY_DIR" jsmpeg 2>/dev/null || true

    # Crear relay.js minimalista
    cat > "$RELAY_DIR/relay.js" << 'RELAY_EOF'
const http = require('http');
const WebSocket = require('ws');

const WS_PORT  = parseInt(process.argv[2]) || 9999;
const MAGIC    = Buffer.from([0x6a, 0x73, 0x6d, 0x70]); // 'jsmp'

// Servidor HTTP que recibe el stream de FFmpeg por POST
const httpServer = http.createServer((req, res) => {
  if (req.method === 'POST') {
    res.writeHead(200);
    req.on('data', (data) => {
      wss.clients.forEach(client => {
        if (client.readyState === WebSocket.OPEN) {
          client.send(data, { binary: true });
        }
      });
    });
  } else {
    res.writeHead(404);
    res.end();
  }
});

// Servidor WebSocket para los navegadores
const wss = new WebSocket.Server({ server: httpServer });

wss.on('connection', (ws) => {
  console.log('[relay] Cliente conectado');
  ws.on('close', () => console.log('[relay] Cliente desconectado'));
});

httpServer.listen(WS_PORT, '0.0.0.0', () => {
  console.log(`[relay] WebSocket relay escuchando en :${WS_PORT}`);
});
RELAY_EOF

    # Instalar dependencia ws
    npm install --prefix "$RELAY_DIR" ws 2>/dev/null
fi

ok "WebSocket relay listo"

# ── Esperar a que RTSP esté disponible ───────────────────────
log "Esperando RTSP stream en $RTSP_SRC..."
for i in $(seq 1 15); do
    if ffprobe -v quiet -rtsp_transport tcp "$RTSP_SRC" 2>/dev/null; then
        ok "Stream RTSP detectado"
        break
    fi
    sleep 1
done

# ── Iniciar relay WebSocket ───────────────────────────────────
log "Iniciando WebSocket relay en puerto $WS_PORT..."
node "$RELAY_DIR/relay.js" "$WS_PORT" &
RELAY_PID=$!
sleep 1

ok "Relay WebSocket corriendo (PID $RELAY_PID)"

# ── FFmpeg: RTSP → MPEG1 → HTTP POST al relay ────────────────
# MPEG1 es el único formato que JSMpeg puede reproducir
# -vf scale=-1:720  → mantiene aspecto en 720p
# -q:v 8            → calidad (1=mejor, 31=peor); 8 balance latencia/calidad
# -r 30             → 30fps salida

log "Iniciando FFmpeg → WebSocket bridge..."
log "Los estudiantes pueden conectarse a: ws://$(hostname -I | awk '{print $1}'):$WS_PORT"

cleanup() {
    kill $RELAY_PID 2>/dev/null
    exit
}
trap cleanup EXIT INT TERM

ffmpeg \
    -fflags nobuffer \
    -flags low_delay \
    -rtsp_transport tcp \
    -i "$RTSP_SRC" \
    -f mpeg1video \
    -vf "scale=-1:720" \
    -b:v 1500k \
    -r 30 \
    -q:v 8 \
    -an \
    "http://localhost:$WS_PORT/stream" \
    -loglevel warning
