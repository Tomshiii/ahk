/**
 * @fileoverview Tomshi functions
 * @aiDisclosure I'm not incredibly versed in typescript - I could mostly follow along with CEP logic but a lot of the coding patterns in UXP go relatively over my head (namely transactions, promise's, async vs sync, etc). As such I tend to use Claude to write/convert functions. Always happy to receive any pull requests to replace ai code with stronger code.
 */

import * as common from "./common";
import * as prop from "./properties";
import * as helpers from "./helperfuncs";
import type { EffectEntry, PropertyEntry } from "./helperfuncs";

import type {
    premierepro,
    Sequence,
    TickTime,
    VideoTrack,
    TrackItemSelection,
    AudioClipTrackItem,
    VideoClipTrackItem,
    ProjectItem,
    Project,
    AppPreference
} from "@adobe/premierepro";

// eslint-disable-next-line @typescript-eslint/no-require-imports
const ppro = require("premierepro") as premierepro;
const { Constants } = ppro;
const openSequences = new Set<string>();
import * as uxp from "uxp";

/**
 * saves the current project
 * @returns {boolean}
 */
export async function save(): Promise<Boolean> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;

    return !!project.save();
}

/**
 * focuses the desired sequence. may cause issues with current selection if you try to focus a sequence that is no longer open
 * @param {String} [ID] the id of the sequence
 * @returns {boolean}
 * @version 26.3.0
 */
export async function focusSequence(ID: string): Promise<boolean | string> {
    if (!(await helpers.isPremVerAtLeast("26.3.0")))
        return "null_version_26.3"

    const project = await ppro.Project.getActiveProject();
    if (!project) return false;
    const origSeq = await project.getActiveSequence();
    const origGUID = await ppro.Guid.toString(origSeq.guid)
    const origSelection = await origSeq.getSelection();

    // Extract the actual items now, before any clearSelection() call empties out origSelection along with the sequence's live selection state.
    const origItems = await origSelection.getTrackItems();
    const guid = await ppro.Guid.fromString(ID);
    if (!guid) return false;

    const sequences = await project.getSequences();
    if (!sequences || sequences.length === 0) return false;

    let sequence = null;
    for (let i = 0; i < sequences.length; i++) {
        var seqGUID = String(sequences[i].guid);
        if (String(seqGUID) == ID) {
            sequence = true;
            break;
        }
    }
    if (!sequence) return false;

    const selectedSequence = await project.getSequence(guid);
    if (!selectedSequence) return false;

    await project.setActiveSequence(selectedSequence);
    const newSeq = await project.getActiveSequence();
    const newGUID = await ppro.Guid.toString(newSeq.guid)
    if (String(origGUID) == String(newGUID)) {
        await origSeq.clearSelection();
        await newSeq.clearSelection();

        let ok = false;
        await ppro.TrackItemSelection.createEmptySelection((newSelection) => {
            for (const item of origItems) {
                newSelection.addItem(item, true);
            }
            ok = origSeq.setSelection(newSelection);
        });
        return ok;
    }
    return true;
}

/**
 * opens the desired sequence
 * @param {String} [ID] the id of the sequence
 * @returns {boolean}
 */
export async function openSequence(ID: string): Promise<boolean> {
    const project = await ppro.Project.getActiveProject();
    const origSequence = await project.getActiveSequence();
    if (!project || !origSequence) return false;

    const guid = await ppro.Guid.fromString(ID);
    const SEQguid = await ppro.Guid.toString(origSequence.guid);
    if (!guid) return false;
    if (SEQguid == ID) return true;

    const selectedSequence = await project.getSequence(guid);
    return await project.openSequence(selectedSequence);
}

/**
 * Closes sequences in the active project.
 * @param allExcept - if true, closes every sequence except the active one;
 *                    if false (default), closes only the active sequence.
 * @returns {Promise<void>}
 */
export async function closeActiveSequence(allExcept: boolean = false): Promise<void> {
    const activeProj = await ppro.Project.getActiveProject();
    const activeSeq = await common.getActiveSequence();
    if (!activeProj || !activeSeq) return;

    const activeID = activeSeq.guid.toString();

    if (!allExcept) {
        await activeProj.closeSequence(activeSeq);
        return;
    }

    const allSequences = await activeProj.getSequences();
    for (const seq of allSequences) {
        if (seq.guid.toString() !== activeID) {
            await activeProj.closeSequence(seq);
        }
    }
}

/**
 * Moves the playhead by a number of seconds, snapped to the frame grid.
 * @param {Integer} seconds Positive moves forward, negative moves backward.
 */
export async function movePlayhead(seconds: number): Promise<void> {
    if (!Number.isFinite(seconds) || seconds === 0) return;
    const sequence = await common.getActiveSequence();
    if (!sequence) return;

    const [settings, currentPos] = await Promise.all([
        sequence.getSettings(),
        sequence.getPlayerPosition(),
    ]);
    const frameRate = settings.getVideoFrameRate();
    const offset = ppro.TickTime.createWithSeconds(Math.abs(seconds));

    let newTime = seconds < 0
        ? currentPos.subtract(offset)
        : currentPos.add(offset);

    if (newTime.ticksNumber < 0) {
        newTime = ppro.TickTime.createWithSeconds(0);
    }

    await sequence.setPlayerPosition(newTime.alignToNearestFrame(frameRate));
}

/**
 * Moves the playhead by a number of frames, snapped to the frame grid.
 * @param {Integer} frames Positive moves forward, negative moves backward.
 */
export async function movePlayheadFrames(frames: number): Promise<void> {
    if (!Number.isInteger(frames) || frames === 0) return;

    const sequence = await common.getActiveSequence();
    if (!sequence) return;

    const [settings, currentPos] = await Promise.all([
        sequence.getSettings(),
        sequence.getPlayerPosition(),
    ]);

    const frameRate = settings.getVideoFrameRate();
    const offset = ppro.TickTime.createWithFrameAndFrameRate(Math.abs(frames), frameRate);
    const base = currentPos.alignToNearestFrame(frameRate);
    let newTime = frames < 0 ? base.subtract(offset) : base.add(offset);
    if (newTime.ticksNumber < 0) {
        newTime = ppro.TickTime.createWithSeconds(0);
    }

    await sequence.setPlayerPosition(newTime);
}

/**
 * returns the current playhead position in ticks
 * @returns {string | false}
 */
export async function getPlayheadPosTicks(): Promise<string | false> {
    const sequence = await common.getActiveSequence();
    if (!sequence) return false;

    const currentPos = await sequence.getPlayerPosition();
    return String(currentPos.ticks);
}

/**
 * sets the playhead position
 * @param {string} [ticks] the position in ticks to set the playhead
 * @returns {boolean}
 */
export async function setPlayheadPosTicks(ticks: string): Promise<boolean> {
    const sequence = await common.getActiveSequence();
    if (!sequence) return false;

    return await sequence.setPlayerPosition(ppro.TickTime.createWithTicks(ticks));
}

/**
 * close current active clip at source monitor
 * @returns {void}
 */
export async function closeClipSourceMon(): Promise<any> {
    return ppro.SourceMonitor.closeClip();
}

/**
 * close all clips at source monitor
 * @returns {void}
 */
export async function closeAllClipSourceMon(): Promise<any> {
    return ppro.SourceMonitor.closeAllClips();
}

/**
 * deselect all trackitems
 * @returns {void}
 */
export async function deselectAll(): Promise<void> {
    const sequence = await common.getActiveSequence();
    if (!sequence) return;

    return await sequence.clearSelection();
}

/**
 * set the sequence zero point
 * @param {number} [frames] the amount of frames. will automatically be converted for the current sequence
 * @returns {void}
 */
export async function setZeroPoint(frames: number): Promise<void> {
    const project = await ppro.Project.getActiveProject();
    const sequence = await common.getActiveSequence();
    if (!sequence) return;
    const settings = await sequence.getSettings();
    const frameRate = settings.getVideoFrameRate(); // synchronous method call
    const offset = ppro.TickTime.createWithFrameAndFrameRate(frames, frameRate);

    const current = await sequence.getZeroPoint();
    if (current.equals(offset)) return;

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            compoundAction.addAction(sequence.createSetZeroPointAction(offset));
        }, "Set Zero Point");
    });
}

/**
 * determine if there is a selection
 * @returns {boolean}
 */
export async function isSelected(): Promise<boolean> {
    const items = await common.getSelectedTrackItems();
    if (!items || items.length === 0) return false;
    return true;
}

/**
 * determine if there is a single selection
 * @returns {boolean}
 */
export async function isSelectedSingle(): Promise<boolean> {
    const items = await common.getSelectedTrackItems();
    if (items.length !== 1) return false;
    return true;
}

/**
 * determine if there is a selection of multiple clips
 * @returns {boolean}
 */
export async function isSelectedMultiple(): Promise<boolean> {
    const items = await common.getSelectedTrackItems();
    if (!items || items.length <= 1) return false;

    return true;
}

/**
 * determines if any of the selected clips are audio files
 */
export async function isSelectedAudio(): Promise<boolean> {
    const items = await common.getSelectedTrackItems();
    if (!items || items.length === 0) return false;

    return items.some((item) => item instanceof ppro.AudioClipTrackItem);
}

/**
 * determine if there is a selection. if there is, return it
 * @returns {TrackItemSelection}
 */
export async function isSelectedReturn(): Promise<TrackItemSelection | false> {
    const items = await common.getSelectedTrackItems();
    if (!items || items.length === 0) return false;
    return items;
}

/**
 * determine if the first selected clip is enabled
 * @returns {boolean}
 */
export async function isClipEnabled(): Promise<boolean> {
    const sequence = await common.getActiveSequence();
    if (!sequence) return false;

    const items = await isSelectedReturn();
    if (!items) return false;
    const isDisabled = await items[0].isDisabled();
    if (isDisabled == true)
        return false;
    return true;
}

/**
 * toggles selected clips
 * @returns {void}
 */
export async function toggleEnabled(): Promise<void> {
    const [project, items] = await Promise.all([
        ppro.Project.getActiveProject(),
        common.getSelectedTrackItems(),
    ]);
    if (!project) return;
    if (!items || items.length === 0) return;

    const states = await Promise.all(items.map((item) => item.isDisabled()));

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            for (let i = 0; i < items.length; i++) {
                const action = items[i].createSetDisabledAction(!states[i]);
                compoundAction.addAction(action);
            }
        }, "Toggle Enabled");
    });
}

/**
 * return the audio track count
 * @returns {String | null}
 */
export async function getAudioTracks(): Promise<string | null> {
    const sequence = await common.getActiveSequence();
    if (!sequence) return null;

    return String(await sequence.getAudioTrackCount());
}

/**
 * return the video track count
 * @returns {String | null}
 */
export async function getVideoTracks(): Promise<string | null> {
    const sequence = await common.getActiveSequence();
    if (!sequence) return null;

    return String(await sequence.getVideoTrackCount());
}

/**
 * returns the current selection in the project panel
 * @returns {boolean | ProjectItem}
 */
export async function getProjectSelection(): Promise<boolean | ProjectItem> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;

    const selection = await ppro.ProjectUtils.getSelection(project);
    if (!selection) return false;

    const items = await selection.getItems();
    if (!items || items.length === 0) return false;
    return items;
}

/**
 * determine if the currently selected project item is a sequence
 * @returns {boolean}
 */
export async function projectSelectionIsSequence(): Promise<boolean> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;

    const items = await getProjectSelection();
    if (!items) return false;

    const selectedId = await items[0].getId();
    const sequences = await helpers.findSequenceByProjectItemId(project, selectedId);
    if (!sequences) return false;

    return true;
}

/**
 * determines if the currently selected clipitem is a sequence
 * @returns {boolean}
 */
export async function clipSelectionIsSequence(): Promise<boolean> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;

    const selection = await isSelectedReturn();
    if (!selection) return false;

    const projItem = await selection[0].getProjectItem();
    const selectedId = await projItem.getId();

    const sequences = await helpers.findSequenceByProjectItemId(project, selectedId);
    if (!sequences) return false;

    return true;
}

/**
 * returns the current project selection and ensures the selected item is a sequence
 * @returns {Sequence | false}
 */
export async function getSelectedProjectItemSequence() {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;

    const selection = await getProjectSelection();
    if (!selection) return false;

    const selectedId = await selection[0].getId();

    const sequence = await helpers.findSequenceByProjectItemId(project, selectedId)
    if (!sequence) return false;
    return sequence;
}

/**
 * Export selected project item using premiere's renderer
 * @param {string} [outputPath] the folder path you want the file to be exported to
 * @param {string} [presetPath] the path of the preset you wish to use to render the file (note: h265 presets will not work)
 * @returns {string | false}
 */
export async function renderInPrem(outputPath: string, presetPath: string): Promise<string | false> {
    const sequence = await getSelectedProjectItemSequence();
    if (!sequence) return false;

    outputPath = outputPath.replace(/\//g, "\\");
    presetPath = presetPath.replace(/\//g, "\\");

    const [rawExtension, encoder] = await Promise.all([
        ppro.EncoderManager.getExportFileExtension(sequence, presetPath),
        ppro.EncoderManager.getManager(),
    ]);
    if (!rawExtension) return false;
    const extension = rawExtension.startsWith(".") ? rawExtension : "." + rawExtension;

    const baseName = sequence.name;
    let finalPath = outputPath + "\\" + baseName;
    let counter = 1;

    while (await helpers.fileExists(finalPath + extension)) {
        console.log("file exists, incrementing:", finalPath + extension);
        finalPath = outputPath + "\\" + baseName + "_" + counter;
        counter++;
    }
    console.log("final path chosen:", finalPath + extension);

    finalPath = finalPath + extension;

    await encoder.exportSequence(
        sequence,
        ppro.Constants.ExportType.IMMEDIATELY,
        finalPath,
        presetPath
    );

    return finalPath;
}

/**
 * import file into project
 * @param {string} [filePath] a filepath to the file to import. `/` must be `//`; eg. `W://work//352. boys lore video (Main Channel)//timeline renders//Nested Sequence 57_3.mov`
 * @param {string} [importPath] a path representation of which bin to import the file into. if left blank, will default to the root
 * @param {boolean} [importAsStills]
 * @returns {boolean}
 */
export async function importFile(filePath: string, importPath: string, importAsStills: boolean): Promise<boolean> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;
    const rootBin = await project.getRootItem();
    if (!rootBin) return false;

    let targetFolder = rootBin;
    if (importPath) {
        const folder = await helpers.findOrCreateFolderPath(rootBin, importPath, true);
        if (folder) targetFolder = folder;
    }

    return project.importFiles([filePath], false, targetFolder, importAsStills);
}

/**
 * move selected clips. may cause visual bugs. see link
 * @link https://forums.creativeclouddeveloper.com/t/reatemoveaction-bugs-invisible-same-source-clip-after-move-and-av-link-breaks-on-backward-audio-move/11831
 * @param {number} seconds Positive moves the clips later, negative moves them earlier. (Signature changed: the old `subtract` boolean is gone.)
 * @returns {void}
 */
export async function moveClip(seconds: number): Promise<void> {
    if (!Number.isFinite(seconds) || seconds === 0) return;

    const project = await ppro.Project.getActiveProject();
    if (!project) return;

    const sequence = await project.getActiveSequence();
    if (!sequence) return;

    const [settings, items] = await Promise.all([
        sequence.getSettings(),
        common.getSelectedTrackItems(),
    ]);
    if (!items || items.length === 0) return;

    const subtract = seconds < 0;
    const frameRate = settings.getVideoFrameRate();
    const frames = Math.round(Math.abs(seconds) * frameRate.value);
    if (frames === 0) return;
    // Always a positive offset; direction is handled with add/subtract below
    const offset = ppro.TickTime.createWithFrameAndFrameRate(frames, frameRate);

    // gather start and end times before transaction
    const [startTimes, endTimes] = await Promise.all([
        Promise.all(items.map((item) => item.getStartTime())),
        Promise.all(items.map((item) => item.getEndTime())),
    ]);

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction: any) => {
            for (let i = 0; i < items.length; i++) {
                const newStart = subtract ? startTimes[i].subtract(offset) : startTimes[i].add(offset);
                const newEnd = subtract ? endTimes[i].subtract(offset) : endTimes[i].add(offset);
                compoundAction.addAction(items[i].createSetStartAction(newStart));
                compoundAction.addAction(items[i].createSetEndAction(newEnd));
            }
        }, "Move Clip");
    });
}

