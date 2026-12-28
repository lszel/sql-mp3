-- Compare independent ranges to a continuous decode, including filter warm-up.
WITH src AS MATERIALIZED (SELECT pg_read_binary_file('/mp3/'||:'filename') data),
serial AS MATERIALIZED (SELECT num,pcm FROM src, LATERAL mp3.decode_frames(data,48)),
chunks AS MATERIALIZED (
    SELECT num,pcm FROM src,generate_series(1,48,12) start_at,
    LATERAL mp3.decode_range(data,start_at,12)
)
SELECT count(*)=48 AND bool_and(serial.pcm IS NOT DISTINCT FROM chunks.pcm) AS matched
FROM serial FULL JOIN chunks USING(num) \gset
\if :matched
    \echo '48 frames matched across four chunks'
\else
    \echo 'Chunk mismatch or short input'
    DO $$ BEGIN RAISE EXCEPTION 'Chunk mismatch or short input'; END $$;
\endif
