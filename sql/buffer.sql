-- Same decoded bytes feed both records. Absolute 100 ms deadlines follow
-- sql_animator/sql/playback.sql, expressed here in audio sample frames.
WITH audio AS MATERIALIZED (
    SELECT string_agg(pcm,''::bytea ORDER BY num) AS data
    FROM mp3.decode_range(pg_read_binary_file('/mp3/'||:'filename'),:start_frame,:chunk)
), records AS (
    SELECT -1 tick, 'A'||replace(encode(data,'base64'),E'\n','') AS packet FROM audio
    UNION ALL
    SELECT tick,'V'||tick||':'||replace(encode(convert_to(
        mp3.picture(true,tick,:total,:'filename',:rate,:channels,
          mp3.levels(substring(data,1+2*:channels*(tick-origin),
              2*:channels*least(768,:total-tick)),:channels)),
        'UTF8'),'base64'),E'\n','')
    FROM audio, LATERAL (SELECT (:start_frame-1)*1152 AS origin) s,
    LATERAL generate_series(((origin+4409)/4410)*4410,
        least(:total,origin+:chunk*1152)-1,4410) tick
    WHERE :'animate'<>'off'
)
SELECT packet FROM records ORDER BY tick;
