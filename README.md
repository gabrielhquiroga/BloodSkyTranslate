# BloodSkyTranslate (`skytr`)

Herramienta de linea de comandos para traducir mods de Skyrim SE/Anniversary (ESP/ESM/ESL) del ingles al espanol: extrae los textos, los traduce con glosario oficial + base validada + modelo de decisiones + LLM local, parchea el plugin sin pasar por EET y verifica que la estructura quede intacta. Desde v0.5.0 incluye una capa de motores configurable (`engines.json`: chat, decisiones, ASR, TTS y clonacion por perfiles) y un modulo de **dubbing** para mods con audio propio (inventario, alineacion ASR, sintetizacion ES con clon y control de duracion, empaquetado FUZ listo como mod MO2).

Escrita en **Blood** (`anomalyco/blood`, probada con v0.0.28). Reemplaza al camino Python/EET para el parcheo de ESP; los scripts viejos de `E:\projects\scripts\` (`patch_esp_text.py`, `verify_esp_translation.py`, `translate_es_llm.py`, `basalt-ollama-bridge.py`) quedan como referencia y para flujos historicos.

## Estado

- `v0.15.0` — **TinyASR nativo dentro de `skytr`** (sin proceso externo): la librería Rust Apache-2.0 (`tinyasr` main, API C v10) se enlaza estáticamente al exe de Blood vía FFI (`vendor/lib/tinyasr.lib` + `Ffi` en `package.blood`); el adapter `tinyasr` (capability asr) lee WAV PCM16, resamplea a 16 kHz mono en Blood, detecta idioma con `tinylid` cuando `--lang auto` y transcribe en proceso. `skytr asr` con `tinyasr` en un wav de 6.5 s: 0.81 s total (vs ~1.2 s del proceso `tinyasr_cli`), exe 2.56 MB (+1.0 MB del motor); `dub align --limit 3` nativo 0.98 s. `tinyasr_local` queda como fallback por proceso. Build de la lib: `C:\dev\tinyasr\build_lib.ps1` (el `.lib` no se versiona, `*.lib` esta gitignoreado). Tests 130.
- `v0.14.0` — ASR local liviano: adapter `tinyasr_local` para **TinyASR** (Zipformer INT4, ~32 MiB, 75 idiomas, CPU sin VRAM; binario `tinyasr-cli.exe` en `C:\dev\tinyasr\target\release` con modelos en `C:\dev\tinyasr\models`). Perfil de ejemplo `tinyasr` en `engines.example.json`; si el perfil no trae `args` el adapter arma `--model MODEL --lang LANG --in INPUT --out OUTPUT` solo. Evaluado contra Whisper large-v3-turbo sobre 6 voces ES de Alternate Start: texto practicamente identico (solo difieren signos `¿`/`¡`), ~0.7 s por linea en CPU (1 hilo, carga del modelo ~0.3 s por invocacion contra ~29.4 MB / ~120 MB RAM). Queda como ASR por defecto en el `engines.json` personal (sin GPU, convive con TTS).
- `v0.13.0` — tolerancia de tempo: `--max-dev` default **+/-35%** (antes +/-20%) y `atempo_plan` clamp **80..120** (antes 80..130). Dentro de la ventana la sintesis conserva su duracion natural; fuera de ella se ajusta como maximo ±20% con `atempo`. La traduccion oficial de Nexus tolera hasta 1.7x, asi que no hace falta acelerar tanto.
- `v0.12.0` — `atempo_plan` con rango natural **80..130** (antes 50..200): si la sintesis se desvia mas de ±30% se conserva la toma en vez de acelerar/estirar la voz a lo brusco (una linea corta con texto ES mas largo ya no sale a 2x).
- `v0.11.0` — seleccion de la muestra de referencia: `dub voice` ya no toma el primer audio ordenado; evalua hasta 16 candidatos por voice type y elige el mejor (`wav_ref_quality` + `ref_quality_score`: pico de voz, **silencio al inicio y al final** (>= 100 ms cada uno), duracion cercana a 6 s); si ninguno califica cae al primero como antes (`list_es_refs`/`pick_best_es_ref`). Adaptado a Qwen3-TTS-Base (clona desde un clip corto y limpio).
- `v0.10.0` — el ASR (whisper) queda explicitamente opcional y como mejora de traduccion: el paso translate de `dub run` lee `aligned.tsv` (si existe) y usa el `heard` del ASR en vez del texto INFO cuando el INFO esta vacio o el align dio `mismatch` (lo que dice el audio manda). Sin ASR configurado no hay `aligned.tsv` y todo queda igual. Medido con AltStart: la fila mismatch (`00177AF1:2`) tradujo el `heard` ("I've got a good feeling about you..." -> "Tengo buenas sensaciones contigo...") en vez del INFO; las silenciosas siguieron silencio.
- `v0.9.0` — audio silencioso: muchos mods dejan lineas de dialogo como silencio con texto INFO vinculado (Alternate Start: 73 de 172 fuz con pico <= -60 dBFS). `wav_peak_abs`/`wav_is_silent` (PCM 16-bit) y estado `silent`: en `dub align` el silencio no llama al ASR; en `dub voice` la fuente silenciosa se copia tal cual (misma duracion, sin TTS); `dub package` la empaqueta igual. Los summaries agregan `silent=`.
- `v0.8.0` — gate del audit: cada coincidencia se clasifica como `KEEP` o `noise`. Solo los contextos de comparacion (`CmpEq`/`CmpLt`/`CmpLte`/`CmpGt`/`CmpGte`) son candidatos; el resto es ruido por regla (`Return`, `GotoState`, `playAnimation`, argumentos). Los candidatos se le preguntan al motor de decisiones (`--decide`/`--d1`/`defaults.decide`; d1 usa su propia pregunta `risk: real|noise`): solo se descarta como `noise` con confianza >= `--d1-min-conf` (default `0.70`); si el motor no esta o no responde, **fallback = keep**. `--mark-keep` escribe `status=keep` (target vacio) en las lineas afectadas (`-o` opcional, si no in-place) para que `translate`/`patch` las dejen en ingles. Con `--all` sobre un extract recien hecho corre **antes de traducir**. En USSEP: 38 matches -> 31 ruido por regla, 7 `KEEP` (los `CmpEq` de `bardsongsscript`; d1 `real` 0.72-0.80) -> 4 lineas marcadas (`Flute` x2, `Drum`, `Lute`).
- `v0.7.0` — auditoria de scripts `.pex`: `skytr audit --lines <l.tsv> [--mod-dir <dir> | --plugin <esp>] [--all]` parsea los scripts compilados del mod (sueltos y de sus BSA) y cruza los **literales de codigo** (tabla de strings, kind 2) contra el texto que la traduccion cambia (o contra todo el source con `--all`); reporta script, funcion, contexto (opcode: `CmpEq`, `Return`, `CallMethod:<name>`...) y la linea del ESP. Probado sobre USSEP: 1746 scripts, 3385 usos, 35 coincidencias en 0.4 s — separa el riesgo real (`bardsongsscript` compara `Instrument` contra `"Flute"/"Lute"/"Drum"` con `CmpEq`) del ruido (`Return` de nombres, `GotoState`/`playAnimation`). `RESULT: OK` (exit 0) / `RESULT: CHECK` (exit 1).
- `v0.6.0` — base validada (feedback loop estilo EET, decisión del usuario 2026-12-30): `skytr promote --lines <l.tsv>` acumula las líneas resueltas (`status=llm` con target) en la base validada (TSV source→target, mismo formato que el glosario; dedupe por source en minúsculas, latest-wins, orden existente preservado). `translate`/`strings-translate` la consultan con `--base` (default `validated.tsv` del cwd): hit exacto → `status=base` sin llamada a modelo; base ausente o ilegible degrada a vacío. Además, el `engines.json` del cwd (gitignoreado) permite defaults personales: en la PC del usuario `defaults.decide: "d1"` deja el pre-filtro prendido por defecto sin cambiar el opt-in del producto.
- `v0.5.1` — d1 opcional + tier determinista (decision del usuario, 2026-12-30): el motor de decisiones queda sin default interno (se activa con `--decide`/`--d1`/`defaults.decide`); lo que el juego ya mapea se resuelve sin modelos (glosario oficial + filtro de codigo + nuevo filtro español conservador `already_es`: >= 2 palabras funcion españolas y ninguna inglesa contraria). `translate` y `strings-translate` comparten el mismo `translate_lines`.
- `v0.5.0` — capa de motores + modulo de dubbing:
  - `engines.json` con perfiles por capability (chat / decide / asr / tts / clone): adapters de protocolo estandar (`ollama_chat`, `openai_chat`, `anthropic_chat`, `systemone_decide`, `openai_asr`, `whisper_local`, `tinyasr` (nativo FFI), `tinyasr_local`, `elevenlabs_asr`, `deepgram_asr`, `openai_tts`, `elevenlabs_tts`, `cartesia_tts`, `tts_process`, `elevenlabs_clone`); la key vive solo como nombre de variable de entorno (`api_key_env`), nunca en el archivo ni en argv; resolucion flag > `defaults.<cap>` > default interno; sin config el comportamiento es identico a v0.4.0;
  - transporte HTTP centralizado en `http.blood` (curl con archivo `-K` temporal para que las keys no pasen por argv, multipart, subida/descarga binaria);
  - modulo de dubbing `skytr dub` (mods con audio propio; nunca toca el juego vanilla): `inventory` (mapeo audio<->INFO con cadena de dependencias estilo xEdit y texto resuelto via tablas companion EN), `decode` (FUZ/XWM->WAV con ffmpeg), `align` (transcripcion ASR + cotejo con el texto INFO), `voice` (sintesis ES con referencia por voice type y control de duracion via `atempo`, +/-20% por defecto), `package` (WAV->XWM con encoder externo + cabecera FUZE en Blood, arbol `sound/voice/<plugin>/<voicetype>` listo como mod MO2) y `run` (orquestador reanudable que saltea lineas ya cubiertas por audio ES oficial);
  - 106 tests nativos; verificacion con herramientas reales (pack ES de USSEP con 5204 archivos, puente LLM en vivo, `xWMAEncode.exe`) sin usar la GPU.
- `v0.4.0` — mejoras de calidad + plugins localizados:
  - prompts estrictos estilo EET (`QUERY`/`QUERY_HTML`): etiquetas y marcadores tal cual, sin puntuacion/espacios/comillas extra, mismo numero de lineas, sin bloques de codigo;
  - QA nueva en `chunk.blood`: mismatch de cantidad de lineas (el modelo no puede fusionar ni partir lineas);
  - filtro de codigo Papyrus (`protect.blood`): lineas compuestas solo por palabras protegidas (lista `TB_FonctionsSkyrim` de EET + keywords de Papyrus), numeros, identificadores o marcadores de descompilador (`::x`) quedan con `status=code` y no llegan a ningun modelo; la prose nunca se marca;
  - TSV con 8a columna opcional `sid` (string ID) solo para campos de plugins localizados cuyo texto vive en tablas de strings;
  - comando nuevo `strings-translate`: traduce las tablas de strings de un plugin localizado (EN + ES oficial como prefill `official`) y escribe tablas completas `<stem>_<lang>.<ext>`; lo no traducido cae al EN de origen y el plugin nunca se parchea;
  - verificacion end-to-end: `Skyrim.esm` (localizado, 27 tablas en `Skyrim - Interface.bsa`) -> 3 tablas de salida de 30.301 entradas cada una, 0 discrepancias con el formato oficial (29.388 coincidencias con ES oficial + 913 fallbacks EN de ids no referenciados por el plugin); `Update.esm` (localizado) extrae 1.840 campos resolviendo sus IDs de 4 bytes; LLM en vivo por la rama de directorio: "Sorcerer"->"Brujo", "Iron Sword of Flame"->"Espada de hierro de llamas".
- `v0.3.0` — funcional de punta a punta y probado contra USSEP 4.4.0:
  - extraccion: 19.255 campos de texto de 59.980 registros en ~0,25 s;
  - glosario oficial EN->ES **directo desde los archivos del juego**: `Skyrim - Interface.bsa` -> 72.525 pares en ~0,3 s, identico al JSON historico; `--game` escanea todos los BSA de `Data` (incluye `_ResourcePack.bsa` y los CC que viven ahi) -> 73.966 pares; sumando el mod `Creation Club Content (AE)` con `--bsa-dir` -> 78.031 pares en ~0,5 s;
  - extraccion de las tablas oficiales de localizacion (`.strings`/`.dlstrings`/`.ilstrings`) a una carpeta, byte-identicas a la extraccion previa;
  - BSA comprimidos (LZ4 frame, flag `0x4`): decodificador LZ4 propio en Blood (`lz4.blood`), probado extrayendo un NIF real de `Skyrim - Meshes0.bsa` (240.179 bytes, cabecera Gamebryo OK);
  - deteccion de strings oficiales en BSA/strings **junto al ESP** (cualquier `*.bsa` de la carpeta, con o sin sufijo tipo `MyMod - Textures.bsa`, emparejando por contenido `<stem>_<lang>.<ext>`);
  - pre-filtro con el modelo de decisiones **d1-2B** (Liquid AI, `:8084/v1/systemone`): ~0,03 s por linea; en una muestra etiquetada de 34 lineas acerto 34/34 y filtro 11 (nombres propios, identificadores, rutas, basura y texto ya en espanol) sin mandarlas al LLM;
  - parcheo directo del ESP (respeta registros comprimidos, CRLF/LF y `XXXX`), no-op byte-identico al original;
  - verificacion estructural: 0 diffs de layout sobre el USSEP traducido;
  - traduccion LLM via puente Ollama (`:11435`) con QA y chunking sin perdida.
- Sin dependencias externas de Blood: solo `std`.

## Arquitectura (modulos `.blood`)

| Modulo | Rol |
|---|---|
| `lines.blood` | Estructura `Line` y formato TSV (7 columnas: `sig`, `fid` hex, `champ`, `occ`, `status`, `source`, `target`; mas una 8a opcional `sid` con el string ID solo para campos localizados), con escape de `\`, `\n`, `\r`, `\t`. |
| `esp.blood` | Lectura/escritura de plugins: records de 24 bytes, `GRUP`, subrecords, registros comprimidos (flag `0x40000`, u32 tamano + zlib), heuristica de campos de texto, `extract_lines` (resuelve IDs de 4 bytes contra la tabla EN para plugins localizados), `record_string_ids`, `changes_from_lines` (ignora lineas con `sid`), `patch_plugin`, `verify_plugin`, normalizacion de puntuacion (`--fix-punct`). |
| `protect.blood` | Filtro de codigo protegido: keywords de Papyrus + funciones nativas (lista EET `TB_FonctionsSkyrim`), numeros, identificadores y marcadores `::x`; `is_protected_code` marca lineas que son codigo puro y nunca deben llegar a los modelos. |
| `strans.blood` | Orquestador de tablas localizadas: filas EN (+ ES oficial como `official`) -> lineas -> mismo pipeline glosario/d1/LLM -> tablas completas `<stem>_<lang>.<ext>` con fallback EN; funciona desde un plugin (descubre tablas y filtra por IDs referenciados) o desde una carpeta con tablas extraidas. |
| `bsa.blood` | Lector de archivos BSA v105 de Skyrim SE (directorio por rangos sin leer todo el archivo, extraccion de un archivo, BSA comprimidos). Los textos oficiales viven en `Data\Skyrim - Interface.bsa`, `_ResourcePack.bsa` y los BSA de CC, carpeta `strings`. |
| `lz4.blood` | Decodificador LZ4 frame + block (formato de los BSA v105 comprimidos: `u32 tamano_original` + frame LZ4; el `size` del record es el tamano almacenado). |
| `strings.blood` | Parser y serializador de `.strings` (zstring) y `.dlstrings`/`.ilstrings` (u32 len + bytes) (`parse_strings_table`/`write_strings_table`), emparejamiento EN/ES por ID, glosario oficial desde BSA/carpeta, lectura de tablas companion (`companion_table_rows`), y descubrimiento de tablas junto a un plugin (BSA con cualquier sufijo + carpeta `strings` suelta) y flag `Localized` del TES4. |
| `glossary.blood` | Conversion del JSON historico (`skyrim-glossary.json`) a TSV deduplicado y lookup insensible a mayusculas/espacios; base validada del feedback loop (`pairs_from_tsv`, `collect_validated`, `merge_pairs`, `load_validated_base`). |
| `pex.blood` | Parser de scripts compilados `.pex` (Skyrim SE v3.2, big-endian): header, tabla de strings, info de debug, objetos -> estados/funciones -> instrucciones; extrae los literales de codigo (valor kind 2) con su funcion y contexto (`CmpEq`, `Return`, `CallMethod:<nombre>`, ...). |
| `audit.blood` | Auditoria de traduccion: indexa las lineas que la traduccion cambia y cruza los literales `.pex` (sueltos y de cada BSA del mod) contra ellas; helpers de listado de scripts/BSA y de match. |
| `decide.blood` | Modelo de decisiones: cliente d1-2B nativo (`/v1/systemone`) y cualquier adapter de chat como decide (prompt de una sola pregunta JSON, parseo tolerante): `action` (translate / keep / identifier / already_spanish / gibberish) y `kind` (dialogue / interface / name / book / identifier / none). |
| `http.blood` | Transporte HTTP generico (`curl.exe`): POST JSON con headers extra (archivo `-K` temporal en `%TEMP%` para que la API key no aparezca en argv), multipart, subida binaria y descarga binaria; armado de URL con/sin ruta de endpoint y extractores JSON por protocolo. |
| `engines.blood` | Config de motores `engines.json`: perfiles (`name`, `adapter`, `url`, `model`, `api_key_env`, `voice`, `command`, `args`), mapeo adapter->capability, resolucion flag > `defaults.<cap>` > interno con los legacy `--bridge`/`--model`/`--d1` como override directo; nunca guarda keys. |
| `chat.blood` | Adapters de chat: `ollama_chat` (`/api/chat`), `openai_chat` (`/chat/completions`), `anthropic_chat` (`/v1/messages`); warning unico por engine si falta la key. |
| `asr.blood` | Adapters de ASR: `openai_asr`/`elevenlabs_asr` (multipart), `deepgram_asr` (binario), `whisper_local` (proceso del usuario con plantilla `{input}/{output}/{lang}`), `tinyasr` (TinyASR nativo en proceso via FFI) y `tinyasr_local` (CLI TinyASR en CPU; args automaticos si el perfil no trae `args`). |
| `tinyasr.blood` | Enlace FFI estatico con tinyasr (Apache-2.0): `wav_to_pcm16k` (RIFF PCM16 mono/stereo -> 16 kHz f32 en Blood), `tinyasr_piece_text` (JSON de palabras), `tinyasr_native_transcribe` (carga modelos, tinylid para `auto`, transcripcion full-context). |
| `tts.blood` | Adapters de TTS/clon: `openai_tts`, `elevenlabs_tts`, `cartesia_tts` (binario a archivo), `tts_process` (proceso del usuario con plantilla `{text}/{out}/{ref}/{lang}`; la entrada exacta `{ref}` se descarta sin clip), `elevenlabs_clone` (multipart, devuelve `voice_id`). |
| `dub.blood` | Modulo de dubbing: inventario (scan + cadena MAST estilo xEdit + resolucion de texto INFO), FUZ (`parse_fuz`/`build_fuz`), decodificacion XWM (ffmpeg), alineacion ASR, voz ES (referencia por voice type + `atempo`), empaquetado (encoder externo + cabecera FUZE) y traduccion por linea con presupuesto de duracion. |
| `chunk.blood` | Chunking lossless (corta por linea/fin de oracion, y por tags/palabras si un atomo excede el limite) + QA: tags `<...>`, `[pagebreak]`, llaves, placeholders `%s/%d/%.1f`, cantidad de lineas, ratio de longitud, `U+FFFD`, y recorte de `</p>` de mas. |
| `bridge.blood` | Cliente del puente Ollama-compatible (`POST /api/chat`) reusando el transporte de `http.blood`; prompts `QUERY`/`QUERY_HTML` estrictos estilo EET: tool `buscar_termino`, etiquetas/marcadores intactos en orden y cantidad, misma cantidad de lineas, sin puntuacion/comillas/espacios extra, solo la traduccion. |
| `pipeline.blood` | Traduce cada linea `todo`: filtro de codigo protegido (`code`) -> glosario exacto -> base validada (`base`) -> filtro español -> d1 opt-in -> LLM con chunking, QA y hasta 3 reintentos por chunk. Guarda progreso cada 25 lineas y al final. |
| `main.blood` | CLI (`skytr`). |

## Pipeline de traduccion

Para cada linea con `status=todo`:

0. **Filtro de codigo protegido** (`protect.blood`): si la linea esta compuesta solo por palabras protegidas (keywords de Papyrus, funciones nativas tipo `setav`/`playgamebark` de la lista EET `TB_FonctionsSkyrim`), numeros, identificadores (`algo.setav`, `mi_var`, `skyrim.esm`) o marcadores de descompilador (`::x`), queda `status=code` con `target` vacio y no llama a ningun modelo. Los comentarios (`; ...`) se ignoran; una sola palabra comun ("Start", "None") pasa al siguiente filtro, que es mas seguro para prose.
1. **Glosario exacto** (case/space insensitive): `status=glossary`, `target=es`. No llama a ningun modelo.
2. **Base validada** (feedback loop de `promote`, estilo BDD de EET): hit exacto en `validated.tsv` (case/space insensitive) → `status=base` con `target`, sin llamada a modelo; si el archivo falta o esta ilegible, degrada a vacío y la linea sigue.
3. **Filtro español determinista** (tier empirico, sin modelo): si la linea tiene >= 2 palabras funcion españolas y ninguna inglesa contraria, queda `status=already_es` con `target` vacio (regla conservadora: un falso negativo solo cuesta una llamada al LLM; un falso positivo dejaria ingles sin traducir).
4. **Motor de decisiones (opt-in)**: solo si lo configuraste (`--decide <nombre>`, `--d1 <url>` o `defaults.decide`); sin configuracion, el pipeline no intenta ningun pre-filtro con modelo. Con motor activo (lineas de hasta 400 bytes), si la accion no es `translate` y la confianza >= `--d1-min-conf` (default `0.55`):
   - `keep` (nombre propio de persona/criatura) -> `status=keep`
   - `identifier` o `gibberish` -> `status=skip`
   - `already_spanish` -> `status=already_es`
   
   Estas lineas quedan con `target` vacio y el parche las deja intactas. Si la accion es `translate` o la confianza es baja, la linea sigue al LLM. Si el motor configurado no responde, se avisa una vez y se continua sin pre-filtro.
5. **LLM** (puente Ollama `:11435` -> Basalt `:8081`, modelo `qwen4-basalt`): chunking + QA + reintentos -> `status=llm`.

`status` posibles: `todo`, `glossary`, `base`, `code`, `keep`, `skip`, `already_es`, `llm` (mas `official` en `strings-translate`, para entradas prefilladas con la traducccion ES oficial del juego). El comando `patch` ignora cualquier linea sin `target` o con `target == source`.

`--no-llm` corre solo los pasos 1-4 (glosario + base validada + filtro español + motor de decisiones si esta configurado) y deja el resto en `todo`; una segunda corrida sin `--no-llm` manda al LLM unicamente lo que queda pendiente.

### Levantar los modelos locales (opcional)

- **Puente + Basalt**: `basalt` en `:8081` y `basalt-ollama-bridge.py` en `:11435` (ya en el arranque de la PC).
- **Modelo de decisiones d1-2B** (opt-in: solo si lo activas con `--decide`/`--d1`/`defaults.decide`; no se levanta solo ni se intenta por defecto):

```powershell
C:\dev\llama.cpp\llama-server.exe -m C:\dev\cache\models\d1-2b-gguf\d1-2B-Q8_0.gguf `
  -c 8192 -ngl 99 -t 6 --host 127.0.0.1 --port 8084
```