/**
 * enable or disable all selected clips
 * @param {boolean} [enabled]
 * @returns {void}
 */
export async function setAllEnabledDisabled(enabled: boolean): Promise<void> {
    const [project, items] = await Promise.all([
        ppro.Project.getActiveProject(),
        common.getSelectedTrackItems(),
    ]);
    if (!project) return;
    if (!items || items.length === 0) return;

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            for (let i = 0; i < items.length; i++) {
                const action = items[i].createSetDisabledAction(!enabled);
                compoundAction.addAction(action);
            }
        }, "Set Enabled/Disabled");
    });

    return;
}

/**
 * removes clips from the current selection based on their disabled state
 * @param {boolean} [removeDisabled] true (default) deselects disabled clips, keeping only enabled ones. false deselects enabled clips, keeping only disabled ones
 * @returns {boolean} true if the selection was updated (or already matched), false if there was nothing to act on
 */
export async function filterSelectionByDisabled(removeDisabled: boolean = true): Promise<boolean> {
    const [sequence, items] = await Promise.all([
        common.getActiveSequence(),
        common.getSelectedTrackItems(),
    ]);
    if (!sequence) return false;
    if (!items || items.length === 0) return false;

    const states = await Promise.all(items.map((item) => item.isDisabled()));
    const kept = items.filter((_, i) => states[i] !== removeDisabled);

    // nothing to remove, leave the selection untouched
    if (kept.length === items.length) return true;

    await sequence.clearSelection();
    if (kept.length === 0) return true;

    let ok = false;
    await ppro.TrackItemSelection.createEmptySelection((newSelection) => {
        for (const item of kept) {
            newSelection.addItem(item, true);
        }
        ok = sequence.setSelection(newSelection);
    });
    return ok;
}

/**
 * selects every clip under the playhead on all tracks (video and audio), ignoring track targeting.
 * Like "Select Clip at Playhead", but not limited to targeted tracks.
 * @param {string} [restoreTicks] if given, the playhead is moved back to this tick position right after selecting. Not awaited, since Premiere's seek is slow (~200ms) and nothing depends on it
 * @param {boolean} [includeVideo] include video tracks (default true)
 * @param {boolean} [includeAudio] include audio tracks (default true)
 * @param {boolean} [skipLocked] skip clips on locked tracks (default false). Requires Premiere 27.1.0+, ignored otherwise
 * @returns {boolean} true if a selection was set, false if there was nothing under the playhead
 */
export async function selectAllClipsAtPlayhead(
    restoreTicks: string = "",
    includeVideo: boolean = true,
    includeAudio: boolean = true,
    skipLocked: boolean = false
): Promise<boolean> {
    const sequence = await common.getActiveSequence();
    if (!sequence) return false;

    const [playerPosition, videoTrackCount, audioTrackCount] = await Promise.all([
        sequence.getPlayerPosition(),
        includeVideo ? sequence.getVideoTrackCount() : 0,
        includeAudio ? sequence.getAudioTrackCount() : 0,
    ]);

    const [videoHits, audioHits] = await Promise.all([
        videoTrackCount > 0 ? helpers.gatherClipsAtTime(sequence, videoTrackCount, playerPosition, true) : [],
        audioTrackCount > 0 ? helpers.gatherClipsAtTime(sequence, audioTrackCount, playerPosition, false) : [],
    ]);

    let hits = [...videoHits, ...audioHits];

    if (skipLocked && await helpers.isPremVerAtLeast("27.1.0")) {
        const lockedVideo = new Set<number>();
        const lockedAudio = new Set<number>();
        await Promise.all([
            ...Array.from({ length: videoTrackCount }, async (_, i) => {
                if ((await sequence.getVideoTrack(i))?.locked) lockedVideo.add(i);
            }),
            ...Array.from({ length: audioTrackCount }, async (_, i) => {
                if ((await sequence.getAudioTrack(i))?.locked) lockedAudio.add(i);
            }),
        ]);
        hits = [
            ...videoHits.filter((h) => !lockedVideo.has(h.trackIndex)),
            ...audioHits.filter((h) => !lockedAudio.has(h.trackIndex)),
        ];
    }

    // no clearSelection(): setSelection replaces the current selection
    let ok = false;
    if (hits.length > 0) {
        await ppro.TrackItemSelection.createEmptySelection((newSelection) => {
            for (const hit of hits) {
                newSelection.addItem(hit.item, true);
            }
            ok = sequence.setSelection(newSelection);
        });
    }

    // deliberately not awaited so the caller isn't held up by Premiere's slow seek
    if (restoreTicks) {
        Promise.resolve(sequence.setPlayerPosition(ppro.TickTime.createWithTicks(restoreTicks))).catch(() => { });
    }
    return ok;
}

/**
 * setup premiere bin structure, optionally seeding "_Assets/01_Other" with standard assets
 * (adjustment layers, mattes, blank audio, etc.) copied out of a template project.
 *
 * @param {string} [templateProjectPath] absolute path to a template .prproj to pull standard assets from. Step is skipped if omitted.
 * @param {boolean} [includeOptionalAssets] also copy Black Video / Color Matte / Bars and Tone / blank audio, not just the adjustment layers
 * @returns {void}
 */
export async function setupProjBin(
    templateProjectPath?: string,
    includeOptionalAssets: boolean = true
): Promise<void> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return;

    const rootItem = await project.getRootItem();
    if (!rootItem) return;

    const ROOTBINS = ["_Assets", "_linked comps & renders", "_Sequences"];
    const SUBBINS = [
        "01_Other",
        "02_Images",
        "03_sfx",
        "04_Music",
        "05_Other Audio",
        "06_Videos",
        "07_Other Assets"
    ];
    const TEMPLATE_ADJUSTMENT_LAYERS = [
        "_colour_adjust layer",
        "_members",
        "_members_bonus",
        "_transform_adjust layer",
        "Adjustment Layer"
    ];

    const TEMPLATE_OPTIONAL_ASSETS = [
        "Black Video",
        "Color Matte_white",
        "Bars and Tone - Rec 709",
        "blank.wav",
        "blank_long.wav"
    ];

    async function getChildNames(folder: any): Promise<string[]> {
        const items = await folder.getItems();
        const names: string[] = [];
        for (let i = 0; i < items.length; i++) {
            names.push(items[i].name);
        }
        return names;
    }

    const rootChildren = await getChildNames(rootItem);

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            for (const binName of ROOTBINS) {
                if (!rootChildren.includes(binName)) {
                    compoundAction.addAction(rootItem.createBinAction(binName, false));
                }
            }
            if (!rootChildren.includes("_Status:Offline")) {
                compoundAction.addAction(rootItem.createSmartBinAction("_Status:Offline", "Offline"));
            }
        }, "Setup Project Bins");
    });

    await new Promise(resolve => setTimeout(resolve, 500));

    const assetsBin = await helpers.findOrCreateFolderPath(rootItem, "_Assets", false);
    if (!assetsBin) return;

    const assetsChildren = await getChildNames(assetsBin);

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            for (const binName of SUBBINS) {
                if (!assetsChildren.includes(binName)) {
                    compoundAction.addAction(assetsBin.createBinAction(binName, false));
                }
            }
        }, "Setup Assets Sub-Bins");
    });

    if (!templateProjectPath) return;

    await new Promise(resolve => setTimeout(resolve, 500));

    // "01_Other" is guaranteed to exist by now, so createIfMissing isn't needed here
    const otherBin = await helpers.findOrCreateFolderPath(rootItem, "_Assets/01_Other", false);
    if (!otherBin) return;

    // Skip names already present, so re-running this is a no-op for items already imported
    const otherBinChildren = await getChildNames(otherBin);

    // Stage the entire template project in a throwaway bin at root so its full
    // contents don't dump directly into the project panel
    const stagingFolder = await helpers.findOrCreateFolderPath(rootItem, "__TemplateImportStaging__", true);
    if (!stagingFolder) return;

    // Equivalent of File > Import > picking a .prproj — brings in the ENTIRE
    // template project's bin structure, nested under a bin named after the file
    const importSuccess = await project.importFiles(
        [templateProjectPath],
        true,
        stagingFolder,
        false
    );

    if (!importSuccess) {
        await project.lockedAccess(() => {
            return project.executeTransaction((compoundAction) => {
                compoundAction.addAction(rootItem.createRemoveItemAction(stagingFolder));
            }, "Remove Template Import Staging Bin");
        });
        return;
    }

    await new Promise(resolve => setTimeout(resolve, 500));

    // The template's own "01_Other" bin will be nested somewhere inside the
    // imported wrapper bin (named after the template file) — location is dynamic,
    // so this uses matchFolders rather than a fixed path
    const templateOtherBin = await helpers.searchForItemByName(stagingFolder, "01_Other", true);

    if (templateOtherBin) {
        const wantedNames = includeOptionalAssets
            ? [...TEMPLATE_ADJUSTMENT_LAYERS, ...TEMPLATE_OPTIONAL_ASSETS]
            : TEMPLATE_ADJUSTMENT_LAYERS;

        const sourceItems = await templateOtherBin.getItems();
        const matches = sourceItems.filter((item: any) =>
            wantedNames.includes(item.name) && !otherBinChildren.includes(item.name)
        );

        await project.lockedAccess(() => {
            return project.executeTransaction((compoundAction) => {
                for (const item of matches) {
                    compoundAction.addAction(otherBin.createMoveItemAction(item, otherBin));
                }
                compoundAction.addAction(rootItem.createRemoveItemAction(stagingFolder));
            }, "Import Template Assets Into 01_Other");
        });
    } else {
        await project.lockedAccess(() => {
            return project.executeTransaction((compoundAction) => {
                compoundAction.addAction(rootItem.createRemoveItemAction(stagingFolder));
            }, "Remove Template Import Staging Bin");
        });
    }

    const audSeq = "Main Sequence-for audio"
    const audSeqExists = await helpers.searchForItemByName(rootItem, audSeq)
    if (!audSeqExists) {
        await helpers.importSequencesFromProject(project, templateProjectPath, audSeq);
    }
}

/**
 * make all video tracks of the curret sequence visible
 * @returns {void}
 */
export async function unhideAllVideoTracks(): Promise<void> {
    const sequence = await common.getActiveSequence();
    if (!sequence) return;

    const trackCount = await sequence.getVideoTrackCount();
    await Promise.all(
        Array.from({ length: trackCount }, async (_, i) => {
            const track = await sequence.getVideoTrack(i);
            await track.setMute(false);
        })
    );
}

/**
 * unmute all audio tracks
 * @returns {void}
 */
export async function unmuteAllTracks(): Promise<void> {
    const sequence = await common.getActiveSequence();
    if (!sequence) return;

    const trackCount = await sequence.getAudioTrackCount();
    await Promise.all(
        Array.from({ length: trackCount }, async (_, i) => {
            const track = await sequence.getAudioTrack(i);
            await track.setMute(false);
        })
    );
}

/**
 * this function expects a `|` delimited list of param/value pairs; x-y-z|x2-y-z2 where `x` is the name of the setting in premiere's settings object, `y` is the new value, `z` is either `true`/`false` to determine if the `y` value should be interpreted as a number instead of as a string
 * params/values must be distinguished by `-` and settings must be separated by `|`.
 * ie. videoFrameHeight-2160-true|videoFrameWidth-3840-true|videoFrameRate-29.97-true
 * @param {string} [params]
 * @returns {string | void}
 */
export async function setSeqSettings(params: string): Promise<string | void> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return;

    const sequence = await common.getActiveSequence();
    if (!sequence) return;

    const settings = await sequence.getSettings();
    if (!settings) return;

    for (const v of params.split("|")) {
        const split = v.split("-");
        const key = split[0];
        const value = split[1];

        switch (key) {
            case "videoFrameRate": {
                const frameRate = ppro.FrameRate.createWithValue(Number(value));
                await settings.setVideoFrameRate(frameRate);
                break;
            }
            case "videoFrameHeight": {
                const rect = await settings.getVideoFrameRect();
                rect.height = Number(value);
                await settings.setVideoFrameRect(rect);
                break;
            }
            case "videoFrameWidth": {
                const rect = await settings.getVideoFrameRect();
                rect.width = Number(value);
                await settings.setVideoFrameRect(rect);
                break;
            }
            case "videoFieldType":
                await settings.setVideoFieldType(Number(value));
                break;
            case "videoPixelAspectRatio":
                await settings.setVideoPixelAspectRatio(value);
                break;
            case "compositeInLinearColor":
                await settings.setCompositeInLinearColor(value === "true");
                break;
            case "maximumBitDepth":
                await settings.setMaximumBitDepth(value === "true");
                break;
            case "maxRenderQuality":
                await settings.setMaxRenderQuality(value === "true");
                break;
            case "previewCodec":
                await settings.setPreviewCodec(value);
                break;
            case "previewFileFormat":
                await settings.setPreviewFileFormat(value);
                break;
            case "audioDisplayFormat":
                await settings.setAudioDisplayFormat(value as any);
                break;
            case "audioSampleRate": {
                const frameRate = ppro.FrameRate.createWithValue(Number(value));
                await settings.setAudioSampleRate(frameRate);
                break;
            }
            case "editingMode":
                await settings.setEditingMode(value);
                break;
            case "previewFrameRect": {
                const rect = await settings.getPreviewFrameRect();
                const [width, height] = value.split("x").map(Number);
                rect.width = width;
                rect.height = height;
                await settings.setPreviewFrameRect(rect);
                break;
            }
            case "videoDisplayFormat":
                await settings.setVideoDisplayFormat(value as any);
                break;
        }
    }

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            compoundAction.addAction(sequence.createSetSettingsAction(settings));
        }, "Set Sequence Settings");
    });
}

/**
 * toggle linear colour for the active sequence
 * @param {boolean} [enableMaxRenderQual]
 * @returns {boolean | string}
 */
