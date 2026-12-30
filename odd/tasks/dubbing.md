# ODD — Módulo de dubbing + capa de motores (BloodSkyTranslate)

Objetivo: sumar a BloodSkyTranslate (`skytr`) un módulo de dubbing (sólo mods con audio propio) y una capa de motores en Blood que permita elegir chat / decide / ASR / TTS / clonación por perfil (`engines.json`), cubriendo todos los adapters acordados (Tier 1, 2 y 3 "opcionales").
Rama: `feat/dubbing` · Delivery: `ask-on-risk` · Test runner: `blood check` + `blood test` (`$env:BLOOD_DB='C:\dev\cache\blood-db-skytr'`, Blood en `C:\dev\blood\bin`).

Supuestos del diseño (asunciones, no requisitos nuevos de negocio):
- A1: `url` en un perfil es la URL base del servidor (`https://api.openai.com/v1`, `https://api.anthropic.com`, `http://127.0.0.1:11435`); el adapter agrega la ruta del endpoint. Si la URL ya termina en esa ruta, no se duplica.
- A2: sin `engines.json` y sin flags nuevos el comportamiento es idéntico a v0.4.0 (mismos defaults y `--bridge`/`--model`/`--d1` siguen andando).
- A3: no se distribuyen pesos ni binarios de modelos: los motores locales se invocan por comando configurado por el usuario; los remotos por URL + key en variable de entorno.
- A4: el inventario v1 lee archivos de voz sueltos bajo `sound\voice\` (BSA de voz queda para después).
- A5: `.lip` queda fuera de v1 (FUZ con `lipSize=0`); es opción posterior.

## Specs

### S1 — Perfiles de motores (`engines.json`)

Origen: "cualquiera pueda elegir que usar", "muchos van a preferir usas apis de terceros con protocolos estandar", "Hagamos todo eso incluso lo opcional".

- Fuente de configuración: `--engines <path>` (flag de valor) o, si se omite, `engines.json` en el cwd si existe; si no existe, rigen los defaults internos.
- Archivo JSON con dos claves: `engines` (array de perfiles) y `defaults` (objeto capability→nombre de perfil):
  ```json
  {
    "engines": [
      { "name": "ollama", "adapter": "ollama_chat", "url": "http://127.0.0.1:11435", "model": "qwen4-basalt" },
      { "name": "d1", "adapter": "systemone_decide", "url": "http://127.0.0.1:8084" },
      { "name": "openai", "adapter": "openai_chat", "url": "https://api.openai.com/v1", "model": "gpt-4.1-mini", "api_key_env": "OPENAI_API_KEY" }
    ],
    "defaults": { "chat": "ollama", "decide": "d1" }
  }
  ```
  Campos de perfil: `name` (único), `adapter` (obligatorio), `url`, `model`, `api_key_env`, `voice`, `command`, `args` (array de strings). Campos desconocidos se ignoran.
- El `adapter` define la capability: chat (`ollama_chat`, `openai_chat`, `anthropic_chat`), decide (`systemone_decide` o cualquier chat), asr (`openai_asr`, `whisper_local`, `elevenlabs_asr`, `deepgram_asr`), tts (`openai_tts`, `elevenlabs_tts`, `cartesia_tts`, `tts_process`), clone (`elevenlabs_clone`).
- Seguridad: el archivo nunca guarda la key, sólo el **nombre** de la variable de entorno (`api_key_env`). Si la variable falta o está vacía, el adapter devuelve "sin motor" y el llamador avisa una vez y sigue (mismo patrón que hoy con d1).
- Resolución para una capability: flag CLI (`--chat`, `--decide`, `--asr`, `--tts`, `--clone`) > `defaults.<cap>` > default interno. Los flags legacy (`--bridge`, `--model`, `--d1`) son override directo y mandan sobre los defaults/perfiles; `--bridge`/`--model` equivalen a un `ollama_chat` inline.
- Defaults internos = comportamiento v0.4.0: chat `ollama_chat` en `http://127.0.0.1:11435` modelo `qwen4-basalt` (endpoint `/api/chat`); decide `systemone_decide` en `http://127.0.0.1:8084` (endpoint `/v1/systemone`).
- Comandos nuevos: `skytr engines list` (muestra perfiles, adapter, defaults; nunca muestra keys) y `skytr engines test <name>` (llamada mínima: chat manda un texto corto; decide clasifica "Start"; errores legibles sin stacktrace).
- Se publica `engines.example.json` en la raíz con perfiles de ejemplo para todas las capabilities.
- Aceptación: con `engines.json` ausente, `translate`/`strings-translate` dan el mismo resultado que v0.4.0; con un perfil `openai_chat` bien configurado, el mismo pipeline funciona cambiando sólo el archivo y la env var.
- Checks: tests unitarios de parseo de config, resolución (flag > default > interno) y dispatch; prueba CLI manual documentada.

### S2 — Transporte HTTP (`http.blood`)

- Todo HTTP sale por `curl.exe` vía `std.sys.Process` (hoy ya se usa en `bridge.blood`), sin dependencias nuevas.
- El transporte base (`http_post_json`) se extrae de `bridge.blood` a un módulo `http.blood` reusable.
- Variantes necesarias:
  - POST JSON con headers extra; el armado de headers va en un archivo de config de curl (`-K`, `header = "..."`) en `%TEMP%`, para que la API key **no** aparezca en argv; el archivo se borra después.
  - POST multipart (`-F`) para ASR/clonación.
  - Upload binario (`--data-binary @archivo` + `Content-Type`).
  - Descarga binaria (`-o archivo`) para TTS.
