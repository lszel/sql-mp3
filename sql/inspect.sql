SELECT count(*) AS frames, min(hz) AS min_hz,max(hz) AS max_hz,
       min(kbps) AS min_kbps,max(kbps) AS max_kbps,max(channels) AS channels,
       round(sum(samples::numeric/hz),3) AS raw_seconds,
       count(*) FILTER (WHERE main_data IS NULL) AS missing_history
FROM mp3.frames(pg_read_binary_file('/mp3/' || :'filename'));
