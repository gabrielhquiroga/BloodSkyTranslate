---
name: skytr
description: "Trigger: skytr, BloodSkyTranslate, traducir mod Skyrim, dubbing, auditar pex, engines.json, TinyASR. Opera el traductor de mods Skyrim SE."
license: Apache-2.0
metadata:
  author: "gabrielhquiroga"
  version: "1.0"
---

## Activation Contract

Load this skill before any task that uses or modifies **BloodSkyTranslate (`skytr`)**: translating Skyrim SE/Anniversary plugins to Spanish, auditing `.pex` scripts, dubbing mod audio, configuring `engines.json`, or building/publishing releases.

## Hard Rules

- Work from the repo root (`E:\projects\apps\BloodSkyTranslate`). Build with `PATH` including `C:\dev\blood\bin` and `C:\Program Files\LLVM\bin`, `BLOOD_DB=C:\dev\cache\blood-db-skytr`; run `blood check`, `blood test`, `blood build`.
- Never edit `E:\game\Data`; write extracted TSVs, patched ESPs, work dirs and mods outside the game. Use scratch under `%LOCALAPPDATA%\Temp\opencode` and remove it at the end.
- Run `skytr audit --lines lines.tsv --plugin orig.esp --all` **before translating**; respect `status=keep` lines (leave them in English in `patch`). Scripts `.pex` are not translated.
- Do not translate plugins localized (`Localized` flag) with `patch`: use `strings-translate` and loose table output.
- Keep `engines.json` personal and gitignored; secrets only as `api_key_env` variable names, never inline. Never print keys.
- Silent source audio (PCM16 peak <= -60 dBFS) stays silent in dubbing; never synthesize a voice there. Duration control: `--max-dev` default 35, atempo clamped 80..120.
- Do not commit `*.exe`, `*.lib`, `engines.json`, `dist/` or scratch. Do not claim success without observed `verify` (`RESULT: OK`), `audit` (0 unexpected matches) and the relevant tests.
- TinyASR is linked natively (`vendor/lib/tinyasr.lib`, built from Apache-2.0 `main` with `tools/build_tinyasr.ps1`); do not use the crates.io 0.1.0 crate (GPL-3.0 LICENSE mismatch).

## Decision Gates

| Request | Route |
|---|---|
| Text translation of inline-text plugin | `extract` -> `audit --all` -> `translate` -> `patch --fix-punct` -> `verify` -> `promote` (optional) |
| Localized plugin / string tables | `extract` (review, `sid`) + `strings-translate --out <dir>`; `patch` not applicable |
| Voice dubbing mod with own audio | `dub inventory` -> `dub align` (optional ASR) -> `dub voice` -> `dub package`, or `dub run` |
| Mod already has official ES voices | Pass `--es-voices <dir>` to `dub inventory` so `es=yes` lines are skipped; use it as voice clone reference in `dub voice` |
| ASR engine | `tinyasr` native (no process, default profile); `tinyasr_local` is CLI fallback; whisper via `whisper_local` |
| TTS/clone engine | `tts_process` with `C:\dev\qwen3-tts\run_tts.py`; optional server `server.py` on `:8091` |

## Execution Steps

1. Read `references/commands.md` for current CLI commands and flags; read `../../../README.md` for setup and engine profiles when needed.
2. Confirm input paths, plugin, target language, and any existing translation/audio coverage before writing.
3. For text: run glossary-build once, then audit `--all`, translate, patch to a new file, verify, and only then promote.
4. For dubbing: build/confirm the TTS profile in `engines.json`; run stages or `dub run`; check summary counters (`ok`, `silent`, `no-text`, `error`) and wav/fuz counts.
5. Run `blood check` and `blood test` after any code edit (currently 130 tests). Verify output structure with `skytr verify`; run `.pex` audit.
6. Clean scratch and report artifacts, counters, and any skipped/failed checks honestly.

## Output Contract

Return: pipeline/stages executed; output paths (ESP, TSV, wav/fuz tree, zip); summary counters; `verify`/`audit` result lines; `blood test` counts; blockers or skipped checks. Never invent PASS or counts.

## References

- [commands.md](references/commands.md) — commands, flags, and paths.
- [README.md](../../../README.md) — full usage, engine config, TinyASR, dubbing.
- [dubbing task log](../../../odd/tasks/dubbing.md) and [pex audit log](../../../odd/tasks/pex-audit.md) — decisions and evidence.
- [build_tinyasr.ps1](../../../tools/build_tinyasr.ps1) — native ASR library build.