export async function toggleLinearColour(enableMaxRenderQual: boolean): Promise<boolean | string> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return "failure";

    const sequence = await common.getActiveSequence();
    if (!sequence) return "failure";

    const settings = await sequence.getSettings();
    if (!settings) return "failure";

    const current = await settings.getCompositeInLinearColor();
    const newValue = !current;

    await settings.setCompositeInLinearColor(newValue);

    if (newValue === true && enableMaxRenderQual === true) {
        await settings.setMaxRenderQuality(true);
    }

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            compoundAction.addAction(sequence.createSetSettingsAction(settings));
        }, "Toggle Linear Colour");
    });

    return newValue;
}

/**
 * Recursively find the folder path (as a string) containing the item with the given nodeId.
 * @returns "" if the item lives directly under rootItem, or null if not found at all.
 */
export async function findItemBinPath(bin: any, targetId: string, currentPath: string): Promise<string | null> {
    const folder = await ppro.FolderItem.cast(bin);
    const children = await folder.getItems();

    for (let i = 0; i < children.length; i++) {
        const child = children[i];
        if (!child) continue;

        const childId = await child.getId();

        if (child.type !== 2 && childId.toString() === targetId.toString()) {
            return currentPath;
        }

        if (child.type === 2) {
            const nextPath = currentPath ? `${currentPath}/${child.name}` : child.name;
            const found = await findItemBinPath(child, targetId, nextPath);
            if (found !== null) return found;
        }
    }
    return null;
}

/**
 * returns the bin path of a selected sequence
 */
export async function getSelectionBinPath(): Promise<false | string> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;
    const selection = await getProjectSelection();
    if (!selection) return false;
    const selectedItem = selection[0];

    // optional: confirm it's actually a sequence
    const isSequence = await getSelectedProjectItemSequence();
    if (!isSequence) return false;

    const selectedId = await selectedItem.getId();

    const rootItem = await project.getRootItem();
    const path = await findItemBinPath(rootItem, selectedId, "");
    return path !== null ? path : "";
}

/**
 * move selected projectitems to a desired bin. the bin will be created if it doesn't exist
 * @returns {boolean}
 */
export async function moveToAssetsBin(folderPath: string): Promise<boolean> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;

    const selection = await getProjectSelection();
    if (!selection) return false;

    const rootItem = await project.getRootItem();
    if (!rootItem) return false;

    const targetFolder = await helpers.findOrCreateFolderPath(rootItem, folderPath, true);
    if (!targetFolder) return false;

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            for (let i = 0; i < selection.length; i++) {
                compoundAction.addAction(targetFolder.createMoveItemAction(selection[i], targetFolder));
            }
        }, "Move To Bin");
    });

    return true;
}

/**
 * organise project. expects my folder layout
 * @param {string} ignoreLabelIndices comma-delimited color label indices to ignore, e.g. "0, 7, 12"
 * @returns {void}
 */
export async function organiseProject(ignoreLabelIndices: string = ""): Promise<void> {
    await setupProjBin();
    const project = await ppro.Project.getActiveProject();
    if (!project) return;

    const ignored = new Set<number>(
        ignoreLabelIndices
            .split(",")
            .map(s => s.trim())
            .filter(s => s !== "")
            .map(Number)
            .filter(n => Number.isInteger(n) && n >= 0)
    );

    const rootItem = await project.getRootItem();
    if (!rootItem) return;
    const root = await ppro.FolderItem.cast(rootItem);

    const rootChildren = await root.getItems();

    let imageFolder: any = null;
    let videoFolder: any = null;
    let linkedCompsFolder: any = null;

    // find existing folders
    for (let i = 0; i < rootChildren.length; i++) {
        const child = rootChildren[i];
        if (child.type !== 2) continue;

        if (child.name === "_Assets") {
            const assetsFolder = await ppro.FolderItem.cast(child);
            const assetsChildren = await assetsFolder.getItems();
            for (let j = 0; j < assetsChildren.length; j++) {
                const name = assetsChildren[j].name;
                if (name === "Images" || name === "02_Images") {
                    imageFolder = await ppro.FolderItem.cast(assetsChildren[j]);
                } else if (name === "Videos" || name === "06_Videos") {
                    videoFolder = await ppro.FolderItem.cast(assetsChildren[j]);
                }
            }
        } else if (child.name === "_linked comps & renders") {
            linkedCompsFolder = await ppro.FolderItem.cast(child);
        }
    }

    // create missing folders
    const foldersToCreate: string[] = [];
    if (!imageFolder) foldersToCreate.push("02_Images");
    if (!videoFolder) foldersToCreate.push("06_Videos");
    if (!linkedCompsFolder) foldersToCreate.push("_linked comps & renders");

    if (foldersToCreate.length > 0) {
        await project.lockedAccess(() => {
            return project.executeTransaction((compoundAction) => {
                for (const name of foldersToCreate) {
                    compoundAction.addAction(root.createBinAction(name, false));
                }
            }, "Create Missing Folders");
        });
        await new Promise(resolve => setTimeout(resolve, 500));

        const updatedChildren = await root.getItems();
        for (let i = 0; i < updatedChildren.length; i++) {
            const name = updatedChildren[i].name;
            if (!imageFolder && name === "02_Images") imageFolder = await ppro.FolderItem.cast(updatedChildren[i]);
            if (!videoFolder && name === "06_Videos") videoFolder = await ppro.FolderItem.cast(updatedChildren[i]);
            if (!linkedCompsFolder && name === "_linked comps & renders") linkedCompsFolder = await ppro.FolderItem.cast(updatedChildren[i]);
        }
    }

    // categorise items
    const imageExts = ["jpg", "jpeg", "png", "webp", "heic", "gif"];
    const videoExts = ["mp4", "mov", "avi", "mkv"];
    const images: any[] = [];
    const videos: any[] = [];
    const linkedComps: any[] = [];

    const freshRootChildren = await root.getItems();
    for (let i = 0; i < freshRootChildren.length; i++) {
        const item = freshRootChildren[i];
        // skip items with an ignored color label
        if (ignored.size > 0 && ignored.has(await item.getColorLabelIndex())) continue;

        const name: string = item.name;
        const ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase();

        if (
            (ext === "aep" && (name.toLowerCase().includes("linked comp"))) ||
            name.substring(name.length - 17).toLowerCase() === ".aep_rendered.mov" ||
            name.substring(0, 15).toLowerCase() === "nested sequence"
        ) {
            linkedComps.push(item);
        } else if (imageExts.includes(ext)) {
            images.push(item);
        } else if (videoExts.includes(ext)) {
            videos.push(item);
        }
    }

    // move items
    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            for (const item of images) compoundAction.addAction(imageFolder.createMoveItemAction(item, imageFolder));
            for (const item of videos) compoundAction.addAction(videoFolder.createMoveItemAction(item, videoFolder));
            for (const item of linkedComps) compoundAction.addAction(linkedCompsFolder.createMoveItemAction(item, linkedCompsFolder));
        }, "Organise Project");
    });
}

/**
 * adjust the audio levels of all selected clips
 * @param {number} [levelInDb] the value to adjust by
 * @returns {void}
 */
export async function changeAllAudioLevels(levelInDb: number): Promise<void> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return;

    const sequence = await common.getActiveSequence();
    if (!sequence) return;

    const [selection, playerPosition] = await Promise.all([
        sequence.getSelection(),
        sequence.getPlayerPosition(),
    ]);
    if (!selection) return;

    const items = await selection.getTrackItems();
    if (!items || items.length === 0) return;

    const results = await Promise.all(items.map(async (item) => {
        if (item.constructor.name !== "AudioClipTrackItem") return null;

        const chain = await item.getComponentChain();
        if (!chain) return null;

        const component = await chain.getComponentAtIndex(0);
        if (!component) return null;

        const param = await component.getParam(1);
        if (!param) return null;

        const isTimeVarying = await param.isTimeVarying();

        let currentValue: number;
        let keyframe: any;

        if (isTimeVarying) {
            const [startTime, inPoint] = await Promise.all([
                item.getStartTime(),
                item.getInPoint(),
            ]);
            const clipPos = inPoint.add(playerPosition.subtract(startTime));

            const valueAtTime = await param.getValueAtTime(clipPos);
            currentValue = (valueAtTime as any).value ?? (valueAtTime as any);

            const newEncoded = helpers.dbToEncoded(helpers.encodedToDb(currentValue) + levelInDb);
            keyframe = await param.createKeyframe(newEncoded);
            keyframe.position = clipPos;
        } else {
            const startValue = await param.getStartValue();
            currentValue = (startValue.value as any).value;

            const newEncoded = helpers.dbToEncoded(helpers.encodedToDb(currentValue) + levelInDb);
            keyframe = await param.createKeyframe(newEncoded);
        }

        return { param, keyframe, isTimeVarying };
    }));
    const paramData = results.filter(
        (r): r is { param: any, keyframe: any, isTimeVarying: boolean } => r !== null
    );

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            for (const { param, keyframe, isTimeVarying } of paramData) {
                try {
                    if (isTimeVarying) {
                        compoundAction.addAction(param.createAddKeyframeAction(keyframe));
                        compoundAction.addAction(param.createSetValueAction(keyframe, true));
                    } else {
                        compoundAction.addAction(param.createSetValueAction(keyframe, true));
                    }
                } catch (e) {
                    console.log("error:", e);
                }
            }
        }, "Change Audio Levels");
    });
}

/**
 * load the desired item path into the source monitor.
 * @param {string} [itemPath] itemPath can be just a filename or a full path like "_Assets/Footage/clip.mov"
 * @returns {boolean}
 */
export async function loadInSourceMonitor(itemPath: string): Promise<boolean> {
    const loadItem = await helpers.projItemByPath(itemPath);
    if (!loadItem) return false;
    return await ppro.SourceMonitor.openProjectItem(loadItem);
}

/**
 * add a marker to the current frame
 * @param {string} [colour] the index value of the desired colour
 * @returns {void}
 */
export async function setMarker(colour: string): Promise<void> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return;

    const sequence = await common.getActiveSequence();
    if (!sequence) return;

    const [playerPosition, settings, selection] = await Promise.all([
        sequence.getPlayerPosition(),
        sequence.getSettings(),
        sequence.getSelection(),
    ]);
    const colourIndex = parseInt(colour);
    const frameRate = settings.getVideoFrameRate();

    const items = selection ? await selection.getTrackItems() : [];

    if (!items || items.length === 0) {
        const alignedPos = playerPosition.alignToFrame(frameRate);
        const sequenceMarkers = await ppro.Markers.getMarkers(sequence);
        if (!sequenceMarkers) return;

        const existingList = sequenceMarkers.getMarkers();
        const match = helpers.findMarkerAtFrame(existingList, alignedPos, frameRate);

        if (match) {
            await project.lockedAccess(() => {
                return project.executeTransaction((compoundAction) => {
                    compoundAction.addAction(match.createSetColorByIndexAction(colourIndex));
                }, "Set Sequence Marker Color");
            });
            return;
        }

        await project.lockedAccess(() => {
            return project.executeTransaction((compoundAction) => {
                compoundAction.addAction(sequenceMarkers.createAddMarkerAction(
                    "",
                    ppro.Marker.MARKER_TYPE_COMMENT,
                    alignedPos,
                    ppro.TickTime.TIME_ZERO,
                    ""
                ));
            }, "Add Sequence Marker");
        });

        await new Promise(resolve => setTimeout(resolve, 200));
        const updatedMarkers = await ppro.Markers.getMarkers(sequence);
        const updatedList = updatedMarkers.getMarkers();
        const newMarker = helpers.findMarkerAtFrame(updatedList, alignedPos, frameRate);
        if (newMarker) {
            await project.lockedAccess(() => {
                return project.executeTransaction((compoundAction) => {
                    compoundAction.addAction(newMarker.createSetColorByIndexAction(colourIndex));
                }, "Set Sequence Marker Color");
            });
        }
        return;
    }

    const processedIds = new Set<string>();

    for (let i = 0; i < items.length; i++) {
        const projItem = await items[i].getProjectItem();
        if (!projItem) continue;

        const itemId = await projItem.getId();
        if (processedIds.has(itemId.toString())) continue;
        processedIds.add(itemId.toString());

        const clipProjItem = await ppro.ClipProjectItem.cast(projItem);
        if (!clipProjItem) continue;

        // check if this project item is actually a sequence (multicam)
        let markerOwner: any = clipProjItem;

        const [isMulticam, isSeq] = await Promise.all([
            clipProjItem.isMulticamClip(),
            clipProjItem.isSequence(),
        ]);

        if (isMulticam || isSeq) {
            const seq = await clipProjItem.getSequence();
            if (seq) markerOwner = seq;
        }

        const [startTime, inPoint] = await Promise.all([
            items[i].getStartTime(),
            items[i].getInPoint(),
        ]);
        const rawClipPos = inPoint.add(playerPosition.subtract(startTime));
        const clipPos = rawClipPos.alignToFrame(frameRate);

        const markers = await ppro.Markers.getMarkers(markerOwner);
        if (!markers) continue;

        const existingMarkers = markers.getMarkers();
        const existingMarker = helpers.findMarkerAtFrame(existingMarkers, clipPos, frameRate);

        if (existingMarker) {
            await project.lockedAccess(() => {
                return project.executeTransaction((compoundAction) => {
                    compoundAction.addAction(existingMarker.createSetColorByIndexAction(colourIndex));
                }, "Set Marker Color");
            });
        } else {
            await project.lockedAccess(() => {
                return project.executeTransaction((compoundAction) => {
                    compoundAction.addAction(markers.createAddMarkerAction(
                        "",
                        ppro.Marker.MARKER_TYPE_COMMENT,
                        clipPos,
                        ppro.TickTime.TIME_ZERO,
                        ""
                    ));
                }, "Add Marker");
            });

            await new Promise(resolve => setTimeout(resolve, 200));
            const updatedMarkers = await ppro.Markers.getMarkers(markerOwner);
            const updatedList = updatedMarkers.getMarkers();
            const newMarker = helpers.findMarkerAtFrame(updatedList, clipPos, frameRate);
            if (newMarker) {
                await project.lockedAccess(() => {
                    return project.executeTransaction((compoundAction) => {
                        compoundAction.addAction(newMarker.createSetColorByIndexAction(colourIndex));
                    }, "Set Marker Color");
                });
            }
        }
    }
}

/**
 * remove marker closest to the playhead (the playhead can park inbetween frames)
 */
