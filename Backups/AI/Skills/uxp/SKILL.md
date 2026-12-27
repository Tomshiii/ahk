---
name: uxp
description: 'Use when writing, editing, reviewing, or debugging Adobe UXP code for the PremiereRemote / AERemote panel (src/actions/**.ts, manifest.json, generate-api.js, esbuild bundle, deploy .ahk scripts) or when wiring a new endpoint that AutoHotkey calls over http://localhost:42401. Covers the exported-function endpoint contract, Premiere Pro typed API (premierepro, lockedAccess/executeTransaction, TickTime), After Effects scripting DOM via require("aftereffects"), UXP storage/host APIs, version gates, return-value protocol for AHK, and the pnpm build + deploy loop.'
---

# Adobe UXP — PremiereRemote / AERemote

One UXP plugin serves **both** Premiere Pro and After Effects. AE actions are just a namespace prefix (`ae/`) inside the same panel, same server, same ports.

## Where the code lives

| Path | What it is |
| --- | --- |
| `%APPDATA%\Adobe\UXP\Plugins\External\PremiereRemote-uxp\client` | **Live tree.** Full upstream project — the repo root also holds `server/` (the HTTP↔WS bridge, `openapi.json`), `shared/` (ports), `compose.yaml`, `Dockerfile`, `.env(.example)` and its own **`AGENTS.md`**. `client/` holds `src/actions/**`, `src/core/`, `src/generated/registry.ts`, `scripts/`, `tests/`, `static/`, `manifest.json` + `manifest.ae.json`, `package.json`, `node_modules`. This is what actually runs and what AHK inspects. |
| `E:\Github\ahk\Backups\Adobe Backups\Premiere\PremiereRemote\uxp\` | Your authored copies of the Premiere action modules (`custom.ts`, `common.ts`, `properties.ts`, `helperfuncs.ts`, `shared\*.ts`) + the build/deploy `.ahk` scripts. |
| `E:\Github\ahk\Backups\Adobe Backups\After Effects\AERemote\uxp\` | Copies of the AE action modules (`custom.ts`, `common.ts`, `properties.ts`) + `replaceAERemote.ahk`. |

The backups contain **only the action modules** — no `manifest.json`, no `src/core/`, no entry/DOM/network layer. Those exist only in the installed client (and upstream). Don't guess their contents; read them there.

Packaged plugins (`uxp\build\de.sebinside.premiereremote_premierepro.ccx`, `de.sebinside.aeremote_ae.ccx`) are zips containing `manifest.json` + `build/index.html` + `build/index.js` — read them by opening the zip, they are the shipping truth.

Manifest facts (both, v4.0.7): `manifestVersion: 5`, `main: "build/index.html"`, one `type: "panel"` entrypoint (`de.sebinside.premiereremote.statuspanel`), `host.app` `premierepro` / minVersion `25.6` (Premiere) and `aftereffects` / `27.1` in `manifest.ae.json`, `clipboard: readAndWrite`, `localFileSystem: fullAccess`. The dev manifests ship `network.domains: "all"` while the **packaged ccx** narrows it to `["ws://localhost"]`. The AE manifest keeps Premiere's entrypoint id verbatim — expected, not a bug to "fix". (`replaceAndReset.ahk` patches `fil["entrypoints"][1]["label"]["default"]` — AHK's JSON lib is **1-based**, so `[1]` *is* that single entrypoint, not a missing second one.)

**The dev project root ships its own `AGENTS.md`** (upstream rulebook: action conventions, sandbox rules, UXP quirks). Read it before changing actions; the notes below merge it with what the `.ts` files actually do.

## Architecture: how AHK reaches the panel

```
AHK (Prem/AE -> AdobeRemoteUXP)  --HTTP GET-->  :42401  docker service premiere-remote
                                                      --WebSocket ws://localhost:42400-->  UXP panel
