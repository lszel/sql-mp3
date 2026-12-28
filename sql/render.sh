#!/bin/sh
set -eu
file=$1
ms=$2
workers=$3
query() {
    psql -X -qAt -U postgres -d mp3 -v ON_ERROR_STOP=1 -v "filename=$file" -v "limit_ms=$ms" "$@"
}
query -f /mp3/sql/mp3.sql
info=$(query -F ' ' -f /mp3/sql/size.sql)
read -r frames channels maxchannels bitrate <<EOF
$info
EOF
[ "$channels" = "$maxchannels" ] || exit 1
chunk=$(( (frames+workers-1)/workers ))
tmp=$(mktemp -d)
trap 'rm -f "$tmp"/*.b64 "$tmp/audio.raw"; rmdir "$tmp"' EXIT
pids=""
start=1
while [ "$start" -le "$frames" ]; do
    count=$((frames-start+1))
    if [ "$count" -gt "$chunk" ]; then count=$chunk; fi
    query -v start_frame="$start" -v chunk="$count" -f /mp3/sql/chunk.sql > "$tmp/$(printf '%010d' "$start").b64" &
    pids="$pids $!"
    start=$((start+chunk))
done
status=0
for pid in $pids; do wait "$pid" || status=1; done
[ "$status" = 0 ] || exit 1
cat "$tmp"/*.b64 | base64 -d > "$tmp/audio.raw"
[ "$(wc -c < "$tmp/audio.raw")" -eq "$((frames*2304*channels))" ] || exit 1
query -v raw="$tmp/audio.raw" -v frames="$frames" -v channels="$channels" -f /mp3/sql/join.sql
