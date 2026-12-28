WITH src AS (SELECT pg_read_binary_file('/mp3/'||:'filename') AS data)
SELECT get_byte(data,pos+3)>>4 AS mode,block,mixed,count(*),max(pairs)
FROM src, lateral mp3.frames(data) f, lateral mp3.granules(side_info,main_data,channels) g
GROUP BY 1,2,3;
