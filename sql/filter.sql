-- Dequantization and short-window reorder. Index 1 is spectral line 0.
CREATE OR REPLACE FUNCTION mp3.requant(q int[],sf int[],gain int,scale int,pre int,
    block int,mixed boolean,subgain int[]) RETURNS float8[]
LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    widths int[] := ARRAY[4,4,4,4,4,4,6,6,8,8,10,12,16,20,24,28,34,42,50,54,76,158];
    shorts int[] := ARRAY[4,4,4,4,6,8,10,12,14,18,22,30,56];
    pt int[] := ARRAY[0,0,0,0,0,0,0,0,0,0,0,1,1,1,1,2,2,3,3,3,2,0];
    x float8[] := array_fill(0::float8,ARRAY[576]);
    i int := 0; dest int; stride int; width int; win int; base int := 0;
    nl int := CASE WHEN block<>2 THEN 22 WHEN mixed THEN 8 ELSE 0 END;
    ns int := CASE WHEN block<>2 THEN 0 WHEN mixed THEN 30 ELSE 39 END;
    factor float8; exponent int;
BEGIN
    FOR band IN 1..nl+ns LOOP
        exponent := gain-210-2*(1+scale)*sf[band];
        IF band<=nl THEN
            stride := 1; dest := i; width := widths[band];
            exponent := exponent-2*(1+scale)*pre*pt[band];
        ELSE
            stride := 3; win := (band-nl-1)%3;
            IF win=0 THEN base := i; END IF;
            dest := base+win;
            width := shorts[1+(band-nl-1)/3+CASE WHEN mixed THEN 3 ELSE 0 END];
            exponent := exponent-8*subgain[win+1];
        END IF;
        factor := power(2::float8,exponent*0.25::float8);
        FOR j IN 1..width LOOP
            i := i+1;
            IF q[i]<>0 THEN
                x[dest+1] := factor*sign(q[i])*power(abs(q[i])::float8,4.0::float8/3);
            END IF;
            dest := dest+stride;
        END LOOP;
    END LOOP;
    RETURN x;
END $$;

-- Windowed IMDCT kernels for normal, start, short and stop blocks.
CREATE OR REPLACE FUNCTION mp3.kernels() RETURNS float8[] LANGUAGE sql IMMUTABLE AS $$
    SELECT array_agg(cos(pi()/n*(i+0.5+n/2)*(k+0.5)) *
        CASE WHEN b=1 AND i>=18 THEN
            CASE WHEN i<24 THEN 1 WHEN i<30 THEN sin(pi()/12*(i-17.5)) ELSE 0 END
        WHEN b=3 AND i<18 THEN
            CASE WHEN i<6 THEN 0 WHEN i<12 THEN sin(pi()/12*(i-5.5)) ELSE 1 END
        ELSE sin(pi()/(2*n)*(i+0.5)) END ORDER BY b,i,k)
    FROM generate_series(0,3) b,
    LATERAL (SELECT CASE WHEN b=2 THEN 6 ELSE 18 END n) z,
    generate_series(0,2*n-1) i,generate_series(0,n-1) k
$$;

CREATE OR REPLACE FUNCTION mp3.hybrid(x float8[],block int,mixed boolean,history float8[],kern float8[],
    OUT bands float8[],OUT tail float8[]) LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    ci float8[] := ARRAY[-0.6,-0.535,-0.33,-0.185,-0.095,-0.041,-0.0142,-0.0037];
    cs float8; ca float8; tmp float8; acc float8; buf float8[];
    a int; b int; t int; n int; offk int; dest int; stride int; src int;
