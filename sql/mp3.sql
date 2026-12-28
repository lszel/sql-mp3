CREATE SCHEMA IF NOT EXISTS mp3;

-- Zero-based offsets. Layer III only, strict frame boundaries.
CREATE OR REPLACE FUNCTION mp3.frames(src bytea)
RETURNS TABLE(frame_no int, pos int, mpeg text, hz int, kbps int, channels int,
              samples int, frame_bytes int, side_info bytea, main_data_begin int,
              main_data bytea)
LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    n int := length(src);
    h int;
    b int;
    v int;
    i int;
    tag_size int := 0;
    side_pos int;
    side_len int;
    payload bytea;
    reservoir bytea := ''::bytea;
BEGIN
    pos := 0;
    frame_no := 0;
    IF substring(src,1,3) = 'ID3'::bytea THEN
        IF n < 10 OR get_byte(src,3) NOT BETWEEN 2 AND 4 THEN
            RAISE EXCEPTION 'Invalid or unsupported ID3 header';
        END IF;
        FOR i IN 6..9 LOOP
            b := get_byte(src,i);
            IF b > 127 THEN RAISE EXCEPTION 'Invalid ID3 size'; END IF;
            tag_size := tag_size*128 + b;
        END LOOP;
        pos := 10 + tag_size;
        IF get_byte(src,3)=4 AND (get_byte(src,5)&16)<>0 THEN pos := pos+10; END IF;
    END IF;
    WHILE pos < n LOOP
        IF n-pos=128 AND substring(src,pos+1,3)='TAG'::bytea THEN EXIT; END IF;
        IF n-pos<4 THEN RAISE EXCEPTION 'Short header at %',pos; END IF;
        h := get_byte(src,pos+1);
        b := get_byte(src,pos+2);
        v := (h>>3)&3;
        IF get_byte(src,pos)<>255 OR (h&230)<>226 OR v=1 OR (b&12)=12
           OR (b>>4) IN (0,15) THEN
            RAISE EXCEPTION 'Invalid or unsupported Layer III header at %',pos;
        END IF;
        mpeg := CASE v WHEN 3 THEN '1' WHEN 2 THEN '2' ELSE '2.5' END;
        hz := (ARRAY[44100,48000,32000])[1+((b>>2)&3)] /
              CASE v WHEN 3 THEN 1 WHEN 2 THEN 2 ELSE 4 END;
        kbps := (CASE WHEN v=3 THEN ARRAY[32,40,48,56,64,80,96,112,128,160,192,224,256,320]
                      ELSE ARRAY[8,16,24,32,40,48,56,64,80,96,112,128,144,160] END)[b>>4];
        channels := CASE WHEN get_byte(src,pos+3)>>6=3 THEN 1 ELSE 2 END;
        samples := CASE WHEN v=3 THEN 1152 ELSE 576 END;
        frame_bytes := samples*125*kbps/hz + ((b>>1)&1);
        IF frame_bytes>n-pos THEN RAISE EXCEPTION 'Short frame at %',pos; END IF;
        side_pos := pos+4+2*(1-(h&1));
        side_len := CASE WHEN v=3 THEN 2+15*channels ELSE 1+8*channels END;
        side_info := substring(src,side_pos+1,side_len);
        main_data_begin := get_byte(side_info,0);
        IF v=3 THEN main_data_begin := main_data_begin*2+(get_byte(side_info,1)>>7); END IF;
        payload := substring(src,side_pos+side_len+1,pos+frame_bytes-side_pos-side_len);
        -- A cut stream may lack the first frame's referenced bytes.
        main_data := CASE WHEN length(reservoir)>=main_data_begin THEN
            substring(reservoir,length(reservoir)-main_data_begin+1)||payload END;
        reservoir := reservoir||payload;
        reservoir := substring(reservoir,greatest(1,length(reservoir)-510));
        frame_no := frame_no+1;
        RETURN NEXT;
        pos := pos+frame_bytes;
    END LOOP;
    IF frame_no=0 THEN RAISE EXCEPTION 'No MP3 frames'; END IF;
END $$;

CREATE OR REPLACE FUNCTION mp3.le32(n int) RETURNS bytea LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT string_agg(substring(int4send(n),i,1),''::bytea ORDER BY i DESC)
    FROM generate_series(1,4) i
$$;

CREATE OR REPLACE FUNCTION mp3.wav(pcm bytea,hz int,channels int)
RETURNS bytea LANGUAGE plpgsql IMMUTABLE STRICT AS $$
BEGIN
    IF channels NOT IN (1,2) OR hz<=0 OR length(pcm)%(2*channels)<>0 THEN
        RAISE EXCEPTION 'Invalid PCM16 format';
    END IF;
    RETURN 'RIFF'::bytea || mp3.le32(length(pcm)+36) || 'WAVEfmt '::bytea ||
        mp3.le32(16) || decode('0100','hex') || substring(mp3.le32(channels),1,2) ||
        mp3.le32(hz) || mp3.le32(hz*channels*2) || substring(mp3.le32(channels*2),1,2) ||
        decode('1000','hex') || 'data'::bytea || mp3.le32(length(pcm)) || pcm;
END $$;
\ir tables.sql
\ir spectrum.sql
\ir filter.sql
\ir decode.sql
\ir screen.sql
\ir levels.sql