```

- The panel is a UXP client: `src/core/wsClient.ts` dials **out** to `ws://localhost:42400` (`INTERNAL_WS_PORT`), reconnect every 1 s, 1 s connect timeout. It never hosts a server.
- AHK side (`lib\Classes\Editors\AdobeRemoteUXP.ahk`) probes TCP `localhost:42401` (`sock.Connect`), then `cmd.httpGet("http://localhost:42401/<route>?<params>")`. `portUXP := 42401` for **both** apps; legacy CEP was `portCEP := 42500` with unprefixed routes (`/isPanelOpen`).
- `Prem.__uxpPrefix := ""`, `AE.__uxpPrefix := "ae/"`.
- Container is managed through Docker: `docker.isContainerRunning("premiereremote-uxp", "premiere-remote")` / `docker.startComposeService(...)` (`Premiere.ahk` L542/L608).
- The panel counts each transport in its UI (`WS` / `HTTP` / `MCP` badges) — the same registry answers all three.

Health/handshake ping: `GET /custom/isPanelOpen` → body `uxp visible=true`. Reload without restarting the host app: `GET /common/reloadPanel` → `location.reload()`.

## The endpoint contract (most important section)

`scripts/generate-api.js` (ts-morph) scans `src/actions/**/*.ts` and generates `src/generated/registry.ts` + an OpenAPI 3 document. Rules:

- An exported function becomes an endpoint **only if its first JSDoc block has a non-empty description**. No description → silently not exposed (`generate-api.js` L107-112).
- Route = `/` + namespace + `/` + function name, where **namespace = path relative to `src/actions/`, minus `.ts`**: `actions/custom.ts` → `custom/movePlayhead`; `actions/ae/custom.ts` → `ae/custom/movePlayhead`; `actions/common/clips.ts` → `common/clips/<fn>`.
- Parameters come from the **TypeScript signature**, not from JSDoc: `resolveParamSchema` maps them to OpenAPI types; a union of string literals becomes a string enum; anything unrecognised falls back to `string` **with a build warning**. `@param {type}` in JSDoc is only the description source — a missing `@param`/`@returns` prints `⚠️ Warning: missing @param description ...`.
- Non-optional parameter → `required: true`.
- Generated entry, never hand-edit (`// Do not edit manually. Changes will be overwritten.`):

```ts
"custom/movePlayhead": {
    fn: custom__movePlayhead,
    params: [{ name: "seconds", type: "number", required: true }],
},
```

- **Deliberate trick, not an accident:** building blocks that take or return UXP objects are exported **without** a JSDoc description precisely so they stay private (see the headers of each `common/*.ts`). Conversely, the scan is `**/*.ts`, so any *documented* export in `shared/`, `samples/`, or `helperfuncs.ts` also becomes a public route (the live registry exposes `shared/effectsUtils/*`, `shared/trackLocks/*`, `helperfuncs/*`). Documented = public API.
- AHK discovers routes from the same file: it caches `__uxpFuncMap`, invalidates on `FileGetTime(remoteDirUXP\src\generated\registry.ts)`, and fetches `common/getRegistryJSON` (AE variant filters keys starting with `ae/`). So a route that isn't in `registry.ts` does not exist, however correct the `.ts` looks.
- Two outputs, two consumers: `src/generated/registry.ts` (in-panel WebSocket dispatch) and **`<repo root>/server/openapi.json`** — written **only when the content changed**, because the server watches that file and restarts on every touch.

## Dev / build loop

