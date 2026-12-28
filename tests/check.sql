DO $$
DECLARE
    f bytea := decode('fffb9000'||repeat('00',412)||'ab','hex');
    g bytea := decode('fffba2000080'||repeat('00',517),'hex');
    r record;
BEGIN
    SELECT * INTO STRICT r FROM mp3.frames(decode('49443304000000000000','hex')||f||g||
        'TAG'::bytea||decode(repeat('00',125),'hex')) WHERE frame_no=2;
    ASSERT r.pos=427 AND r.frame_bytes=523 AND r.kbps=160 AND r.hz=44100;
    ASSERT r.main_data_begin=1 AND get_byte(r.main_data,0)=171;
    SELECT * INTO STRICT r FROM mp3.frames(decode('fff280c0abcd'||repeat('00',202),'hex'));
    ASSERT r.hz=22050 AND r.channels=1 AND r.samples=576 AND length(r.main_data)=193;
    SELECT * INTO STRICT r FROM mp3.frames(decode('ffe380c0'||repeat('00',413),'hex'));
    ASSERT r.hz=11025 AND r.mpeg='2.5';
    ASSERT mp3.wav(decode('0000','hex'),44100,1)=decode(
        '524946462600000057415645666d7420100000000100010044ac0000885801000200100064617461020000000000','hex');
    BEGIN
        PERFORM * FROM mp3.frames(substring(f,1,416));
        ASSERT false;
    EXCEPTION WHEN raise_exception THEN
        ASSERT SQLERRM='Short frame at 0';
    END;
END $$;
DO $$
DECLARE
    f bytea := decode('fffb9000'||repeat('00',413),'hex');
    result bytea;
BEGIN
    SELECT pcm INTO STRICT result FROM mp3.decode_frames(f,1);
    ASSERT result=decode(repeat('00',4608),'hex');
    ASSERT (mp3.unpack(B'00001',1,ARRAY[1,0,0],ARRAY[36,576],0))[1:2]=ARRAY[1,-1];
END $$;
