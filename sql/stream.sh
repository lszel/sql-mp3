#!/bin/sh
set -eu
file=$1
ms=$2
workers=$3
display=$4
query() {
    psql -X -qAt -U postgres -d mp3 -v ON_ERROR_STOP=1 -v "filename=$file" -v "limit_ms=$ms" "$@"
}
query -f /mp3/sql/mp3.sql
info=$(query -F ' ' -f /mp3/sql/size.sql)
read -r frames channels maxchannels bitrate <<EOF
$info
EOF
[ "$channels" = "$maxchannels" ] || exit 1
samples=$((frames*1152))
if [ "$ms" -gt 0 ] && [ "$((ms*441/10))" -lt "$samples" ]; then samples=$((ms*441/10)); fi
echo "H$channels $samples"
tmp=$(mktemp -d)
trap 'rm -f "$tmp"/*.buf; rmdir "$tmp"' EXIT
start=1
while [ "$start" -le "$frames" ]; do
    pids=""
    files=""
    i=0
    while [ "$i" -lt "$workers" ] && [ "$start" -le "$frames" ]; do
        count=$((frames-start+1))
        if [ "$count" -gt 32 ]; then count=32; fi
        part="$tmp/$i.buf"
        query -v animate="$display" -v total="$samples" -v channels="$channels" -v rate="$bitrate" -v start_frame="$start" -v chunk="$count" -f /mp3/sql/buffer.sql > "$part" &
        pids="$pids $!"
        files="$files $part"
        start=$((start+count))
        i=$((i+1))
    done
    status=0
    for pid in $pids; do wait "$pid" || status=1; done
    [ "$status" = 0 ] || exit 1
    cat $files
done