export async function removeMarkerAtPlayhead(): Promise<void> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return;

    const sequence = await common.getActiveSequence();
    if (!sequence) return;

    const [playerPosition, settings, selection] = await Promise.all([
        sequence.getPlayerPosition(),
        sequence.getSettings(),
        sequence.getSelection(),
    ]);
    const frameRate = settings.getVideoFrameRate();
    const alignedPos = playerPosition.alignToFrame(frameRate);

    const items = selection ? await selection.getTrackItems() : [];

    if (!items || items.length === 0) {
        // remove sequence marker
        const sequenceMarkers = await ppro.Markers.getMarkers(sequence);
        if (!sequenceMarkers) return;

        const existingList = sequenceMarkers.getMarkers();
        const match = helpers.findMarkerAtFrame(existingList, alignedPos, frameRate);

        if (match) {
            await project.lockedAccess(() => {
                return project.executeTransaction((compoundAction) => {
                    compoundAction.addAction(sequenceMarkers.createRemoveMarkerAction(match));
                }, "Remove Sequence Marker");
            });
        }
        return;
    }

    const processedIds = new Set<string>();

    for (let i = 0; i < items.length; i++) {
        const projItem = await items[i].getProjectItem();
        if (!projItem) continue;

        const itemId = await projItem.getId();
        if (processedIds.has(itemId.toString())) continue;
        processedIds.add(itemId.toString());

        const clipProjItem = await ppro.ClipProjectItem.cast(projItem);
        if (!clipProjItem) continue;

        let markerOwner: any = clipProjItem;
        const isMulticam = await clipProjItem.isMulticamClip();
        const isSeq = await clipProjItem.isSequence();
        if (isMulticam || isSeq) {
            const seq = await clipProjItem.getSequence();
            if (seq) markerOwner = seq;
        }

        const [startTime, inPoint] = await Promise.all([
            items[i].getStartTime(),
            items[i].getInPoint(),
        ]);
        const rawClipPos = inPoint.add(playerPosition.subtract(startTime));
        const clipPos = rawClipPos.alignToFrame(frameRate);

        const markers = await ppro.Markers.getMarkers(markerOwner);
        if (!markers) continue;

        const existingMarkers = markers.getMarkers();
        const match = helpers.findMarkerAtFrame(existingMarkers, clipPos, frameRate);

        if (match) {
            await project.lockedAccess(() => {
                return project.executeTransaction((compoundAction) => {
                    compoundAction.addAction(markers.createRemoveMarkerAction(match));
                }, "Remove Marker");
            });
        }
    }
}

/**
 * apply effects to all selected clips
 * @param {string} [effectName] the name of the effect
 * @returns {boolean}
 */
export async function applyEffectOnAllSelectedClips(effectName: string): Promise<boolean> {
    const [project, items] = await Promise.all([
        ppro.Project.getActiveProject(),
        common.getSelectedTrackItems(),
    ]);
    if (!project) return false;
    if (!items || items.length === 0) return false;

    const videoFilterFactory = ppro.VideoFilterFactory;
    const audioFilterFactory = ppro.AudioFilterFactory;

    // Clips are independent, so build their components in parallel. The name
    // fallbacks *within* a clip stay sequential (try one, then the next).
    const results = await Promise.all(items.map(async (item) => {
        const isVideo = item.constructor.name === "VideoClipTrackItem";

        const chain = await item.getComponentChain();
        if (!chain) return null;

        let component: any = null;

        if (isVideo) {
            const matchNames = [
                effectName,
                `AE.ADBE ${effectName}`,
                `PR.ADBE ${effectName}`,
            ];
            for (const name of matchNames) {
                try {
                    component = await videoFilterFactory.createComponent(name);
                    if (component) break;
                } catch (e) {
                    console.log(`video createComponent(${name}) failed:`, e);
                }
            }
        } else {
            try {
                component = await audioFilterFactory.createComponentByDisplayName(effectName, item);
            } catch (e) {
                console.log(`audio createComponentByDisplayName failed:`, e);
            }
            if (!component) {
                try {
                    component = await audioFilterFactory.createComponent(effectName, item);
                } catch (e) {
                    console.log(`audio createComponent failed:`, e);
                }
            }
        }

        if (!component) return null;

        return { chain, component };
    }));
    const clipData = results.filter((r): r is { chain: any, component: any } => r !== null);

    if (clipData.length === 0) return false;

    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            for (const { chain, component } of clipData) {
                try {
                    compoundAction.addAction(chain.createInsertComponentAction(component, 2));
                } catch (e) {
                    console.log("transaction error:", e);
                }
            }
        }, "Apply Effect");
    });

    return true;
}

/**
 * list all effects on selected clips in the console
 * @returns {string}
 */
export async function listEffectsOnSelectedClip(): Promise<string | false> {
    const items = await common.getSelectedTrackItems();
    if (!items || items.length === 0) return false;

    const item = items[0];
    const chain = await item.getComponentChain();
    if (!chain) return false;

    const componentCount = await chain.getComponentCount();

    const lines = await Promise.all(
        Array.from({ length: componentCount }, async (_, i) => {
            const component = await chain.getComponentAtIndex(i);
            const [displayName, matchName] = await Promise.all([
                component.getDisplayName(),
                component.getMatchName(),
            ]);
            return `${i}: ${displayName} (matchName: ${matchName})\n`;
        })
    );
    const effectsList = "Effects on clip:\n" + lines.join("");

    console.log(effectsList);
    return effectsList
}

/**
 * return all available effects. when returned as a string will be split between effects with `|` and between video/audio with `||`. replace all `||` and `|` with newlines for easy splitting
 * @returns {string}
 */
export async function listAllAvailableEffects(): Promise<string> {
    const videoFilterFactory = ppro.VideoFilterFactory;
    const audioFilterFactory = ppro.AudioFilterFactory;

    const [vidMatchNames, audMatchNames] = await Promise.all([
        videoFilterFactory.getMatchNames(),
        audioFilterFactory.getDisplayNames(),
    ]);
    console.log("all video match names:", vidMatchNames);
    console.log("all audio match names:", audMatchNames);
    return "VIDEO:||" + vidMatchNames.join("|") + "||AUDIO:||" + audMatchNames.join("|");
}

const SKIPPED_MATCH_NAMES: { [key: string]: boolean } = {
    "AE.ADBE Motion": true,
    "AE.ADBE Opacity": true,
    "AE.ADBE Anchor Point": true,
    "Internal Volume Stereo": true,
    "Internal Channel Volume Stereo": true,
    "Internal Volume Mono": true,
};

/**
 * saves all effects on a selected clip (minus defaults) to a json string and returns it
 * @returns {string}
 */
export async function saveEffectSlotJSON(): Promise<string> {
    try {
        const sequence = await common.getActiveSequence();
        if (!sequence) return "ERROR: no active sequence";

        const selection = await sequence.getSelection();
        if (!selection) return "ERROR: no selection";

        const items = await selection.getTrackItems();
        if (!items || items.length === 0) return "ERROR: no clip selected";

        // Everything below is read-only, so items, components and params are
        // resolved concurrently (Promise.all preserves ordering). Keyframe values
        // are still read one at a time within each param.
        const buckets = await Promise.all(items.map(async (item) => {
            const mediaType = item.constructor.name === "VideoClipTrackItem" ? "Video" : "Audio";

            const chain = await item.getComponentChain();
            if (!chain) return null;

            const componentCount = await chain.getComponentCount();

            // Clip timing, used to work out which time domain the keyframes are in.
            // Best-effort: if it fails we just save without origin info.
            let clipTimes: { inT: bigint, startT: bigint, durT: bigint } | null = null;
            try {
                const [inPoint, clipStart, clipDuration] = await Promise.all([
                    item.getInPoint(),
                    item.getStartTime(),
                    item.getDuration(),
                ]);
                clipTimes = {
                    inT: BigInt(inPoint.ticks),
                    startT: BigInt(clipStart.ticks),
                    durT: BigInt(clipDuration.ticks),
                };
            } catch (e) {
                console.log("saveEffectSlotJSON: could not read clip timing:", e);
            }

            const maybeEffects = await Promise.all(
                Array.from({ length: componentCount }, async (_, c): Promise<EffectEntry | null> => {
                    const component = await chain.getComponentAtIndex(c);
                    const matchName = await component.getMatchName();
                    if (SKIPPED_MATCH_NAMES[matchName]) return null;

                    const [displayName, paramCount] = await Promise.all([
                        component.getDisplayName(),
                        component.getParamCount(),
                    ]);

                    const properties = await Promise.all(
                        Array.from({ length: paramCount }, async (_, j): Promise<PropertyEntry> => {
                            const param = await component.getParam(j);
                            const paramDisplayName = param.displayName;
                            const isTimeVarying = await param.isTimeVarying();

                            const entry: PropertyEntry = { displayName: paramDisplayName, isTimeVarying };

                            if (isTimeVarying) {
                                const tickTimes = await param.getKeyframeListAsTickTimes();
                                // Sequential on purpose (matches the original behaviour)
                                entry.keyframes = [];
                                for (const tickTime of tickTimes) {
                                    const kfValue = await param.getValueAtTime(tickTime);
                                    entry.keyframes.push({
                                        time: tickTime.ticks,
                                        value: (kfValue as any)?.value ?? kfValue,
                                    });
                                }
                            } else {
                                const startValue = await param.getStartValue();
                                entry.value = (startValue?.value as any)?.value ?? startValue;
                            }

                            return entry;
                        })
                    );

                    const entry: EffectEntry = { matchName, displayName, properties };

                    // Work out whether this effect's keyframe times sit in source time
                    // (relative to the in-point) or sequence time (relative to clip start)
                    const kfTimes = properties.flatMap((p) => p.keyframes ?? []).map((k) => BigInt(k.time));
                    if (clipTimes && kfTimes.length > 0) {
                        const { inT, startT, durT } = clipTimes;
                        if (kfTimes.every((t) => t >= inT && t <= inT + durT)) {
                            entry.timeDomain = "source";
                            entry.timeOrigin = inT.toString();
                        } else if (kfTimes.every((t) => t >= startT && t <= startT + durT)) {
                            entry.timeDomain = "timeline";
                            entry.timeOrigin = startT.toString();
                        }
                    }

                    return entry;
                })
            );

            const effects = maybeEffects.filter((e): e is EffectEntry => e !== null);
            return { mediaType, effects };
        }));

        const payload = buckets.filter(
            (b): b is { mediaType: string, effects: EffectEntry[] } => b !== null
        );

        return JSON.stringify(payload);
    } catch (e: any) {
        return "ERROR in saveEffectSlotJSON: " + e.toString();
    }
}

/**
 * applies effects from file (custom JSON file or a .prpreset file)
 * @param {string} [data] either the filepath to a file generated using data from `saveEffectSlotJSON()`, a base64 encoded version of data generated by `saveEffectSlotJSON()`, or the filepath to a `.prfpset` file
 * @returns {string}
 */
export async function applyEffectSlotJSON(data: string): Promise<string> {
    let payload: { mediaType: string, effects: EffectEntry[] }[] | false;
    try {
        payload = await helpers.readAndDecodeText(data);
    } catch (e: any) {
        return "ERROR at decode/parse: " + e.toString();
    }

    if (!payload) return "ERROR: could not read/parse preset data";

    const project = await ppro.Project.getActiveProject();
    if (!project) return "ERROR: no active project";

    const sequence = await common.getActiveSequence();
    if (!sequence) return "ERROR: no active sequence";

    const selection = await sequence.getSelection();
    if (!selection) return "ERROR: no selection";

    const items = await selection.getTrackItems();
    if (!items || items.length === 0) return "ERROR: no clip selected";

    const allResults: string[] = [];

    // Items and effects stay sequential: each effect is inserted and then looked
    // up again by match name, so parallel inserts would confuse that lookup.
    for (let i = 0; i < items.length; i++) {
        const item = items[i];
        const mediaType = item.constructor.name === "VideoClipTrackItem" ? "Video" : "Audio";
        const isVideo = mediaType === "Video";

        // find matching bucket
        const bucket = payload.find(b => b.mediaType === mediaType);
        if (!bucket) {
            allResults.push(`[${mediaType}]: SKIPPED (no saved effects for this media type)`);
            continue;
        }

        const chain = await item.getComponentChain();
        if (!chain) {
            allResults.push(`[${mediaType}]: ERROR no component chain`);
            continue;
        }

        for (const fx of bucket.effects) {
            if (SKIPPED_MATCH_NAMES[fx.matchName]) {
                allResults.push(`[${mediaType}] ${fx.matchName}: SKIPPED`);
                continue;
            }

            try {
                let component: any = null;
                if (isVideo) {
                    try {
                        component = await ppro.VideoFilterFactory.createComponent(fx.matchName);
                    } catch {
                        allResults.push(`[${mediaType}] ${fx.matchName}: FAILED (video effect not found)`);
                        continue;
                    }
                } else {
                    try {
                        component = await ppro.AudioFilterFactory.createComponentByDisplayName(fx.displayName ?? fx.matchName, item);
                    } catch {
                        try {
                            component = await ppro.AudioFilterFactory.createComponent(fx.matchName, item);
                        } catch {
                            allResults.push(`[${mediaType}] ${fx.matchName}: FAILED (audio effect not found)`);
                            continue;
                        }
                    }
                }

                if (!component) {
                    allResults.push(`[${mediaType}] ${fx.matchName}: FAILED (component is null)`);
                    continue;
                }

                await project.lockedAccess(() => {
                    return project.executeTransaction((compoundAction) => {
                        compoundAction.addAction(chain.createInsertComponentAction(component, 2));
                    }, "Insert Effect");
                });

                await new Promise(resolve => setTimeout(resolve, 200));

                const newChain = await item.getComponentChain();
                const newCount = await newChain.getComponentCount();
                let newComponent: any = null;
                for (let c = newCount - 1; c >= 0; c--) {
                    const comp = await newChain.getComponentAtIndex(c);
                    const mn = await comp.getMatchName();
                    if (mn === fx.matchName) {
                        newComponent = comp;
                        break;
                    }
                }

                if (!newComponent) {
                    allResults.push(`[${mediaType}] ${fx.matchName}: FAILED (could not find inserted component)`);
                    continue;
                }

                const paramCount = await newComponent.getParamCount();
                const keyframeShift = await helpers.computeKeyframeShift(item, fx);
                if (fx.properties.some((p) => p.isTimeVarying)) {
                    console.log(
                        `[applyEffectSlotJSON] ${fx.matchName}: domain=${fx.timeDomain ?? "none"} savedOrigin=${fx.timeOrigin ?? "n/a"} shift=${keyframeShift}`
                    );
                }

                // Kept SEQUENTIAL on purpose: creating keyframes concurrently (per param or
                // per keyframe) stopped the stored keyframes from being applied. Each keyframe
                // is created and positioned before the next one is created.
                const paramData: { param: any, keyframes?: { keyframe: any }[], staticKeyframe?: any }[] = [];

                for (let j = 0; j < fx.properties.length && j < paramCount; j++) {
                    const savedProp = fx.properties[j];
                    const param = await newComponent.getParam(j);

                    if (savedProp.isTimeVarying && savedProp.keyframes) {
                        const keyframes: { keyframe: any }[] = [];
                        const hasAnchors = fx.anchorInPoint !== undefined && fx.anchorOutPoint !== undefined;

                        if (hasAnchors) {
                            // PRESET PATH: scale keyframe timing to fit the target clip's duration
                            const anchorIn = BigInt(fx.anchorInPoint!);
                            const anchorOut = BigInt(fx.anchorOutPoint!);
                            const originalSpan = anchorOut - anchorIn;

                            const clipDuration = await item.getDuration();
                            const clipDurationTicks = BigInt(clipDuration.ticks);

                            for (const kf of savedProp.keyframes) {
                                const relativeOffset = BigInt(kf.time) - anchorIn;
                                const scaledOffset = originalSpan > 0n
                                    ? (relativeOffset * clipDurationTicks) / originalSpan
                                    : relativeOffset;

                                const tickTime = ppro.TickTime.createWithTicks(scaledOffset.toString());
                                const keyframe = await helpers.createParamKeyframe(param, kf.value, `${fx.matchName}/${savedProp.displayName} @ ${tickTime.ticks}`);
                                if (!keyframe) continue;
                                keyframe.position = tickTime;
                                keyframes.push({ keyframe });
                            }
                        } else {
                            // PLAIN JSON PATH: times are absolute, so re-map them onto this clip
                            // (keyframeShift is 0 for the original clip / older saves)
                            for (const kf of savedProp.keyframes) {
                                const tickTime = ppro.TickTime.createWithTicks((BigInt(kf.time) + keyframeShift).toString());
                                const keyframe = await helpers.createParamKeyframe(param, kf.value, `${fx.matchName}/${savedProp.displayName} @ ${tickTime.ticks}`);
                                if (!keyframe) continue;
                                keyframe.position = tickTime;
                                keyframes.push({ keyframe });
                            }
                        }

                        paramData.push({ param, keyframes });
                    } else if (savedProp.value !== undefined) {
                        try {
                            const coerced = typeof savedProp.value === "boolean"
                                ? savedProp.value
                                : typeof savedProp.value === "string" && !isNaN(Number(savedProp.value))
                                    ? Number(savedProp.value)
                                    : savedProp.value;
                            const keyframe = await param.createKeyframe(await helpers.toParamValue(coerced));
                            paramData.push({ param, staticKeyframe: keyframe });
                        } catch (e) {
                            console.log(`[applyEffectSlotJSON] static createKeyframe FAILED for ${fx.matchName}/${savedProp.displayName}, value=`, savedProp.value, e);
                        }
                    }
                }

                const txErrors: string[] = [];
                let txOk: any = undefined;
                await project.lockedAccess(() => {
                    txOk = project.executeTransaction((compoundAction) => {
                        for (const pd of paramData) {
                            try {
                                if (pd.keyframes) {
                                    compoundAction.addAction(pd.param.createSetTimeVaryingAction(true));
                                    for (const { keyframe } of pd.keyframes) {
                                        compoundAction.addAction(pd.param.createAddKeyframeAction(keyframe));
                                        compoundAction.addAction(pd.param.createSetValueAction(keyframe, false));
                                    }
                                } else if (pd.staticKeyframe) {
                                    compoundAction.addAction(pd.param.createSetTimeVaryingAction(false));
                                    compoundAction.addAction(pd.param.createSetValueAction(pd.staticKeyframe, false));
                                }
                            } catch (e: any) { txErrors.push(String(e)); }
                        }
                    }, "Restore Effect Params");
                });

                // Read back what actually landed so silent failures show up in the result
                const details: string[] = [];
                for (const pd of paramData) {
                    if (!pd.keyframes) continue;
                    try {
                        const applied = await pd.param.getKeyframeListAsTickTimes();
                        details.push(`${pd.param.displayName || "param"}: ${applied.length}/${pd.keyframes.length} keyframes`);
                    } catch (e: any) {
                        details.push(`${pd.param.displayName || "param"}: readback failed (${String(e)})`);
                    }
                }
                const suffix = details.length ? ` [${details.join("; ")}]` : "";
                if (txOk === false || txErrors.length > 0) {
                    allResults.push(`[${mediaType}] ${fx.matchName}: PARTIAL (transaction=${txOk}, errors=${txErrors.join(" | ") || "none"})${suffix}`);
                } else {
                    allResults.push(`[${mediaType}] ${fx.matchName}: OK${suffix}`);
                }
            } catch (e: any) {
                allResults.push(`[${mediaType}] ${fx.matchName}: FAILED -- ${e.toString()}`);
            }
        }
    }

    console.log("[applyEffectSlotJSON] result:\n" + allResults.join("\n"));
    return "DONE:\n" + allResults.join("\n");
}

