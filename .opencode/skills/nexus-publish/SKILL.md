---
name: nexus-publish
description: "Trigger: publicar en Nexus, subir traduccion a Nexus, Nexus mod page, Nexus upload, publicar mod. Publica traducciones/mods en Nexus Mods."
license: Apache-2.0
metadata:
  author: "gabrielhquiroga"
  version: "1.0"
---

## Activation Contract

Load this skill when the user asks to publish, upload or update a mod/translation on **Nexus Mods** (typically a Skyrim SE translation built with `skytr`). For building the translated files, load `../skytr/SKILL.md` first.

## Hard Rules

- Require an explicit user instruction to publish and the repository/link to include in the page. Never publish to a public page without that authorization.
- Do not invent credits, descriptions, permissions or acknowledgements. Credit the original mod author and any third-party content; verify the user has the right to redistribute translated text/audio/voice clones before publishing.
- Declare the **Generative AI usage** field accurately (e.g. Mod Content -> AI-Generated when voices/translations/assets were AI-generated; the required field is not optional).
- Keep Nexus **Mod Name** to allowed characters only: letters (ASCII), numbers, spaces and `_ ' ( ) . -` (no accents/ñ). Keep display names <= 50 chars; file version/Mod version must match the base mod version when the page is a translation (e.g. 4.2.7, not 1.0).
- Mark "This is a translation of another mod" and select the real original mod. Never upload to the original author's page; create your own mod page linked to it.
- Use the user's real browser session via `browse` MCP. Do not ask for credentials; if a login, 2FA or GitHub sudo confirmation appears, hand off to the user. Never enter a security code from email unless the user explicitly authorizes access to that account in the session.
- No secrets in the archive or description; never upload model weights or personal data. Verify the release archive first (structure, non-empty, size), and run `skytr verify`/`audit` when applicable before uploading.
- If a label/file version mismatch is requested, update the page and re-check the live page (not just the edit form).

## Decision Gates

| Task | Go to |
|---|---|
| New mod page | Games -> Skyrim Special Edition -> Upload -> Upload mod (draft) -> edit General |
| Existing own page | `/games/skyrimspecialedition/mods/<id>/edit/general` (edit sections: Media, Files, Requirements, Permissions) |
| Translation of existing mod | Check "This is a translation of another mod" -> pick original in "Original mod" combobox |
| Check/repair version metadata | General `Mod version` and Files file `Version`; both should equal official base version |
| New archive upload | Files -> Add file -> fill Display name/File version -> Save file |
| Release archive | `Alternate Start - ... (Doblaje IA)` folder with ESP + sound + LEEME + zip |

## Execution Steps

1. Confirm artifact readiness and gather metadata: original mod URL/id, base version, translated plugin name, voice/audio contents, translator credit, repo URL, AI usage.
2. Open Edge via `browse` (if disconnected, `browse.status` -> open Edge, reconnect). Navigate to the Skyrim SE mods page.
3. Follow `references/nexus-flow.md` for the exact upload/edit flow, fields, upload forms and confirmation dialogs.
4. Fill General (title, short/full description with repo link, language, original mod relation, tags, AI disclosure), Media (at least one image required), Files (archive + version), then Publish.
5. Verify the public URL returns the published page and shows the expected Version, Original File link, image and file. Update the repository/LEEME links if needed, and report the public URL.

## Output Contract

Report: public Nexus URL; page title and version; whether linked as translation (original mod id); archive name/size and contents; tags/AI disclosure used; local artifact path; any pending activation/moderation or user steps. Never claim published without reading the live page.

## References

- [nexus-flow.md](references/nexus-flow.md) — Nexus UI fields, exact flow and pitfalls.
- [skytr skill](../skytr/SKILL.md) — building and verifying the translation first.
- [README.md](../../../README.md) — project usage and repository link.
