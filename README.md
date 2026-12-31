# BloodSkyTranslate (`skytr`)

Herramienta de linea de comandos escrita en **Blood** para traducir mods de Skyrim SE/Anniversary (ESP/ESM/ESL) del ingles al español, con capa de motores configurable (chat, decisiones, ASR, TTS, clonacion) y un modulo de **dubbing** para mods con audio propio.

- Traduce el plugin de forma directa (extraccion -> glosario oficial + base validada + modelo de decisiones opcional + LLM -> parche binario -> verificacion estructural).
- Audita los scripts `.pex` del mod **antes** de traducir para no romper dependencias de texto.
- Dobla audio: inventario de voces, transcripcion ASR (opcional), sintesis ES con clonacion de voz de referencia y control de duracion, y empaquetado `.fuz` listo como mod MO2.
- Incluye **TinyASR nativo** (motor ASR en C/Apache-2.0 enlazado al ejecutable por FFI, sin proceso externo ni GPU).

## Contenido

- [Requisitos](#requisitos)
- [Compilacion](#compilacion)
- [Pruebas](#pruebas)
- [Flujo de traduccion de texto](#flujo-de-traduccion-de-texto)
- [Dubbing](#dubbing)
- [Motores (`engines.json`)](#motores-enginesjson)
- [TinyASR (ASR nativo)](#tinyasr-asr-nativo)
- [Auditoria de scripts `.pex`](#auditoria-de-scripts-pex)
- [Plugins localizados y tablas de strings](#plugins-localizados-y-tablas-de-strings)
- [Estructura del repositorio](#estructura-del-repositorio)
- [Limitaciones conocidas](#limitaciones-conocidas)
- [Creditos y licencias de terceros](#creditos-y-licencias-de-terceros)

## Requisitos

- Windows x86-64.
- **Blood** 0.0.28 (`anomalyco/blood`) y **LLVM/Clang 16+** (`blood build` compila nativo).
- **Rust/Cargo** solo para construir la libreria estatica de TinyASR (`tools/build_tinyasr.ps1`); el `.lib` no se versiona.
- **ffmpeg** para decodificar audio (XWM/FUZ -> WAV) y control de duracion (`atempo`).
- Opcional: `xWMAEncode.exe` (EET) como `--xwm-tool` para empaquetar WAV -> XWM -> FUZ.
- Motores locales opcionales (definidos por `engines.json`): puente Ollama/Basalt (`:11435`), d1-2B (`:8084`), Qwen3-TTS, Whisper, TinyASR.

Los modelos y pesos no se distribuyen en el repo: se configuran rutas locales en `engines.json` (ignorado por git).

## Compilacion

```powershell
$env:PATH = "C:\dev\blood\bin;C:\Program Files\LLVM\bin;$env:PATH"
$env:BLOOD_DB = 'C:\dev\cache\blood-db-skytr'

# libreria nativa de TinyASR (una vez; clona la rama main Apache-2.0 y copia vendor/lib/tinyasr.lib)
powershell -File .\tools\build_tinyasr.ps1

blood check
blood test
blood build -o blood_sky_translate.exe
```

`vendor/lib/tinyasr.lib` y el `*.exe` estan en `.gitignore`; ver [TinyASR](#tinyasr-asr-nativo).

## Pruebas

```powershell
blood check
blood test    # 130 tests nativos (sin red ni modelos; bytes sinteticos + MemFs)
```

Cubren: lineas TSV, ESP/ESM/ESL, glosario, d1/LLM, proteccion de codigo, tablas `.strings`, BSA v105/LZ4, parser `.pex` y auditoria, HTTP, motores, ASR/TTS/dubbing y la conversion WAV/JSON de TinyASR.

## Flujo de traduccion de texto

```powershell
$x = ".\blood_sky_translate.exe"

skytr extract <plugin.esp> -o lines.tsv
skytr glossary-build --game "E:\game" -o glossary.tsv          # glosario oficial directo del juego
skytr audit --lines lines.tsv --plugin <plugin.esp> --all        # gate .pex antes de traducir (opcional)
skytr translate --lines lines.tsv -o lines_es.tsv --glossary glossary.tsv
skytr patch --original <orig.esp> --lines lines_es.tsv --output <mod_es.esp> --fix-punct
skytr verify --original <orig.esp> --translated <mod_es.esp> --show 10
skytr promote --lines lines_es.tsv --base validated.tsv          # feedback loop (base validada)
```

Resumen del pipeline:

| Etapa | Que hace |
|---|---|
| `extract` | Extrae los campos de texto del plugin a TSV (`sig`, `fid`, `champ`, `occ`, `status`, `source`, `target`, `sid` opcional). Resuelve plugins localizados via tablas companion. |
| `glossary-build` | Genera el glosario oficial EN->ES desde `Data`, BSAs de CC, un plugin o tablas extraidas (dedupe, sin Python). |
| `audit` | Cruza literales de scripts `.pex` contra los textos a traducir (ver [auditoria](#auditoria-de-scripts-pex)). |
| `translate` | Resuelve determinista lo que el juego ya mapea (glosario, codigo, filtro español, base validada); el resto va al LLM (o d1 opcional). |
| `patch` | Escribe los textos traducidos en el ESP respetando registros comprimidos, CRLF/LF y `XXXX`. |
| `verify` | Compara estructura y subrecords entre original y traducido (`RESULT: OK` / diffs). |
| `promote` | Acumula lineas resueltas en `validated.tsv` para reusar sin modelos. |

`engines.json` (en el cwd) permite configurar chat/decide/ASR/TTS/clon sin flags; `--engines <path>` alterna archivo. Sin `engines.json` rigen los defaults internos (chat = puente Basalt `:11435`; decide es opt-in).

## Dubbing

Modulo para mods con audio propio; **nunca modifica el juego vanilla** y cada etapa deja artefactos reanudables.

| Etapa | Comando | Artefacto |
|---|---|---|
| Inventario | `skytr dub inventory <mod-dir\|plugin.esp> [--game] [--plugin-esp] [--es-voices] [--out inv.tsv]` | TSV audio <-> INFO (cobertura ES opcional) |
| Decode | `skytr dub decode <file.fuz\|xwm\|wav> --out <file.wav> [--ffmpeg PATH]` | WAV 16-bit PCM mono 44.1 kHz |
| Alineacion | `skytr dub align <inv.tsv> --mod-dir <dir> [--asr] [--lang] [--limit] [--out aligned.tsv]` | Estado `ok`/`mismatch`/`empty`/`silent`/`error` |
| Voz | `skytr dub voice <inv.tsv> --es-texts <tsv> --mod-dir <dir> --es-voices <dir> --out-dir <dir> [--tts] [--voice] [--max-dev 35] [--limit] [--out rows.tsv]` | WAVs ES por linea |
| Paquete | `skytr dub package <wav-dir> --out-dir <dir> --xwm-tool <path> [--limit]` | `sound/voice/<plugin>/<voicetype>/*.fuz` (mod MO2) |
| Run | `skytr dub run --mod-dir <dir> --out-dir <work> [--es-voices] [--game] [--plugin-esp] ...` | Todo lo anterior en secuencia |

Notas:

- **Silencios**: si el audio fuente es PCM16 con pico <= -60 dBFS (`wav_is_silent`), la linea queda `silent`: `align` no llama al ASR y `voice` copia el WAV tal cual sin TTS.
- **Referencia de voz**: `pick_best_es_ref` evalua hasta 16 clips ES del `voice_type` y elige el mejor (`wav_ref_quality`/`ref_quality_score`: voz audible, silencio >= 100 ms al inicio y al final, duracion cercana a 6 s; fallback al primero).
- **Duracion**: `atempo_plan` aplica `ffmpeg atempo` solo si la sintesis se desvia mas de `--max-dev` (default **±35%**); aun asi el ajuste se limita al rango **80..120** (±20%) para no apurar la voz.
- **ASR opcional**: si existe `aligned.tsv`, la traduccion del `dub run` usa el `heard` cuando el INFO falta o el align dio `mismatch`; sin ASR nada cambia.
- **Silencio fuente**: las lineas silenciosas del mod se mantienen silenciosas (no se inventa voz) por requisito del proyecto.

## Motores (`engines.json`)

Perfiles por capability: `chat`, `decide`, `asr`, `tts`, `clone`. La resolucion es flag CLI (`--chat`, `--decide`, `--asr`, `--tts`, `--clone`) > `defaults.<cap>` > default interno. Las keys nunca se guardan en el archivo: solo el **nombre** de la variable de entorno (`api_key_env`).

| Capability | Adapters |
|---|---|
| chat | `ollama_chat`, `openai_chat`, `anthropic_chat` |
| decide | `systemone_decide` o cualquier chat (opt-in) |
| asr | `openai_asr`, `elevenlabs_asr`, `deepgram_asr`, `whisper_local`, `tinyasr`, `tinyasr_local` |
| tts | `openai_tts`, `elevenlabs_tts`, `cartesia_tts`, `tts_process` |
| clone | `elevenlabs_clone` |

Ejemplo minimo (ver `engines.example.json` con 15 perfiles):

```json
{
  "engines": [
    { "name": "ollama", "adapter": "ollama_chat", "url": "http://127.0.0.1:11435", "model": "qwen4-basalt" },
    { "name": "d1", "adapter": "systemone_decide", "url": "http://127.0.0.1:8084" },
    { "name": "tinyasr", "adapter": "tinyasr", "model": "C:/dev/tinyasr/models/en-es-it-pt.tzf" },
    { "name": "qwen3-tts", "adapter": "tts_process", "command": "C:/dev/qwen3-tts/.venv/Scripts/python.exe",
      "args": ["C:/dev/qwen3-tts/run_tts.py", "--text", "{text}", "--out", "{out}", "--ref", "{ref}", "--lang", "{lang}", "--model", "{model}"],
      "model": "Qwen/Qwen3-TTS-12Hz-1.7B-Base" }
  ],
  "defaults": { "chat": "ollama", "decide": "d1", "asr": "tinyasr", "tts": "qwen3-tts" }
}
```

- `skytr engines list` muestra perfiles y defaults (nunca keys); `skytr engines test <name>` hace una llamada minima.
- `tts_process` / `whisper_local` / `tinyasr_local` ejecutan procesos del usuario con plantillas `{input}`, `{output}`, `{lang}`, `{model}`, `{text}`, `{out}`, `{ref}`. En Windows, para `.cmd` usar `"command": "cmd.exe", "args": ["/c", "<ruta.cmd>", ...]`.
- Qwen3-TTS local de referencia: wrapper `C:\dev\qwen3-tts\run_tts.py` (contrato `--text --out --ref --lang --model`) con servidor opcional `C:\dev\qwen3-tts\server.py` (`POST :8091/generate`, mantiene el modelo cargado; `run_tts.py` lo usa si responde).

## TinyASR (ASR nativo)

**TinyASR** (`TelegramMessenger/TinyASR`, codigo Apache-2.0 de `github.com/dkaraush/tinyasr` rama `main`, API C v10) es un ASR Zipformer INT4 de ~37 MB con VAD Silero y 75 idiomas.

- `tools/build_tinyasr.ps1` compila la `staticlib` y copia `vendor/lib/tinyasr.lib`.
- El adapter `tinyasr` corre **en proceso** (sin exe externo ni spawn): `tinyasr.blood` declara el servicio FFI, convierte WAV PCM16 mono/estereo de cualquier sample rate a 16 kHz mono en Blood, detecta idioma con `tinylid` cuando `--lang auto` y parsea las palabras JSON.
- Perfil: `{ "name": "tinyasr", "adapter": "tinyasr", "model": "C:/dev/tinyasr/models/en-es-it-pt.tzf" }`. En la misma carpeta se esperan `silero_vad.onnx` (obligatorio), `tinypar.tpar` y `tinylid.bin` (opcionales).
- Modelos (pesos, no versionados): `en-es-it-pt.tzf` (36.9 MB), `silero_vad.onnx` (2.2 MB), `tinypar.tpar` (0.8 MB), `tinylid.bin` (4.4 MB), desde la pagina Hugging Face `TelegramMessenger/TinyASR`.
- `tinyasr_local` (perfil `tinyasr-local`) queda como fallback por proceso via `C:\dev\tinyasr\target\release\tinyasr-cli.exe`.

## Auditoria de scripts `.pex`

`skytr audit --lines <l.tsv> [--mod-dir <dir> | --plugin <esp>] [--all] [--mark-keep]` responde si algun script del mod depende de un texto que la traduccion cambia:

- Parsea `.pex` sueltos y los de cada `.bsa` del mod; toma literales de codigo (`kind 2`) con funcion y opcode (`CmpEq`, `CmpLt`, ...), `Return` o llamada.
- Cruza contra lineas cuyo `target` difiere del `source` (o contra todo `source` con `--all`).
- Solo `CmpEq`/`CmpLt`/`CmpLte`/`CmpGt`/`CmpGte` son candidatos `KEEP`; el resto es `noise` por regla. El motor de decisiones (opt-in) puede descartar candidatos como `noise` solo con confianza >= `--d1-min-conf` (default 0.70); fallback = `KEEP`.
- `--mark-keep` escribe `status=keep` (target vacio) para que `translate` y `patch` dejen esas lineas en ingles.
- Salida con `RESULT: OK` (exit 0) o `RESULT: CHECK` (exit 1).

## Plugins localizados y tablas de strings

- `skytr strings-find <plugin.esp>`: detecta flag `Localized`, BSAs companion (cualquier sufijo) y tablas sueltas.
- `skytr strings-extract --game <dir|bsa> --out <dir> [--all]`: extrae tablas oficiales `.strings`/`.dlstrings`/`.ilstrings`.
- `skytr strings-translate <plugin.esp|dir> --out <dir> [--lang spanish] [--glossary] [--base] [--tsv] ...`: traduce tablas completas `<stem>_<lang>.<ext>` con prefill oficial, glosario, filtro y LLM. Para plugins localizados el plugin no se parchea: se colocan las tablas sueltas en un mod a mayor prioridad.

## Estructura del repositorio

| Ruta | Descripcion |
|---|---|
| `main.blood` | CLI y comandos (`extract`, `translate`, `patch`, `dub`, `audit`, `asr`, `tts`, `engines`). |
| `asr.blood` | Adapters ASR remotos y de proceso (`openai_asr`, `deepgram_asr`, `whisper_local`, `tinyasr_local`). |
| `tinyasr.blood` | Enlace FFI nativo con TinyASR + conversion WAV->16 kHz + parseo JSON. |
| `tts.blood` | Adapters TTS/clon (`openai_tts`, `elevenlabs_tts`, `cartesia_tts`, `tts_process`, `elevenlabs_clone`). |
| `engines.blood` | Config `engines.json`, perfiles, resolucion de capability. |
| `chat.blood` / `decide.blood` / `bridge.blood` | Clientes de chat, d1-2B y puente Ollama legacy. |
| `http.blood` | Transporte HTTP con curl (JSON/multipart/binario, keys fuera de argv). |
| `esp.blood` / `lines.blood` / `pipeline.blood` / `chunk.blood` / `protect.blood` | Parsing y parcheo de plugins, lineas TSV, orquestacion, QA de chunks, filtro de codigo. |
| `glossary.blood` / `strings.blood` / `strans.blood` / `bsa.blood` / `lz4.blood` | Glosario oficial, tablas de strings, BSAs v105/LZ4, traduccion de tablas localizadas. |
| `pex.blood` / `audit.blood` | Parser `.pex` y auditoria de literales. |
| `dub.blood` | Inventario de audio, FUZ/XWM, alineacion, voz/atempo, empaquetado y traduccion con presupuesto. |
| `package.blood` | Manifest Blood (incluye `ffi` y `windows: Link` para `tinyasr`). |
| `engines.example.json` | Perfiles de ejemplo de todas las capabilities. |
| `odd/tasks/` | Especificaciones y bitacora ODD del modulo de dubbing y la auditoria `.pex` (decisiones, pruebas y evidencias). |
| `CHANGELOG.md` | Historial de versiones. |
| `skills/` | Skills para agentes: `skytr` (usar el traductor) y `nexus-publish` (publicar traducciones en Nexus Mods). Copias activas en `.opencode/skills/`. |
| `tools/build_tinyasr.ps1` | Compila `tinyasr.lib` (Rust, main Apache-2.0) y la copia a `vendor/lib`. |
| `docs/licenses/` | Textos de licencia de terceros embebidos/enlazados. |

## Limitaciones conocidas

- `patch` no aplica a plugins localizados (sus campos son IDs de 4 bytes; usar `strings-translate`).
- v1 del dubbing lee audio suelto bajo `sound\voice\` y empaqueta con `lipSize=0` (sin `.lip`); BSA de voz con `.lip` queda para versiones futuras.
- TinyASR nativo espera WAV PCM16 (mono/estereo); el resto de formatos/audio comprimido se decodifica con ffmpeg antes (por ejemplo `dub decode` o `skytr asr` con un wav).
- Las lineas con audio fuente silencioso se mantienen silenciosas por diseño.
- La traduccion de scripts `.pex` (fase 2) no esta implementada: solo se auditan dependencias.

## Creditos y licencias de terceros

- **TinyASR** (`dkaraush/tinyasr`, modelo `TelegramMessenger/TinyASR`): Apache-2.0; enlazado estaticamente al binario (licencia en [docs/licenses/tinyasr-LICENSE.txt](docs/licenses/tinyasr-LICENSE.txt)).
- **Silero VAD**: MIT (incluido como archivo VAD de TinyASR).
- **Qwen3-TTS**: Apache-2.0 (motor TTS opcional, pesos fuera del repo).
- **xWMAEncode** (EET): herramienta externa opcional para empaquetar XWM.
- Traducciones de mods: los textos y voces generados con `skytr` pertenecen a sus respectivos autores de mods originales; respetar las licencias/permisos de cada mod al publicar parches.
