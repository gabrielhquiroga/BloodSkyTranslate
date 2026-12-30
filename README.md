# BloodSkyTranslate (`skytr`)

Herramienta de linea de comandos para traducir mods de Skyrim SE/Anniversary (ESP/ESM/ESL) del ingles al espanol: extrae los textos, los traduce con glosario oficial + modelo de decisiones + LLM local, parchea el plugin sin pasar por EET y verifica que la estructura quede intacta.

Escrita en **Blood** (`anomalyco/blood`, probada con v0.0.28). Reemplaza al camino Python/EET para el parcheo de ESP; los scripts viejos de `E:\projects\scripts\` (`patch_esp_text.py`, `verify_esp_translation.py`, `translate_es_llm.py`, `basalt-ollama-bridge.py`) quedan como referencia y para flujos historicos.

## Estado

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
| `glossary.blood` | Conversion del JSON historico (`skyrim-glossary.json`) a TSV deduplicado y lookup insensible a mayusculas/espacios. |
| `decide.blood` | Cliente del modelo de decisiones d1-2B (`/v1/systemone`): pregunta `action` (translate / keep / identifier / already_spanish / gibberish) y `kind` (dialogue / interface / name / book / identifier / none). |
| `chunk.blood` | Chunking lossless (corta por linea/fin de oracion, y por tags/palabras si un atomo excede el limite) + QA: tags `<...>`, `[pagebreak]`, llaves, placeholders `%s/%d/%.1f`, cantidad de lineas, ratio de longitud, `U+FFFD`, y recorte de `</p>` de mas. |
| `bridge.blood` | Cliente HTTP generico (`curl.exe`) + cliente del puente Ollama-compatible (`POST /api/chat`); prompts `QUERY`/`QUERY_HTML` estrictos estilo EET: tool `buscar_termino`, etiquetas/marcadores intactos en orden y cantidad, misma cantidad de lineas, sin puntuacion/comillas/espacios extra, solo la traduccion. |
| `pipeline.blood` | Traduce cada linea `todo`: filtro de codigo protegido (`code`) -> glosario exacto -> filtro d1 -> LLM con chunking, QA y hasta 3 reintentos por chunk. Guarda progreso cada 25 lineas y al final. |
| `main.blood` | CLI (`skytr`). |

## Pipeline de traduccion

Para cada linea con `status=todo`:

0. **Filtro de codigo protegido** (`protect.blood`): si la linea esta compuesta solo por palabras protegidas (keywords de Papyrus, funciones nativas tipo `setav`/`playgamebark` de la lista EET `TB_FonctionsSkyrim`), numeros, identificadores (`algo.setav`, `mi_var`, `skyrim.esm`) o marcadores de descompilador (`::x`), queda `status=code` con `target` vacio y no llama a ningun modelo. Los comentarios (`; ...`) se ignoran; una sola palabra comun ("Start", "None") pasa al modelo de decisiones, que es mas seguro para prose.
1. **Glosario exacto** (case/space insensitive): `status=glossary`, `target=es`. No llama a ningun modelo.
2. **Modelo de decisiones d1-2B** (solo lineas de hasta 400 bytes): si la accion no es `translate` y la confianza >= `--d1-min-conf` (default `0.55`):
   - `keep` (nombre propio de persona/criatura) -> `status=keep`
   - `identifier` o `gibberish` -> `status=skip`
   - `already_spanish` -> `status=already_es`
   
   Estas lineas quedan con `target` vacio y el parche las deja intactas. Si la accion es `translate` o la confianza es baja, la linea sigue al LLM. Si el servidor d1 no responde, se avisa una vez y se continua sin pre-filtro.
3. **LLM** (puente Ollama `:11435` -> Basalt `:8081`, modelo `qwen4-basalt`): chunking + QA + reintentos -> `status=llm`.

`status` posibles: `todo`, `glossary`, `code`, `keep`, `skip`, `already_es`, `llm` (mas `official` en `strings-translate`, para entradas prefilladas con la traducccion ES oficial del juego). El comando `patch` ignora cualquier linea sin `target` o con `target == source`.

`--no-llm` corre solo los pasos 1-2 (glosario + filtro d1) y deja el resto en `todo`; una segunda corrida sin `--no-llm` manda al LLM unicamente lo que queda pendiente.

### Levantar los modelos locales (opcional)

- **Puente + Basalt**: `basalt` en `:8081` y `basalt-ollama-bridge.py` en `:11435` (ya en el arranque de la PC).
- **Modelo de decisiones d1-2B** (no se levanta solo):

```powershell
C:\dev\llama.cpp\llama-server.exe -m C:\dev\cache\models\d1-2b-gguf\d1-2B-Q8_0.gguf `
  -c 8192 -ngl 99 -t 6 --host 127.0.0.1 --port 8084
```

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
                [--lang spanish] [--glossary g.tsv] [--tsv progress.tsv] [--bridge URL] [--model NAME]
                [--limit N] [--no-llm] [--max-chunk N] [--d1 URL] [--d1-min-conf 0.55] [--no-d1]
