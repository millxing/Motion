#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/bench
xcrun swiftc -O -swift-version 6 -parse-as-library Sources/{Treatment,Wallpaper}.swift Tests/Benchmark.swift -o build/bench/measure
echo 'fixture,displays,effects,state,cpu_percent,peak_rss_MiB,ready_ms,total_loops' > build/bench/results.csv
for row in '1920x1080 60 h264' '3840x2160 30 hevc' '3840x2160 30 prores' '5120x2880 30 hevc' '6016x3384 30 hevc' '7680x4320 30 hevc'; do
    read -r size fps codec <<< "$row"
    file="build/bench/${size}-${fps}-${codec}.mov"
    case "$codec" in
        hevc) args=(-c:v hevc_videotoolbox -tag:v hvc1 -b:v 14M);;
        prores) args=(-c:v prores_videotoolbox -profile:v proxy);;
        h264) args=(-c:v h264_videotoolbox -b:v 5M);;
    esac
    ffmpeg -hide_banner -loglevel error -y -f lavfi -i "testsrc2=size=$size:rate=$fps" -t 1 "${args[@]}" "$file"
    build/bench/measure "$file" >> build/bench/results.csv
    if [[ "$size $codec" = '3840x2160 hevc' ]]; then
        build/bench/measure "$file" --both >> build/bench/results.csv
        build/bench/measure "$file" --effects >> build/bench/results.csv
    fi
done