- `-s -S -m <timeout>`; retorno `Option` (None si curl falla o sale != 0), stderr capturado para diagnóstico.
- Aceptación/checks: helpers puros (escape de valores para `-K`, armado de URL con/sin ruta de endpoint, extracción de campos JSON de respuestas) con tests de `blood test`; integración real contra endpoints locales/manual documentada.

### S3 — Adapters de chat + integración al pipeline (`skytr translate` / `strings-translate`)

- `ollama_chat`: `POST {url}/api/chat`, body `{"model", "messages":[{"role":"user","content":prompt}], "stream":false, "options":{"temperature":0.1}}`, respuesta `message.content` (comportamiento actual).
- `openai_chat`: `POST {url}/chat/completions`, body `{"model", "messages":[{"role":"user","content":prompt}], "temperature":0.1}`, auth `Authorization: Bearer $KEY`, respuesta `choices[0].message.content`. Cubre OpenAI, Groq, OpenRouter, Together, DeepInfra, vLLM, llama.cpp-server, Ollama en modo compat.
- `anthropic_chat`: `POST {url}/v1/messages`, headers `x-api-key: $KEY` y `anthropic-version: 2023-06-01`, body `{"model", "max_tokens":4096, "messages":[{"role":"user","content":prompt}]}`, respuesta `content[0].text`.
- Los prompts de traducción (`QUERY`/`QUERY_HTML` de `bridge.blood`) y toda la QA/chunking no cambian: el adapter sólo cambia transporte/body/parse.
- El pipeline usa el engine de chat resuelto (flag `--chat`, default del config, o interno) para cada chunk; `translate_chunk`/`translate_text`/`translate_lines` pasan a recibir la descripción del engine en vez de `bridge_url+model`.
- Aceptación: traducción de una línea con `openai_chat`/`ollama_chat` mockeado (parse) y con servidor real local; sin config, igual que v0.4.0.
- Checks: tests unitarios de request/response por adapter; CLI `--chat` documentado en usage/README.

### S4 — Adapters de decisión (pre-filtro d1 y fallback LLM)

- `systemone_decide`: cliente actual de `/v1/systemone` (mismas preguntas `action`/`kind`, mismo parseo).
- Cualquier adapter de chat puede usarse como engine de `decide` (p. ej. alguien sin d1 usa OpenAI/Groq/local): prompt de clasificación con las mismas 5 acciones (`translate`, `keep`, `identifier`, `already_spanish`, `gibberish`) y los mismos kinds, pidiendo un único objeto JSON `{"action":"...","kind":"...","confidence":0.0}`; parseo tolerante (primer `{...}`); si falla o la confianza es baja se aplica la misma regla de siempre (sólo saltea con acción != translate y confianza >= `--d1-min-conf`).
- CLI: `--decide <profile>` elige el engine; `--no-d1` sigue desactivando el pre-filtro; `--d1 <url>` sigue siendo override directo al endpoint systemone.
- Si el engine de decisión no responde: warning única y continúa sin pre-filtro (comportamiento actual).
- Checks: tests de prompt/clasificación JSON y de parseo; integración con d1 local o un chat local.

### S5 — Adapters de ASR + `skytr asr`

- Comando: `skytr asr <audio> [--asr <name>] [--lang es] [-o out.txt]` → imprime (o guarda) el texto transcripto; exit != 0 y mensaje claro si falla o falta engine.
- Entrada: archivo de audio (wav/mp3/…); el decode `.fuz`→wav es etapa del dubbing (S8).
- Adapters:
  - `openai_asr`: `POST {url}/audio/transcriptions`, multipart `file=@<audio>`, `model=<model>`, `language=<lang>` (si no es auto), `response_format=json`; auth Bearer; parsea `.text`. Sirve para OpenAI (`gpt-transcribe`, `whisper-large-v3-turbo` etc.) y Groq (mismo shape).
  - `whisper_local`: proceso con `command` + `args` template; placeholders `{input}`, `{output}`, `{lang}`, `{model}`. Si `args` incluye `{output}`, lee el texto de ese archivo; si no, usa stdout. (Encaja con `transcribir.py` del skill `transcribir-media` o con cualquier CLI Whisper local.)
  - `elevenlabs_asr`: `POST {url}/v1/speech-to-text`, multipart `file`, `model_id=<model>`; header `xi-api-key: $KEY`; parsea `.text`.
  - `deepgram_asr`: `POST {url}/v1/listen?model=<model>&language=<lang>` con audio crudo (`--data-binary`, `Content-Type: audio/wav`), header `Authorization: Token $KEY`; parsea `results.channels[0].alternatives[0].transcript`.
- Aceptación/checks: tests de builders/parseo por adapter; `skytr asr` con `whisper_local` sobre un wav corto de prueba (manual/CLI).

### S6 — Adapters de TTS y clonación + `skytr tts` / `skytr clone`