## Motores (`engines.json`)

Toda la inferencia (chat, decisiones, ASR, TTS y clonacion) se elige por perfiles: ningun proveedor esta hardcodeado, cualquier API de terceros con protocolo estandar funciona. Config: `--engines <path>` o `engines.json` en el cwd; si no existe, rigen los defaults internos (chat = puente Ollama/Basalt, identico a v0.4.0). Desde la decision del usuario del 2026-12-30 el **motor de decisiones es opt-in**: sin `--decide`/`--d1`/`defaults.decide` el pipeline no intenta ningun pre-filtro con modelo (lo que el juego ya mapea se resuelve determinista: glosario oficial + filtro de codigo + filtro español).

El `engines.json` del cwd esta **gitignoreado**: es la forma de tener defaults personales sin cambiar el repo para quien clona. Por ejemplo, con un perfil `d1` (`systemone_decide`, `http://127.0.0.1:8084`) y `defaults.decide: "d1"`, el pre-filtro queda prendido por defecto en tu PC; si el servidor esta caido, un warning y se continua.

```json
{
  "engines": [
    { "name": "ollama", "adapter": "ollama_chat", "url": "http://127.0.0.1:11435", "model": "qwen4-basalt" },
    { "name": "openai", "adapter": "openai_chat", "url": "https://api.openai.com/v1", "model": "gpt-4.1-mini", "api_key_env": "OPENAI_API_KEY" },
    { "name": "d1", "adapter": "systemone_decide", "url": "http://127.0.0.1:8084" },
    { "name": "whisper-local", "adapter": "whisper_local", "command": "whisper-wrapper.cmd", "args": ["{input}", "{output}", "{lang}"] },
    { "name": "tinyasr", "adapter": "tinyasr", "model": "C:/dev/tinyasr/models/en-es-it-pt.tzf" },
    { "name": "openai-tts", "adapter": "openai_tts", "url": "https://api.openai.com/v1", "model": "gpt-4o-mini-tts", "voice": "alloy", "api_key_env": "OPENAI_API_KEY" },
    { "name": "local-clone-tts", "adapter": "tts_process", "command": "C:/dev/qwen3-tts/.venv/Scripts/python.exe", "args": ["C:/dev/qwen3-tts/run_tts.py", "--text", "{text}", "--out", "{out}", "--ref", "{ref}", "--lang", "{lang}", "--model", "{model}"], "model": "Qwen/Qwen3-TTS-12Hz-1.7B-Base" }
  ],
  "defaults": { "chat": "ollama", "tts": "local-clone-tts" }
}
```

