#!/bin/bash
# Diagnóstico de cámara — corre esto primero si tienes problemas

CYAN='\033[0;36m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
NC='\033[0m'

echo -e "${CYAN}═══════════════════════════════════════${NC}"
echo -e "${CYAN}  Diagnóstico de Cámara${NC}"
echo -e "${CYAN}═══════════════════════════════════════${NC}"

echo ""
echo -e "${YELLOW}▶ Dispositivos de video disponibles:${NC}"
ls /dev/video* 2>/dev/null || echo "  Ninguno encontrado"

echo ""
echo -e "${YELLOW}▶ Formatos soportados por /dev/video0:${NC}"
ffmpeg -f v4l2 -list_formats all -i /dev/video0 2>&1 | grep -E "pixel|Compressed|Raw" || echo "  No se pudo leer"

echo ""
echo -e "${YELLOW}▶ Info detallada (v4l2-ctl):${NC}"
if command -v v4l2-ctl >/dev/null 2>&1; then
    v4l2-ctl --list-formats-ext --device /dev/video0
else
    echo "  v4l2-ctl no instalado (opcional: sudo apt install v4l-utils)"
fi

echo ""
echo -e "${YELLOW}▶ Permisos del usuario sobre /dev/video0:${NC}"
ls -la /dev/video0 2>/dev/null
groups | grep -q video && echo -e "${GREEN}  Usuario en grupo 'video' ✓${NC}" \
    || echo -e "  Usuario NO está en grupo 'video' — ejecuta: sudo usermod -aG video \$USER"

echo ""
echo -e "${YELLOW}▶ IP local:${NC}"
hostname -I | awk '{print "  " $1}'

echo ""
echo -e "${YELLOW}▶ Docker:${NC}"
docker --version 2>/dev/null || echo "  Docker no instalado"

echo ""
echo -e "${YELLOW}▶ FFmpeg:${NC}"
ffmpeg -version 2>/dev/null | head -1 || echo "  FFmpeg no instalado"

echo ""
echo -e "${CYAN}═══════════════════════════════════════${NC}"
