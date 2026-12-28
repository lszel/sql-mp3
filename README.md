# SQLAmp — I turned PostgreSQL into an MP3 player

English | [Magyar](README.hu.md)

![PostgreSQL plays MP3?! A blue elephant wearing headphones listens to SQLAmp.](assets/headline.png)

![PostgreSQL 17](https://img.shields.io/badge/PostgreSQL-17-4169E1?logo=postgresql&logoColor=white)
![Decoder SQL + PL/pgSQL](https://img.shields.io/badge/Decoder-SQL_%2B_PL%2FpgSQL-orange)
![Docker Compose](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![Windows PowerShell](https://img.shields.io/badge/Windows-PowerShell-5391FE)
![PCM16](https://img.shields.io/badge/PCM16-44.1_kHz-00A86B)

**What does a database sound like when it plays Beethoven?**

PostgreSQL turns compressed MP3 frames into 16-bit audio. It also measures the frequencies in those samples to draw a live spectrum in your terminal.

I borrowed the playback idea from [SQL MIDI](https://github.com/lszel/sql-midi) and the terminal animation technique from [SQL Animator](https://github.com/lszel/sql-animator). The MP3 decoder runs entirely in **SQL and PL/pgSQL** on stock PostgreSQL 17. No extensions or external audio codecs are required.

## Hear it in one command

Start Docker Desktop in Linux container mode. Open Windows PowerShell in the project directory. Put a **44.1 kHz MPEG-1 Layer III** file in `mp3` and substitute its name for `song.mp3` below. MP3s are excluded from Git. [Three CC0 recordings](mp3/SOURCES.md) are good starting points.

```powershell
.\winamp.cmd ".\mp3\song.mp3"
```

Double-clicking [winamp.cmd](winamp.cmd) plays the first MP3 alphabetically. **Ctrl+C** stops playback. Use Windows Terminal with at least **93 columns × 21 rows** for the animated display. A smaller window or redirected output gives you audio only. The buttons are ASCII artwork.

To inspect the file, listen to 15 seconds without the display, or export the whole track to a new WAV file, run the corresponding command.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\inspect.ps1 ".\mp3\song.mp3"
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\play-mp3.ps1 ".\mp3\song.mp3" -LimitMs 15000 -NoScreen
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\play-mp3.ps1 ".\mp3\song.mp3" -LimitMs 0 -OutFile song.wav -NoPlay
```

[play-mp3.ps1](play-mp3.ps1) defaults to a five-second preview. Set `-LimitMs 0` for the whole track. `-Workers` accepts 1–16 PostgreSQL connections and defaults to 8. WAV export renders the entire requested section before playback and refuses to overwrite a file.

## SQLAmp in action

![SQLAmp playing Für Elise with a moving spectrum, clock and position bar](winamp/sqlamp.gif)

Eight seconds of *Für Elise*, starting at 00:42. PostgreSQL generated all 80 frames of this silent GIF. [Still image](winamp/sqlamp.svg)

## What actually runs inside PostgreSQL?

Open a SQL prompt with `docker compose exec db psql -U postgres -d mp3` after starting the player. Try inspecting the first five frames.

```sql
SELECT frame_no, hz, kbps, channels, frame_bytes, main_data_begin
FROM mp3.frames(pg_read_binary_file('/mp3/mp3/song.mp3'))
LIMIT 5;
```

The last column tells you how many bytes the decoder needs from earlier frames. That matters when eight database sessions are trying to play one song.

| Stage | What happens |
| --- | --- |
| [Read frames](sql/mp3.sql) | Skip ID3 tags, parse headers and recover the bit reservoir. |
| [Unpack the spectrum](sql/spectrum.sql) | Read scalefactors and decode Huffman pairs and quadruples. |
| [Reconstruct audio](sql/filter.sql) | Requantize, reorder short blocks, reduce aliasing and run the inverse MDCT and synthesis filter bank. |
| [Join the pieces](sql/decode.sql) | Restore stereo and interleave PCM16 samples. Each worker warms up its filters with the preceding frame and leaves that extra frame out of the result. |
| [Draw the player](sql/screen.sql) | Every 4,410 samples, [15 Goertzel filters](sql/levels.sql) measure frequencies from 65 Hz to 14 kHz. SQL draws the spectrum, clock and position bar at 10 fps. |

[The stream script](sql/stream.sh) puts the workers’ results in order. PowerShell passes 32-frame buffers to [Windows waveOut](scripts/AudioQueue.cs). Playback normally starts after three buffers, about 2.5 seconds of audio. The display follows the sound device’s sample counter and skips late frames. Once less than 250 ms of queued audio remains, drawing pauses until more audio arrives or decoding finishes.

## Can it keep up?

On the development machine, eight connections rendered **210.08 seconds of music to WAV in 44.10 seconds**. In a separate streaming test, the first three buffers arrived in **2.17 seconds**. All 252 PCM buffers matched the WAV byte for byte, and SQL produced 2,101 animation frames. Results depend on CPU capacity and Docker settings.

## Tests and limits

The first test command after startup needs no music. The last compares four independently decoded chunks against a continuous 48-frame decode of your file.

```powershell
docker compose up -d --wait
docker compose exec -T db psql -X -U postgres -d mp3 -v ON_ERROR_STOP=1 -f /mp3/sql/mp3.sql -f /mp3/tests/check.sql -f /mp3/tests/animation.sql
docker compose exec -T db psql -X -U postgres -d mp3 -v ON_ERROR_STOP=1 -v "filename=mp3/song.mp3" -f /mp3/tests/chunks.sql
```

- **Playback** supports mono, stereo and mid/side stereo at 44.1 kHz, with constant or variable bitrate. Intensity stereo, free-format streams and gapless trimming are unsupported.
- **Inspection** also recognizes MPEG-2 and 2.5 Layer III. The reader scans the whole file even for a short preview. It skips CRC fields without validating them and stops at invalid frame boundaries.
- **Local data** stays on your machine. [Compose](compose.yaml) mounts the media directories read-only, publishes no database port and keeps PostgreSQL data in a named volume. Run `docker compose stop` to stop the database.

## Credits

The Huffman and synthesis tables in [tables.sql](sql/tables.sql) come from [minimp3](https://github.com/lieff/minimp3) (CC0). The terminal layout takes inspiration from the classic Winamp interface. The [recording credits](mp3/SOURCES.md) apply only to the three listed recordings.
