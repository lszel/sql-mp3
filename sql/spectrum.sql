-- MPEG-1, 44.1 kHz. All bit offsets are zero-based, MSB first.
CREATE OR REPLACE FUNCTION mp3.bits(data bytea) RETURNS varbit
LANGUAGE sql IMMUTABLE STRICT AS $$ SELECT ('x'||encode(data,'hex'))::varbit $$;

CREATE OR REPLACE FUNCTION mp3.granules(side bytea, data bytea, nch int)
RETURNS TABLE(gr int,ch int,block int,mixed boolean, gain int, subgain int[],
    pre int, scale int, sf int[], pairs int, books int[], ends int[], quad int, codes varbit)
LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    s varbit := mp3.bits(side);
    d varbit := mp3.bits(data);
    p int := CASE nch WHEN 1 THEN 15 ELSE 13 END;
    scfsi varbit := substring(s,p,4*nch);
    prev int[] := array_fill(0,ARRAY[2,39]);
    limits int[] := ARRAY[4,8,12,16,20,24,30,36,44,52,62,74,90,110,134,162,196,238,288,342,418,576];
    a int; b int; t int; n int; w int; ix int; reuse boolean;
    offbit int := 1;
    stopbit int;
BEGIN
    p := p+4*nch;
    FOR k IN 0..2*nch-1 LOOP
        gr := k/nch;
        ch := k%nch+1;
        stopbit := offbit+substring(s,p,12)::int;
        pairs := substring(s,p+12,9)::int;
        gain := substring(s,p+21,8)::int;
        t := substring(s,p+29,4)::int+1;
        a := (ARRAY[0,0,0,0,3,1,1,1,2,2,2,3,3,3,4,4])[t];
        b := (ARRAY[0,1,2,3,0,1,2,3,1,2,3,1,2,3,2,3])[t];
        IF pairs>288 OR stopbit>length(d)+1 THEN RAISE EXCEPTION 'Invalid granule size'; END IF;
        IF get_bit(s,p+32)=1 THEN
            block := substring(s,p+34,2)::int;
            IF block=0 THEN RAISE EXCEPTION 'Invalid switched block'; END IF;
            mixed := get_bit(s,p+35)=1;
            books := ARRAY[substring(s,p+37,5)::int,substring(s,p+42,5)::int,0];
            ends := ARRAY[36,576];
            subgain := ARRAY[substring(s,p+47,3)::int,substring(s,p+50,3)::int,substring(s,p+53,3)::int];
        ELSE
            block := 0; mixed := false;
            books := ARRAY[substring(s,p+34,5)::int,substring(s,p+39,5)::int,substring(s,p+44,5)::int];
            ix := substring(s,p+49,4)::int+1;
            ends := ARRAY[limits[ix],limits[least(22,ix+substring(s,p+53,3)::int+1)]];
            subgain := ARRAY[0,0,0];
        END IF;
        pre := get_bit(s,p+55);
        scale := get_bit(s,p+56);
        quad := get_bit(s,p+57);
        p := p+59;
        sf := array_fill(0,ARRAY[39]);
        ix := 1;
        FOR j IN 1..4 LOOP
            reuse := gr=1 AND block<>2 AND get_bit(scfsi,(ch-1)*4+j-1)=1;
            n := CASE WHEN block<>2 THEN (ARRAY[6,5,5,5])[j]
                      WHEN mixed THEN (ARRAY[8,9,18,0])[j] ELSE (ARRAY[9,9,9,9])[j] END;
            w := CASE WHEN j<=2 THEN a ELSE b END;
            FOR i IN 1..n LOOP
                IF reuse THEN sf[ix] := prev[ch][ix];
                ELSIF w>0 THEN
                    sf[ix] := substring(d,offbit,w)::int;
                    offbit := offbit+w;
                END IF;
                prev[ch][ix] := sf[ix];
                ix := ix+1;
            END LOOP;
        END LOOP;
        IF offbit>stopbit THEN RAISE EXCEPTION 'Scalefactors exceed granule'; END IF;
        codes := substring(d,offbit,stopbit-offbit);
        offbit := stopbit;
        RETURN NEXT;
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION mp3.unpack(codes varbit,pairs int,books int[],ends int[],quad int)
RETURNS int[] LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    tab int[] := mp3.tabs(); offsets_ int[] := mp3.tabindex(); ext int[] := mp3.g_linbits();
    smalltab int[] := CASE quad WHEN 0 THEN mp3.tab32() ELSE mp3.tab33() END;
    x int[] := array_fill(0,ARRAY[576]);
    n int := length(codes); d varbit := codes||B'00000000000000000000000000000000';
    p int := 1; i int := 0; book int; base int; w int; leaf int; v int; lin int;
BEGIN
    WHILE i<2*pairs LOOP
        book := books[CASE WHEN i<ends[1] THEN 1 WHEN i<ends[2] THEN 2 ELSE 3 END];
        IF book IN (4,14) THEN RAISE EXCEPTION 'Reserved Huffman table'; END IF;
        base := offsets_[book+1]+1;
        lin := ext[book+1];
        w := 5;
        leaf := tab[base+substring(d,p,w)::int];
        WHILE leaf<0 LOOP
            p := p+w;
            w := leaf&7;
            leaf := tab[base+substring(d,p,w)::int-(leaf>>3)];
        END LOOP;
        p := p+(leaf>>8);
        FOR j IN 1..2 LOOP
            v := leaf&15;
            leaf := leaf>>4;
            IF v=15 AND lin>0 THEN
                v := v+substring(d,p,lin)::int;
                p := p+lin;
            END IF;
            IF v<>0 THEN
                IF get_bit(d,p-1)=1 THEN v := -v; END IF;
                p := p+1;
            END IF;
            i := i+1; x[i] := v;
        END LOOP;
        IF p>n+1 THEN RAISE EXCEPTION 'Huffman pair exceeds granule'; END IF;
    END LOOP;
    WHILE i<=572 AND p<=n LOOP
        leaf := smalltab[1+substring(d,p,4)::int];
        IF (leaf&8)=0 THEN
            leaf := smalltab[1+(leaf>>3)+substring(d,p+4,leaf&3)::int];
        END IF;
        p := p+(leaf&7);
        EXIT WHEN p>n+1;
        FOR j IN 0..3 LOOP
            IF (leaf&(128>>j))<>0 THEN
                x[i+j+1] := 1-2*get_bit(d,p-1);
                p := p+1;
            END IF;
        END LOOP;
        IF p>n+1 THEN
            FOR j IN 1..4 LOOP x[i+j] := 0; END LOOP;
            EXIT;
        END IF;
        i := i+4;
    END LOOP;
    RETURN x;
END $$;