Adapters por capability:

| Capability | Adapters |
|---|---|
| chat | `ollama_chat`, `openai_chat`, `anthropic_chat` |
| decide | `systemone_decide` (d1-2B nativo) o cualquier adapter de chat (opt-in) |
| asr | `openai_asr`, `elevenlabs_asr`, `deepgram_asr`, `whisper_local`, `tinyasr`, `tinyasr_local` |
| tts | `openai_tts`, `elevenlabs_tts`, `cartesia_tts`, `tts_process` |
| clone | `elevenlabs_clone` |

- `url` es la URL base del servidor; el adapter agrega la ruta del endpoint (si la URL ya termina en esa ruta, no la duplica).
- Las keys solo se guardan como **nombre** de variable de entorno (`api_key_env`); el archivo nunca contiene la key y esta no aparece en argv (los headers de curl van por un archivo `-K` temporal en `%TEMP%`). Si la variable falta o esta vacia: un warning y se continua (chat/decide) o error claro (asr/tts).
- Resolucion por capability: flag CLI (`--chat`, `--decide`, `--asr`, `--tts`, `--clone`) > `defaults.<cap>` > default interno. Los flags legacy `--bridge`/`--model`/`--d1` son override directo y mandan sobre todo. Excepcion: `decide` no tiene default interno (opt-in desde 2026-12-30); sin configuracion, el pre-filtro con modelo esta simplemente apagado.
- `engines.example.json` en la raiz del repo: 15 perfiles de ejemplo que cubren todas las capabilities.
- `skytr engines list` muestra perfiles y defaults (nunca keys); `skytr engines test <name>` hace una llamada minima de diagnostico.

