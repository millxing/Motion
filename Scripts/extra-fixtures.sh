#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/fixtures
ffmpeg -loglevel error -y -f lavfi -i 'testsrc=s=360x640:r=30:decimals=2' -t 2 -pix_fmt yuv420p -c:v libx264 build/fixtures/portrait-counter.mp4
ffmpeg -loglevel error -y -f lavfi -i 'testsrc2=s=640x360:r=60:d=2' -vf "select='lt(t,1)+not(mod(n,3))'" -fps_mode vfr -c:v libx264 build/fixtures/variable-rate.mp4
ffmpeg -loglevel error -y -f lavfi -i 'color=blue:s=640x360:r=30' -t 1 -c:v libx264 build/fixtures/seamless-blue.mp4
stream=$(mktemp)
trap 'rm -f "$stream"' EXIT
ffmpeg -loglevel error -y -f lavfi -i 'testsrc2=s=640x360:r=30' -t 1 -pix_fmt yuv420p10le -c:v libx265 -preset ultrafast -x265-params 'log-level=error:bframes=0:repeat-headers=1:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc' -f hevc "$stream"
ffmpeg -loglevel error -y -r 30 -i "$stream" -c copy -tag:v hvc1 -color_trc smpte2084 -color_primaries bt2020 -colorspace bt2020nc -movflags +write_colr build/fixtures/pq-checked.mp4
