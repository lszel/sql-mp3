SELECT count(*),min(channels),max(channels),round(avg(kbps))
FROM (SELECT channels,kbps FROM mp3.frames(pg_read_binary_file('/mp3/'||:'filename'))
      LIMIT CASE WHEN :limit_ms=0 THEN NULL ELSE ceil(:limit_ms*44.1/1152)::int END) f;