### Wrappers de proceso local (`whisper_local` / `tts_process`)

El contrato de `{output}`/`{out}` es **el archivo exacto que la herramienta escribe**. `transcribir.py` (faster-whisper) escribe `<salida>/<stem>.txt` y manda ruido de estado a stdout, asi que necesita un wrapper que deje la transcripcion en la ruta exacta de `{output}`. Ejemplo `whisper-wrapper.cmd`:

```batch
@echo off
rem %1 = wav de entrada, %2 = ruta exacta de salida, %3 = idioma
setlocal
set "WD=%TEMP%\skytr_whisper_%RANDOM%"
mkdir "%WD%"
C:\dev\whisper\.venv\Scripts\python.exe C:\dev\whisper\transcribir.py "%~1" --salida "%WD%" --idioma %3 --motor large-v3-turbo >nul 2>&1
for %%F in ("%WD%\*.txt") do copy /y "%%F" "%~2" >nul
rmdir /s /q "%WD%"
exit /b %ERRORLEVEL%
```

Igual patron para TTS/clon local (`tts_process`): el script del usuario recibe `{text}`, `{out}`, `{ref}` y `{lang}` y escribe el audio en `{out}`. Ojo: si la plantilla lleva `--ref` y `{ref}` como entradas separadas y no hay clip de referencia, la entrada `{ref}` se descarta pero el literal `--ref` queda colgando: el wrapper debe tolerarlo (o usar la forma `--ref={ref}` segun su parser).

