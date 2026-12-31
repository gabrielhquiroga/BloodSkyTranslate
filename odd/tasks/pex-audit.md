# ODD — Auditoria de scripts (.pex) para riesgo de traduccion

Objetivo: detectar referencias de texto en scripts compilados (.pex) que dependan de strings del ESP que la traduccion cambia, para saber si traducir un string puede romper una quest o evento. Nace tras la review de EET/REA (el script no se traduce; lo que puede romperse es una comparacion o busqueda por nombre contra un texto que el ESP traduce). Caso de testeo elegido por el usuario: USSEP (modifica 1746 scripts, su traduccion ES es un ESP de 23 MB).
Rama: `feat/dubbing` · Delivery: `ask-on-risk` · Test runner: `blood check` + `blood test` (`$env:BLOOD_DB='C:\dev\cache\blood-db-skytr'`, Blood en `C:\dev\blood\bin`).

## Specs

### S1 — Parser PEX (`pex.blood`)

- `pub fn parse_pex(data: [u8]) -> PexScript fails { std.Malformed }`: formato Papyrus compilado Skyrim SE (big-endian, version 3.x, game id 1):
  - header: u32 magic 0xFA57C0DE, u8 major, u8 minor, u16 game id, u64 compile time, wstring source, wstring user, wstring machine;
  - string table: u16 count + wstring[count] (wstring = u16 length + bytes);
  - debug info: u8 flag; si esta: u64 time, u16 count, por entrada 3 u16 indices + u8 kind + u16 lineCount + lineCount*u16;
  - user flags: u16 count + (u16, u8)[count];
  - objects: u16 count; por objeto: u16 name, u32 size, u16 parent, u16 doc, u32 user flags, u16 auto state, variables (name u16, type u16, flags u32, value), properties (name/type/doc u16, flags u32, flags u8; automatico -> u16 variable; si no, getter/setter = funcion sin nombre), states (u16 name, u16 count, por funcion u16 name + cuerpo);
  - funcion: return type u16, doc u16, user flags u32, flags u8, params (count u16 + 4*count), locals (idem), instructions (count u16);
  - valor: u8 kind (0 null, 1 identifier u16, 2 string literal u16, 3 int32, 4 float32, 5 bool);
  - opcodes 0x00..0x23 con operandos fijos (tabla `PEX_OP_FIXED`); variadic 23/24/25: un valor int con la cantidad de argumentos, luego esos valores.
- Salida: `PexScript { source, strings, literals }`; cada literal `PexLiteral { text, func, context }` donde `context` = nombre del opcode (`CmpEq`, `Return`, ...) o `CallMethod:<nombre>` / `CallParent:<nombre>` / `CallStatic:<clase>.<nombre>` para llamadas. Solo cuentan literales (kind 2); identificadores (kind 1) no.
- Tolerante a ficheros raros: magic/version/opcode/kind/truncamiento invalido -> `Malformed` (el llamador lo reporta y sigue).
- Checks: tests unitarios con bytes sinteticos (script minimo con `Return` de literal, `CmpEq` con literal y `CallMethod` con literal; magic invalido; truncado).

### S2 — Comando `skytr audit`

- `skytr audit --lines <lines.tsv> [--mod-dir <dir> | --plugin <esp>] [--all]`
- Fuentes de scripts: `<mod-dir>/**/*.pex` sueltos (recursivo) + todas las entradas `.pex` de cada `*.bsa` de `<mod-dir>` (descompresion con `bsa.blood`). `--plugin <esp>` sin `--mod-dir` usa la carpeta del plugin.
- Lineas a cruzar: por defecto las que el pipeline cambia (`target` no vacio y `target != source`); con `--all`, todas las lineas `source` (auditoria previa a traducir).
- Match: literal (trim + lowercase ASCII) == source (trim + lowercase ASCII), exacto.
- Reporte por hallazgo: script, funcion, contexto, literal, linea (`sig fid champ occ`, source -> target). Resumen: scripts, usos de literales, lineas cruzadas, matches. `RESULT: OK` (sin matches, exit 0) / `RESULT: CHECK` (con matches, exit 1).
- Limite conocido: la tabla de strings de PEX mezcla literales de codigo con identificadores; solo se reportan literales reales (kind 2), pero un literal puede coincidir con un texto del ESP por casualidad (p.ej. `Return('Whiterun')`, `GotoState('Blade')`, `playAnimation('Take')`): el contexto lo hace evidente y se descarta a mano. El audit no detecta dependencias indirectas (texto que un script lee via `GetName()` de un form y compara con otro form traducido, sin literal) ni scripts de masters.
- Checks: tests unitarios (carga de lineas, clave de match); prueba CLI manual sobre USSEP (1746 pex, 20 matches) y Alternate Start (159 pex).

