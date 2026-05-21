#!/bin/bash

docker run --network=host -d -p 8554:8554 bluenviron/mediamtx

# input_format mjpeg or yuyv422, obtained using v4l2-ctl --list-formats-ext
# List available filters
#ffmpeg -filters | grep -E "rga|mpp|rockchip|vaapi"
# Check what formats your camera supports
#ffmpeg -f v4l2 -list_formats all -i /dev/video0

ffmpeg -f v4l2 -input_format yuyv422 -video_size 1920x1080 -framerate 30 \
-i /dev/video0 \
-fflags +genpts -r 30 \
-vf "format=nv12" \
-c:v hevc_rkmpp \
-g 15 -keyint_min 15 -b:v 4000k -maxrate 4000k -bufsize 8000k \
-f rtsp -rtsp_transport tcp -muxdelay 0 -muxpreload 0 \
rtsp://localhost:8554/live