En Windows, `whisper_local`/`tts_process` lanzan el proceso directo (CreateProcess), que **no ejecuta `.cmd` por si solo**: configurar `"command": "cmd.exe"` y `"args": ["/c", "<ruta absoluta al wrapper.cmd>", "{input}", "{output}", "{lang}"]` (o el equivalente para `tts_process`).

**TinyASR (`tinyasr`, nativo)**: ASR local en CPU sin VRAM ni Python (~37 MiB de modelo, 75 idiomas, Apache-2.0) enlazado dentro del exe de Blood. La librería Rust (rama `main` de github.com/dkaraush/tinyasr, API C v10, licencia Apache-2.0) se compila como `tinyasr.lib` y se enlaza con `ffi: Ffi` + `windows: Link` en `package.blood`; el `.lib` no se versiona (`*.lib` gitignoreado) y se regenera con `powershell -File C:\dev\tinyasr\build_lib.ps1` (deja `vendor/lib/tinyasr.lib`). Perfil minimo: `{ "name": "tinyasr", "adapter": "tinyasr", "model": "C:/dev/tinyasr/models/en-es-it-pt.tzf" }` — los otros archivos se buscan en la misma carpeta que el `.tzf`: `silero_vad.onnx` (obligatorio), `tinypar.tpar` y `tinylid.bin` (opcionales; `--lang auto` usa tinylid entre los idiomas del modelo). Entrada: WAV PCM16 mono o estereo (cualquier sample rate; se resamplea a 16 kHz mono en Blood). Medido en 6 lineas ES de Alternate Start contra Whisper large-v3-turbo: misma transcripcion (solo faltan `¿`/`¡`); `skytr asr --lang auto` 0.81 s total en un wav EN de 6.5 s, `dub align --limit 3` 0.98 s; exe 2.56 MB.

`tinyasr_local` (proceso) queda como fallback: `C:\dev\tinyasr\target\release\tinyasr-cli.exe` (wrapper `C:\dev\tinyasr\src\main.rs`) con `--lang LANG --in WAV --out TXT`, decodifica con ffmpeg y soporta `--lang auto` via tinylid; perfil `{ "name": "tinyasr-local", "adapter": "tinyasr_local", "command": "C:/dev/tinyasr/target/release/tinyasr-cli.exe", "model": "C:/dev/tinyasr/models/en-es-it-pt.tzf" }` (sin `args` el adapter arma la linea de comandos; con `args` expande `{input}/{output}/{lang}/{model}`).

Instalacion local de referencia (probada en RTX 5060 Ti 16 GB): **Qwen3-TTS-12Hz-1.7B-Base** (Apache-2.0, clonacion con ~3 s de audio, 24 kHz, 10 idiomas incluido español) en `C:\dev\qwen3-tts` (venv Python 3.12 + torch cu128; pesos ~4.3 GB en el cache de HF) con el wrapper `run_tts.py` (contrato `--text --out --ref --lang --model`; tolera `--ref` colgante y usa `x_vector_only_mode` cuando no hay transcript de la referencia). Perfil: ver `engines.example.json` (`local-clone-tts`).

Para evitar cargar el modelo en cada linea, `C:\dev\qwen3-tts\server.py` lo mantiene cargado y responde `POST /generate` (`run_tts.py` lo usa solo si esta en `http://127.0.0.1:8091`, si no genera in-process):

```powershell
C:\dev\qwen3-tts\.venv\Scripts\python.exe C:\dev\qwen3-tts\server.py   # deja el modelo cargado (ocupa VRAM; pararlo con Stop-Process)
```

Medido: in-process ~45 s por linea (carga ~14 s + gen ~13 s por 3 s de audio, sin flash-attn); con el server, ~20 s por linea (prompt de clonacion cacheado por referencia). 3 lineas de Alternate Start (`maleguard`): 65 s total, `ok=3/3` (una con `atempo 2.00` por desvio de duracion).

## Dubbing (mods con audio propio)

Modulo de doblaje: traduccion de voz para mods que tienen su propio audio (el dialogo vanilla ya trae doblaje ES oficial). **Nunca toca el juego vanilla**: lee el mod y escribe en `<out-dir>`. Cada etapa deja un artefacto durable y es reanudable (omite lo ya hecho):

| Etapa | Comando | Artefacto |
|---|---|---|
| Inventario | `skytr dub inventory <mod-dir\|plugin.esp> [--game] [--plugin-esp] [--es-voices] [--out inv.tsv]` | TSV: plugin, voice_type, fid, resp, texto INFO, audio, cobertura ES |
| Decode | `skytr dub decode <file.fuz\|xwm\|wav> --out <file.wav> [--ffmpeg]` | WAV 16-bit PCM mono 44.1 kHz |
| Alineacion | `skytr dub align <inv.tsv> --mod-dir <dir> [--asr] [--lang] [--limit] [--out aligned.tsv]` | Estado por linea: `ok`/`mismatch`/`empty`/`error`/`skip` |
| Voz | `skytr dub voice <inv.tsv> --es-texts <tsv> --mod-dir <dir> --es-voices <dir> --out-dir <dir> [--tts] [--voice] [--max-dev 20] [--limit] [--out rows.tsv]` | Wavs ES por linea |
| Paquete | `skytr dub package <wav-dir> --out-dir <dir> --xwm-tool <path> [--limit]` | `sound/voice/<plugin>/<voicetype>/<name>.fuz` listo como mod MO2 |
| Run | `skytr dub run --mod-dir <dir> --out-dir <work> [...]` | Todo lo anterior en secuencia |

Detalles:

