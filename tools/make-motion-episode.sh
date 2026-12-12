#!/usr/bin/env bash
# Encode two seconds once, then remux repeats to exercise long-distance seeks.
set -euo pipefail
out=${1:?output movie required}
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
ffmpeg -v error -f lavfi -i color=navy:s=1920x1080:r=24:d=2 \
  -f lavfi -i color=white:s=160x128:r=24:d=2 \
  -filter_complex "overlay=x='120+720*t':y=476" -frames:v 48 \
  -c:v libx264 -threads 2 -g 48 -pix_fmt yuv420p -an "$scratch/segment.mp4"
ffmpeg -v error -stream_loop 599 -i "$scratch/segment.mp4" -map 0:v:0 -c copy \
  -movflags +faststart -y "$out"