### S3 — Docs

- `usage()` y README (seccion "Auditoria de scripts (.pex)"): que detecta, como leer el contexto, limites.

### S4 — Gate pre-traduccion (heuristica + d1 + fallback keep)

- Correr antes de traducir sobre el extract (`audit --lines lines.tsv --all --mod-dir <mod> --mark-keep`).
- Clasificacion de cada coincidencia:
  - `noise` por regla: contextos que no son comparacion (`Return`, `GotoState`, `playAnimation`, argumentos de llamada, etc.). No bloquea.
  - Candidatos: contextos `CmpEq`/`CmpLt`/`CmpLte`/`CmpGt`/`CmpGte`. Se consulta al motor de decisiones (resolucion de `translate`: `--decide`/`--d1`/`defaults.decide`; en `systemone_decide` pregunta propia `risk: real|noise` con `state` de contexto; en chat, prompt JSON equivalente). Solo se marca `noise` si el modelo dice `noise` con confianza >= `--d1-min-conf` (default `0.70`). Si el motor no esta o no responde: `fallback = KEEP` (conservador: el error caro es descartar una dependencia real). El reporte anota `(rule)` / `(d1 real 0.79)` / `(fallback)`.
- `--mark-keep`: escribe `status=keep` y `target=""` en las lineas de las coincidencias `KEEP` (in-place o `-o <out.tsv>`). `translate` saltea `keep`; `patch` las deja en ingles: el script queda consistente.
- `pex.blood`: `pex_calls_name(strs)` (el script menciona GetName/GetDisplayName) viaja en `AuditHit.name_call` y en el contexto que se le pasa al modelo.
- Checks: tests unit de `audit_is_compare`, `parse_audit_d1`/`parse_audit_chat`, `audit_should_keep`, `audit_d1_body` y `pex_calls_name`; prueba real contra d1 con USSEP.

## Tasks

- T1 — S1 — route: inline — status: done — `pex.blood` parser + tests. Commits: f2a7902
- T2 — S2 + S3 — route: inline — status: done — `skytr audit` + docs + verificacion con USSEP. Commits: f2a7902 + docs
- T3 — S4 — route: inline — status: done — gate heuristic+d1+fallback keep + `--mark-keep`. Commits: 7797521 + docs

## Log

