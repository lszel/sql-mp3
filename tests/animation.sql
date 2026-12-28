DO $$
DECLARE
    pcm bytea;
    levels int[];
    frame text;
BEGIN
    SELECT string_agg(substring(mp3.le32(round(12000*sin(2*pi()*1000*j/44100))::int),1,2)||
                      substring(mp3.le32(-round(12000*sin(2*pi()*1000*j/44100))::int),1,2),
                      ''::bytea ORDER BY j)
    INTO pcm FROM generate_series(0,767) j;
    levels := mp3.levels(pcm,2);
    ASSERT levels[8]>=7 AND levels[8]>levels[7] AND levels[8]>levels[9];
    ASSERT mp3.levels(decode(repeat('00',1536),'hex'),1)=array_fill(0,ARRAY[15]);
    FOR i IN 0..9 LOOP
        frame := mp3.picture(false,44100*i,441000,'mp3/name.mp3',320,2,levels);
        ASSERT (SELECT bool_and(length(rowtext)=92) AND count(*)=20
                FROM regexp_split_to_table(frame,E'\n') rowtext);
        ASSERT position('name.mp3' in frame)>0;
    END LOOP;
END $$;