- **Inventario**: lee audio suelto bajo `sound\voice\` (v1; los BSA de voz quedan para despues) y resuelve el texto de cada `INFO` con cadena de dependencias estilo xEdit (plugin propio primero, luego masters transitivos, cycle-safe; los masters localizados resuelven sus string IDs via la tabla companion EN). El FormID matchea por los bits bajos 24 (los exports de audio indexan en `00`). `--es-voices` marca las lineas ya cubiertas por audio ES oficial (`es=yes`).
- **Decode**: FUZ = `FUZE` + u32 version + u32 lipSize + lip + xWMA; ffmpeg decodifica xWMA nativamente (solo CPU).
- **Alineacion**: transcribe con el motor ASR y compara contra el texto INFO tras normalizar (minusculas ASCII, sin puntuacion ASCII, espacios colapsados). Los audios silenciosos (pico <= -60 dBFS) quedan `silent` sin llamar al ASR.
- **Voz**: referencia ES por voice type elegida por calidad (`pick_best_es_ref` evalua hasta 16 clips de `--es-voices/<plugin>/<voicetype>/`: decodifica y puntua con `wav_ref_quality`/`ref_quality_score` = pico de voz + silencio >= 100 ms al inicio y al final + duracion cerca de 6 s; fallback al primero si ninguno califica), sintesis con el motor TTS/clon pasando la referencia (`{ref}`) y control de duracion contra el original via `ffmpeg atempo` solo cuando la desviacion supera `--max-dev` (default +/-35%, clamp 80..120: dentro de la tolerancia se conserva la duracion natural de la sintesis y mas alla de ±20% tampoco se fuerza, para no sonar apurada). Las fuentes silenciosas se copian tal cual (`silent`, misma duracion) sin TTS: el silencio con texto se mantiene.
- **Paquete**: WAV->XWM con encoder externo (`--xwm-tool`, contrato `<tool> <in.wav> <out.xwm>` — p.ej. `xWMAEncode.exe` de EET; cualquier encoder detras de un wrapper de dos lineas sirve), FUZ armado en Blood (`lipSize=0` en v1; `.lip` despues). El arbol de salida es un mod MO2 drop-in.
- **Run**: inventario -> alineacion (se omite con warning si no hay motor ASR; `cached` si ya existe `aligned.tsv`) -> traduccion (motor chat por linea, texto ES con presupuesto de duracion ~1.2x palabras, `es.tsv` reanudable, saltea lineas `es=yes`) -> voz -> paquete. El ASR es opcional: si existe `aligned.tsv` y el texto INFO esta vacio o el align dio `mismatch`, la traduccion usa el `heard` (lo que realmente se dice en el audio) en vez del INFO (`parse_aligned_tsv`); sin ASR nada cambia. Falla temprano si no hay motor TTS. Sin `--es-voices` corre TTS plano (sin referencia).
- Las dependencias externas salen solo por procesos configurados: `ffmpeg` (`--ffmpeg`), encoder (`--xwm-tool`) y scripts del usuario (`whisper_local`/`tts_process`).

## Auditoria de scripts (`.pex`)

`skytr audit --lines <l.tsv> [--mod-dir <dir> | --plugin <esp>] [--all] [--mark-keep] [--decide NAME] [--d1 URL] [--d1-min-conf 0.70] [--no-d1]` responde a "¿algun script del mod depende de un texto que la traduccion cambia?" y puede correrse **antes de traducir** para marcar que lineas no tocar.

- Parsea cada `.pex` del mod (sueltos bajo la carpeta + todas las entradas `.pex` de sus `*.bsa`) y se queda con los **literales de codigo** (`kind 2`), con funcion y contexto: el opcode que los consume (`CmpEq`, `CmpLt`, ...), `Return`, o una llamada (`CallMethod:<nombre>`, `CallParent:<nombre>`, `CallStatic:<clase>.<nombre>`).
- Cruza contra las lineas cuyo `target` difiere del `source` (lo que `patch` escribiria); con `--all` contra todo `source` (auditoria previa: extract -> audit -> translate). Match exacto tras trim + minusculas ASCII.
- **Clasificacion**: solo los contextos de comparacion (`CmpEq`/`CmpLt`/`CmpLte`/`CmpGt`/`CmpGte`) son candidatos (`KEEP`); el resto es `noise` por regla. Cada candidato se consulta al motor de decisiones (misma resolucion que `translate`: `--decide`/`--d1`/`defaults.decide`; en `systemone_decide` pregunta `risk: real|noise`, en chat usa un prompt JSON equivalente). Solo pasa a `noise` si el modelo dice `noise` con confianza >= `--d1-min-conf` (default `0.70`); sin motor o sin respuesta, **fallback = KEEP**. El reporte anota el porque: `(rule)` / `(d1 real 0.79)` / `(fallback)`.
- `--mark-keep`: escribe `status=keep` con `target` vacio en las lineas afectadas (en el mismo archivo, o en `-o <out.tsv>`). `translate` saltea las lineas `keep` y `patch` las deja en ingles: el script sigue consistente.
- Salida: una linea por coincidencia prefijada `KEEP`/`noise`, resumen (`scripts= literal_uses= lines= matches= bad=`), `classify: keep= noise_rule= noise_model= model=`, y `RESULT: OK` (exit 0) / `RESULT: CHECK` (exit 1).

Como leer el contexto: `CmpEq` es el unico candidato real (el script compara contra un texto que podria venir de `GetName()`/`GetDisplayName()`); `Return('Whiterun')`, `GotoState('Blade')` y `playAnimation('Take')` son ruido tipico (display/estado/animacion que coincide por casualidad). En USSEP (1746 scripts): 38 matches -> 31 ruido por regla, 7 `KEEP` (`bardsongsscript` `CmpEq` con `Flute`/`Lute`/`Drum`; d1 `real` 0.72-0.80) -> `--mark-keep` marca 4 lineas (`Flute` x2, `Drum`, `Lute`).

Limites: es un cruce de literales, no analisis de flujo (un script que lee `GetName()` de un form y lo compara contra *otro* form traducido sin literal no aparece); no lee scripts de masters ajenos; los `.pex` no se traducen; el descarte por `noise` del modelo solo ocurre con confianza alta (el error caro es descartar una dependencia real). Si en vez de dejar el texto en ingles se quiere traducir el script junto con el string (`pex-patch`), queda como fase 2.

## Uso

Compilar (PowerShell):

```powershell
$env:PATH = "C:\dev\blood\bin;C:\Program Files\LLVM\bin;$env:PATH"
$env:BLOOD_DB = 'C:\dev\cache\blood-db-skytr'   # DB propia de este proyecto
blood build -o "$env:LOCALAPPDATA\Temp\opencode\skytr.exe"
```

(Blood portable en `C:\dev\blood`; LLVM/clang en `C:\Program Files\LLVM\bin`.)

Comandos:

```text
skytr extract <plugin.esp> [-o lines.tsv]
skytr stats <lines.tsv>
skytr glossary-build <skyrim-glossary.json> -o <glossary.tsv>
skytr glossary-build --game <Skyrim dir|Data dir|Interface.bsa> -o <glossary.tsv>
skytr glossary-build --bsa <Interface.bsa> -o <glossary.tsv>
skytr glossary-build --bsa-dir <dir> -o <glossary.tsv>      # p.ej. Creation Club: escanea todos los *.bsa
skytr glossary-build --plugin <plugin.esp> -o <glossary.tsv> # strings oficiales en BSAs/strings junto al ESP
skytr glossary-build --strings-dir <extracted dir> -o <glossary.tsv>
skytr strings-extract --game <Skyrim dir|Interface.bsa> --out <dir> [--all]
skytr strings-find <plugin.esp>                               # flag Localized + tablas/BSAs encontrados junto al plugin
skytr strings-translate <plugin.esp|dir> --out <dir>          # traduce tablas de strings (plugin localizado o carpeta con tablas extraidas)
                [--lang spanish] [--glossary g.tsv] [--base validated.tsv] [--tsv progress.tsv] [--bridge URL] [--model NAME] [--chat NAME] [--decide NAME]
                [--limit N] [--no-llm] [--max-chunk N] [--d1 URL] [--d1-min-conf 0.55] [--no-d1]