- L1 (2026-12-30, usuario, textual): "Mi objetivo es ver si la traducción de un string puede romper una misión, así que aplica a los .pex"
- L2 (2026-12-30, usuario, textual): "En ussep se tocan y traducen muchos scripts de hecho he visto tradiciones que rompen misiones o eventos. Es un buen ejemplo de testeo"
- E1 (2026-12-30, evidencia, exploracion): PEX Skyrim SE = v3.2, gameId 1, big-endian; string = u16 BE len + bytes; tabla de strings tras header (u16 count). Alternate Start: 159 pex, 2912 strings unicos; el literal "Geraldine" de arth_lal_patch417retroscript.pex es un identificador de la tabla de strings (alias), no un literal de codigo (kind 2): el parser completo da 45 literales distintos (0 matches exactos contra las lineas). USSEP: 1746 pex en BSA LZ4 (2.9 MB), 3385 usos de literales de codigo; 35 matches contra 18520 lineas traducidas del ESP. Contextos: `bardsongsscript.pex` `CmpEq(Instrument, "Flute"/"Lute"/"Drum")` (riesgo real); `cwscript.HoldName` `Return("Whiterun")` (display); `GotoState("Blade"/"bear")` y `playAnimation("Take")` (estado/animacion). Conclusion de diseno: reportar el contexto de uso (opcode) junto al match para separar senal de ruido.
- E2 (2026-12-30, evidencia, T1+T2): `pex.blood` (parser completo + `parse_pex_quiet`; `@derive(Copy)` en `PexVal`; tests con PEX sintetico de 204 bytes). `audit.blood` (`audit_key`/`audit_lines`/`audit_index`/`audit_script`, `audit_loose_pex`/`audit_bsas`/`audit_basename`/`audit_dirname`; 4 tests). `main.blood`: `cmd_audit` + dispatch + usage. Tests 117/117. Lint: pex.blood y audit.blood 0 findings; main sin findings nuevos. Smoke real: USSEP `audit --lines ussep_changed.tsv --mod-dir ...` -> scripts=1746 literal_uses=3385 lines=18520 matches=35 bad=0, 0.4 s, exit 1 (CHECK); `--all` con orig.tsv -> lines=19255 matches=38; Alternate Start `--all` -> 159 scripts, 101 usos, 0 matches (el "Geraldine" era identificador); sin args exit 1; `--plugin` deriva la carpeta. Version 0.6.0 -> 0.7.0. Risk: none — modulo nuevo + comando nuevo aditivo (no toca extract/translate/patch/verify). RDD: gentle-ai no instalado -> assess de f2a7902 no disponible (consistente).
- E3 (2026-12-30, evidencia, T3): decision del usuario: run antes de traducir + d1 para decidir (`keep` como fallback; d1 puede descartar falsos positivos). `pex.blood`: `pex_calls_name` (+1 test). `audit.blood`: `AuditHit.name_call`, `AuditVerdict`, `audit_is_compare`, `audit_hit_context`, `audit_d1_body`/`parse_audit_d1`, `audit_chat_prompt`/`parse_audit_chat`, `audit_classify`, `audit_should_keep` (+6 tests: compare, d1 parse, chat parse, should_keep, body JSON, calls_name). `main.blood`: `cmd_audit` clasifica (regla/`d1`/fallback), imprime `KEEP`/`noise` con nota (`rule`/`d1 real 0.79`/`fallback`) + `classify: keep= noise_rule= noise_model= model=`, y con `--mark-keep` reescribe `lines.tsv` (`status=keep`, target vacio; `-o` opcional). Verificacion real USSEP (`extract` -> `audit --all --mark-keep`, d1 vivo en 8084): 38 matches -> `noise_rule=31`, `keep=7` (los `CmpEq` de `bardsongsscript`; d1 `real` 0.72-0.80), 4 lineas marcadas (`Flute` x2, `Drum`, `Lute`), exit 1 (CHECK); `--no-d1` -> mismo keep con nota `fallback`; sin `--all` sobre el extract (todo `todo`) -> 0 lineas. Verificacion de `bardsongsscript`: su tabla de strings no menciona GetName; `Instrument` llega por literal de los fragmentos (`PlaySong("Flute")`), por eso d1 `real` queda conservador (no se descarta). Tests 123/123. Lint: audit.blood/pex.blood 0 findings; main sin findings en lo nuevo. Version 0.7.0 -> 0.8.0. Risk: none — comando aditivo (flags nuevas) sin tocar translate/patch/verify. RDD: gentle-ai no instalado -> assess no disponible (consistente).
- Setup (2026-12-30): Ghidra 12.2 en `C:\dev\ghidra` + Temurin JDK 25 en `C:\dev\jdk-25`, `JAVA_HOME`/`GHIDRA_INSTALL_DIR` y PATH de usuario; REA reporta provider ghidra `available`. RTK 1.4.0 en `C:\dev\rtk` + PATH + plugin `~/.config/opencode/plugins/rtk.ts` + `RTK_BIN`.