pnpm scripts (from the installed client's `package.json`):

| Script | What it does |
| --- | --- |
| `pnpm run setup` | clean → `generate-api.js` → `copy-static.js` |
| `pnpm run dev` | clean, then `nodemon --watch src --ignore src/generated` → `generate-api` → bundle → `sync-build` |
| `pnpm run bundle` | `esbuild src/core/index.ts --bundle --outfile=build/index.js --platform=node --format=iife --keep-names --external:uxp` plus `--alias:premierepro=./scripts/shims/premierepro.cjs` and `--alias:aftereffects=...` |
| `pnpm run host:premiere` / `host:ae` / `host:both` | `scripts/set-host.js` switches which host manifest is active |
| `format` / `check-format` | prettier (`.prettierrc.json` is just `{ "tabWidth": 4 }`) |
| `check-types` / `check-lint` / `test` | `tsc --noEmit`, `eslint`, `vitest run` |

The `premierepro` / `aftereffects` aliases are **build shims** so `tsc` and esbuild are happy; at runtime UXP resolves the real modules, and `--external:uxp` keeps `uxp` unbundled. (`notes.txt` L8 still has the older one-liner that instead passes `--external:premierepro` — the package.json form is current.) `--keep-names` keeps the original function names in the bundle, which is what makes the `[functionName]` console logs and stack traces readable.

Watch mode (upstream flow): `pnpm dev` in `client/` regenerates the API, bundles, and **syncs the build to a Windows-visible folder** on every change — that target comes from `PREMIERE_REMOTE_SYNC_DIR` in the repo root `.env` (see `.env.example`; inside the dev container it's mounted at `/uxp-sync` and `client/scripts/sync-build.js` warns if the link is missing, because Premiere's UXP tooling cannot watch files inside WSL/the container). Run `pnpm dev` in `server/` too — it restarts whenever `server/openapi.json` changes. Then in *UXP Developer Tools* add the plugin from the sync folder's `manifest.json` and press **Load** and **Watch**. Premiere needs an open project with an active sequence.

**Two install roots — know which one you are editing:**

| Root | What |
| --- | --- |
| `%APPDATA%\Adobe\UXP\Plugins\External\PremiereRemote-uxp\` (＋ `client\`, ＋ `compose.yaml`) | **Dev / UDXP project.** Loaded by *Adobe UXP Developer Tools* (AHK drives it via UIA: row `de.sebinside.premiereremote`, Load/Reload/Unload; debug window title `PremiereRemote - Premiere Pro v27.x (Debug)`). This is where the `.ts` files get copied and where `pnpm` runs. |
| `%COMMONPROGRAMFILES%\Adobe\UXP\Plugins\External\de.sebinside.<name>_<version>\` | **Packaged install**, placed by `UnifiedPluginInstallerAgent.exe /install <ccx>` (dir `%CommonProgramFiles%\Adobe\Adobe Desktop Common\RemoteComponents\UPI\UnifiedPluginInstallerAgent`). |

`resetBuild.ahk` bridges them: when only the packaged ccx exists it copies the dev `client\build\*` ＋ manifest (＋ `manifest.ae.json`, kept outside `build\` so xcopy can't grab it) over the `de.sebinside.*_<ver>` folders, then `common/reloadPanel`.

Deploy from the repo backups (copy-only, overwrite, recursive — never deletes stale files):

- `replacePremRemote.ahk` / `replaceAERemote.ahk`: `loop files backupPath\*.ts, "FR"` → `FileCopy` into `…PremiereRemote-uxp\client\src\actions\` and `…\src\actions\ae\` respectively (AE actions deploy into the **shared** PremiereRemote-uxp folder).
- `replaceAndReset.ahk` is the orchestrator: sets `HKCU\Software\Adobe\CSXS.12\PlayerDebugMode = 1`, requires Docker, patches the manifest (`localFileSystem: fullAccess` — comment: needed so `renderInPrem` can check a file exists — and `entrypoints[1].label.default = "PremiereRemote"`, written via a `manifest_temp.json` delete+move dance), runs `replacePremRemote.ahk false` → `replaceAERemote.ahk false` → `resetBuild.ahk`; exits `CONST.ErrorCode.GENERIC_PASS` (1), aborts `PREMIEREREMOTE_NOT_INSTALLED` (60) if the client dir is missing.
- `resetBuild.ahk`: `pnpm run host:premiere` → `npm run build` → `node scripts/generate-api.js` → `xcopy static build` → `pnpm run bundle` → `docker compose down && docker compose up --build -d` (`funcs.ahk` injects `restart: unless-stopped` into `compose.yaml`) → reload panel. Reload is here, **not** in the copy scripts; the copy scripts don't check whether Premiere/AE is running.
- `build\generateCCX.ahk`: `pnpm run host:premiere`, stamps `version` into both the dev and the upstream `manifest.json`, then `7z a -tzip <ccx> manifest.json build icons` (cwd = dev project), so a ccx is exactly those three entries. For the AE ccx it rewrites id/name/`host.app`/`host.minVersion`, zips, and a `finally` **always restores** the four original values. `ccx.version` beside the ccx tracks the last version actually shipped.
- `install_PremiereRemoteUXP.ahk` hard-blocks while `Adobe Premiere Pro.exe`/`(Beta)`/`AfterFX.exe`/`(Beta)` are running, installs both ccx, exit 101 on failure. `uninstall` removes **by name** (`/remove "PremiereRemote"`, `"AERemote"`) with a stuck-detector loop. `update` reads the version *out of the zip* (`JSON.parse(zip.readFile(ccx, "manifest.json"))["version"]`) and compares with `VerCompare`.

## Premiere Pro host API

```ts
const ppro = require("premierepro") as premierepro;
const { Constants } = ppro;
import type { premierepro, Sequence, TickTime, VideoTrack, ... } from "@adobe/premierepro";
```

Every call goes through `ppro.` / `Constants.`. There is no CEP-era `ExecuteAction` / `utils.getModProp` anywhere.

**Mutation pattern** — every write goes through `runTransaction` from `common/utils.ts` (no `executeAsModal` in Premiere — that is Photoshop; `app.beginUndoGroup` doesn't exist here either):

```ts
runTransaction(project, "Rename clip", () => [item.createSetNameAction("New")]);
// internally: project.lockedAccess(() => project.executeTransaction(c => actions.forEach(a => c.addAction(a)), "[PR] " + label))
```

`runTransaction` is **sync** (it captures a `success` flag), prefixes every undo label with `[PR] ` so automated edits are findable in Premiere's history panel, treats an empty action list as success, and `throw`s `"Premiere rejected the transaction …"` on failure. Older code (`custom.ts`) inlines the raw idiom instead — `await project.lockedAccess(() => project.executeTransaction((compoundAction) => { compoundAction.addAction(a); }, "Label"))` — and some sites omit the `await` (L2054, L2087, L2201, L3293). Prefer `runTransaction` in new code; resolve **every** host object *before* the callback and precompute booleans outside it.

**Action-factory style**: build an action, add it to a compound action, commit. `item.createSetNameAction()`, `createSetDisabledAction()`, `createMoveAction(tickDelta)`, `markers.createAddMarkerAction("", ppro.Marker.MARKER_TYPE_COMMENT, tickPos, ppro.TickTime.TIME_ZERO, "")`, `editor.createInsertProjectItemAction(item, startTime, trackIdx, audioTrackIdx, false)`, `chain.createInsertComponentAction(component, 2)`, `param.createSetValueAction(kf, atTimeVarying)`.

**Actions are computed against the state at their creation** (upstream finding, Premiere 27.0): two `createSetEndAction(E)` on one clip in a single transaction extend *twice*; a move that only becomes valid after a preceding trim fails with `"Invalid parameter"`. Also: `createSetInPointAction` trims the head (start moves with it) — only `createMoveAction` changes the start/in relation; `createCloneTrackItemAction` returns no handle, so find the clone by start time afterwards; passing an explicit `undefined` to an optional UXP param can fail with `"Illegal Parameter type"` — omit the argument; there is no API for clip linking, and prefer **match names** over localized display names.

**Argument conventions** (`common/utils.ts` is the reference): clips are addressed by `(trackType, trackIndex, clipIndex)` **or** the whole selection — never "the first selected clip"; times in seconds; project items by bin path. Reuse `resolveClips`, `findProjectItemByPath`, `splitClips`, `requireActiveProject`, `requireActiveSequence`, `createTimeStampConverter`, `getAlignedPlayhead` before writing anything similar — extend `common/` if a genuinely reusable block is missing. Typings to read: `client/node_modules/@adobe/premierepro/src/premierepro.d.ts`.

**Sync vs async is not guesswork** — `settings.getVideoFrameRate()` is sync (see comment L256), `param.displayName` is sync, `sequence.name`/`sequence.guid` are plain properties, while almost everything else returns a Promise. `.cast()` functions are inconsistent across this codebase (`FolderItem.cast` awaited in one place, sync in another) — verify rather than copy.

**TickTime**: keep arithmetic in `ticks` (a string — use `BigInt(tickTime.ticks)`) or `ticksNumber`. `.seconds` is a lossy float for 29.97 / 23.976 / 59.94 and was the cause of occasional 1-frame-short results (L2102-2105). Constructors: `TickTime.createWithSeconds`, `.createWithFrameAndFrameRate(frames, frameRate)`, `.createWithTicks(stringTicks)`; helpers `.add/.subtract/.equals/.alignToFrame(fr)`, constants `TIME_ZERO`, `TIME_INVALID`.

**Selection**: extract items from the live selection *before* any `clearSelection()` (L57); `setSelection` already replaces the selection, so no clear needed (L670). `TrackItemSelection.createEmptySelection(cb)` uses a **callback**, then `seq.setSelection(sel)`.

**Sequencing rules the comments insist on**: parallel is fine for independent clips (L1526), but effect inserts that are re-looked-up by match name must stay sequential (L1790), keyframe creation must stay sequential or stored keyframes silently fail to apply (L1876-1878), and steps whose actions capture state at *creation* time (e.g. an item's duration) must be committed one transaction at a time (L2143-2151).

**Version gates**: `await helpers.isPremVerAtLeast("26.3.0")` (`compareVersions` is AHK `VerCompare`-style — missing segments = 0, so `"27.0"` and `"27.0.0"` both work), written as the **first statement** of the endpoint, returning the literal sentinel string `"null_version_26.3"` / `"null_version_27.1"` when unmet so AHK can tell "unsupported here" apart from `false`. Gates in use: `25.6.0` (`attachProxy`, not undoable), `26.3.0` (`focusSequence`, matched adjustment layer, …), `26.5.0` (`host.getBackgroundColor`), `27.0` (`ProjectItemType`, `TickTime.timeToTimecode`), `27.1.0` (track locks, track targeting, skip-locked). JSDoc carries it as a repo-specific tag: `@version 27.1.0` = minimum Premiere version.

**Reliability quirks (Adobe-side, already worked around — copy the workaround):**

- `getTrackItems()` lists can contain **nulls** ("most often the clip under the playhead"); readers re-fetch up to 3 times, and probing only a few clips per track *caused* nulls, so read every clip rather than binary searching.
- Placement actions want the **raw `ProjectItem`**; the cast `ClipProjectItem` is only for in/out-point actions — passing the cast object is what produced `"Invalid parameter."`
- Premiere intermittently returns null for the odd item; treat a missing track as occupied, not free.
- Media type is detected two ways: `item.constructor.name === "VideoClipTrackItem"` (custom) vs `item instanceof ppro.VideoClipTrackItem` (properties). A bin is `folderChild.type === 2` (magic number). Nested sequences and multicams are ordinary clips as far as `TrackItemType` goes, so check those first.
- Keyframes crossing to AHK are `{ time: string; value: any }` — **time stays a string** because ticks exceed Number safe-integer; rebuild math is `BigInt(kf.time) + shift`.
- Marker owner is the `ClipProjectItem` *or* the inner `Sequence` for multicam/nested; after an add-marker or insert-effect transaction the code sleeps 200 ms and re-reads.
- Track indices: `parseTrackList("1,2")` returns a 0-based `Set` (`n - 1`); AHK-facing JSON keys are 1-based (`{"video":{"1":"locked"}}`).

**Untyped members** need a cast plus a note: `(ppro as any).ProjectActions.createAdjustmentLayerProjectItemAction(project) // ProjectActions isn't typed yet`, `track.isTargeted() // isTargeted isn't typed yet`.

## After Effects host API

```ts
const aeModule: any = require("aftereffects");
// The official docs show require("aftereffects") being the app itself, but at least in 27.1 the app is `.app`.
const app: any = aeModule?.app ?? aeModule;
```

That dual form is deliberate forward-compat — keep it. AE has **no published TypeScript types** ("The AE UXP API is in beta"), so host objects are `any` and you check shapes at runtime.

AE code is the classic ExtendScript DOM, not a UXP-native API: `app.project`, `app.project.activeItem`, `project.numItems` / `project.item(i)`, `comp.numLayers` / `comp.layer(i)`, `layer.property("ADBE Effect Parade")`, `prop.numKeys`, `prop.setValue` / `setValueAtKey`.

- **Indexing**: `comp.layers`, `comp.layer(i)`, `property(i)` are **1-based**; `comp.selectedLayers` is **0-based** (custom.ts L7).
- **Undo**: wrap mutations, always release — `undoable(name, fn)` = `app.beginUndoGroup(name)` then `try { return await fn(); } finally { app.endUndoGroup(); }`.
- **Detect a comp by duck-typing**, not `instanceof`: `item.layers !== undefined && typeof item.numLayers === "number"`; compare identity by `id` because host wrappers aren't guaranteed to be the same object.
- Cameras/lights have no effects group and no `layer.source` → wrap those reads in `try { … } catch { … continue; }`.
- `Transform` is `ADBE Geometry2` when adding via `addProperty`.
- Menus are locale-dependent: resolve once with `app.findMenuCommandId(menuText)` then `app.executeCommand(id)`; hard-code ids for locale-proof calls.
- Enums may live on the module or globally: `ae.KeyframeInterpolationType || globalThis.KeyframeInterpolationType`.
- Zoom is normalized: `viewer.views[0].options.zoom = zoom / 100` (1.0 = 100%).
- Not present in this repo (don't invent them): markers, render queue, `addComp`, expressions (`setExpression`), `uxp/storage`, `localFileSystem` on the AE side.

## UXP platform APIs actually used

- **File read is the whole file API here**: `import { storage } from "uxp"; const lfs = storage.localFileSystem;` → `await lfs.getEntryWithUrl("file:///" + path.replace(/\\/g, "/"))` → `await entry.read({ format: storage.formats.utf8 })` (`shared/effectsUtils.ts` L60/L63). There is **no** `getFolder` / `getFile` / `createAsync` / `write` / `requestPermission` anywhere — permission is patched into `manifest.json` on disk (`fullAccess`), never asked at runtime. Clean the incoming path first (trim, strip quotes, strip `file:///`) so the existence check and the open agree.
- **Existence checks use Node-ish `fs`, not localFileSystem**: `const fs = require("fs"); fs.readdirSync(dir)` then a case-insensitive compare, because Windows paths are case-insensitive; ENOENT shows up as `code === -4058` (Windows) / `-2` / `"ENOENT"`.
- **No persistence**: zero `localStorage`/`sessionStorage` in the tree. Module-level state (`storeSequence.ts`: MRU `seqIds` capped at 10, `guards` Map keyed by an incrementing integer token, 1000 ms one-shot `ignore`) lives in RAM and is **wiped by `common/reloadPanel`**. `storeSequence.ts` registers `ppro.EventManager.addGlobalEventListener(...)` for `SequenceEvent.ACTIVATED/CLOSED` and `ProjectEvent.ACTIVATED/CLOSED` as an **import side effect** (`init()` at L21) — importing the file changes app behaviour. `trackLocks.ts` is stateless; its only "config" is the `TRACKS = { video: {count, get}, audio: {count, get} }` dispatch table.
- Host info: `{ host } = require("uxp")` → `host.version`, `await host.getBackgroundColor()` (26.5+); `require("uxp").host.uiLocale` (AE). Node-ish `require("os")` for `os.homedir()`. `properties.ts` calls `path.join` / `path.basename` **without requiring `path`** — a latent bug, don't copy it.
- There is **no `alert`** in UXP: `helperfuncs.notify()` probes `globalThis.alert`, then falls back to `console.warn` — and hardcodes the prefix `"[matchSelectedClipsToLowestTrack] "`, so ignore that tag when it appears on unrelated messages.
- `location.reload()` works and is the panel-reload mechanism (`reloadPanel` delays slightly "so the response can be sent back over the websocket first"); `setTimeout` is available and used as a 200-500 ms settle wait after transactions before re-reading state.
- Debug builds need `HKCU\Software\Adobe\CSXS.12\PlayerDebugMode = 1` (set by `replaceAndReset.ahk` / `install_…`).
- **No SequencePreset API.** "Preset" here means either a `.prfpset` (which is **Premiere XML**, `<?xml` / `<PremiereData`, parsed by regex over `ObjectID`/`ObjectRef` — not binary) handed to `parsePrfpsetOrJSON`, or a plain `presetPath` string handed to `ppro.EncoderManager` → `encoder.exportSequence(seq, Constants.ExportType.IMMEDIATELY, finalPath, presetPath)` (`note: h265 presets will not work`).

## Return-value protocol with AHK

Responses are plain strings; `AdobeRemoteUXP.__remoteUXP()` parses the body as JSON and hands back an object when it parses, otherwise the raw string.

- Structured data: `JSON.stringify(payload)`.
- Flat lists: `|`-joined (`"name1|name2"`, `category|displayName|matchName`) or `\n`-joined; multi-section payloads use markers, e.g. `"VIDEO:||…||AUDIO:||…"`.
- Compound params are pipe DSLs, e.g. `setSeqSettings` takes `videoFrameHeight-2160-true|videoFrameWidth-3840-true`.
- Failure: `"ERROR: …"` / `"ERROR in <fn>: " + e.toString()`. Existing prefixes are inconsistent (`ERROR:` vs `Error:` vs bare sentences) — match the file you're editing rather than "fixing" it mid-change.
- Version gate: `"null_version_26.3"` / `"null_version_27.1"`.
- In AHK, remember this repo's `null` tri-state: `null` is a truthy object, so check `if !resp || resp == null` (see the `ahk` skill).

## Style

- **4-space indent** (prettier `tabWidth: 4`), **one-true-brace (K&R)** — `{` closes the header line. AE `custom.ts` L536-643 is a 2-space island from a copy-paste; don't spread it.
- Exported endpoints: `export async function …` with `Promise<T>` and a JSDoc first block (description + `@param {type} name` + `@returns`). Headers use `@fileoverview`, `@aiDisclosure`, and custom `@version 26.3.0` tags.
- camelCase functions/vars; SCREAMING_SNAKE for const tables (`SETTINGS`, `ROOTBINS`, `SKIPPED_MATCH_NAMES`); no `__` prefix (unlike the AHK lib).
- Guard clauses early and brace-less where one line: `if (!comp) return [];`.
- `Promise.all([...])` destructuring is the house style for concurrent reads; `!!` coerces host returns to boolean.
- Logging: `console.log/warn/error` with a `[functionName]` bracket prefix.
- Loop bodies swallow per-item failures on purpose (`console.log` + `continue`) so one bad clip doesn't abort the batch.
- Barrels: `helperfuncs.ts` is ~50 lines of `export * from "./shared/{timecode,prfpset,fileUtils,effectsUtils,projectUtils}"` plus `compareVersions` / `isPremVerAtLeast` / `notify`. Import helpers through `helpers`, not by deep path — but note it does **not** re-export `storeSequence.ts` or `trackLocks.ts`, whose own exports still become endpoints because the scan walks every file.

## Traps

1. No JSDoc description → the function silently never becomes an endpoint.
2. Route name comes from the **file path**, so renaming/moving a file breaks every AHK caller of it.
3. `src/generated/registry.ts` is generated; editing it is thrown away (but AHK reads its timestamp, so regenerate rather than hand-patch).
4. AHK caches the func map by `registry.ts` timestamp — after deploying actions, regenerate; stale cache means "unknown function".
5. Premiere mutations only stick inside `lockedAccess(() => executeTransaction(...))`, with all awaits done beforehand.
6. `await` usage across this codebase is genuinely inconsistent (`getTrackItems`, `cast`, `setSelection`, some `lockedAccess`. Read the typings, don't treat an existing call as precedent.
7. `.seconds` is lossy on non-integer frame rates; use `ticks` / `BigInt`, and keep tick times as strings when they cross to AHK.
8. Extract the selection before `clearSelection()`.
9. Keyframe creation and match-name lookups after insert must stay sequential (comments L1790/L1876).
10. AE is `require("aftereffects").app` in practice, all `any`, 1-based indexing except `selectedLayers`.
11. Premiere reports the correct **count** of audio transition track items but returns `null` objects — no `AudioTransition` wrapper class yet; `addTransitionsToEnabledAudioEditPoints` is non-functional/stubbed. Don't "discover" this again.
12. `attachProxy` is not undoable (UXP 25.6+); h265 export presets don't work; `properties.ts` says proxies can't be got/set "yet" while `custom.ts` does `attachProxy` — the latter is newer.
13. Deploy scripts copy but never delete — a removed action stays live until the client is reinstalled; install/uninstall hard-blocks while Premiere/AE is running.
14. `notify()`/`alert` doesn't exist in UXP (console only), and its fallback prefix is a hardcoded wrong function name.
15. `common/reloadPanel` wipes all module RAM state — sequence MRU and guards in `storeSequence.ts` are gone after a reload.
16. `properties.ts` uses `path.*` without `require("path")`; `setMyPreferences` `return`s inside its loop so only the first setting applies; `listAllAvailableEffects` pairs video `getMatchNames()` with audio `getDisplayNames()`. Known defects — don't imitate them.

## Verifying

- `pnpm run generate-api` and read the console: every `⚠️ Warning` is a broken/incomplete endpoint doc (missing `@param`, unsupported param type, param type outside `string | number | boolean`).
- `pnpm run check-types`, `check-lint`, `check-format`, `test`.
- Ask the running server what exists: `GET http://localhost:42401/common/getRegistryJSON` (AE: `ae/common/getRegistryJSON`). The live registry has **202** endpoints — including things nobody meant to publish (`helperfuncs/notify`, `shared/fileUtils/fileExists`, `_playground/playground/play`, `samples/general/functionWithSomeParameters`). Grep `src/generated/registry.ts` for the exact key when in doubt.
- First call when debugging: `GET /common/app/getHostInfo` (AE: `ae/custom/getHostInfo`) — APIs differ by Premiere version (razor actions only exist from 27.1). `"Premiere Pro is not connected"` = plugin not loaded / not dialled in; `"Unknown operation"` = the server hasn't reloaded `server/openapi.json` yet.
- Panel ping: `GET /custom/isPanelOpen` → `uxp visible=true`; reload via `GET /common/reloadPanel`.
- AHK side: `Prem.__remoteUXP('<route>', …)` / `AE.__remoteUXP('ae/<route>', …)`; "Unable to connect to localhost server" is usually the Docker container being down.
- **Never experiment on the user's real sequence.** Sandbox: `cloneActiveSequence?name=__EXPERIMENT_x&activate=true` → test scoped to one track → compare against `getClips` snapshots → `setActiveSequence?nameOrGuid=<original>` → `deleteSequence?nameOrGuid=<clone guid>`. Project-level test items get the `__EXPERIMENT_` prefix and are removed with `removeProjectItem`. Never call `saveProject`.
