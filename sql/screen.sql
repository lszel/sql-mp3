-- 92-column transcription of winamp/winamp-header.png.
-- Keep layout and ANSI palette separate so the frame is useful in plain terminals too.
CREATE OR REPLACE FUNCTION mp3.picture(colour boolean, at_sample bigint, total bigint, title text, rate int, nch int, bars int[])
RETURNS text LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    lines text[] := ARRAY[
    '@d+------------------------------------------------------------------------------------------+',
    '@d| @y /_   =============================== @w   SQLAmp   @y============================  @w_  []  @yX @d|',
    '@d|  @y/                                                                                       @d|',
    '@d|  @b+------------------------------+@d   @b+-------------------------------------------------+  @d|',
    '@d|  @b| @g||     .--. .--.   .--. .--. @b|@d   @b| @g 1. DJ Mike Llama - Llama Whip                  @b|  @d|',
    '@d|  @b| @g||     |  | |  | : |  |    | @b|@d   @b+-------------------------------------------------+  @d|',
    '@d|  @b| @g       |  | |  |   |  | .--'' @b|@d                                                        @d|',
    '@d|  @b| @g       |  | |  | : |  | |    @b|@d   @b[ @g56 @b] @wkbps   @b[ @g22 @b] @wkHz          @dmono    @gstereo     @d|',
    '@d|  @b| @g       ''--'' ''--''   ''--'' ''--'' @b|@d                                                        @d|',
    '@d|  @b|@d                   @y#          @b|@d   @y===========@k[|||]@y===   @g====@k[|||]@g===   @k[ EQ ] [ PL ]   @d|',
    '@d|  @b|@d   @w..              @g#@w..        @b|@d                                                        @d|',
    '@d|  @b|@c..:..:...........:###:........@b|@d                                                        @d|',
    '@d|  @b+------------------------------+@d                                                        @d|',
    '@d|                                                                                          |',
    '@d|    @b|-----------------------------@y[=======]@b------------------------------------------|    @d|',
    '@d|                                                                                          |',
    '@d|    @k[ |<< ]@d @k[  >  ]@d @k[ | | ]@d @k[  #  ]@d @k[ >>| ]@d   @k[  ^  ]@d    @k[ SHUFFLE ]@d @k[ REPEAT ]@d    @y  /    @d|',
    '@d|                                                                                   @y /_/   @d|',
    '@d|                                                                                   @y /     @d|',
    '@d+------------------------------------------------------------------------------------------+'
    ];
    tags text[] := ARRAY['@d','@w','@y','@b','@g','@c','@k','@r'];
    colours text[] := ARRAY['38;2;145;148;178;48;2;43;43;67','97;48;2;43;43;67',
        '38;2;255;207;105;48;2;43;43;67','38;2;95;102;134;48;2;5;6;16',
        '38;2;39;255;27;48;2;5;6;16','38;2;50;168;240;48;2;5;6;16',
        '38;2;35;46;68;48;2;191;206;218','38;2;255;170;54;48;2;5;6;16'];
    rowtext text; result text := '';
BEGIN
    IF total>0 THEN
        DECLARE
            elapsed int := at_sample/44100;
            digits text := lpad((elapsed/60%100)::text,2,'0')||lpad((elapsed%60)::text,2,'0');
            font text[] := ARRAY[
              '.--.|  ||  ||  |''--''','  |  /|   |   |  ---',
              '.--.   |.--''|   ''--''','.--.   | --.   |''--''',
              '|  ||  |''--|   |   |','----|   ''--.   |''--''',
              '.--.|   |--.|  |''--''','----   /  /  /   |  ',
              '.--.|  | -- |  |''--''','.--.|  |''--|   |''--'''];
            pos int := least(71,at_sample*71/greatest(1,total-1));
            digitrow text; meter text; rightpart text;
            name text := regexp_replace(regexp_replace(title,'^.*/',''),'[[:cntrl:]@]',' ','g');
        BEGIN
            FOR j IN 0..4 LOOP
                digitrow := '';
                FOR i IN 1..4 LOOP
                    digitrow := digitrow || CASE WHEN i=3 THEN CASE WHEN j IN (1,3) THEN ' : ' ELSE '   ' END
                                                WHEN i=1 THEN '' ELSE ' ' END ||
                                substring(font[1+substring(digits,i,1)::int],1+4*j,4);
                END LOOP;
                rightpart := substring(lines[5+j] from strpos(lines[5+j],'@b|@d'));
                lines[5+j] := '@d|  @b| @g'||CASE WHEN j<2 THEN '>>' ELSE '  ' END||
                              '     '||digitrow||' '||rightpart;
            END LOOP;
            lines[5] := replace(lines[5],' 1. DJ Mike Llama - Llama Whip                  ',rpad(' 1. '||name,48));
            lines[8] := replace(replace(lines[8],'56 @b]',lpad(rate::text,3)||'@b]'),'22 @b]','44 @b]');
            IF nch=1 THEN lines[8] := replace(lines[8],'@dmono    @gstereo','@gmono    @dstereo'); END IF;
            FOR j IN 0..2 LOOP
                meter := '';
                FOR i IN 1..15 LOOP
                    meter := meter||substring(' .+#',1+least(3,greatest(0,bars[i]-6+j*3)),1)||' ';
                END LOOP;
                rightpart := regexp_replace(lines[10+j],'^.*@b[|]@d','');
                lines[10+j] := '@d|  @b|'||(ARRAY['@r','@g','@c'])[j+1]||meter||'@b|@d'||rightpart;
            END LOOP;
            lines[15] := '@d|    @b|'||repeat('-',pos)||'@y[=======]@b'||repeat('-',71-pos)||'|    @d|';
        END;
    END IF;
    FOREACH rowtext IN ARRAY lines LOOP
        FOR i IN 1..array_length(tags,1) LOOP
            rowtext := replace(rowtext,tags[i],CASE WHEN colour THEN chr(27)||'['||colours[i]||'m' ELSE '' END);
        END LOOP;
        result := result || CASE WHEN result='' THEN '' ELSE E'\n' END || rowtext ||
                  CASE WHEN colour THEN chr(27)||'[0m' ELSE '' END;
    END LOOP;
    RETURN result;
END $$;



CREATE OR REPLACE FUNCTION mp3.screen(colour boolean DEFAULT true)
RETURNS text LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT mp3.picture(colour,0,0,'',0,2,ARRAY[]::int[])
$$;
