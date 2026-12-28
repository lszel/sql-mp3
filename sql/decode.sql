-- Decode complete frames, keeping overlap and filter state between granules.
CREATE OR REPLACE FUNCTION mp3.decode_range(src bytea, first_frame int, max_frames int)
RETURNS TABLE(num int, pcm bytea) LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    lb int; lm boolean; f record; g record; h record; z record; mode int;
    kernels float8[] := mp3.kernels(); mat float8[];
    spec float8[]; l float8[]; r float8[]; a float8; b float8;
    hl float8[] := array_fill(0::float8,ARRAY[576]); hr float8[] := hl;
    vl float8[] := array_fill(0::float8,ARRAY[1024]); vr float8[] := vl;
    leftpcm int[]; v int; idx int; nch int;
BEGIN
    SELECT array_agg(cos(pi()/64*(16+i)*(2*k+1)) ORDER BY i,k) INTO mat
    FROM generate_series(0,63) i,generate_series(0,31) k;
    FOR f IN SELECT * FROM mp3.frames(src) OFFSET greatest(first_frame-2,0) LIMIT max_frames+CASE WHEN first_frame>1 THEN 1 ELSE 0 END LOOP
        IF f.mpeg<>'1' OR f.hz<>44100 OR f.channels<>nch OR f.main_data IS NULL THEN
            RAISE EXCEPTION 'Need continuous MPEG-1 44.1 kHz at frame %',f.frame_no;
        END IF;
        nch := f.channels;
        mode := get_byte(src,f.pos+3)>>4;
        IF mode IN (5,7) THEN RAISE EXCEPTION 'Intensity stereo unsupported'; END IF;
        num := f.frame_no;
        pcm := decode(repeat('00',2304*nch),'hex');
        idx := 0;
        FOR g IN SELECT * FROM mp3.granules(f.side_info,f.main_data,nch) LOOP
            spec := mp3.requant(mp3.unpack(g.codes,g.pairs,g.books,g.ends,g.quad),
                g.sf,g.gain,g.scale,g.pre,g.block,g.mixed,g.subgain);
            IF g.ch=1 THEN
                l := spec; lb := g.block; lm := g.mixed;
                IF nch=2 THEN CONTINUE; END IF;
            ELSE
                r := spec;
                IF mode=6 THEN
                    FOR i IN 1..576 LOOP
                        a := l[i]; b := r[i];
                        l[i] := (a+b)*0.7071067811865476::float8;
                        r[i] := (a-b)*0.7071067811865476::float8;
                    END LOOP;
                END IF;
            END IF;
            SELECT * INTO h FROM mp3.hybrid(l,lb,lm,hl,kernels);
            hl := h.tail;
            SELECT * INTO z FROM mp3.synth(h.bands,vl,mat);
            vl := z.tail; leftpcm := z.pcm;
            IF nch=2 THEN
                SELECT * INTO h FROM mp3.hybrid(r,g.block,g.mixed,hr,kernels);
                hr := h.tail;
                SELECT * INTO z FROM mp3.synth(h.bands,vr,mat);
                vr := z.tail;
            END IF;
            FOR i IN 1..576 LOOP
                FOR c IN 1..nch LOOP
                    v := CASE c WHEN 1 THEN leftpcm[i] ELSE z.pcm[i] END;
                    pcm := set_byte(set_byte(pcm,idx,v&255),idx+1,(v>>8)&255);
                    idx := idx+2;
                END LOOP;
            END LOOP;
        END LOOP;
        IF num>=first_frame THEN RETURN NEXT; END IF;
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION mp3.decode_frames(src bytea,max_frames int)
RETURNS TABLE(num int,pcm bytea) LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT * FROM mp3.decode_range(src,1,max_frames)
$$;