- `skytr tts --text <t> --out <file> [--tts name] [--voice v] [--ref <audio>] [--lang es]` → escribe audio (formato del engine; la normalización a wav 44.1k/16-bit/1ch para empaquetar es etapa del dubbing).
- `skytr clone --ref <audio> [--name n] [--clone name]` → clonación comercial (devuelve `voice_id` imprimible para usar como `voice` en un perfil TTS).
- Adapters:
  - `openai_tts`: `POST {url}/audio/speech`, body `{"model", "input": text, "voice": voice, "response_format": "wav"}`, auth Bearer; respuesta binaria → archivo.
  - `elevenlabs_tts`: `POST {url}/v1/text-to-speech/<voice_id>`, header `xi-api-key: $KEY`, body `{"text", "model_id"}`; salida binaria a archivo (`--out`/`-o`).
  - `cartesia_tts`: `POST {url}/tts/bytes`, headers `X-API-Key: $KEY` y `Cartesia-Version: 2024-10-01` (o el vigente), body `{"model_id", "transcript", "voice":{"mode":"id","id":voice}, "output_format":{"container":"wav","encoding":"pcm_s16le","sample_rate":44100}}`; salida binaria.
  - `tts_process`: motor local/clon por proceso (`command` + `args` template); placeholders `{text}`, `{out}`, `{ref}` (clip de referencia de voz, opcional), `{model}`, `{lang}`. Cubre Qwen3-TTS Base (3 s de referencia), CosyVoice 3 y VoxCPM2 mediante un wrapper/CLI configurado por el usuario; sin pesos embebidos.
  - `elevenlabs_clone`: `POST {url}/v1/voices/add`, multipart `name` + `files=@<ref>`, header `xi-api-key`; parsea `voice_id`.
- Aceptación/checks: tests de builders/parseo por adapter; `skytr tts` con engine local o mock; documentado que algún motor local con `--ref` permite clonar la voz ES.

### S7 — Inventario de audio (`skytr dub inventory`)

Origen: "Esto solo aplica para los mods que tienen audios".

- Comando: `skytr dub inventory <mod-dir|plugin.esp> [--game <Data dir>] [--es-voices <dir>] [--out inv.tsv]`.
- Si el mod no trae audio (`<mod-dir>/sound/voice/` ausente o sin `.fuz`/`.xwm`): imprime `no audio: dubbing not applicable` y sale 0 (no es error).
- Escaneo: `<mod-dir>/sound/voice/<plugin-dir>/<voice-type>/*.{fuz,xwm}` (archivos sueltos).
- Nombre de archivo (convención verificada en USSEP/Voces y documentación de Skyrim): `<quest>_<topic>_<8hex FormID>_<n>.(fuz|xwm)`; `n` es el índice 1-based de la respuesta dentro del `INFO`; `8hex` es el FormID exportado por el plugin que define el `INFO` (sus propios registros con índice `00`, los de un master con el índice del master en el byte alto).
- Resolución a `INFO`: parsear el plugin del directorio `<plugin-dir>` (o `<mod-dir>/<plugin>`) y sus masters (`TES4` `MAST`, ubicados en `--game\Data` o junto al mod); matchear por **low 24 bits** para registros propios/del mismo rango y por índice de master en el byte alto; `voice_type` = nombre de la carpeta.
- Texto de la respuesta = `NAM1` de la respuesta N (las `NAM1` van en orden, 1..n). Si no hay texto o no hay archivo, la celda queda vacía ("audio sin sonido queda vacío").
- Salida TSV: `plugin`, `voice_type`, `fid` (8 hex lowercase), `resp`, `text`, `audio`, `es`.
  - `es` con `--es-voices <dir>`: `yes`/`no` según exista el archivo equivalente (mismo plugin-dir, voice type y nombre; case-insensitive) en el pack de voces ES; sin la opción, columna vacía.
- Resumen a stdout: total de audios, mapeados a INFO, sin mapear, con/sin texto, por voice type, y cobertura ES si corresponde.
- Aceptación: sobre `E:\mo2\mods\USSEP - Spanish (Voces)` + USSEP.esp se mapean los 67 `.fuz` del plugin (y los de `skyrim.esm`/DLC si se resuelven masters con `--game`); el caso sin audio informa no aplicable.
- Checks: tests unitarios de parseo de nombre (incluye `quest_topic_fid_n` y `topic__fid_n`), low24, selección de respuesta N y lookup de cobertura ES; integración manual con USSEP.

### S8 — Etapas del pipeline de dubbing (`skytr dub <stage>`)

Origen: "La idea es... Whisper... mapeo... identificar el NPC... voz original en español... clonar", "La pipeline de dubbing es parte del traductor, es un modulo", "Debe estar en BLOOD de ser posible".