skytr bsa-extract <archive.bsa> <folder/file> --out <path>    # extrae un archivo (BSA comprimido LZ4 incluido)
skytr glossary <glossary.tsv> <term> [--limit N]
skytr translate --lines <lines.tsv> [-o out.tsv] [--glossary glossary.tsv] [--bridge URL]
                [--model NAME] [--limit N] [--no-llm] [--max-chunk N]
                [--d1 URL] [--d1-min-conf 0.55] [--no-d1]
skytr patch --original <orig.esp> --lines <l.tsv> --output <out.esp> [--fix-punct]
skytr verify --original <a.esp> --translated <b.esp> [--show N]
skytr bridge-test ["texto"] [--bridge URL] [--model M]   # diagnostico del puente LLM
skytr d1-test ["texto"] [--d1 URL]                       # diagnostico del modelo de decisiones
```

Defaults: `--bridge http://127.0.0.1:11435/api/chat`, `--model qwen4-basalt`, `--max-chunk 1500`, `--limit 0` (sin limite), `--d1 http://127.0.0.1:8084/v1/systemone`, `--d1-min-conf 0.55`, `--lang spanish`. `--limit` cuenta lineas procesadas; `--no-d1` desactiva el pre-filtro. En `strings-translate`, `--tsv` recibe el progreso (si se omite, un scratch en `%TEMP%`); con un plugin localizado solo se traducen los IDs que el plugin referencia realmente (la tabla de salida incluye todas las entradas EN).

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

# fase 1: glosario + filtro d1 (rapido); deja en todo lo que necesita LLM
& $x translate --lines "$t\lines.tsv" --glossary "$t\glossary.tsv" --no-llm
& $x stats "$t\lines.tsv"

# fase 2: solo lo pendiente va al LLM (puede limitarse con --limit)
& $x translate --lines "$t\lines.tsv" -o "$t\lines_es.tsv" --glossary "$t\glossary.tsv" --limit 300

& $x patch --original "E:\mo2\mods\MiMod\MiMod.esp" --lines "$t\lines_es.tsv" --output "$t\MiMod_es.esp" --fix-punct
& $x verify --original "E:\mo2\mods\MiMod\MiMod.esp" --translated "$t\MiMod_es.esp" --show 10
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
blood test            # 36 tests nativos (lines, esp, chunk, glossary, bridge, bsa, lz4, strings, decide, protect, strans)
```

Los tests usan bytes sinteticos (BSA v105 normal y comprimido LZ4, tablas .strings/.dlstrings) y no requieren el puente ni plugins reales. Las pruebas manuales de integracion se hicieron contra USSEP 4.4.0 (19.255 campos, TSV de 7 columnas intacto), `Skyrim.esm` y `Update.esm` (localizados: extraccion con `sid` + `strings-translate` end-to-end con 0 discrepancias de formato), `Skyrim - Interface.bsa`, `Skyrim - Meshes0.bsa` (NIF comprimido extraido OK), `_ResourcePack.bsa` + 74 BSAs de CC, un BSA de companion con sufijo y comprimido, el puente `:11435` (traduccion en vivo) y d1-2B `:8084`.

## Empaquetar / distribuir

No hay binario versionado en el repo: se compila con `blood build` (arriba). Para compartir el proyecto alcanza con la carpeta `BloodSkyTranslate`; `blood` + LLVM son herramientas de `C:\dev` y `C:\Program Files\LLVM`.

## Relacion con el pipeline Python (EET)

- El glosario oficial es el mismo; ahora se puede generar directo del juego. El puente LLM es el mismo `basalt-ollama-bridge.py` (`:11435`) sobre Basalt (`:8081`).
- Diferencias: aca no se usa EET ni XML intermedios; el parcheo es binario directo sobre el ESP, la verificacion compara subrecords por (firma, FormID, tipo, ocurrencia) y el modelo de decisiones filtra lineas antes de gastar tiempo de LLM.
- Pendiente para futuras versiones: traduccion en paralelo (hoy secuencial), traduccion de scripts `.pex` (tablas de strings de Papyrus, reusando la lista de funciones protegidas) y fuz/audio (siguen por el flujo EET/Python).
