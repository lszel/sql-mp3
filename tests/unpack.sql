SELECT count(*) AS granules,max(abs(v)) AS peak
FROM mp3.frames(pg_read_binary_file('/mp3/'||:'filename')) f,
LATERAL mp3.granules(side_info,main_data,channels) g,
LATERAL (SELECT max(abs(q)) v FROM unnest(mp3.unpack(codes,pairs,books,ends,quad)) q) a;
