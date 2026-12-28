-- Frame-aligned PCM16 chunks have no Base64 padding (1152 samples per channel).
SELECT encode(pcm,'base64')
FROM mp3.decode_range(pg_read_binary_file('/mp3/'||:'filename'),:start_frame,:chunk)
ORDER BY num;
