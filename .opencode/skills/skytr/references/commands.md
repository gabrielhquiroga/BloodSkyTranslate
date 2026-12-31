# skytr commands

Run from the repo root (`E:\projects\apps\BloodSkyTranslate`). Executable: `.\blood_sky_translate.exe` (or `blood run blood_sky_translate.main -- ...`).

## Build / test

```powershell
$env:PATH = "C:\dev\blood\bin;C:\Program Files\LLVM\bin;$env:PATH"
$env:BLOOD_DB = 'C:\dev\cache\blood-db-skytr'
powershell -File .\tools\build_tinyasr.ps1   # once: builds vendor\lib\tinyasr.lib
blood check
blood test        # 130 tests
blood build
```

## Text pipeline

```powershell
skytr glossary-build --game "E:\game" -o glossary.tsv
skytr extract <orig.esp> -o lines.tsv
skytr audit --lines lines.tsv --plugin <orig.esp> --all [--mark-keep]
skytr translate --lines lines.tsv -o lines_es.tsv --glossary glossary.tsv [--base validated.tsv] [--no-llm] [--limit N]
skytr patch --original <orig.esp> --lines lines_es.tsv --output <out.esp> --fix-punct
skytr verify --original <orig.esp> --translated <out.esp> [--show N]
skytr promote --lines lines_es.tsv --base validated.tsv
```

Localized plugins: `skytr strings-find <plugin.esp>`, `skytr strings-extract --game "E:\game" --out <dir>`, `skytr strings-translate <plugin.esp|dir> --out <dir>`.

## Audit `.pex`

```powershell
skytr audit --lines lines.tsv --plugin <orig.esp> --all [--mark-keep]
# contexts CmpEq/CmpLt/CmpLte/CmpGt/CmpGte -> KEEP unless d1 says noise (conf >= --d1-min-conf 0.70)
# --mark-keep writes status=keep target empty; translate/patch leave those lines in English
```

## Dubbing

```powershell
skytr dub inventory <mod-dir|plugin.esp> [--game <dir>] [--plugin-esp <esp>] [--es-voices <dir>] [--out inv.tsv]
skytr dub decode <file.fuz|xwm|wav> --out <file.wav> [--ffmpeg PATH]
skytr dub align inv.tsv --mod-dir <dir> [--asr NAME] [--lang auto] [--limit N] [--out aligned.tsv]
skytr dub voice inv.tsv --es-texts es.tsv --mod-dir <dir> --es-voices <dir> --out-dir wavs --lang es [--tts NAME] [--max-dev 35] [--out rows.tsv]
skytr dub package wavs --out-dir <mod-dir> --xwm-tool "E:\tools\eet\Tools\xWMAEncode.exe"
skytr dub run --mod-dir <dir> --out-dir <work> [--es-voices <dir>] [--game <dir>] [--plugin-esp <esp>] [--chat NAME] [--asr NAME] [--tts NAME] [--lang es] [--ffmpeg PATH] [--xwm-tool PATH] [--max-dev 35] [--limit N]
```

`dub run` skips lines marked `es=yes` from `--es-voices`; use staged commands to dub a mod that already has official ES voices (pass real `--es-voices` only to `dub voice` as clone reference; `dub voice` itself does not skip `es=yes`).

## Engines / ASR / TTS

```powershell
skytr engines list [--engines path]
skytr engines test <name>
skytr asr <audio.wav> [--asr tinyasr] [--lang auto]
skytr tts --text "Hola" --out out.wav [--tts qwen3-tts] [--ref ref.wav] [--lang es]
```

Models for native TinyASR live in `C:\dev\tinyasr\models`: `en-es-it-pt.tzf`, `silero_vad.onnx`, optional `tinypar.tpar`/`tinylid.bin`. Profile: `{ "name": "tinyasr", "adapter": "tinyasr", "model": "C:/dev/tinyasr/models/en-es-it-pt.tzf" }`.
Qwen3-TTS wrapper: `C:\dev\qwen3-tts\run_tts.py`; persistent server: `C:\dev\qwen3-tts\server.py` (`http://127.0.0.1:8091`).
`DEFAULT --max-dev 35`; atempo plan clamps to 80..120. Silent source (peak <= -60 dBFS) is copied as-is without TTS.
