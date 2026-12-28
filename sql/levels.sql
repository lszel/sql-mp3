-- Fifteen logarithmically spaced Goertzel filters. Keep the two channels
-- separate until power summation so phase-inverted stereo stays visible.
CREATE OR REPLACE FUNCTION mp3.levels(pcm bytea,nch int)
RETURNS int[] LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    freq int[] := ARRAY[65,100,150,215,320,460,680,1000,1450,2100,3100,4500,6600,9600,14000];
    levels int[] := array_fill(0,ARRAY[15]);
    x float8[] := array_fill(0::float8,ARRAY[768]);
    a float8; b float8; c float8; coeff float8; energy float8; p int;
    n int := least(768,length(pcm)/(2*nch));
BEGIN
    IF n=0 THEN RETURN levels; END IF;
    FOR ch IN 0..nch-1 LOOP
        FOR j IN 1..n LOOP
            p := 2*((j-1)*nch+ch);
            x[j] := (((get_byte(pcm,p)+256*get_byte(pcm,p+1))#32768)-32768)
                    * (0.5-0.5*cos(2*pi()*j/n));
        END LOOP;
        FOR i IN 1..15 LOOP
            coeff := 2*cos(2*pi()*freq[i]/44100);
            a := 0; b := 0;
            FOR j IN 1..n LOOP
                c := x[j]+coeff*a-b;
                b := a; a := c;
            END LOOP;
            energy := (a*a+b*b-coeff*a*b)/(8192.0*n)^2;
            levels[i] := greatest(levels[i],least(9,ceil(10+ln(greatest(1e-12::float8,energy))*0.72)::int));
        END LOOP;
    END LOOP;
    RETURN levels;
END $$;