Etapas con artefacto durable por etapa y reanudables (omiten lo ya hecho; nunca tocan el juego vanilla):
- `skytr dub decode <wav-out-dir>`: extrae `.xwm` del `.fuz` (FUZE: magic `FUZE` + u32 ver + u32 lipSize + lip + xwm) y decodifica XWM→WAV (16-bit PCM mono 44.1 kHz) vía el decodificador externo configurado; deja wavs listos para ASR y medición.
- `skytr dub align`: transcribe cada wav con el engine ASR (S5), coteja contra el texto del `INFO` y reporta (match / mismatch / vacío), escribiendo el estado por línea.
- `skytr dub voice`: elige referencia ES por voice type (`--es-voices` o el clip original ES si existe), sintetiza la traducción con el engine TTS/clon (S6) usando `--ref`, y controla duración contra el original (duration factor del motor o `atempo` de ffmpeg, ±20% por defecto).
- `skytr dub package`: WAV→XWM→FUZ (AutoMod CLI `wav-to-xwm` + `create-fuz` o `xWMAEncode.exe` + cabecera FUZE en Blood), carcasa `sound/voice/<plugin>/<voicetype>/<name>.fuz` lista como mod MO2; `lipSize=0` en v1 (`.lip` opcional después).
- `skytr dub run`: orquesta inventario → decode → align → translate (snake + restricción de duración) → voice → package, saltando líneas ya cubiertas por audio ES oficial.
- Aceptación: cada etapa deja un artefacto en `<out-dir>` y se puede retomar; `dub run` no re-procesa lo completo.

### S9 — Compatibilidad, docs y repo compartible

- Sin config ni flags nuevos: comportamiento idéntico a v0.4.0 (regresión).
- `skytr` usage + README del repo actualizados: sección "Motores" (`engines.json`, adapters, ejemplos de perfiles por capability, variables de entorno) y sección "Dubbing" (comandos y etapas).
- `engines.example.json` en la raíz.
- Todo el código nuevo en Blood; dependencias externas sólo por proceso configurado (curl, ffmpeg, scripts de usuario).
- Checks: `blood check` + `blood test` en verde; verificación manual CLI documentada.

## Tasks

- T1 — S2 — route: inline — status: done — `http.blood`: transporte (extraer `http_post_json` de `bridge.blood`, headers con `-K` temporal, multipart, binario) + tests. Commits: f024df3
- T2 — S1 — route: inline — status: done — `engines.blood`: parseo `engines.json`, resolución flag > default > interno, defaults internos, `engines.example.json`. Commits: 0f1c1b3
- T3 — S3 + S1 — route: inline — status: done — chat adapters (`ollama_chat` existente, `openai_chat`, `anthropic_chat`) + integración pipeline (`--chat`). Commits: 7f1f311
- T4 — S4 — route: inline — status: done — decide adapters (`systemone_decide`, chat-como-decide) + `--decide` + integración pipeline. Commits: 9fa340e
- T5 — S5 — route: inline — status: done — ASR adapters (`openai_asr`, `whisper_local`, `elevenlabs_asr`, `deepgram_asr`) + `skytr asr`. Commits: d4fd5a0
- T6 — S6 — route: inline — status: done — TTS/clone adapters (`openai_tts`, `elevenlabs_tts`, `cartesia_tts`, `tts_process`, `elevenlabs_clone`) + `skytr tts` / `skytr clone`. Commits: d49aea9
- T7 — S7 — route: inline — status: done — `skytr dub inventory` (parseo de nombre, resolución INFO low24/masters, TSV, cobertura ES, resumen). Commits: 19897f4
- T8 — S8 — route: inline — status: done — `skytr dub decode` (FUZ→XWM→WAV). Commits: 0b3f32d
- T9 — S8 — route: inline — status: done — `skytr dub align` (ASR + cotejo con INFO). Commits: 9e4818b
- T10 — S8 — route: inline — status: todo — `skytr dub voice` (referencia ES + clon/TTS + control de duración). Commits: —
- T11 — S8 — route: inline — status: todo — `skytr dub package` + `skytr dub run` (WAV→XWM→FUZ, salida mod MO2). Commits: —
- T12 — S9 — route: inline — status: todo — docs (README, usage), verificación final y regresión. Commits: —

Forecast de líneas: ~1.800–2.800 líneas authored (módulo de motores + inventory + dubbing + tests/docs). Heurística ODD, no un cap.

## Log

- L1 (2026-12-30, pedido que abre este ODD, usuario, textual):
  "Hagamos todo eso incluso lo opcional

Inicia un odd

Inicia un proyecto local en engram

Conviene mover esta session a la carpeta de blood

Continia"
- L2 (2026-12-30, contexto, usuario, textual):
  "Respecto a los motores de inferencia Qwen, LFM, whisper...etc como recomiendas implementar los o corregirlos en el repositorio para que cualquiera pueda elegir que usar? muchos van a preferir usas apis de terceros con protocolos estandar"
- L3 (2026-12-30, usuario, textual):
  "Identifica primero los protocolos más populares hay varios sistemas de voz también tts y cloning"
- L4 (2026-12-30, usuario, textual):
  "Esto solo aplica para los mods que tienen audios"
- L5 (2026-12-30, alcance previo, usuario, textual):
  "La idea es crear un repositorio para traductor, podemos llamarlo BloodSkyTranslate"
  "La pipeline de dubbing es parte del traductor, es un modulo"
  "Debe estar en BLOOD de ser posible"
- L6 (2026-12-30, usuario, textual):
  "Nah, usemos lo más prolijo la idea es luego compartir este repositorio con un skill y hacer todo lo más eficiente posible"