skytr bsa-extract <archive.bsa> <folder/file> --out <path>    # extrae un archivo (BSA comprimido LZ4 incluido)
skytr glossary <glossary.tsv> <term> [--limit N]
skytr translate --lines <lines.tsv> [-o out.tsv] [--glossary glossary.tsv] [--base validated.tsv] [--bridge URL]
                [--model NAME] [--chat NAME] [--decide NAME] [--limit N] [--no-llm] [--max-chunk N]
                [--d1 URL] [--d1-min-conf 0.55] [--no-d1]
skytr promote --lines <lines.tsv> [--base validated.tsv]   # acumula las lineas resueltas en la base validada (feedback loop)
skytr audit --lines <l.tsv> [--mod-dir <dir> | --plugin <esp>] [--all] [--mark-keep]
                [--decide NAME] [--d1 URL] [--d1-min-conf 0.70] [--no-d1]   # gate .pex: KEEP/noise + marca keep
skytr patch --original <orig.esp> --lines <l.tsv> --output <out.esp> [--fix-punct]
skytr verify --original <a.esp> --translated <b.esp> [--show N]
skytr bridge-test ["texto"] [--bridge URL] [--model M]   # diagnostico del puente LLM
skytr d1-test ["texto"] [--d1 URL]                       # diagnostico del modelo de decisiones
skytr engines list|test <name> [--engines path]          # perfiles/config de motores (nunca muestra keys)
skytr asr <audio> [--asr NAME] [--lang es] [-o out.txt]  # transcripcion con el motor ASR configurado
skytr tts --text <t> --out <file> [--tts NAME] [--voice v] [--ref clip] [--lang es]
skytr clone --ref <audio> [--name n] [--clone NAME]      # clonacion comercial; devuelve voice_id
skytr dub inventory <mod-dir|plugin.esp> [--game] [--plugin-esp] [--es-voices] [--out inv.tsv]
skytr dub decode <file.fuz|xwm|wav> --out <file.wav> [--ffmpeg PATH]
skytr dub align <inv.tsv> --mod-dir <dir> [--asr NAME] [--lang L] [--limit N] [--out aligned.tsv]
skytr dub voice <inv.tsv> --es-texts <tsv> --mod-dir <dir> --es-voices <dir> --out-dir <dir>
                [--tts NAME] [--voice V] [--lang L] [--max-dev N] [--limit N] [--out rows.tsv] [--ffmpeg PATH]
skytr dub package <wav-dir> --out-dir <dir> --xwm-tool <path> [--limit N]
skytr dub run --mod-dir <dir> --out-dir <work> [--es-voices] [--game] [--plugin-esp]
                [--chat] [--asr] [--tts] [--voice] [--lang] [--ffmpeg] [--xwm-tool] [--max-dev N] [--limit N]
```

Defaults: `--bridge http://127.0.0.1:11435/api/chat`, `--model qwen4-basalt`, `--max-chunk 1500`, `--limit 0` (sin limite), `--d1 http://127.0.0.1:8084/v1/systemone`, `--d1-min-conf 0.55`, `--lang spanish`, `--base validated.tsv` (cwd). `--limit` cuenta lineas procesadas; `--no-d1` desactiva el pre-filtro. Sin `engines.json` rigen estos defaults internos (identico a v0.4.0); con perfiles, la resolucion es flag > `defaults.<cap>` > default interno (ver Motores). En `strings-translate`, `--tsv` recibe el progreso (si se omite, un scratch en `%TEMP%`); con un plugin localizado solo se traducen los IDs que el plugin referencia realmente (la tabla de salida incluye todas las entradas EN).

### Flujo tipico

```powershell
$x = "$env:LOCALAPPDATA\Temp\opencode\skytr.exe"
$t = "$env:LOCALAPPDATA\Temp\opencode"

# glosario oficial directo desde el juego (Data: base + DLC + ResourcePack + CC en Data)
& $x glossary-build --game "E:\game" -o "$t\glossary.tsv"
# opcional: sumar los 74 BSAs de CC que vive en MO2 y las traducciones junto al mod
& $x glossary-build --game "E:\game" --bsa-dir "E:\mo2\mods\Creation Club Content (AE)" -o "$t\glossary.tsv"
& $x glossary-build --plugin "E:\mo2\mods\MiMod\MiMod.esp" --bsa-dir "E:\mo2\mods\MiMod" -o "$t\glossary_mod.tsv"

& $x extract "E:\mo2\mods\MiMod\MiMod.esp" -o "$t\lines.tsv"

# fase 1: glosario + base validada + filtro español (rapido); deja en todo lo que necesita LLM
& $x translate --lines "$t\lines.tsv" --glossary "$t\glossary.tsv" --no-llm
& $x stats "$t\lines.tsv"

# fase 2: solo lo pendiente va al LLM (puede limitarse con --limit)
& $x translate --lines "$t\lines.tsv" -o "$t\lines_es.tsv" --glossary "$t\glossary.tsv" --limit 300

& $x patch --original "E:\mo2\mods\MiMod\MiMod.esp" --lines "$t\lines_es.tsv" --output "$t\MiMod_es.esp" --fix-punct
& $x verify --original "E:\mo2\mods\MiMod\MiMod.esp" --translated "$t\MiMod_es.esp" --show 10

# feedback loop: lo resuelto alimenta la base para futuros mods
& $x promote --lines "$t\lines_es.tsv" --base "$t\validated.tsv"
```

