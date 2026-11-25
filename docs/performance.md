# Playback measurements

M4 Max, macOS 27.2.1, two 3440 × 1440 displays at 100 Hz. Scripts/benchmark.sh compiled the app’s playback and presentation classes with optimization. Each fresh process played a one-second generated SDR moving pattern on actual desktop windows. All measurements used original files. CPU is process user plus system time divided by elapsed time over three seconds. Memory is peak resident size through the playing and paused samples. Ready is elapsed time until all player layers reported readiness. Loop counts are summed across displays.

| Original clip | Screens | Filters | Playing CPU | Paused CPU | Peak MiB | Ready ms | Loops |
|---|---:|---|---:|---:|---:|---:|---:|
| 1920x1080-60-h264.mov | 1 | off | 3.63% | 0.07% | 62.3 | 149 | 3 |
| 3840x2160-30-hevc.mov | 1 | off | 3.35% | 0.06% | 72.7 | 154 | 3 |
| 3840x2160-30-hevc.mov | 2 | off | 3.48% | 0.08% | 100.0 | 157 | 6 |
| 3840x2160-30-hevc.mov | 1 | on | 10.09% | 0.20% | 93.8 | 310 | 3 |
| 3840x2160-30-prores.mov | 1 | off | 3.04% | 0.06% | 144.0 | 160 | 3 |
| 5120x2880-30-hevc.mov | 1 | off | 3.27% | 0.03% | 73.1 | 161 | 3 |
| 6016x3384-30-hevc.mov | 1 | off | 1.57% | 0.09% | 74.2 | 158 | 3 |
| 7680x4320-30-hevc.mov | 1 | off | 2.56% | 0.06% | 74.6 | 164 | 3 |

The single-stream 4K HEVC sample used 3.35% CPU against the aspirational 3% target. Filters increased that sample to 10.09%. These are short process measurements. Decoder service CPU, energy, GPU occupancy, frame drops and long-run growth were not measured. A one-second synthetic clip cannot establish performance on a full project or validate HDR output. All profiles currently resolve to the same original asset.

A separate stress check created, paused, resumed and disposed of 150 players, alternating filtered and unfiltered playback. Resident memory was 60 MiB at cycle 10 and 61 MiB at each ten-cycle sample from 30 through 150. It exercised decoder replacement. An overnight desktop run remains open.

To repeat the stress check after generating the default fixture:

```sh
xcrun swiftc -O -swift-version 6 -parse-as-library Sources/{Treatment,Wallpaper}.swift Tests/Soak.swift -o build/Soak
build/Soak build/fixtures/moving-bars.mp4 150
```
