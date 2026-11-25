#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/fixtures
ffmpeg -loglevel error -y -f lavfi -i 'testsrc=s=360x640:r=30:decimals=2' -t 2 -pix_fmt yuv420p -c:v libx264 build/fixtures/portrait-counter.mp4
ffmpeg -loglevel error -y -f lavfi -i 'testsrc2=s=640x360:r=60:d=2' -vf "select='lt(t,1)+not(mod(n,3))'" -fps_mode vfr -c:v libx264 build/fixtures/variable-rate.mp4
ffmpeg -loglevel error -y -f lavfi -i 'color=blue:s=640x360:r=30' -t 1 -c:v libx264 build/fixtures/seamless-blue.mp4
ffmpeg -loglevel error -y -f lavfi -i 'testsrc2=s=1920x1080:r=30' -t 1 -vf format=p010le -c:v hevc_videotoolbox -profile:v main10 -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc -tag:v hvc1 build/fixtures/pq-tagged.mov