/**
 * adds adjustment layer above selected clips. On 27.1+ it is created at the given path if it does not exist
 * @param {string} [adjustmentLayerPath] the bin path to the adjustment layer you wish to add above the selected clips
 * @param {boolean} [makeSelection] whether you wish for the newly added adjustment layer to become the selected clip
 * @returns {void}
 * @version 26.3.0
 */
export async function addMatchedAdjustmentLayer(adjustmentLayerPath: string, makeSelection: boolean): Promise<void | string> {
    if (!(await helpers.isPremVerAtLeast("26.3.0")))
        return "null_version_26.3"
    const project = await ppro.Project.getActiveProject();
    if (!project) {
        helpers.notify("No active project.");
        return;
    }

    const sequence = await project.getActiveSequence();
    if (!sequence) {
        helpers.notify("No active sequence.");
        return;
    }

    // --- Gather selected clips per video track ---
    // Looping tracks and checking getIsSelected() per clip avoids having to
    // distinguish video vs audio items coming back from sequence.getSelection(),
    // since that returns a mixed VideoClipTrackItem | AudioClipTrackItem array.
    const videoTrackCount = await sequence.getVideoTrackCount();
    const selectedEntries = await helpers.gatherSelectedVideoClips(sequence, videoTrackCount);

    if (selectedEntries.length === 0) {
        helpers.notify("No video clips are selected in the timeline.");
        return;
    }

    // --- Find the adjustment layer, creating it if it doesn't exist (27.1+) ---
    // Done after the selection check so nothing is created if there's nothing to cover.
    let rawProjItem: any = await helpers.projItemByPath(adjustmentLayerPath);
    if (!rawProjItem) {
        if (!(await helpers.isPremVerAtLeast("27.1.0"))) {
            helpers.notify('Could not find adjustment layer at path: "' + adjustmentLayerPath + '"');
            return;
        }

        const parts = adjustmentLayerPath.split(/[\/\\]+/).filter(p => p);
        const layerName = parts.pop();
        if (!layerName) {
            helpers.notify("No adjustment layer path was given.");
            return;
        }

        // findOrCreateFolderPath only creates the last bin, so build the path one level at a time
        const root = await project.getRootItem();
        let folder = root;
        for (let i = 1; i <= parts.length; i++) {
            folder = await helpers.findOrCreateFolderPath(root, parts.slice(0, i).join("/"), true);
            if (!folder) {
                helpers.notify('Could not create bin: "' + parts.slice(0, i).join("/") + '"');
                return;
            }
        }

        // the new item lands in the root bin, so note what's there to identify it afterwards
        const idsBefore = new Set(
            await Promise.all((await root.getItems()).map(async (item) => (await item.getId()).toString()))
        );

        let created = false;
        try {
            project.lockedAccess(() => {
                // ProjectActions isn't typed yet
                const action = (ppro as any).ProjectActions.createAdjustmentLayerProjectItemAction(project);
                created = project.executeTransaction((compoundAction) => {
                    compoundAction.addAction(action);
                }, "Create Adjustment Layer");
            });
        } catch (err) {
            console.error(`Failed to create an adjustment layer: ${err}`);
        }

        if (created) {
            await new Promise(resolve => setTimeout(resolve, 500));
            for (const item of await root.getItems()) {
                if (!idsBefore.has((await item.getId()).toString())) {
                    rawProjItem = item;
                    break;
                }
            }
        }
        if (!rawProjItem) {
            helpers.notify("Failed to create an adjustment layer.");
            return;
        }

        const labels: Record<string, number> = {
            "_Assets/01_Other/_members": Constants.ProjectItemColorLabel.TAN,
            "_Assets/01_Other/_colour_adjust layer": Constants.ProjectItemColorLabel.CERULEAN,
            "_Assets/01_Other/_transform_adjust layer": Constants.ProjectItemColorLabel.CARIBBEAN,
        };
        const label = labels[[...parts, layerName].join("/")];
        const newClip = await ppro.ClipProjectItem.cast(rawProjItem);

        project.lockedAccess(() => {
            project.executeTransaction((compoundAction) => {
                compoundAction.addAction(newClip.createSetNameAction(layerName));
                if (label !== undefined) compoundAction.addAction(newClip.createSetColorLabelAction(label));
                if (parts.length > 0) compoundAction.addAction(root.createMoveItemAction(rawProjItem, folder));
            }, "Set up Adjustment Layer");
        });
    }

    const [clipProjItem, editor] = await Promise.all([
        ppro.ClipProjectItem.cast(rawProjItem),
        ppro.SequenceEditor.getEditor(sequence),
    ]);

    // --- Compute overall time range + the highest (topmost) selected track ---
    // Comparisons/arithmetic use TickTime's own ticksNumber/subtract rather than
    // .seconds, since .seconds is a lossy float for non-integer frame rates
    // (29.97, 23.976, 59.94, etc.) -- round-tripping through it here was the cause
    // of the occasional 1-frame-short result.
    let overallStart: TickTime | null = null;
    let overallEnd: TickTime | null = null;
    let highestTrackIndex = -1;

    for (const entry of selectedEntries) {
        if (!overallStart || entry.start.ticksNumber < overallStart.ticksNumber) overallStart = entry.start;
        if (!overallEnd || entry.end.ticksNumber > overallEnd.ticksNumber) overallEnd = entry.end;
        if (entry.trackIndex > highestTrackIndex) highestTrackIndex = entry.trackIndex;
    }

    const durationTime = overallEnd.subtract(overallStart);
    if (durationTime.seconds <= 0) {
        helpers.notify("Invalid selection duration.");
        return;
    }

    // --- Find first video track above the highest selected clip with enough free space ---
    const { trackIndex: targetTrackIndex, needsNewTrack } = await helpers.findFirstFreeTrack(
        (i) => sequence.getVideoTrack(i),
        videoTrackCount,
        overallStart,
        overallEnd,
        highestTrackIndex + 1
    );

    // --- Read the adjustment layer's original in/out points, to restore afterward ---
    const [originalInPoint, originalOutPoint] = await Promise.all([
        clipProjItem.getInPoint(ppro.Constants.MediaType.VIDEO),
        clipProjItem.getOutPoint(ppro.Constants.MediaType.VIDEO),
    ]);
    const invalidTime = ppro.TickTime.TIME_INVALID;
    const hadOriginalInOut = !originalInPoint.equals(invalidTime) && !originalOutPoint.equals(invalidTime);

    const zeroTime = ppro.TickTime.TIME_ZERO;
    const startTime = overallStart; // the exact TickTime Premiere gave us for the earliest selected clip's start
    const audioTrackIndex = 0;

    // --- Steps 1-3 below MUST stay sequential (each is its own committed transaction) ---

    // --- Step 1: commit the temporary in/out points as their own transaction,
    // BEFORE the placement action is even created. The insert/overwrite action
    // appears to capture the project item's duration at the moment it's created,
    // not when the transaction actually executes -- so bundling this into the same
    // transaction as the placement doesn't work. Committing it first guarantees the
    // placed clip can never be longer than the free space already verified above,
    // so it can't overwrite anything adjacent on the target track. ---
    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            const setTempInOutAction = clipProjItem.createSetInOutPointsAction(zeroTime, durationTime);
            compoundAction.addAction(setTempInOutAction);
        }, "Set temporary adjustment layer duration");
    });

    // --- Step 2: place it, now that the project item's own duration already
    // matches exactly what we need. ---
    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            const placeAction = needsNewTrack
                ? editor.createInsertProjectItemAction(rawProjItem, startTime, targetTrackIndex, audioTrackIndex, false)
                : editor.createOverwriteItemAction(rawProjItem, startTime, targetTrackIndex, audioTrackIndex);
            compoundAction.addAction(placeAction);
        }, "Add matched adjustment layer");
    });

    // --- Step 3: restore the project item's original in/out points so manually
    // dragging it in from the bin afterward isn't affected. ---
    await project.lockedAccess(() => {
        return project.executeTransaction((compoundAction) => {
            const restoreInOutAction = hadOriginalInOut
                ? clipProjItem.createSetInOutPointsAction(originalInPoint, originalOutPoint)
                : clipProjItem.createClearInOutPointsAction();
            compoundAction.addAction(restoreInOutAction);
        }, "Restore adjustment layer duration");
    });

    // --- Step 4: snap the placed clip's end to the exact sequence time ---
    // The in/out points above are quantised to the project item's own frame rate,
    // which may not match the sequence's, so the placed clip can come up short.
    const targetTrack = await sequence.getVideoTrack(targetTrackIndex);
    let placedClip = null;
    for (const item of targetTrack.getTrackItems(ppro.Constants.TrackItemType.CLIP, false)) {
        const start = await item.getStartTime();
        if (start.ticksNumber === overallStart.ticksNumber) {
            placedClip = item;
            break;
        }
    }

    if (!placedClip) {
        helpers.notify("Added the adjustment layer, but couldn't find it to set its length.");
        return;
    }

    const placedEnd = await placedClip.getEndTime();
    if (placedEnd.ticksNumber !== overallEnd.ticksNumber) {
        project.lockedAccess(() => {
            project.executeTransaction((compoundAction) => {
                compoundAction.addAction(placedClip.createSetEndAction(overallEnd));
            }, "Match adjustment layer length");
        });
    }

    if (makeSelection) {
        await ppro.TrackItemSelection.createEmptySelection((selection) => {
            selection.addItem(placedClip);
            sequence.setSelection(selection);
        });
    }
}

/**
 * add transitions to certain audio edit points. This will (hopefully in the future) enable adding audio transitions to any audio clips that are either enabled, or have an enabled clip adjacent to them. This will not add transitions to clips that already contain them.
 * ! Currently this function is non functional as there are api shortcomings. Hopefully this is one day useable
 * ! this function would need to be adjusted to not add transitions to bars and tone
 * ? potentially also add a param to ignore any tracks below a certain track index (to completely ignore music/sfx)
 */
