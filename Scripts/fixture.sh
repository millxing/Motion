#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/fixtures
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'testsrc2=size=640x360:rate=30' -f lavfi -i 'sine=frequency=330:sample_rate=48000' -t 2 -c:v libx264 -pix_fmt yuv420p -c:a aac -movflags +faststart build/fixtures/moving-bars.mp4
