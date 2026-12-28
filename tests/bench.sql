\timing on
SELECT count(*),sum(length(pcm)) FROM mp3.decode_frames(pg_read_binary_file('/mp3/'||:'filename'),100);