export async function addTransitionsToEnabledAudioEditPoints(dryRun: boolean, debug: boolean) {
    const project = await ppro.Project.getActiveProject();
    const sequence = await project.getActiveSequence();

    if (!sequence) {
        console.warn("No active sequence.");
        return;
    }

    const audioTrackCount = await sequence.getAudioTrackCount();
    const results = [];

    for (let trackIndex = 0; trackIndex < audioTrackCount; trackIndex++) {
        const audioTrack = await sequence.getAudioTrack(trackIndex);

        // false = don't include empty/gap track items, just real clips
        // Defensively filter out any null/undefined entries - some track item
        // queries can return sparse arrays with nulls in gap slots.
        const rawClips = await audioTrack.getTrackItems(Constants.TrackItemType.CLIP, false);
        const clips = (rawClips || []).filter(Boolean);

        if (clips.length < 2) continue;

        // Pull back any transitions ALREADY on this track (existing, user-placed
        // ones included) so we can skip edit points that already have one.
        //
        // KNOWN LIMITATION: as of the current UXP release, Premiere reports the
        // correct *count* of transition track items on an audio track, but the
        // objects themselves come back as null (no AudioTransition wrapper class
        // is implemented yet - the same "not built out yet" state Adobe has
        // confirmed for CaptionTrack items). That means we can detect that
        // transitions exist, but not which edit points they're on, so this
        // check cannot safely be used to skip specific edit points right now.
        // Filtered for null/undefined entries; see debug logging below.
        const loadTransitions = async () => {
            const rawTransitions = await audioTrack.getTrackItems(Constants.TrackItemType.TRANSITION, true);
            const existingTransitions = (rawTransitions || []).filter(Boolean);
            const transitionRanges = await Promise.all(
                existingTransitions.map(async (t) => {
                    const [start, end] = await Promise.all([t.getStartTime(), t.getEndTime()]);
                    return { start: start.ticksNumber, end: end.ticksNumber };
                })
            );
            return { rawTransitions, existingTransitions, transitionRanges };
        };

        // Everything below is read-only and independent, so it's fetched in one go:
        //  - every clip's disabled state ONCE (guarantees clip N's state is never
        //    checked twice as we slide the window across edit points)
        //  - every clip's start/end ONCE (ticks for the precise overlap comparison,
        //    seconds purely for the human-readable timecode in the log line)
        //  - any transitions already on the track
        const [disabledStates, clipRanges, transitionInfo] = await Promise.all([
            Promise.all(clips.map((clip) => clip.isDisabled())),
            Promise.all(
                clips.map(async (clip) => {
                    const [start, end] = await Promise.all([clip.getStartTime(), clip.getEndTime()]);
                    return {
                        startTicks: start.ticksNumber,
                        endTicks: end.ticksNumber,
                        startSeconds: start.seconds,
                        endSeconds: end.seconds,
                    };
                })
            ),
            loadTransitions(),
        ]);
        const { rawTransitions, existingTransitions, transitionRanges } = transitionInfo;

        if (debug) {
            console.log(`Track ${trackIndex}: raw transition item count = ${(rawTransitions || []).length}, after filtering nulls = ${existingTransitions.length}`);
            transitionRanges.forEach((r, idx) => {
                console.log(`  transition[${idx}]: startTicks=${r.start} endTicks=${r.end} (~${helpers.formatTimecode(r.start / 254016000000)} to ${helpers.formatTimecode(r.end / 254016000000)})`);
            });
        }

        let skippedBothDisabled = 0;
        let skippedAlreadyHasTransition = 0;
        let qualified = 0;

        for (let i = 0; i < clips.length - 1; i++) {
            const leftClip = clips[i];
            const rightClip = clips[i + 1];
            const leftDisabled = disabledStates[i];
            const rightDisabled = disabledStates[i + 1];

            const bothDisabled = leftDisabled && rightDisabled;

            if (bothDisabled) {
                // Skip entirely - neither clip contributes audio, no transition needed.
                skippedBothDisabled++;
                continue;
            }

            // The edit point sits between leftClip's end and rightClip's start.
            // If a transition already straddles that point (whether it was placed
            // by the user or a prior run of this script), leave it alone.
            const editPointTick = (clipRanges[i].endTicks + clipRanges[i + 1].startTicks) / 2;
            const editPointSeconds = (clipRanges[i].endSeconds + clipRanges[i + 1].startSeconds) / 2;
            const alreadyHasTransition = transitionRanges.some(
                (r) => editPointTick >= r.start && editPointTick < r.end
            );

            if (debug) {
                console.log(
                    `  editPoint[${i}] @ ${helpers.formatTimecode(editPointSeconds)}: ` +
                    `leftEndTicks=${clipRanges[i].endTicks} rightStartTicks=${clipRanges[i + 1].startTicks} ` +
                    `midpointTick=${editPointTick} -> alreadyHasTransition=${alreadyHasTransition}`
                );
            }

            if (alreadyHasTransition) {
                skippedAlreadyHasTransition++;
                continue;
            }

            // At least one side is enabled, and no transition exists yet -> qualifies.
            qualified++;
            results.push({ trackIndex, editPointIndex: i, leftClip, rightClip, editPointSeconds });

            if (!dryRun) {
                await applyAudioTransitionAtEditPoint(project, leftClip, rightClip);
            } else {
                const [leftName, rightName] = await Promise.all([leftClip.getName(), rightClip.getName()]);
                console.log(
                    `[${helpers.formatTimecode(editPointSeconds)}] Would add transition on track ${trackIndex}, edit point ${i} - between "${leftName}" (disabled=${leftDisabled}) and "${rightName}" (disabled=${rightDisabled})`
                );
            }
        }

        console.log(
            `Track ${trackIndex} summary: ${clips.length} clips, ${clips.length - 1} edit points, ` +
            `${existingTransitions.length} existing transitions found, ` +
            `${skippedBothDisabled} skipped (both disabled), ` +
            `${skippedAlreadyHasTransition} skipped (already has transition), ` +
            `${qualified} qualified`
        );
    }

    return results;
}


/**
 * STUB - fill this in once an audio transition creation API exists.
 * Pattern mirrors the *documented* video equivalent so it's a drop-in
 * once/if AudioClipTrackItem gets createAddAudioTransitionAction (or
 * similar), or if TransitionFactory gains createAudioTransition().
 */
export async function applyAudioTransitionAtEditPoint(project: Project, leftClip: AudioClipTrackItem, rightClip: AudioClipTrackItem, options = {}) {
    const {
        matchName = "Constant Power", // placeholder - not a confirmed matchName
        durationSeconds = 1,
        applyToStart = false,
    } = options;

    await project.lockedAccess(async () => {
        // --- Not currently supported for audio, shown for structure only ---
        // const transition = TransitionFactory.createAudioTransition(matchName); // does not exist yet
        // const transitionOptions = new AddTransitionOptions()
        //   .setApplyToStart(applyToStart)
        //   .setDuration(TickTime.createWithSeconds(durationSeconds));
        // const action = leftClip.createAddAudioTransitionAction(transition, transitionOptions); // does not exist yet
        // await project.executeTransaction((compoundAction) => {
        //   compoundAction.addAction(action);
        // }, "Add audio transition");

        throw new Error(
            "applyAudioTransitionAtEditPoint: no audio transition creation API is currently exposed by UXP. See comments above."
        );
    });
}


/**
 * nest selection, remove audio and replace with nested audio track
 * @version 26.3.0
 */
export async function nestSelectionReplaceNestedAudio(
    ignoreTrackTargeting: boolean = false,
    makeSelection: boolean = true,
    subsequenceName: string,
    ignoreVideoTracks: string = "",
    ignoreAudioTracks: string = ""
): Promise<void | string> {
    if (!(await helpers.isPremVerAtLeast("26.3.0")))
        return "null_version_26.3"
    const project = await ppro.Project.getActiveProject();
    if (!project) {
        helpers.notify("No active project.");
        return;
    }

    const sequence = await project.getActiveSequence();
    if (!sequence) {
        helpers.notify("No active sequence.");
        return;
    }

    const editor = await ppro.SequenceEditor.getEditor(sequence);
    const ignoreVideoTrackIndexes = helpers.parseTrackList(ignoreVideoTracks);
    const ignoreAudioTrackIndexes = helpers.parseTrackList(ignoreAudioTracks);

    // --- Step 1: capture the FULL selection (video + audio) before nesting.
    const [videoTrackCount, audioTrackCount] = await Promise.all([
        sequence.getVideoTrackCount(),
        sequence.getAudioTrackCount(),
    ]);

    const [selectedVideoEntries, selectedAudioEntries] = await Promise.all([
        helpers.gatherSelectedEntries((i) => sequence.getVideoTrack(i), videoTrackCount),
        helpers.gatherSelectedEntries((i) => sequence.getAudioTrack(i), audioTrackCount),
    ]);

    if (selectedVideoEntries.length === 0 && selectedAudioEntries.length === 0) {
        helpers.notify("No clips are selected in the timeline.");
        return;
    }

    if (await helpers.isPremVerAtLeast("27.1.0")) {
        for (const [entries, isVideo] of [[selectedVideoEntries, true], [selectedAudioEntries, false]] as const) {
            for (const entry of entries) {
                const track: any = await (isVideo ? sequence.getVideoTrack(entry.trackIndex) : sequence.getAudioTrack(entry.trackIndex));
                if (track.locked) {
                    helpers.notify("Cannot nest: the selection includes a clip on a locked track.");
                    return;
                }
            }
        }
    }

    const haveVideo = selectedVideoEntries.length > 0;
    const haveAudio = selectedAudioEntries.length > 0;

    let highestVideoTrackIndex = -1;
    let combinedStart: TickTime | null = null; // earliest point across video + audio -- the nest's internal zero
    let videoStart: TickTime | null = null;
    let videoEnd: TickTime | null = null;
    let audioStart: TickTime | null = null;
    let audioEnd: TickTime | null = null;

    for (const entry of selectedVideoEntries) {
        if (!videoStart || entry.start.ticksNumber < videoStart.ticksNumber) videoStart = entry.start;
        if (!videoEnd || entry.end.ticksNumber > videoEnd.ticksNumber) videoEnd = entry.end;
        if (entry.trackIndex > highestVideoTrackIndex) highestVideoTrackIndex = entry.trackIndex;
    }
    for (const entry of selectedAudioEntries) {
        if (!audioStart || entry.start.ticksNumber < audioStart.ticksNumber) audioStart = entry.start;
        if (!audioEnd || entry.end.ticksNumber > audioEnd.ticksNumber) audioEnd = entry.end;
    }
    for (const entry of [...selectedVideoEntries, ...selectedAudioEntries]) {
        if (!combinedStart || entry.start.ticksNumber < combinedStart.ticksNumber) combinedStart = entry.start;
    }

    // --- Step 2: build the nest. ---
    const subsequence = await sequence.createSubsequence(ignoreTrackTargeting);
    if (!subsequence) {
        helpers.notify("Failed to create subsequence.");
        return;
    }
    const nestedProjItem = await subsequence.getProjectItem();
    if (!nestedProjItem) {
        helpers.notify("Could not resolve the nested item -- skipping timeline replacement.");
        return;
    }
    const clipProjItem = await ppro.ClipProjectItem.cast(nestedProjItem);

    if (subsequenceName) {
        await project.lockedAccess(() => {
            return project.executeTransaction((compoundAction) => {
                const renameAction = nestedProjItem.createSetNameAction(subsequenceName);
                compoundAction.addAction(renameAction);
            }, "Rename nested sequence");
        });
    }

    // --- Step 3: re-scan and remove the original clips left behind by
    // createSubsequence(). The two scans are read-only, so they run together;
    // the two removals are transactions and stay sequential. ---
    const [videoOrphans, audioOrphans] = await Promise.all([
        helpers.findMatchingItems((i) => sequence.getVideoTrack(i), selectedVideoEntries),
        helpers.findMatchingItems((i) => sequence.getAudioTrack(i), selectedAudioEntries),
    ]);

    await helpers.removeItems(project, editor, videoOrphans, ppro.Constants.MediaType.VIDEO, "Remove original video after nest");
    await helpers.removeItems(project, editor, audioOrphans, ppro.Constants.MediaType.AUDIO, "Remove original audio after nest");

    // --- Step 4: capture original in/out for restoring between/after passes. ---
    const zeroTime = ppro.TickTime.TIME_ZERO;
    const invalidTime = ppro.TickTime.TIME_INVALID;
    const inOutMediaType = haveVideo ? ppro.Constants.MediaType.VIDEO : ppro.Constants.MediaType.AUDIO;
    const [originalInPoint, originalOutPoint] = await Promise.all([
        clipProjItem.getInPoint(inOutMediaType),
        clipProjItem.getOutPoint(inOutMediaType),
    ]);
    const hadOriginalInOut = !originalInPoint.equals(invalidTime) && !originalOutPoint.equals(invalidTime);

    // --- Step 5: video pass -- reuse the topmost originally-selected video
    // track, starting exactly where the video itself started (not dragged
    // back by any earlier J-cut audio lead-in). ---
    if (haveVideo) {
        const sliceIn = videoStart.subtract(combinedStart);
        const sliceOut = videoEnd.subtract(combinedStart);
        await helpers.placeMediaSlice(
            project, editor, sequence, nestedProjItem, clipProjItem,
            sliceIn, sliceOut, videoStart,
            highestVideoTrackIndex, true,
            originalInPoint, originalOutPoint, hadOriginalInOut,
            ignoreVideoTrackIndexes, ignoreAudioTrackIndexes
        );
    }

    // --- Step 6: audio pass -- first audio track with free space across
    // audio's own range, starting exactly where the audio itself started. ---
    if (haveAudio) {
        const sliceIn = audioStart.subtract(combinedStart);
        const sliceOut = audioEnd.subtract(combinedStart);
        const refreshedAudioTrackCount = await sequence.getAudioTrackCount();
        const audioTarget = await helpers.findFirstFreeTrack(
            (i) => sequence.getAudioTrack(i),
            refreshedAudioTrackCount,
            audioStart,
            audioEnd,
            0,
            ignoreAudioTrackIndexes
        );
        await helpers.placeMediaSlice(
            project, editor, sequence, nestedProjItem, clipProjItem,
            sliceIn, sliceOut, audioStart,
            audioTarget.trackIndex, false,
            originalInPoint, originalOutPoint, hadOriginalInOut,
            ignoreVideoTrackIndexes, ignoreAudioTrackIndexes
        );
    }

    // --- Step 7 (optional): select the newly placed video clip (preferred)
    // or audio clip. ---
    if (makeSelection) {
        if (haveVideo) {
            const track = await sequence.getVideoTrack(highestVideoTrackIndex);
            const item = await helpers.findItemAtStart(track, videoStart);
            if (item) {
                await ppro.TrackItemSelection.createEmptySelection((selection) => {
                    selection.addItem(item);
                    sequence.setSelection(selection);
                });
            }
        } else if (haveAudio) {
            const refreshedAudioTrackCount = await sequence.getAudioTrackCount();
            const audioTarget = await helpers.findFirstFreeTrack(
                (i) => sequence.getAudioTrack(i),
                refreshedAudioTrackCount,
                audioStart,
                audioEnd,
                0,
                ignoreAudioTrackIndexes
            );
            const track = await sequence.getAudioTrack(audioTarget.trackIndex);
            const item = await helpers.findItemAtStart(track, audioStart);
            if (item) {
                await ppro.TrackItemSelection.createEmptySelection((selection) => {
                    selection.addItem(item);
                    sequence.setSelection(selection);
                });
            }
        }
    }
}

/**
 * copies the value of a Transform component's Anchor Point parameter to its Position parameter, if the clip has exactly one Transform effect
 * @returns {boolean}
 */
export async function anchorToPosition(): Promise<boolean> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;

    const sequence = await common.getActiveSequence();
    if (!sequence) return false;

    const items = await common.getSelectedTrackItems();
    if (!items || items.length !== 1) return false;

    const item = items[0];
    const chain = await item.getComponentChain();
    if (!chain) return false;

    const componentCount = await chain.getComponentCount();

    // Look up every component's display name in parallel, then keep the Transforms
    const components = await Promise.all(
        Array.from({ length: componentCount }, (_, i) => chain.getComponentAtIndex(i))
    );
    const displayNames = await Promise.all(components.map((c: any) => c.getDisplayName()));
    const transformComponents: any[] = components.filter((_: any, i: number) => displayNames[i] === "Transform");

    if (transformComponents.length !== 1) return false;

    const transform = transformComponents[0];
    const paramCount = await transform.getParamCount();

    const transformParams = await Promise.all(
        Array.from({ length: paramCount }, (_, p) => transform.getParam(p))
    );

    let anchorPointParam: any = null;
    let positionParam: any = null;

    for (const param of transformParams) {
        if (param.displayName === "Anchor Point") anchorPointParam = param;
        else if (param.displayName === "Position") positionParam = param;
    }

    if (!anchorPointParam || !positionParam) return false;

    const anchorIsTimeVarying = await anchorPointParam.isTimeVarying();
    let rawAnchorValue: any;

    if (anchorIsTimeVarying) {
        const playerPosition = await sequence.getPlayerPosition();
        rawAnchorValue = await anchorPointParam.getValueAtTime(playerPosition);
    } else {
        rawAnchorValue = await anchorPointParam.getStartValue();
    }

    // unwrap down to the raw [x, y] array
    const unwrapped = (rawAnchorValue as any)?.value ?? rawAnchorValue;
    const point = (unwrapped as any)?.value ?? unwrapped;

    if (!Array.isArray(point) || typeof point[0] !== "number" || typeof point[1] !== "number") {
        console.log("could not resolve x/y from anchor value:", point);
        return false;
    }

    const anchorPointF = await ppro.PointF(point[0], point[1]);

    const positionIsTimeVarying = await positionParam.isTimeVarying();
    const positionKeyframe = await positionParam.createKeyframe(anchorPointF);

    let success = false;
    await project.lockedAccess(() => {
        success = project.executeTransaction((compoundAction) => {
            if (positionIsTimeVarying) {
                compoundAction.addAction(positionParam.createAddKeyframeAction(positionKeyframe));
            }
            compoundAction.addAction(positionParam.createSetValueAction(positionKeyframe, true));
        }, "Sync Transform Anchor to Position");
    });

    return success;
}

