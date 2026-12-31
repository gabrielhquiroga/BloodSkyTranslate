# Nexus Mods publishing flow (translations / Skyrim SE)

Verified on the live Nexus UI (late 2026, Edge session).

## 1. Open Edge / browse

- `tools.browse.status()`; if disconnected, launch Edge (`C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe`) and wait for `connected: true`.
- User is logged in as their Nexus account (profile menu says "Open profile menu"; in this setup `gabrielunm`).

## 2. Create the draft page

1. Navigate to `https://www.nexusmods.com/skyrimspecialedition`.
2. Click **Upload** -> in dialog **Upload to Skyrim Special Edition** click **Upload mod**.
3. Dialog **Create your draft mod page**:
   - **Mod Name**: ASCII-only allowed (`letters, numbers, spaces, _ ' ( ) . -`); e.g. `Alternate Start - Live Another Life - Traduccion al Espanol (Doblaje IA - BloodSkyTranslate)`.
   - **Short description**: <= 350 chars (page counts; leave margin).
   - **Game**: defaults Skyrim Special Edition (combobox); **Category**: click **Show categories**, scroll list, pick **Miscellaneous** for translations (or UI/Audio as appropriate; use `Miscellaneous` is accepted).
   - **Create draft** enables only when name/description/category valid; click it. It redirects to `/games/skyrimspecialedition/mods/<newId>/edit/general` (unpublished draft; note the new ID).

## 3. General tab (`/edit/general`)

Fields via `input`/`textarea`/custom combos:
- **Mod Name** (ASCII only), **Mod version** (set to the base/original mod version, e.g. `4.2.7` — not `1.0`), **Author or team name** (prefilled account name).
- **Short description** (<=350).
- **Full description**: SCEditor iframe (`iframe[src="about:blank"]`, contenteditable body). Click inside iframe, `Control+A`, type text with real keyboard. Use plain text/URLs; `Import description` is "coming soon" (don't rely on it). Include original mod credit/URL, requirements, install steps, AI-disclosure note, repo URL.
- **Translations and language**: click **Show languages**, scroll list; choose `Spanish (Spain)` or `Spanish (Latin America)` (select option refs; list is virtualized/scrollable). Check **This is a translation of another mod** -> **Show mods** -> type original name (e.g. `Alternate Start`) -> choose the original page (not another translation), e.g. `Alternate Start - Live Another Life - SSE` (#272).
- **Tags**: type in `Tags` input (e.g. `Translation`); select option. AI tag is added automatically when the AI disclosure is selected.
- **Generative AI usage (required)**: these are labels `for=headlessui-control-_r_..._` inside the general form:
  - Mod Content options: `AI-Generated` (majority AI: code/UI/voices/dialogue/translations/assets) or `AI Assisted`.
  - Media options: `AI-Generated` (promo art/thumbnails/descriptions) or `No AI was used to create this mod or its media`.
  - Click label via CSS e.g. `label[for="headlessui-control-_r_n_"]` (find actual id dynamically). Verify `aria-checked`/`checked` state.
- Click **Save** (disabled when saved). Later edits on published pages persist live after Save.

## 4. Media tab (`/edit/media`)

- Header optional (1300x372 recommended). **Images*** required (1920x1080 recommended; jpg/png/gif <=8MB).
- File inputs are hidden `input[type=file][accept*="image"]`; first = Header, second = Images (build a unique CSS path via `nth-of-type` path from `#mainContent`, or use browser upload fallback).
- Upload with `browse.upload` pointing to the file input; wait for "Section complete" (preview appears as thumbnail).
- Summaries/titles can be left default; Save is automatic/disabled when complete.

## 5. Files tab (`/edit/files`)

- **Upload a file *** -> `Add file` -> hidden input `input[type=file][accept*=".zip"]` (accepts rar/zip/7z/exe/omod; <=20GB); upload via `browse.upload`.
- After upload form appears: **File category** `Main` (default), **Display name** <=50 ASCII chars, **File version** (same base version, e.g. `4.2.7`), optional changelog. Click **Save file**. Wait for "Section complete" and "Added files".
- Note: main page **Version** comes from General's Mod version; the Files row shows the file version separately (update it with the row **Update** button; the sticky footer can cover it — scroll before clicking).

## 6. Requirements / Permissions

- Requirements optional: could add original mod relation (already in General "Original mod"); skip if not needed.
- Permissions optional: third-party content question/credits; default recommended settings are acceptable if user didn't specify custom permission terms.

## 7. Publish

- Click **Publish** (top right, enabled when required sections complete, page says "Well done! Your mod is ready to publish").
- Dialog **Publishing '<title>'**: review warnings (credit original authors; recommended), click **Publish mod**.
- Redirects to `/games/skyrimspecialedition/mods/<id>?published=1`; maybe shows a "Generative AI Tagging & Categorisation" info dialog -> close.
- Verify public page: title, `Version`, **Original File** link to original mod (`/mods/272`), file count, image, description content, tags.

## Editing a published page

- Navigate to `.../mods/<id>/edit/general` (or `edit/files`), change field, click **Save**. Live page updates immediately; no republish needed.
- Title without audio accents (ASCII only); include `(BloodSkyTranslate)` in the title if the user asks for the repo/tool name.
- Hallucination checks: re-read live page `document.title` / text after save.

## Pitfalls

- Some `open` review dialogs cover fields: press Escape / close dialog first.
- Sticky bottom bar intercepts clicks on lower buttons: scroll the target into view or use `force: true` on `browse.click`.
- `browse` refs expire after page changes/snapshot; re-snapshot.
- `browse.click` selector is CSS (no `:has-text`/`:text-is`); use `label[for=...]`, unique class/attribute selectors, `button:nth-child`, or ancestor paths.
- Login/2FA/sudo: if a login appears, handoff to user; do not enter passwords/2FA codes unless user explicitly authorizes access.
