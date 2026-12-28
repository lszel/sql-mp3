# SQLAmp — MP3-lejátszót építettem PostgreSQL-ben

[English](README.md) | Magyar

![A PostgreSQL MP3-at játszik? A kék elefánt fejhallgatóval hallgatja az SQLAmpot.](assets/headline.png)

![PostgreSQL 17](https://img.shields.io/badge/PostgreSQL-17-4169E1?logo=postgresql&logoColor=white)
![Decoder SQL + PL/pgSQL](https://img.shields.io/badge/Decoder-SQL_%2B_PL%2FpgSQL-orange)
![Docker Compose](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![Windows PowerShell](https://img.shields.io/badge/Windows-PowerShell-5391FE)
![PCM16](https://img.shields.io/badge/PCM16-44.1_kHz-00A86B)

**Hogy szól Beethoven, ha egy adatbázis játssza?**

A PostgreSQL az MP3 tömörített kereteiből 16 bites hangmintákat állít elő. Ezekből méri az egyes frekvenciák erősségét is, hogy lejátszás közben kirajzolja a spektrumot a terminálban.

A lejátszás ötletét az [SQL MIDI](https://github.com/lszel/sql-midi), a terminálanimáció időzítését az [SQL Animator](https://github.com/lszel/sql-animator) projektből vettem át. A teljes MP3-dekóder **SQL-ben és PL/pgSQL-ben** fut. Elég hozzá az alap PostgreSQL 17, külön bővítmény vagy külső audiokodek nélkül.

## Hallgasd meg egyetlen paranccsal

Indítsd el a Docker Desktopot Linux-konténeres módban, majd nyisd meg a Windows PowerShellt a projekt könyvtárában. Másolj egy **44,1 kHz-es MPEG-1 Layer III** fájlt az `mp3` mappába. A példákban a `song.mp3` helyére írd a saját fájlod nevét. A Git figyelmen kívül hagyja az MP3-akat. Ha kipróbálnád, innen választhatsz [három CC0-felvétel közül](mp3/SOURCES.md).

```powershell
.\winamp.cmd ".\mp3\song.mp3"
```

Ha duplán kattintasz a [winamp.cmd](winamp.cmd) fájlra, az ábécérendben első MP3 indul el. A **Ctrl+C** leállítja a lejátszást. Az animációhoz legalább **93 oszlop és 21 sor** kell. A Windows Terminalt ajánlom. Kisebb ablakban vagy átirányított kimenetnél csak a hang szól. A gombok az ASCII-rajz részei.

Az első paranccsal megnézheted a fájl adatait, a másodikkal meghallgathatsz 15 másodpercet kép nélkül, a harmadikkal pedig új WAV-fájlba mentheted a teljes számot.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\inspect.ps1 ".\mp3\song.mp3"
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\play-mp3.ps1 ".\mp3\song.mp3" -LimitMs 15000 -NoScreen
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\play-mp3.ps1 ".\mp3\song.mp3" -LimitMs 0 -OutFile song.wav -NoPlay
```

A [play-mp3.ps1](play-mp3.ps1) alapból öt másodpercet játszik le. A teljes számhoz add meg a `-LimitMs 0` kapcsolót. A `-Workers` 1–16 PostgreSQL-kapcsolatot enged, az alapérték 8. WAV-mentéskor a lejátszás csak a kért rész elkészülte után indul. A program meglévő fájlt nem ír felül.

## SQLAmp működés közben

![Az SQLAmp a Für Elise lejátszása közben, mozgó spektrummal, órával és pozíciójelzővel](winamp/sqlamp.gif)

Nyolc másodperc a *Für Elise* lejátszásából, 00:42-től. A néma GIF mind a 80 képkockáját a PostgreSQL állította elő. [Állókép](winamp/sqlamp.svg)

## Mi történik az adatbázisban?

A lejátszó első indítása után a `docker compose exec db psql -U postgres -d mp3` paranccsal nyithatsz SQL-konzolt. Nézd meg az első öt keretet.

```sql
SELECT frame_no, hz, kbps, channels, frame_bytes, main_data_begin
FROM mp3.frames(pg_read_binary_file('/mp3/mp3/song.mp3'))
LIMIT 5;
```

Az utolsó oszlopból kiderül, hány bájtot kér vissza a dekóder a korábbi keretekből. Ennek akkor lesz igazán jelentősége, amikor nyolc adatbázis-kapcsolat egyszerre dolgozik ugyanazon a számon.

| Lépés | Mit csinál a PostgreSQL? |
| --- | --- |
| [Keretolvasás](sql/mp3.sql) | Átugorja az ID3-címkéket, értelmezi a fejléceket, és összegyűjti a korábbi keretekből hivatkozott bájtokat. |
| [A spektrum kibontása](sql/spectrum.sql) | Kiolvassa a skálafaktorokat, majd Huffman-kódokból számpárokat és négyeseket fejt vissza. |
| [A hang helyreállítása](sql/filter.sql) | Visszakvantálja az értékeket, átrendezi a rövid blokkokat, csökkenti az átlapolódási torzítást, majd elvégzi az inverz MDCT-t és a szintézisszűrést. |
| [A részek illesztése](sql/decode.sql) | Helyreállítja a sztereó hangot, és felváltva írja ki a két csatorna PCM16-mintáit. Minden rész elején az előző kerettel állítja be a szűrőket. Ezt a keretet csak egyszer hallod. |
| [A lejátszó kirajzolása](sql/screen.sql) | 4410 mintánként [15 Goertzel-szűrő](sql/levels.sql) méri a frekvenciák erősségét 65 Hz és 14 kHz között. Az SQL másodpercenként tízszer rajzolja újra a spektrumot, az órát és a pozíciójelzőt. |

A [vezérlőszkript](sql/stream.sh) sorba rendezi a párhuzamosan elkészült részeket. A PowerShell 32 keretenként adja át a hangot a [Windows waveOut](scripts/AudioQueue.cs) lejátszónak. A zene általában három puffer után indul, ennyi adat körülbelül 2,5 másodpercnyi hangot jelent. A kijelző a hangeszköz mintaszámlálóját követi, a késő képkockákat kihagyja. Ha 250 ms-nál kevesebb hang van sorban, a képfrissítés szünetel, amíg újabb hang érkezik vagy a dekódolás befejeződik.

## Tartja a tempót?

A fejlesztői gépen nyolc kapcsolattal **210,08 másodpercnyi zenéből 44,10 másodperc alatt készült WAV**. Egy külön lejátszási tesztben az első három puffer **2,17 másodperc alatt** érkezett meg. Mind a 252 hangpuffer bájtról bájtra egyezett a WAV megfelelő részével, közben az SQL 2101 képkockát állított elő. Az eredmény a processzortól és a Docker beállításaitól is függ.

## Tesztek és korlátok

Az indítás utáni első teszthez nem kell zenefájl. Az utolsó parancs a saját fájlod első 48 keretét dekódolja egyben, majd négy külön részben, és összehasonlítja a két eredményt.

```powershell
docker compose up -d --wait
docker compose exec -T db psql -X -U postgres -d mp3 -v ON_ERROR_STOP=1 -f /mp3/sql/mp3.sql -f /mp3/tests/check.sql -f /mp3/tests/animation.sql
docker compose exec -T db psql -X -U postgres -d mp3 -v ON_ERROR_STOP=1 -v "filename=mp3/song.mp3" -f /mp3/tests/chunks.sql
```

- **Lejátszás.** A dekóder 44,1 kHz-es monó, sztereó és közép–oldal sztereó fájlokat kezel állandó és változó bitrátával. Az intensity stereo és a free-format kódolást nem támogatja. A kódoló késleltetését és a kitöltőmintákat nem vágja le.
- **Fájlelemzés.** A keretolvasó az MPEG-2 és 2.5 Layer III formátumot is felismeri. Rövid előnézetnél is végigolvassa a fájlt. A CRC-mezőket ellenőrzés nélkül átugorja, hibás kerethatárnál megáll.
- **Helyi adatok.** A zene a gépeden marad. A [Compose](compose.yaml) csak olvasásra csatolja a zenéket tartalmazó mappákat, nem publikál adatbázisportot, a PostgreSQL adatait pedig névvel ellátott Docker-köteten tárolja. Az adatbázist a `docker compose stop` paranccsal állíthatod le.

## Források

A [tables.sql](sql/tables.sql) Huffman- és szintézistáblái a [minimp3](https://github.com/lieff/minimp3) CC0 forrásából származnak. A terminálképet a klasszikus Winamp felülete ihlette. A [felvételek forrásjegyzéke](mp3/SOURCES.md) kizárólag az ott felsorolt három hangfelvételre vonatkozik.