/**
 * deselects the current selection then returns it as a selection
 * @version 26.3.0
 */
export async function resetSelection(): Promise<boolean | string> {
    if (!(await helpers.isPremVerAtLeast("26.3.0")))
        return "null_version_26.3"
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;

    const origSeq = await project.getActiveSequence();
    const origSelection = await origSeq.getSelection();
    const items = await origSelection.getTrackItems();
    await origSeq.clearSelection();
    await deselectAll();

    let ok = false;
    await ppro.TrackItemSelection.createEmptySelection((newSelection) => {
        for (const item of items) {
            newSelection.addItem(item, true);
        }
        ok = origSeq.setSelection(newSelection);
    });

    return ok;
}

let panelVisible = false;
/**
 * sets panel state var
 */
export async function setPanelVisible(v: boolean) { panelVisible = v; }

/**
 * a simple ping to confirm the UXP extension is currently loaded and able to respond
 * @returns {boolean}
 */
export async function isPanelOpen(): Promise<string> {
    return `uxp visible=${panelVisible}`;
}

/**
 * Match selected clips to the span of the selected clip(s) on the lowest track index.
 * If several clips are selected on that lowest track, the earliest start and the latest end define the range.
 * @param {String} [startMode] may be "move" or "trim". Defines how the top most track will be adjusted to match the lowest. "move" will move the top track to the same relative starting position before expanding the end point to match. "trim" will extend both the start/end points of the top track until it matches the bottom. Defaults to "move"
 * @returns {void}
 */
export async function matchSelectedClipsToLowestTrack(startMode: "move" | "trim" = "move"): Promise<void> {
    const project = await ppro.Project.getActiveProject();
    if (!project) {
        helpers.notify("No active project.");
        return;
    }

    const sequence = await project.getActiveSequence();
    if (!sequence) {
        helpers.notify("No active sequence.");
        return;
    }

    // --- Gather selected clips per video track ---
    const videoTrackCount = await sequence.getVideoTrackCount();
    const selectedEntries = await helpers.gatherSelectedVideoClips(sequence, videoTrackCount);

    if (selectedEntries.length === 0) {
        helpers.notify("No video clips are selected in the timeline.");
        return;
    }

    // --- Reference group: all selected clips on the lowest track index ---
    let lowestTrack = selectedEntries[0].trackIndex;
    for (const e of selectedEntries) {
        if (e.trackIndex < lowestTrack) lowestTrack = e.trackIndex;
    }

    const referenceEntries = selectedEntries.filter((e) => e.trackIndex === lowestTrack);
    const targets = selectedEntries.filter((e) => e.trackIndex !== lowestTrack);

    if (targets.length === 0) {
        helpers.notify("Select at least one clip on a higher track than the reference clip(s).");
        return;
    }

    // Earliest start / latest end across the reference clips
    let refStart = referenceEntries[0].start;
    let refEnd = referenceEntries[0].end;
    for (const e of referenceEntries) {
        if (e.start.ticksNumber < refStart.ticksNumber) refStart = e.start;
        if (e.end.ticksNumber > refEnd.ticksNumber) refEnd = e.end;
    }
    const refStartTicks = refStart.ticksNumber;
    const refEndTicks = refEnd.ticksNumber;
    if (refEndTicks - refStartTicks <= 0) {
        helpers.notify("Invalid reference range.");
        return;
    }

    const selectedItems = new Set(selectedEntries.map((e) => e.item));

    // --- Validate against unselected neighbors on each target's track ---
    // The edit happens in two steps, so the clip temporarily covers the union of its
    // old range and the new range; check that whole span.
    const blockedResults = await Promise.all(
        targets.map(async (target) => {
            const track = await sequence.getVideoTrack(target.trackIndex);
            const items = track.getTrackItems(ppro.Constants.TrackItemType.CLIP, false);

            const lo = Math.min(refStartTicks, target.start.ticksNumber);
            const hi = Math.max(refEndTicks, target.end.ticksNumber);

            const others = items.filter((other: any) => other !== target.item && !selectedItems.has(other));
            const overlaps = await Promise.all(
                others.map(async (other: any) => {
                    const [otherStart, otherEnd] = await Promise.all([other.getStartTime(), other.getEndTime()]);
                    return otherStart.ticksNumber < hi && otherEnd.ticksNumber > lo;
                })
            );

            return overlaps.some(Boolean) ? await target.item.getName() : null;
        })
    );
    const blocked = blockedResults.filter((n): n is string => n !== null);

    if (blocked.length > 0) {
        helpers.notify(
            "Cannot match the following clip(s) to the reference range -- an unselected " +
            "clip is in the way on the same track: " + blocked.join(", ")
        );
        return;
    }

    // --- Apply ---
    const refDur = refEndTicks - refStartTicks;

    switch (startMode) {
        case "trim": {
            // Adjust start and end independently (original behaviour).
            //   Moving later:   extend end first, then trim start.
            //   Moving earlier: extend start first, then trim end.
            const movesLater = (t: any) => refStartTicks > t.start.ticksNumber;
            const needsStart = (t: any) => t.start.ticksNumber !== refStartTicks;
            const needsEnd = (t: any) => t.end.ticksNumber !== refEndTicks;

            const pass1 = targets.filter((t) => (movesLater(t) ? needsEnd(t) : needsStart(t)));
            if (pass1.length > 0) {
                await project.lockedAccess(() =>
                    project.executeTransaction((ca) => {
                        for (const t of pass1) {
                            ca.addAction(
                                movesLater(t)
                                    ? t.item.createSetEndAction(refEnd)
                                    : t.item.createSetStartAction(refStart)
                            );
                        }
                    }, "Match selected clips to lowest track (1/2)")
                );
            }

            const pass2 = targets.filter((t) => (movesLater(t) ? needsStart(t) : needsEnd(t)));
            if (pass2.length > 0) {
                await project.lockedAccess(() =>
                    project.executeTransaction((ca) => {
                        for (const t of pass2) {
                            ca.addAction(
                                movesLater(t)
                                    ? t.item.createSetStartAction(refStart)
                                    : t.item.createSetEndAction(refEnd)
                            );
                        }
                    }, "Match selected clips to lowest track (2/2)")
                );
            }
            break;
        }

        case "move": {
            // Keep the in-point: slide the clip, then fix the length.
            //   Moving later:   resize in place to the reference duration, then move.
            //   Moving earlier: move, then resize to the reference end.
            const mkTicks = (n: number) => ppro.TickTime.createWithTicks(String(n));
            const deltaOf = (t: any) => refStartTicks - t.start.ticksNumber;

            const pass1 = targets.filter((t) => {
                const d = deltaOf(t);
                if (d > 0) return t.end.ticksNumber !== t.start.ticksNumber + refDur; // needs resize
                if (d < 0) return true;                                               // needs move
                return t.end.ticksNumber !== refEndTicks;                             // resize only
            });
            if (pass1.length > 0) {
                await project.lockedAccess(() =>
                    project.executeTransaction((ca) => {
                        for (const t of pass1) {
                            const d = deltaOf(t);
                            ca.addAction(
                                d > 0
                                    ? t.item.createSetEndAction(mkTicks(t.start.ticksNumber + refDur))
                                    : d < 0
                                        ? t.item.createMoveAction(mkTicks(d))
                                        : t.item.createSetEndAction(refEnd)
                            );
                        }
                    }, "Match selected clips to lowest track (1/2)")
                );
            }

            const pass2 = targets.filter((t) => {
                const d = deltaOf(t);
                if (d > 0) return true;                                  // needs move
                if (d < 0) return t.end.ticksNumber + d !== refEndTicks; // needs resize after move
                return false;
            });
            if (pass2.length > 0) {
                await project.lockedAccess(() =>
                    project.executeTransaction((ca) => {
                        for (const t of pass2) {
                            const d = deltaOf(t);
                            ca.addAction(
                                d > 0
                                    ? t.item.createMoveAction(mkTicks(d))
                                    : t.item.createSetEndAction(refEnd)
                            );
                        }
                    }, "Match selected clips to lowest track (2/2)")
                );
            }
            break;
        }

        default: {
            const unreachable: never = startMode; // compile error if a mode is added but not handled
            throw new Error(`Unknown startMode: ${unreachable}`);
        }
    }
}

/**
 * toggle playback within the source monitor
 */
export async function sourceMonitorPlay(speed: number): Promise<boolean> {
    if (!Number.isFinite(speed)) return false;
    if (!await prop.getSourceMonitorName()) return false;
    return await ppro.SourceMonitor.play(speed);
}

/**
 * open selected ProjectItem in the source monitor
 */
export async function openSelectedProjItemInSourceMonitor(): Promise<boolean> {
    const project = await ppro.Project.getActiveProject();
    if (!project) return false;

    const selection = await ppro.ProjectUtils.getSelection(project);
    const items = await selection.getItems();
    if (!items || items.length === 0) return false;

    for (const item of items) {
        let isClip = false;
        try {
            isClip = !!ppro.ClipProjectItem.cast(item);
        } catch {
            isClip = false;
        }
        if (!isClip) continue;

        try {
            return await ppro.SourceMonitor.openProjectItem(item);
        } catch (e) {
            console.warn(`openProjectItem failed for "${item.name}":`, e);
        }
    }
    return false;
}

/**
 * Finds video project items without proxies and attaches matching files from
 * a sibling `_proxy` folder. Proxy filenames use the source filename stem
 * followed by `_proxy.mov`.
 *
 * Scanning and filesystem checks finish before any proxies are attached.
 * `attachProxy` is not undoable (Premiere Pro UXP 25.6+).
 */
export async function attachMissingProxies(): Promise<string> {
    if (!(await helpers.isPremVerAtLeast("25.6.0"))) {
        const errorResult = {
            checked: 0,
            matched: 0,
            attached: 0,
            failed: [],
            error: "Requires Premiere Pro 25.6 or newer.",
        };
        console.warn("attachMissingProxies requires Premiere Pro 25.6 or newer.");
        return JSON.stringify(errorResult);
    }

    const project = await ppro.Project.getActiveProject();
    if (!project) {
        return JSON.stringify({
            checked: 0,
            matched: 0,
            attached: 0,
            failed: [],
            error: "No active project.",
        });
    }

    // Gather every project item, including items nested inside bins.
    const rootItem = await project.getRootItem();
    const projectItems: ProjectItem[] = await rootItem.getItems();
    for (let i = 0; i < projectItems.length; i++) {
        const folder = ppro.FolderItem.cast(projectItems[i]);
        if (folder) projectItems.push(...await folder.getItems());
    }

    const clipItems: any[] = [];
    for (const item of projectItems) {
        const clipItem = ppro.ClipProjectItem.cast(item);
        if (clipItem) clipItems.push(clipItem);
    }

    // Phase 1: determine all eligible items and confirm their proxy files exist.
    const candidates = await Promise.all(clipItems.map(async (clipItem) => {
        try {
            const [contentType, alreadyHasProxy, canProxy] = await Promise.all([
                clipItem.getContentType(),
                clipItem.hasProxy(),
                clipItem.canProxy(),
            ]);

            if (
                contentType !== ppro.Constants.ContentType.MEDIA ||
                alreadyHasProxy ||
                !canProxy
            ) return null;

            const [videoChain, rawSourcePath] = await Promise.all([
                clipItem.getComponentChain(ppro.Constants.MediaType.VIDEO),
                clipItem.getMediaFilePath(),
            ]);
            if (!videoChain || !rawSourcePath) return null;

            // Normalize file:// paths while preserving the native slash style.
            const sourcePath = String(rawSourcePath)
                .replace(/^file:\/\/\/?/i, "")
                .replace(/^\/(?=[A-Za-z]:)/, "");
            const separator = sourcePath.includes("\\") ? "\\" : "/";
            const lastSeparator = Math.max(
                sourcePath.lastIndexOf("\\"),
                sourcePath.lastIndexOf("/")
            );
            if (lastSeparator < 0) return null;

            const fileName = sourcePath.slice(lastSeparator + 1);
            const extensionIndex = fileName.lastIndexOf(".");
            if (extensionIndex <= 0) return null;

            const sourceDirectory = sourcePath.slice(0, lastSeparator);
            const proxyName = `${fileName.slice(0, extensionIndex)}_proxy.mov`;
            const proxyPath = `${sourceDirectory}${separator}_proxy${separator}${proxyName}`;

            if (!(await helpers.fileExists(proxyPath))) return null;
            return { clipItem, sourcePath, proxyPath };
        } catch (error) {
            console.warn(`[attachMissingProxies] Could not inspect "${clipItem.name}":`, error);
            return null;
        }
    }));

    const matches = candidates.filter((candidate) => candidate !== null) as {
        clipItem: any;
        sourcePath: string;
        proxyPath: string;
    }[];

    // Phase 2: attach all matches. One failure will not stop the remaining items.
    const results = await Promise.all(matches.map(async ({ clipItem, sourcePath, proxyPath }) => {
        try {
            return {
                sourcePath,
                proxyPath,
                success: await clipItem.attachProxy(proxyPath, false), // false = attach as proxy
            };
        } catch (error) {
            console.warn(`[attachMissingProxies] Failed to attach "${proxyPath}" to "${sourcePath}":`, error);
            return { sourcePath, proxyPath, success: false };
        }
    }));

    const failed = results
        .filter((result) => !result.success)
        .map(({ sourcePath, proxyPath }) => ({ sourcePath, proxyPath }));
    const summary = {
        checked: clipItems.length,
        matched: matches.length,
        attached: results.length - failed.length,
        failed,
    };

    console.log("[attachMissingProxies] Complete:", summary);
    return JSON.stringify(summary);
}

/**
 * Moves clips to other tracks (same time position) in ONE transaction, then selects the moved clips
 * plus any in `keep` (clips that didn't need to move).
 * Premiere has no "move to track" action that I know of, so each clip is cloned and its original removed.
 * Each clone is immediately followed by its original's removal, so a later clone can reuse the space.
 * VERIFY: createCloneTrackItemAction argument order/types against your API typings.
 */