El ESP parcheado se deja como mod nuevo en `E:\mo2\mods\` (o como override en un mod propio); nunca tocar `E:\game\data`.

### Traducciones oficiales desde los archivos del juego

- `Skyrim - Interface.bsa` contiene las 30 tablas EN/ES de `skyrim`, `update`, `dawnguard`, `hearthfires` y `dragonborn` (`.strings`, `.dlstrings`, `.ilstrings`), mas tablas de otros 7 idiomas.
- `_ResourcePack.bsa` y cada uno de los 74 BSA de CC (los que estan en `Data` y los de `E:\mo2\mods\Creation Club Content (AE)`) traen 27 tablas: su propio plugin en 9 idiomas × 3 extensiones, con english y spanish incluidos. Total escaneado: 76 BSAs con strings, todos BSA v105 sin comprimir.
- `skytr glossary-build --game "E:\game"` escanea todos los `*.bsa` de `Data` leyendo solo el directorio por rangos (no carga los BSA gigantes), empareja EN/ES por ID y deduplica: 72.525 pares (solo Interface) -> 73.966 con Data completo. Agregando `--bsa-dir "E:\mo2\mods\Creation Club Content (AE)"` suma las traducciones oficiales de los 74 CC: 78.031 pares en ~0,5 s.
- `skytr strings-extract --game "E:\game" --out <dir>` vuelca las 30 tablas EN/ES de Interface; con `--all` vuelca las 135.
- El historico `E:\projects\scripts\skyrim-glossary.json` y `build_glossary.py` siguen funcionando; el comando nuevo da el mismo glosario sin dependencias de Python ni extracciones previas.

### Strings junto al ESP (BSA con sufijos y tablas sueltas)

- `skytr strings-find <plugin.esp>` mira la carpeta del plugin, lista **todos** los `*.bsa` (sin importar el nombre: `MyMod.bsa`, `MyMod - Textures.bsa`, `MyMod - Strings.bsa`, etc.) y tambien una carpeta `strings\` suelta. El match es por contenido: dentro de `strings/` de cada BSA busca `<stem>_<lang>.<ext>` para el stem del plugin (case-insensitive). Reporta el flag `Localized` del TES4 (bit `0x80`), los BSAs escaneados, las tablas encontradas y cuantos pares EN->ES oficiales hay.
- BSA comprimidos (LZ4 frame, flag `0x4`): soportados tanto para listar el directorio (solo cabecera + tablas) como para extraer/decodificar entradas (`lz4.blood`). Formato confirmado: record.size = bytes almacenados (incluye un `u32` con el tamano original + frame LZ4); lectura por rangos (`open` + `read_exact_at`) para no cargar archivos de 1 GB.
- `skytr glossary-build --plugin <plugin.esp>` convierte esas tablas en glosario EN->ES (o se pasa el glosario resultante a `translate`).
- `skytr bsa-extract <archive.bsa> <folder/file> --out <path>` sirve para inspeccionar/extraer cualquier entrada, tambien de BSAs comprimidos.

### Plugins localizados (tablas de strings)

Un plugin con flag `Localized` (TES4 bit `0x80`) no guarda texto inline: sus campos de texto (FULL, DESC, CNAM, NAM1, DNAM, etc.) llevan un ID de 4 bytes y el texto vive en `strings/<stem>_<lang>.<ext>` (dentro de un BSA companion o suelto). Para esos plugins:

- `skytr extract` resuelve cada ID contra la tabla EN y emite la linea con una 8a columna `sid` (el ID); `patch` ignora esas lineas (el plugin no se parchea inline: mantiene sus IDs de 4 bytes).
- `skytr strings-translate <plugin.esp> --out <dir>` recorre el pipeline completo sobre las filas de la tabla EN:
  1. si existe la tabla ES oficial del juego junto al plugin, cada ID con traduccion oficial se prellena con `status=official` (no gasta modelos);
  2. el resto pasa por glosario -> filtro d1 -> LLM (mismas reglas que el texto inline);
  3. escribe tablas completas `<stem>_<lang>.<ext>` (una por extension EN encontrada): cada entrada EN presente en la tabla de origen; las traducidas usan su target y todo lo demas (keep/skip/code/no traducidas/ids no referenciados) cae al EN de origen, asi la tabla nunca queda con strings vacios.
- Solo se traducen los IDs que el plugin referencia realmente (`record_string_ids`); la tabla de salida incluye todas las entradas EN (las no referenciados con fallback EN), para que el archivo sea autocompleto.
- Tambien acepta una **carpeta** con tablas `<stem>_english.<ext>` (por ejemplo volcadas con `strings-extract`): traduce todas las entradas de cada stem.
- Las tablas de salida son archivos sueltos con el formato oficial (mismo layout que las del juego, verificado byte-a-byte contra `Skyrim - Interface.bsa`): se colocan como mod propio en `E:\mo2\mods\<MiTraduccion>\strings\` con prioridad sobre el mod original. La precedencia de archivos sueltos sobre BSAs es estandar en los juegos Bethesda; conviene verificarlo in-game con el mod concreto.

Limitaciones conocidas:
- `patch` (texto inline) no aplica a plugins localizados: sus campos guardan IDs de 4 bytes; para esos se usa `strings-translate` (tablas de salida completas, plugin intacto). `extract` si resuelve los IDs a texto EN para revisar/contar (columna `sid`).
- `strings-translate` escribe tablas sueltas; si el mod distribuye sus strings dentro de un BSA, la tabla suelta gana por precedencia estandar de assets, pero la prioridad MO2 hay que configurarla a mano.
- `strings-extract` asume que el BSA tiene nombres de carpeta/archivo incluidos (flag `0x1`/`0x2`).

## Pruebas

```powershell
blood check
blood test            # 130 tests nativos (lines, esp, chunk, glossary, pex, audit, bridge, bsa, lz4, strings, decide, protect, strans, http, engines, chat, asr, tinyasr, tts, dub)
```

Los tests usan bytes sinteticos (BSA v105 normal y comprimido LZ4, tablas .strings/.dlstrings, FUZ/XWM, `engines.json`, MemFs para el scan de audio) y no requieren puentes ni plugins reales. Las pruebas manuales de integracion se hicieron contra USSEP 4.4.0 (19.255 campos, TSV de 7 columnas intacto), `Skyrim.esm` y `Update.esm` (localizados: extraccion con `sid` + `strings-translate` end-to-end con 0 discrepancias de formato), `Skyrim - Interface.bsa`, `Skyrim - Meshes0.bsa` (NIF comprimido extraido OK), `_ResourcePack.bsa` + 74 BSAs de CC, un BSA de companion con sufijo y comprimido, el puente `:11435` (traduccion en vivo) y d1-2B `:8084`. El modulo de dubbing se verifico con herramientas reales sin usar la GPU: inventario sobre el pack ES de USSEP (5204 archivos, 98.2% mapeados con texto), FUZ reales decodificados con ffmpeg, pipeline `dub run` completo (inventario -> alineacion con ASR echo -> traduccion en vivo del puente -> voz con referencia y `atempo` -> empaquetado con `xWMAEncode.exe` + roundtrip de decodificacion) y resume sin repetir trabajo.

## Empaquetar / distribuir

No hay binario versionado en el repo: se compila con `blood build` (arriba). Para compartir el proyecto alcanza con la carpeta `BloodSkyTranslate`; `blood` + LLVM son herramientas de `C:\dev` y `C:\Program Files\LLVM`.

## Relacion con el pipeline Python (EET)

- El glosario oficial es el mismo; ahora se puede generar directo del juego. El puente LLM es el mismo `basalt-ollama-bridge.py` (`:11435`) sobre Basalt (`:8081`).
- Diferencias: aca no se usa EET ni XML intermedios; el parcheo es binario directo sobre el ESP, la verificacion compara subrecords por (firma, FormID, tipo, ocurrencia) y el modelo de decisiones filtra lineas antes de gastar tiempo de LLM. La base validada (`promote` + `validated.tsv`) replica el feedback loop de la BDD de EET: las lineas resueltas se acumulan y futuras corridas las reusan sin modelos.
- Pendiente para futuras versiones: traduccion en paralelo (hoy secuencial), traduccion de scripts `.pex` (tablas de strings de Papyrus, reusando la lista de funciones protegidas), BSA de voz en el inventario de dubbing (v1 lee archivos sueltos bajo `sound\voice\`) y `.lip` (v1 empaqueta con `lipSize=0`).
