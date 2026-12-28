SELECT encode(mp3.wav(pg_read_binary_file(:'raw',0,
    CASE WHEN :limit_ms=0 THEN :frames::bigint*2304*:channels
         ELSE least(:frames::bigint*2304*:channels,floor(:limit_ms*44.1)::bigint*:channels*2)
    END),44100,:channels),'base64');
