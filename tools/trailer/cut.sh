#!/usr/bin/env bash
# Cuts the trailer from a Movie Maker take: cut.sh FRAMES_DIR CARDS_DIR SHOTS_JSON OUT.mp4
# FRAMES_DIR holds f%08d.png + f.wav (godot --write-movie FRAMES_DIR/f.png).
set -eu
REC=$1; CARDS=$2; SHOTS=$3; OUT=$4
FPS=30
TMP=$(mktemp -d)
# Seconds of each shot to use, in order: dusk massing flares assault overlord wide
LENS=(2.5 4 4.5 6 5 5)
i=0
for name in dusk massing flares assault overlord wide; do
  start=$(python3 -c "import json,sys; print([s for s in json.load(open('$SHOTS')) if s['name']=='$name'][0]['start'])")
  len=${LENS[$i]}
  ss=$(python3 -c "print($start/$FPS)")
  card="$CARDS/c$((i+1)).png"
  cin=0.35; cout=$(python3 -c "print($len-0.5)")
  [ "$name" = "wide" ] && cout=2.2
  ffmpeg -loglevel error -y -framerate $FPS -start_number $start -i "$REC/f%08d.png" -loop 1 -framerate $FPS -i "$card" \
    -ss "$ss" -t "$len" -i "$REC/f.wav" \
    -filter_complex "[1]format=rgba,fade=in:st=$cin:d=0.35:alpha=1,fade=out:st=$cout:d=0.35:alpha=1[c];[0][c]overlay=shortest=1,trim=duration=$len,setpts=PTS-STARTPTS,format=yuv420p[v];[2]afade=in:d=0.08,afade=out:st=$(python3 -c "print($len-0.1)"):d=0.1[a]" \
    -map "[v]" -map "[a]" -t "$len" -c:v libx264 -crf 16 -preset medium -r $FPS -c:a pcm_s16le "$TMP/s$i.mov"
  i=$((i+1))
done
# End: the last frame of the wide shot, darkened, with the title; music fades out.
wstart=$(python3 -c "import json; print([s for s in json.load(open('$SHOTS')) if s['name']=='wide'][0]['start'])")
last=$((wstart + 5*FPS - 1)); while [ ! -f "$REC/f$(printf %08d $last).png" ]; do last=$((last-1)); done
wss=$(python3 -c "print(($wstart)/$FPS + 5)")
ffmpeg -loglevel error -y -loop 1 -framerate $FPS -i "$REC/f$(printf %08d $last).png" -loop 1 -framerate $FPS -i "$CARDS/title.png" \
  -i "$REC/f.wav" \
  -filter_complex "[0]eq=brightness=-0.12,fade=out:st=2.4:d=0.6[b];[1]format=rgba,fade=in:st=0:d=0.5:alpha=1,fade=out:st=2.4:d=0.6:alpha=1[t];[b][t]overlay,trim=duration=3,format=yuv420p[v];[2]atrim=start=$(python3 -c "print($wstart/$FPS+2)"):duration=3,asetpts=PTS-STARTPTS,volume=0.8,afade=out:st=0.5:d=2.5[a]" \
  -map "[v]" -map "[a]" -t 3 -c:v libx264 -crf 16 -r $FPS -c:a pcm_s16le "$TMP/s6.mov"
# The title fades in over the wide shot's last 2.8 s as well.
for k in 0 1 2 3 4 5 6; do echo "file '$TMP/s$k.mov'"; done > "$TMP/list.txt"
ffmpeg -loglevel error -y -f concat -safe 0 -i "$TMP/list.txt" -c:v libx264 -crf 18 -preset slow -pix_fmt yuv420p -movflags +faststart \
  -af "loudnorm=I=-16:TP=-1.5" -c:a aac -b:a 192k -ar 48000 "$OUT"
rm -rf "$TMP"