- L7 (2026-12-30, setup): repo renombrado a `E:\projects\apps\BloodSkyTranslate`, package `blood_sky_translate` v0.4.0, rama `feat/dubbing` creada; sesión movida al repo; Engram resolve el proyecto como `bloodskytranslate` (git_root).
- E1 (2026-12-30, evidencia, protocolos): el wire format de chat dominante es OpenAI Chat Completions (`POST /v1/chat/completions`) — adoptado nativo o por compat por OpenAI, Anthropic, Google, DeepSeek, Together, DeepInfra, OpenRouter, vLLM, Ollama, llama.cpp, SGLang, LocalAI, LM Studio; secundarios: Anthropic Messages y Ollama nativo. ASR: `POST /v1/audio/transcriptions` es el estándar (Groq lo expone compat OpenAI; Whisper Large V3 Turbo/V3 son los más usados por requests). TTS está fragmentado: ElevenLabs domina (share de búsqueda ~96%), luego Cartesia/Murf/Play.ht/Resemble/Polly/OpenAI; forma OpenAI `/v1/audio/speech` (sin clon) y forma ElevenLabs (clon, emulada por LocalAI). Clonación local con licencia distribuible: Qwen3-TTS (Apache-2.0), CosyVoice 3 (Apache-2.0), VoxCPM2 (Apache-2.0), ZONOS3-Mini (MIT/Apache); XTTS-v2 (CPML) y F5-TTS (CC-BY-NC) son no comerciales; Chatterbox retirado (ago-2026); IndexTTS-2.5 (licencia bilibili, control de duración/emoción) y comerciales ElevenLabs/Cartesia/Inworld/Fish Audio/MiniMax.
- E2 (2026-12-30, evidencia, inventario): en `USSEP.esp` los `VNAM` son de `RACE/ACTI/WEAP/PROJ/IMAD/AVIF/SCEN` (no `INFO`); el `INFO` no referencia el audio: la ruta se reconstruye por nombre `<plugin>\sound\voice\<plugin>\<voiceType>\<quest>_<topic>_<8hex>_<n>.fuz`. `USSEP - Spanish (Voces)` tiene 5.204 `.fuz`: 67 bajo el plugin `unofficial skyrim special edition patch.esp` (26 con `topic__fid_n`, 41 con `quest_topic_fid_n`) y el resto bajo `skyrim.esm`/`dawnguard.esm`/`dragonborn.esm`/`hearthfires.esm`. En USSEP los INFO propios tienen FormID con byte alto de índice de master variable (0,2,3,4,5,8,10): el match se hace por low 24 bits (`0x2f9a` está como low24); el FormID del archivo se exporta con el índice propio en `00` y el de masters según su posición. `INFO` no tiene un subrecord con voz; el `voice_type` sale de la carpeta (VTYP EDID en minúsculas).
- E3 (2026-12-30, evidencia, tooling): `std.json` en Blood ofrece `Cursor.new(bytes)` + `.field(k)?` / `.next_elem()?`, `decode<T:std.Json>`/`encode` con `@derive(std.Json)`, y `format_pretty`; no hay HTTP/HTTPS nativo → curl.exe. `whisper_local` puede usar `C:\dev\whisper\.venv\Scripts\python.exe` + `transcribir.py` (CLI: entradas posicionales, `--salida <dir>`, `--idioma`, `--motor`; escribe `.txt`/`.srt`). `ffmpeg` tiene `atempo`/`rubberband`. `E:\tools\eet\Tools\xWMAEncode.exe` y AutoMod CLI (`E:\game\tools\automod-cli.sh`: `audio wav-to-xwm`/`create-fuz`/`extract-fuz`) existen para el empaquetado.
- E4 (2026-12-30, evidencia, T1): `http.blood` creado (16 KB): helpers puros (`curl_k_escape`, `to_forward_slashes`, `join_url`, `build_k_file`, extractores JSON por protocolo: openai/anthropic/ollama/transcript/deepgram/voice_id), runners curl (`curl_run`, `write_k_file`, `http_post_json`, `http_post_json_h` con `-K`, `http_post_multipart`, `http_post_binary`, `http_post_file`), 10 tests nuevos. `bridge.blood`: `http_post_json` extraído, `bridge_chat` reusa `json_ollama_content`. Verificación: `blood check` ok, `blood test` 46/46 (36 cache + 10 nuevos), `blood build` ok. Lint: warnings `unwired_export` transitorios en http.blood (se cablean en T3/T5/T6); `empty_catch_swallow` en `remove_quiet` intencional (limpieza best-effort). Sintaxis: `let mut` no existe en Blood v0.0.28 → `let`. Skill `blood` instalada en `~/.config/opencode/skills/blood` desde `C:\dev\blood\share\blood\skill`.
- E5 (2026-12-30, evidencia, T2): `engines.blood` (~580 líneas con tests): structs `EngineProfile`/`EnginesConfig`/`LegacyOverrides`, `adapter_capability` + `profile_serves` (chat puede servir decide), parseo con validación de documento completo (`format_pretty` como gate: el Cursor es perezoso y no falla en JSON malformado sin claves conocidas), dedup de nombres (first-wins), campos desconocidos ignorados, resolución `legacy > flag > defaults.<cap> > interno` con capability gating, `load_engines_config`/`default_engines_path`/`format_engines_list`. `engines.example.json`: 13 perfiles (todas las capabilities) + defaults chat/decide. `main.blood`: flag `--engines`, `cmd_engines` (`engines list`; `test` queda para T3), usage, dispatch. Verificación: `blood check` ok, `blood test` 57/57, `blood build` ok; smoke CLI: sin config → defaults internos, ejemplo → 13 perfiles + defaults (nunca keys), inválido → warning + fallback (exit 0), subcomando desconocido → exit 1. Lint: solo `unwired_export` transitorio de `resolve_engine` (se cablea en T3). Gotchas de Blood: binding de `match` no admite métodos mut (bind `let x = binding`); `?` no aplica a `Option` en tests (usar `match`); `try` solo captura fallos raiseados con `?`/`fail`; `.Some(...)` como brazo de match exige tipo esperado anotado (`dot_call`); `std.text.from_utf8` (no `std.bytes.from_utf8`). RDD: `gentle-ai` no instalado en el entorno → assess de f024df3 y 0f1c1b3 no disponible (no se infiere tier).
- E6 (2026-12-30, evidencia, T3): `chat.blood` nuevo: `engine_api_key` (lee la env en cada llamada), `chat_engine_warning` (aviso único), `openai_chat_body`/`anthropic_chat_body`, `chat_adapter_call` (dispatch ollama/openai/anthropic; adapter desconocido → None sin red) + 5 tests. `bridge.blood`: `translation_prompt` extraído (QUERY/QUERY_HTML), `bridge_chat` lo reusa. `pipeline.blood` + `strans.blood`: `translate_chunk`/`translate_text`/`translate_lines`/`process_stem`/`strings_translate` reciben `EngineProfile` en vez de `bridge_url+model`. `main.blood`: flag `--chat` (VALUE_FLAGS 23), `resolve_chat_engine` (legacy > flag > defaults > interno + warning de key), `engines test <name>` para perfiles de chat. Verificación: `blood check` ok, `blood test` 62/62, `blood build` ok, lint sin warnings nuevos. Regresión A2 con bridge real (ollama :11435 UP): sin config `Hello there`→`Hola` (llm=1, exit 0); override legacy `--bridge <endpoint completo>` idéntico; `engines test ollama` → `ok: OK`; `--chat openai` sin key → warning única + failed=1 + exit 0; `--chat <inexistente>` → fallback al default interno. Gotchas Blood: los `test` no aceptan `needs` → `provide { std.sys.Host }` dentro del bloque; `.is_none()`/`.is_some()` en vez de match con ramas (lint `conditional_assert`); `return .Some(x)` (no `return x`); `Option` no lleva `?` en tests. RDD: `gentle-ai` no instalado → assess de 7f1f311 no disponible.
- E7 (2026-12-30, evidencia, T4): `decide.blood`: `decide_prompt` (mismas 5 acciones/kinds que d1, pide un único objeto JSON), `parse_chat_decision` (tolerante: primer `{` .. último `}`, confidence falta → 0.0 que nunca saltea), `decide_classify` (dispatch: `systemone_decide` → `join_url` + cliente d1 actual; cualquier chat adapter → prompt + `chat_adapter_call` + parseo) + 3 tests. `pipeline.blood`/`strans.blood`: `translate_lines`/`process_stem`/`strings_translate` reciben `decide_engine: EngineProfile` en vez de `d1_url`; `d1_active = use_d1`; engine no responde → warning única y sigue sin pre-filtro. `main.blood`: flag `--decide` (VALUE_FLAGS 24), `resolve_decide_engine` (legacy `--d1` > flag > defaults > interno), `engines test` para `systemone_decide` (clasifica "Start"). Verificación: `blood check` ok, `blood test` 65/65, `blood build` ok, lint sin warnings nuevos. Regresión CLI: d1 caído → warning única `decision engine 'internal-d1' unavailable` + llm=1 + exit 0 (igual v0.4.0); `--decide ollama` → chat-como-decide end-to-end (clasifica y traduce `Hello there`→`Hola`); `engines test d1` caído → error legible exit 1; `--no-d1` → sin warning. Gotcha: el escaneo de braces necesita asignar `start = i` (el test lo pescó: caso limpio pasaba, caso con prosa fallaba). RDD: `gentle-ai` no instalado → assess de 9fa340e no disponible.
- E8 (2026-12-30, evidencia, T5): `asr.blood` nuevo: `deepgram_listen_url` (query `?model=`/`&language=`, auto/empty omitidos), `template_arg` (placeholders `{input}/{output}/{lang}/{model}`), `openai_asr_fields`/`elevenlabs_asr_fields`, `asr_engine_warning` (command faltante en whisper_local, key unusable), `whisper_local_run` (`timeout_ns`, salida por archivo `{output}` o stdout, limpieza best-effort del temporal) y `asr_transcribe` (dispatch multipart openai/elevenlabs + binario deepgram; key por env) + 6 tests. `main.blood`: flag `--asr` (VALUE_FLAGS 25), `cmd_asr` (existe-el-archivo, resolución asr, warning única, stdout o `-o`) + usage + dispatch. `engines.blood`: `skip_utf8_bom` antes de parsear (PowerShell 5.1 `Set-Content -Encoding UTF8` y editores Windows agregan BOM EF BB BF y el parseo JSON lo rechazaba — pescó el smoke) + test. `engines.example.json`: whisper-local corregido a wrapper placeholder — `transcribir.py` escribe `<salida>/<stem>.txt` (no el archivo `{output}` exacto) y su stdout es ruido de estado; el contrato `{output}` = archivo que la herramienta escribe, wrapper documentar en T12. Verificación: `blood check` ok, `blood test` 71/71, `blood build` ok. Lint: 2 advisories en asr.blood (`swappable_str_params` en template_arg, `manual_for_else` en whisper_local_run — loop probado por tests) + `empty_catch_swallow` intencional (limpieza). Smoke CLI 5 caminos: sin args exit 1, archivo inexistente exit 1, sin engine exit 1, whisper_local vía wrapper `cmd.exe /c echo` → `transcripto-prueba` exit 0 (también validó BOM), openai-asr sin key → warning + exit 1. Regresión translate sin config intacta (`Hello there`→`Hola`). Gotchas: `moved_read_param` en builders de tuples/campos prestados (`.clone()`); en tests el template va primero en `template_arg`. RDD: `gentle-ai` no instalado → assess de d4fd5a0 no disponible.
- E9 (2026-12-30, evidencia, T6): `tts.blood` nuevo: `openai_tts_body`/`elevenlabs_tts_url`/`elevenlabs_tts_body`/`cartesia_tts_body` (formats wav/pcm 44.1k por spec), `tts_template_arg` + `tts_process_args` (placeholders `{text}/{out}/{ref}/{model}/{lang}`; entrada exacta `{ref}` se descarta sin clip), `tts_synthesize` (dispatch binario-a-archivo openai/elevenlabs/cartesia vía `http_post_file`; proceso vía `tts_process_run` con `timeout_ns`), `elevenlabs_clone_call` (multipart `name`+`files` + parse `voice_id`) y warnings de configuración. `main.blood`: flags `--tts/--clone/--voice/--ref` (VALUE_FLAGS 29), `cmd_tts` (voice efectivo = flag > perfil; verifica archivo de salida) y `cmd_clone` (imprime `voice_id`). `engines.blood`: helper `profile_voice`. 7 tests. Smoke CLI 6 caminos (sin VRAM, wrapper `cmd.exe`): sin engine exit 1, sin `--out` exit 1, wrapper echo → `written:` exit 0 (19 bytes), openai-tts sin key → warning + exit 1, clone sin ref exit 1, clone sin key → warning + exit 1. Bug pescado por smoke: el warning de voice usaba solo el flag CLI ignorando el voice del perfil (fix: voice efectivo). Gotchas Blood: match sobre campo de valor owned exige helper (`.None => .None` sin tipo esperado → `unsupported_type`); `for` sobre Vec temporal itera views (`push` necesita owned → índice + `get_cloned`); `needs` mínimo por función (lint `unused_needs`). Verificación: `blood check` ok, `blood test` 79/79, `blood build` ok. RDD: `gentle-ai` no instalado → assess de d49aea9 no disponible.
- Nota de proceso (decisión del usuario, 2026-12-30): "solo avisame cuando termines todo el ODD" — se trabaja de forma autónoma T7→T12 sin informes intermedios; mirror Engram se refresca al cierre (git + doc de feature ya son recuperables por tarea). Restricción del usuario: la VRAM del equipo está ocupada por modelos corriendo localmente — las pruebas NO cargan modelos (whisper/TTS locales se validan con unit tests y mocks por proceso; ffmpeg/AutoMod/xWMAEncode son CPU).
- Correcciones del usuario (2026-12-30, verbatim): "algo importante a considerar es que todo esp/esl/esm tiene dependencias que son necesarias leer en conjunto asi hace seedit" — implementado: cadena de dependencias vía subrecord MAST estilo xEdit (plugin propio primero, luego masters transitivos, cache global por ruta). "de hecho puedes usar las tools de REA en seedit" — se evaluó: para los hechos de formato bastó el parser del repo (validado con extract/patch/verify sobre estos mismos archivos) + dump de bytes reales; no hizo falta analizar el binario de xEdit. "recuerda que los skill de blood aca son muy importantes." — skill `blood` cargada antes de la implementación (ownership/views, `let mut` removido, `mut` en call sites, MemFs para tests).
- E10 (2026-12-30, evidencia, T7): Smoke inicial del inventario destapó la causa raíz: los masters SSE están **localizados** (TES4 flags 0x81) — sus NAM1 son string IDs de 4 bytes, no texto inline; el `info_map` primero decodificaba el ID crudo (la fila de `00014fa0` mostraba `"7\x18"` = bytes LE de sid 6199). Fix: `companion_en_ids` (esp.blood, reutiliza `plugin_is_localized` + `load_companion_en_ids`) + `info_map_texts` resuelve IDs vía la tabla EN companion (" " si falta). Hechos de formato verificados en bytes reales: tamaño de subrecord **u16** con extensión `XXXX` (>65535); header de record SSE = **24 bytes** (sig+dsize+flags+fid+8 ignorados por el parser; EDID real arranca en record+24); MAST de Dawnguard real = Skyrim.esm, Update.esm. Cadena xEdit: `plugin_masters` + `build_chain` (propio primero, transitivo, cycle-safe, parsea cada ruta una vez) + `resolve_chain` (exacto full-fid → low-24 dentro de cada paso). Scan acepta `.wav` y cuenta `skipped` (pack real: 1 duplicado `" (2).fuz"`). Tests 89/89 (+4): `plugin_masters`, `companion_en_ids` (plugin faltante), `info_map_texts` (IDs+inline), `resolve_chain` (low24 propio + exacto en master), `build_inventory` sintético completo sobre **MemFs** (scan→cadena→parse→resolución→texto). Smoke real (USSEP, solo lectura): total=5204 mapped=5190 unmapped=14 with_text=5112 (98.2%) skipped=1, 6.3s; textos reales verificados ("I knew I heard something!", "Nnnnyyaarrgghh!", línea del farmhouse de USSEP); cobertura ES: dir inexistente → es_no=5204, pack propio → es_yes=5204. Lint: código nuevo limpio (`empty_catch_swallow` ×3 en `companion_en_ids` y `cmd_dub_inventory` reestructurados a fallback explícito); findings preexistentes en otros archivos intactos (trabajo aparte). Risk: none — helpers aditivos en esp.blood (sin cambios en funciones existentes), dub.blood nuevo, flags aditivos `--es-voices`/`--plugin-esp`; comandos/parsers existentes sin cambios. RDD: `gentle-ai` no instalado → assess de 19897f4 no disponible (consistente con T1-T6).
- E11 (2026-12-30, evidencia, T8): Formato FUZ verificado en bytes reales (`dlc1dialog__00010dcd_1.fuz`): `FUZE` + u32 ver=1 + u32 lipSize=2824 + lip(2824) + xwm en offset 2836 (FourCC `XWMA`, RIFF). **ffmpeg decodifica xWMA nativamente** (PCM mono 44.1kHz 16-bit; solo CPU — dato de formato para T10). Implementación: `parse_fuz` (pura: magic/header truncado/lip fuera de EOF → None) + `xwm_to_wav` (ffmpeg vía capa de procesos con args escapados — sin shell, sin inyección; temp `<out>.xwm.tmp` junto a la salida, limpieza con `Fs.remove` — existe aunque `blood map` no la liste, probada vía `http.blood`). `skytr dub decode`: `--out` requerido, `--ffmpeg` opcional (default PATH), `.wav` pasa con mensaje. Tests 90/90 (+1 `parse_fuz`; el test pescó un conteo mío: 16≠15). Smoke real: fuz → wav 163918 bytes exit 0; xwm directo → mismo tamaño; wav passthrough exit 0; sin `--out` exit 1; magic inválido exit 1; sin restos `.tmp`. Gotchas Blood: variable local `out` shadoweaba la función `out()` (renombrada `out_wav`); `str + str` inválido (interpolar `"${a}.xwm.tmp"`); `Fs.lstat` devuelve `Stat` (sacar `.len`); `duplicate_definition` con `remove_quiet` de http.blood (resuelto usando `Fs.remove` directo). Lint: código nuevo limpio (`needless_clone` ×2 corregidos). Risk: none — etapa aditiva (`dub decode` + flag `--ffmpeg`), parseo de FUZ de solo lectura. RDD: `gentle-ai` no instalado → assess de 0b3f32d no disponible (consistente con T1-T7).
- E12 (2026-12-30, evidencia, T9): `skytr dub align <inv.tsv> --mod-dir <raíz del mod>` reutiliza `resolve_engine` (T2) + `asr_transcribe` (T5) + `parse_fuz`/`xwm_to_wav` (T8): por línea decodifica el audio (`.fuz`/`.xwm` vía temp compartido en `%TEMP%\skytr_align.wav`, borrado al final; `.wav` directo), transcribe con el motor ASR y compara con el texto del inventario. Estados: `skip` (sin texto), `empty` (ASR vacío), `ok` (iguales tras `normalize_for_compare`: minúsculas ASCII, fuera puntuación ASCII, espacios colapsados — sin plegado Unicode en v1), `mismatch`, `error`. Flags `--asr/--lang/--limit/--out/--ffmpeg`. Tests 94/94 (+4: normalize, align_status, roundtrip `parse_inv_line`, to_tsv+summary). Smoke con ASR echo-wrapper (`cmd.exe /c echo`, sin VRAM) contra archivo real del pack: ok=1 (eco coincide tras normalizar — comillas y CRLF los absorbe la normalización), mismatch=1, error=1 (audio faltante), `--limit 2` ✓, sin restos de temp. Diagnósticos del smoke: (1) la clave JSON de engines es `"engines"` (no `"profiles"` — error mío en el test); (2) `--mod-dir` es la raíz del mod igual que `dub inventory` — align une `sound\voice` internamente (los paths del TSV son relativos a esa raíz); (3) TSV escrito a mano con backslashes simples los come `unesc_field` — el inventario real escapa con `\\` y el roundtrip es correcto. Gotchas Blood: `parse_u64` falla (no devuelve Option) → try/catch; `read_text` también raising `Malformed`; `clone_in_loop` → mover campos de AlignRow (cada campo se usa una vez por iteración). Lint: código nuevo limpio. Risk: none — etapa aditiva (`dub align` + flag `--mod-dir`), reutiliza engines existentes, sin cambios en comandos previos. RDD: `gentle-ai` no instalado → assess de 9e4818b no disponible (consistente con T1-T8).
- Próximo paso: T10 (`skytr dub voice`).