BEGIN
    FOR j IN 1..8 LOOP
        cs := 1/sqrt(1+ci[j]*ci[j]); ca := ci[j]*cs;
        FOR sb IN 1..(CASE WHEN block<>2 THEN 31 WHEN mixed THEN 1 ELSE 0 END) LOOP
            a := sb*18+1-j; b := sb*18+j;
            tmp := x[a]*cs-x[b]*ca;
            x[b] := x[b]*cs+x[a]*ca;
            x[a] := tmp;
        END LOOP;
    END LOOP;
    bands := array_fill(0::float8,ARRAY[576]); tail := bands;
    FOR sb IN 0..31 LOOP
        t := CASE WHEN mixed AND sb<2 THEN 0 ELSE block END;
        n := CASE WHEN t=2 THEN 6 ELSE 18 END;
        stride := 18/n;
        buf := array_fill(0::float8,ARRAY[36]);
        FOR win IN 0..stride-1 LOOP
            offk := (ARRAY[0,648,1296,1368])[t+1];
            dest := CASE WHEN t=2 THEN 6+6*win ELSE 0 END;
            src := 18*sb+win+1;
            FOR j IN 1..2*n LOOP
                -- Fixed-size dot products avoid per-coefficient PL/pgSQL dispatch.
                IF n=18 THEN
                    acc := x[src+0]*kern[offk+1] +
                    x[src+1]*kern[offk+2] +
                    x[src+2]*kern[offk+3] +
                    x[src+3]*kern[offk+4] +
                    x[src+4]*kern[offk+5] +
                    x[src+5]*kern[offk+6] +
                    x[src+6]*kern[offk+7] +
                    x[src+7]*kern[offk+8] +
                    x[src+8]*kern[offk+9] +
                    x[src+9]*kern[offk+10] +
                    x[src+10]*kern[offk+11] +
                    x[src+11]*kern[offk+12] +
                    x[src+12]*kern[offk+13] +
                    x[src+13]*kern[offk+14] +
                    x[src+14]*kern[offk+15] +
                    x[src+15]*kern[offk+16] +
                    x[src+16]*kern[offk+17] +
                    x[src+17]*kern[offk+18];
                ELSE
                    acc := x[src+0]*kern[offk+1] +
                    x[src+3]*kern[offk+2] +
                    x[src+6]*kern[offk+3] +
                    x[src+9]*kern[offk+4] +
                    x[src+12]*kern[offk+5] +
                    x[src+15]*kern[offk+6];
                END IF;
                buf[dest+j] := buf[dest+j]+acc;
                offk := offk+n;
            END LOOP;
        END LOOP;
        FOR i IN 0..17 LOOP
            a := 18*sb+i+1;
            bands[32*i+sb+1] := (buf[i+1]+history[a])*CASE WHEN (sb&i&1)=1 THEN -1 ELSE 1 END;
            tail[a] := buf[i+19];
        END LOOP;
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION mp3.synth(bands float8[],history float8[],matrix float8[],
    OUT pcm int[], OUT tail float8[]) LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    w int[] := mp3.g_win();
    v float8[] := array_fill(0::float8,ARRAY[64]);
    acc float8; row_start int; band_start int;
BEGIN
    pcm := array_fill(0,ARRAY[576]); tail := history;
    FOR slot IN 0..17 LOOP
        band_start := slot*32;
        -- Cosine symmetry gives the other 32 rows by reflection.
        FOR i IN 0..48 LOOP
            IF i=16 THEN v[17] := 0; CONTINUE; END IF;
            IF i BETWEEN 17 AND 32 THEN v[i+1] := -v[33-i]; CONTINUE; END IF;
            row_start := i*32;
            v[i+1] := bands[band_start+1]*matrix[row_start+1] +
                    bands[band_start+2]*matrix[row_start+2] +
                    bands[band_start+3]*matrix[row_start+3] +
                    bands[band_start+4]*matrix[row_start+4] +
                    bands[band_start+5]*matrix[row_start+5] +
                    bands[band_start+6]*matrix[row_start+6] +
                    bands[band_start+7]*matrix[row_start+7] +
                    bands[band_start+8]*matrix[row_start+8] +
                    bands[band_start+9]*matrix[row_start+9] +
                    bands[band_start+10]*matrix[row_start+10] +
                    bands[band_start+11]*matrix[row_start+11] +
                    bands[band_start+12]*matrix[row_start+12] +
                    bands[band_start+13]*matrix[row_start+13] +
                    bands[band_start+14]*matrix[row_start+14] +
                    bands[band_start+15]*matrix[row_start+15] +
                    bands[band_start+16]*matrix[row_start+16] +
                    bands[band_start+17]*matrix[row_start+17] +
                    bands[band_start+18]*matrix[row_start+18] +
                    bands[band_start+19]*matrix[row_start+19] +
                    bands[band_start+20]*matrix[row_start+20] +
                    bands[band_start+21]*matrix[row_start+21] +
                    bands[band_start+22]*matrix[row_start+22] +
                    bands[band_start+23]*matrix[row_start+23] +
                    bands[band_start+24]*matrix[row_start+24] +
                    bands[band_start+25]*matrix[row_start+25] +
                    bands[band_start+26]*matrix[row_start+26] +
                    bands[band_start+27]*matrix[row_start+27] +
                    bands[band_start+28]*matrix[row_start+28] +
                    bands[band_start+29]*matrix[row_start+29] +
                    bands[band_start+30]*matrix[row_start+30] +
                    bands[band_start+31]*matrix[row_start+31] +
                    bands[band_start+32]*matrix[row_start+32];
            IF i BETWEEN 33 AND 47 THEN v[97-i] := v[i+1]; END IF;
        END LOOP;
        tail := v||tail[1:960];
        FOR j IN 1..32 LOOP
            acc := tail[j+0]*w[j+0] +
                    tail[j+96]*w[j+32] +
                    tail[j+128]*w[j+64] +
                    tail[j+224]*w[j+96] +
                    tail[j+256]*w[j+128] +
                    tail[j+352]*w[j+160] +
                    tail[j+384]*w[j+192] +
                    tail[j+480]*w[j+224] +
                    tail[j+512]*w[j+256] +
                    tail[j+608]*w[j+288] +
                    tail[j+640]*w[j+320] +
                    tail[j+736]*w[j+352] +
                    tail[j+768]*w[j+384] +
                    tail[j+864]*w[j+416] +
                    tail[j+896]*w[j+448] +
                    tail[j+992]*w[j+480];
            pcm[slot*32+j] := greatest(-32768,least(32767,round(acc*0.5)));
        END LOOP;
    END LOOP;
END $$;