async function moveClipsToTracks(
    project: Project, sequence: Sequence, editor: any,
    moves: { isVideo: boolean; item: any; start: TickTime; from: number; to: number }[],
    keep: any[]
): Promise<void> {
    if (moves.length > 0) {
        await project.lockedAccess(() =>
            project.executeTransaction((ca: any) => {
                for (const m of moves) {
                    const delta = m.to - m.from;
                    ca.addAction(editor.createCloneTrackItemAction(m.item, ppro.TickTime.TIME_ZERO, m.isVideo ? delta : 0, m.isVideo ? 0 : delta, false, false));
                    ppro.TrackItemSelection.createEmptySelection((sel: any) => {
                        sel.addItem(m.item);
                        ca.addAction(editor.createRemoveItemsAction(sel, false, m.isVideo ? ppro.Constants.MediaType.VIDEO : ppro.Constants.MediaType.AUDIO));
                    });
                }
            }, "Move clips to tracks")
        );
    }

    // Moved clips are new items, so find them again by track + start time and reselect
    const moved = await Promise.all(moves.map(async (m) =>
        helpers.findItemAtStart(await (m.isVideo ? sequence.getVideoTrack(m.to) : sequence.getAudioTrack(m.to)), m.start)));
    moved.forEach((item, i) => { if (!item) console.warn(`[spreadFlatten] could not find moved ${moves[i].isVideo ? "video" : "audio"} clip at track ${moves[i].to}, start ${moves[i].start.ticksNumber}`); });
    const toSelect = [...keep, ...moved.filter(Boolean)];
    await ppro.TrackItemSelection.createEmptySelection((sel: any) => {
        for (const item of toSelect) sel.addItem(item);
        sequence.setSelection(sel);
    });
}

/**
 * Gives every selected video and audio clip a track with nothing else on it.
 * Clips already alone on their track stay put. Nothing is overwritten, as clips only land on empty tracks.
 * If there aren't enough empty tracks, new ones are added past the end of the timeline.
 */
export async function spreadSelectedClips(): Promise<void> {
    const project = await ppro.Project.getActiveProject();
    const sequence = await project?.getActiveSequence();
    if (!project || !sequence) return helpers.notify("No active project/sequence.");
    const editor = await ppro.SequenceEditor.getEditor(sequence);

    const moves: { isVideo: boolean; item: any; start: TickTime; from: number; to: number }[] = [];
    const keep: any[] = [];
    const used = { video: new Set<number>(), audio: new Set<number>() };

    const checkLocks = await helpers.isPremVerAtLeast("27.1.0");

    // Plan both kinds first (reads only), so moves can't affect which tracks we think are free
    for (const isVideo of [true, false]) {
        const getTrack = (i: number) => (isVideo ? sequence.getVideoTrack(i) : sequence.getAudioTrack(i));
        const trackCount = await (isVideo ? sequence.getVideoTrackCount() : sequence.getAudioTrackCount());
        const usedSet = isVideo ? used.video : used.audio;
        const selected = await helpers.gatherSelectedVideoClips(sequence, trackCount, isVideo);
        let extra = 0; // new tracks needed beyond the current end

        for (const clip of selected) {
            if (checkLocks && ((await getTrack(clip.trackIndex)) as any).locked) continue; // can't move off a locked track
            const onTrack = (await getTrack(clip.trackIndex)).getTrackItems(ppro.Constants.TrackItemType.CLIP, false);
            if (onTrack.length === 1 && !usedSet.has(clip.trackIndex)) {
                usedSet.add(clip.trackIndex); // already alone
                keep.push(clip.item);
                continue;
            }
            const free = await helpers.findFirstFreeTrack(getTrack, trackCount, clip.start, clip.end, 0, usedSet);
            // No free track: target the next index past the end, which Premiere creates on demand
            const to = free.needsNewTrack ? trackCount + extra++ : free.trackIndex;
            usedSet.add(to);
            moves.push({ isVideo, item: clip.item, start: clip.start, from: clip.trackIndex, to });
        }
    }
    if (moves.length === 0 && keep.length === 0) return helpers.notify("No movable clips are selected.");

    await moveClipsToTracks(project, sequence, editor, moves, keep);
}

/**
 * Packs the SELECTED clips down onto the lowest tracks possible (video and audio separately).
 * Works any time, no need to have run spread first. Spread leaves the clips selected, so just run this after syncing.
 * The lowest track holding a selected clip is the floor, so nothing is pushed below where the group started.
 * Plans every move in memory first (a clip can take space another clip is vacating), then applies them all at once.
 */
export async function flattenSelectedClips(): Promise<void> {
    const project = await ppro.Project.getActiveProject();
    const sequence = await project?.getActiveSequence();
    if (!project || !sequence) return helpers.notify("No active project/sequence.");
    const editor = await ppro.SequenceEditor.getEditor(sequence);

    const moves: { isVideo: boolean; item: any; start: TickTime; from: number; to: number }[] = [];
    const keep: any[] = [];

    const checkLocks = await helpers.isPremVerAtLeast("27.1.0");

    for (const isVideo of [true, false]) {
        const getTrack = (i: number) => (isVideo ? sequence.getVideoTrack(i) : sequence.getAudioTrack(i));
        const trackCount = await (isVideo ? sequence.getVideoTrackCount() : sequence.getAudioTrackCount());
        const selected = await helpers.gatherSelectedVideoClips(sequence, trackCount, isVideo);
        if (selected.length === 0) continue;
        const floor = Math.min(...selected.map((c) => c.trackIndex));

        // Read every clip from the floor upward (including unselected ones) into an in-memory map
        const occupied: { item: any; start: TickTime; end: TickTime; selected: boolean; trackIndex: number }[][] = [];
        const locked = new Set<number>();
        for (let t = floor; t < trackCount; t++) {
            if (checkLocks && ((await getTrack(t)) as any).locked) locked.add(t);
            const items = (await getTrack(t)).getTrackItems(ppro.Constants.TrackItemType.CLIP, false) ?? [];
            occupied[t] = await Promise.all(items.map(async (item: any) => ({
                item, trackIndex: t, selected: await item.getIsSelected(),
                start: await item.getStartTime(), end: await item.getEndTime(),
            })));
        }

        // Selected clips, earliest first
        const clips = occupied.flat().filter((c) => c.selected && !locked.has(c.trackIndex));
        clips.sort((a, b) => a.start.ticksNumber - b.start.ticksNumber);

        for (const clip of clips) {
            // Lowest track below the clip's own that has nothing overlapping it
            let to = -1;
            for (let t = floor; t < clip.trackIndex && to < 0; t++) {
                if (!locked.has(t) && !occupied[t].some((o) => o.start.ticksNumber < clip.end.ticksNumber && o.end.ticksNumber > clip.start.ticksNumber)) to = t;
            }
            if (to < 0) { keep.push(clip.item); continue; }
            occupied[clip.trackIndex] = occupied[clip.trackIndex].filter((o) => o !== clip);
            occupied[to].push({ ...clip, trackIndex: to });
            moves.push({ isVideo, item: clip.item, start: clip.start, from: clip.trackIndex, to });
        }
    }
    if (moves.length === 0 && keep.length === 0) return helpers.notify("No movable clips are selected.");

    await moveClipsToTracks(project, sequence, editor, moves, keep);
}

/**
 * Returns whether the desired track(s) in the active sequence are targeted.
 * @param tracks - comma delimited 1-based track numbers, e.g. "1,3"
 * @param audioOrVideo - "audio" or "video". If unset, both are checked
 * @returns a bool if exactly one track matched, else a json string e.g. {"aud":{"1":true},"vid":{"1":false}}. null if there is no active sequence or no track matched
 * @version 27.1.0
 */
export async function isTrackTargeted(tracks: string, audioOrVideo?: string): Promise<boolean | string | null> {
    if (!(await helpers.isPremVerAtLeast("27.1.0"))) return "null_version_27.1";

    const sequence = await common.getActiveSequence();
    if (!sequence) return null;

    const indexes = [...helpers.parseTrackList(tracks)]; // 0-based
    const type = audioOrVideo?.trim().toLowerCase();
    const result: { aud?: Record<number, boolean>; vid?: Record<number, boolean> } = {};
    const states: boolean[] = [];

    if (!type || type === "audio") {
        const count = await sequence.getAudioTrackCount();
        result.aud = {};
        for (const i of indexes.filter((i) => i >= 0 && i < count)) {
            const track: any = await sequence.getAudioTrack(i); // isTargeted isn't typed yet
            states.push(result.aud[i + 1] = await track.isTargeted());
        }
    }

    if (!type || type === "video") {
        const count = await sequence.getVideoTrackCount();
        result.vid = {};
        for (const i of indexes.filter((i) => i >= 0 && i < count)) {
            const track: any = await sequence.getVideoTrack(i);
            states.push(result.vid[i + 1] = await track.isTargeted());
        }
    }

    if (states.length === 0) return null;
    return states.length === 1 ? states[0] : JSON.stringify(result);
}


/**
 * Toggles the track targeting of the desired track(s) in one undoable transaction.
 * @param tracks - comma delimited 1-based track numbers, e.g. "1,3"
 * @param audioOrVideo - "audio" or "video". If unset, both are toggled
 * @returns true if the target state was successfully applied
 * @version 27.1.0
 */
export async function toggleTrackTargeted(tracks: string, audioOrVideo?: string): Promise<boolean | string> {
    if (!(await helpers.isPremVerAtLeast("27.1.0"))) return "null_version_27.1";

    const project = await ppro.Project.getActiveProject();
    const sequence = await project?.getActiveSequence();
    if (!project || !sequence) return false;

    const indexes = [...helpers.parseTrackList(tracks)]; // 0-based
    const type = audioOrVideo?.trim().toLowerCase();
    const found: any[] = []; // targeting methods aren't typed yet

    if (!type || type === "audio") {
        const count = await sequence.getAudioTrackCount();
        for (const i of indexes.filter((i) => i >= 0 && i < count)) {
            found.push(await sequence.getAudioTrack(i));
        }
    }

    if (!type || type === "video") {
        const count = await sequence.getVideoTrackCount();
        for (const i of indexes.filter((i) => i >= 0 && i < count)) {
            found.push(await sequence.getVideoTrack(i));
        }
    }

    if (found.length === 0) return false;

    let success = false;
    try {
        const states = await Promise.all(found.map((t) => t.isTargeted()));
        project.lockedAccess(() => {
            const actions = found.map((t, i) => t.createSetTargetedAction(!states[i]));
            success = project.executeTransaction((compoundAction) => {
                actions.forEach((a) => compoundAction.addAction(a));
            }, "Toggle Track Targeting");
        });
    } catch (err) {
        console.error(`Toggle track targeting failed: ${err}`);
    }

    return success;
}

/**
 * Targets or untargets all tracks in the active sequence in one undoable transaction.
 * @param targeted - the target state to apply. Defaults to true
 * @param audioOrVideo - "audio" or "video". If unset, both are set
 * @returns true if the target state was successfully applied
 * @version 27.1.0
 */
export async function setAllTracksTargeted(targeted = true, audioOrVideo?: string): Promise<boolean | string> {
    if (!(await helpers.isPremVerAtLeast("27.1.0"))) return "null_version_27.1";

    const project = await ppro.Project.getActiveProject();
    const sequence = await project?.getActiveSequence();
    if (!project || !sequence) return false;

    const type = audioOrVideo?.trim().toLowerCase();
    const pending: Promise<any>[] = [];

    if (!type || type === "audio") {
        const count = await sequence.getAudioTrackCount();
        for (let i = 0; i < count; i++) pending.push(sequence.getAudioTrack(i));
    }

    if (!type || type === "video") {
        const count = await sequence.getVideoTrackCount();
        for (let i = 0; i < count; i++) pending.push(sequence.getVideoTrack(i));
    }

    const tracks = await Promise.all(pending);
    if (tracks.length === 0) return false;

    let success = false;
    try {
        project.lockedAccess(() => {
            success = project.executeTransaction((compoundAction) => {
                tracks.forEach((t) => compoundAction.addAction(t.createSetTargetedAction(targeted)));
            }, targeted ? "Target All Tracks" : "Untarget All Tracks");
        });
    } catch (err) {
        console.error(`Set all tracks targeted failed: ${err}`);
    }

    return success;
}

const SETTINGS: Record<string, string | number | boolean> = {
    AUTO_PEAK_GENERATION: true,
    MULTITHREADED_PEAKFILE_GENERATION: true,
    IMPORT_WORKSPACE: true,
    SHOW_QUICKSTART_DIALOG: false,
    SHOW_LOAD_ERROR_DIALOG: true,
    WRITE_CLIP_MARKERS_TO_XMP: false,
    ALLOW_DUPLICATE_MEDIA_DURING_PROJECT_IMPORT: false,
    SELECTION_FOLLOWS_PLAYHEAD: false,
    IMPORT_EXPORTED_FRAMES_INTO_PROJECT: false,
    UNDO_MAX_LEVELS: 1000,
    DEFAULT_VIDEO_TRANSITION: "AE.AE_Impact_Dissolve",
    DEFAULT_VIDEO_TRANSITION_DURATION_IN_FRAMES: 10,
    DEFAULT_AUDIO_TRANSITION_DURATION_IN_SECONDS: 1,
    DEFAULT_AUDIO_TRANSITION_DURATION_UNIT: 0,
    STILL_IMAGES_DEFAULT_FRAMERATE: 8475667200,
    STILL_IMAGES_DEFAULT_IS_DROP_FRAME: 1,

    LABEL_DEFAULT_BIN: 7,
    LABEL_DEFAULT_SEQUENCE: 5,
    LABEL_DEFAULT_VIDEO: 0,
    LABEL_DEFAULT_AUDIO: 2,
    LABEL_DEFAULT_AV: 1,
    LABEL_DEFAULT_STILL: 3,
    LABEL_DEFAULT_DYNAMIC_LINK: 6,
    LABEL_DEFAULT_CAPTIONS: 7,
}

// [name, color], array position = label index
const LABELS: [string, number][] = [
    ["Violet", 14717094],
    ["Iris", 13408882],
    ["Caribbean", 10016297],
    ["Lavender", 14910691],
    ["Cerulean", 14597935],
    ["Forest", 5814353],
    ["--Mully(Rose)", 10776567],
    ["--Juicy(Mango)", 1740249],
    ["Purple", 9917079],
    ["--Narrator(Blue)", 14051621],
    ["--Eddie(Teal)", 8421376],
    ["Magenta", 15151847],
    ["Tan", 9814478],
    ["Red", 4868819],
    ["Brown", 5992847],
    ["--Josh(Yellow)", 6611682],
]

LABELS.forEach(([name, color], i) => {
    SETTINGS[`LABEL_NAME_${i}`] = name
    SETTINGS[`LABEL_COLOR_${i}`] = color
})

/**
 * set my individual preferences
 */
export async function setMyPreferences() {
    const keys = ppro.Constants.PreferenceKey as Record<string, any>

    for (const [name, value] of Object.entries(SETTINGS)) {
        const key = keys[name]
        if (key === undefined) {
            console.warn(`Unknown preference key: ${name}`)
            continue
        }

        await ppro.AppPreference.setValue(key, value, ppro.Constants.PropertyType.PERSISTENT)
    }
}

/**
 * return preference value
 */
export async function getPreference(prefKey: any): Promise<any> {
    const key = ppro.Constants.PreferenceKey[prefKey]
    if (key === undefined) {
        return null
    }
    return await ppro.AppPreference.getValue(key)
}