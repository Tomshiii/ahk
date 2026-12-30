/************************************************************************
 * @description my version of the `HotkeylessAHK` file
 * @link https://github.com/sebinside/HotkeylessAHK
 * @author sebinside, tomshi
 * @date 2026/12/30
 * @version 1.1.34
 ***********************************************************************/

#Requires AutoHotkey v2.0
#SingleInstance Force
SetWorkingDir(A_ScriptDir)
A_IconTip := "HotkeylessAHK"
; { \\ #Includes
#Include files\lib.ahk
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\Editors\Premiere.ahk
#Include Classes\ptf.ahk
#Include Classes\switchTo.ahk
#Include Classes\ffmpeg.ahk
#Include Functions\detect.ahk
#Include Functions\checkBool.ahk
#Include Other\UIA\UIA.ahk
#Include GUIs\tomshiBasic.ahk
; }
TraySetIcon(ptf.Icons "\hotkeyless.ico")
; #NoTrayIcon

; HotkeylessAHK by sebinside
; ALL INFORMATION: https://github.com/sebinside/HotkeylessAHK
; Make sure that you have downloaded everything, especially the "/files" folder.
; Make sure that you have Node.js installed and available in the PATH variable.

serverPort := 42800 ; The port that the server will listen on. Make sure that this port is not blocked by your firewall or used by another application.

functionClassNames := ["CustomFunctions", "OtherFuncs"] ; this can be expanded to allow for other function classes, i.e., PersonalFunctions, WorkFunctions and so on. Note that duplicate function names may hide each other as there is no handling for scopes!
; These classes can (of course) be defined in other AHK files and imported using #Include "<path to AHK file>".

debug := false ; set to true to see the console output of the Node.js server. This will also show the console window, which is hidden by default.

SetupServer(serverPort, debug)
RunClient(serverPort, functionClassNames)

; Your custom functions go into the 'CustomFunctions' class.
; You can then call them by using the URL "localhost:<serverPort>/send/<functionName>"
; The function name "kill" is reserved.

Class CustomFunctions {
    changeLabel(label)                                       => (prem.changeLabel(label))
    changeDupe()                                             => (prem.changeDupeFrameMarkers())
    setMarker(colour)                                        => (prem.__remoteUXP('custom/setMarker',, "colour=" colour))
    removeMarker()                                           => (prem.__remoteUXP('custom/removeMarkerAtPlayhead'))
    moveToAssetBin(folder)                                   => (prem.__remoteUXP('custom/moveToAssetsBin',, 'folderPath=' folder))
    toggleLinearColour(enableMaxRenderQual)                  => (prem.toggleLinearColour(enableMaxRenderQual))
    renderPreviews()                                         => (prem.renderPreviewsInOut())
    deleteAllEmptyTracks()                                   => (prem.deleteEmptyTracks())
    renderSelection(outputPath, presetName, import := true,
                        importPngSeq := false)               => (prem.renderProjectSelection(outputPath, presetName, import, importPngSeq))
    setSettings(params := "")                                => (prem.__remoteUXP('custom/setSeqSettings',, "params=" params))
    goToLastProjPanelItem()                                  => (prem.goToLastProjPanelItem())
    setBlendMode(blendModeString)                            => (prem.setBlendMode(blendModeString))
    setAllEnableDisabled(enabled := "true")                  => (prem.__remoteUXP('custom/setAllEnabledDisabled',, "enabled=" enabled))
    effectSlot(save := true, slot := 1, saveToFile := false) => (prem.effectSlot(save, slot, saveToFile))
    matchLayers()                                            => (prem.__remoteUXP("custom/matchSelectedClipsToLowestTrack"))
    filterSelectionByDisabled(removeDisabled := "true")      => (prem.__remoteUXP('custom/filterSelectionByDisabled',, "removeDisabled=" removeDisabled))
    spreadSelectedClips()                                    => (prem.__remoteUXP('custom/spreadSelectedClips'))
    flattenSelectedClips()                                   => (prem.__remoteUXP('custom/flattenSelectedClips'))

    addMatchedAdjustmentLayer(adjustmentLayerPath := "_Assets/01_Other/Adjustment Layer",
                                makeSelection := true)       => (OtherFuncs.addAdjustLayer(adjustmentLayerPath, makeSelection))
    renderAndReplace(changeLabel, labelHotkey, dropPreset,
                        dropSource, dropFormat, path,
                        timeout, handles?, inceff?)          => (OtherFuncs.rndrRplcOrg(changeLabel, labelHotkey, dropPreset, dropSource, dropFormat, path, timeout, handles?, inceff?))
    organiseProj(ignore := "")                               => (OtherFuncs.orgProj(ignore))
    setupProject()                                           => OtherFuncs.setupProject()
    setupMusicTracks(audioType := "Standard")                => OtherFuncs.setupMusicTracks(audioType)
    attachMissingProxies()                                   => (OtherFuncs.attachMissingProxies())

    reclone_syncDir(which)                                   => (Run(ptf.StreamDeckAHK "\rclone\syncDir.ahk " which))
    closeExplorer()                                          => (ProcessClose("explorer.exe"))
    convertFuncs(from, to)                                   => ffmpeg().all_XtoY(, from, to)


    ;// AE
    setKeyframeInterpolation(interpolation*)                 => (OtherFuncs.setKeyframeInterpolation(interpolation))
}

;// === any functions/hotkeys that don't really make much sense anywhere else
class OtherFuncs {
    /**
     * calls `UXP` function `custom/organiseProject`
     * @param {String} [ignore=""] a comma delimited list of colour labels to IGNORE. Must be the string name of your own individual colour labels (so if you've renamed them in preferences, your new names)
     */
    static orgProj(ignore := "") {
        getIgnore := prem.__getColourLabelIgnore(ignore)
        prem.__remoteUXP('custom/organiseProject',, "ignoreLabelIndices=" getIgnore)
    }

    /** calls `prem.renderAndReplace()` then calls the `organiseProj` `PremiereRemote` function. Might not make sense for anyone else with a different prem bin structure */
    static rndrRplcOrg(changeLabel, labelHotkey, dropPreset, dropSource, dropFormat, path, timeout, handles?, inceff?) {
        if !prem.__checkPremRemoteFunc('custom/organiseProject') {
            ;// throw
            errorLog(MethodError("PremiereRemote UXP extension is required for this function"))
            return
        }
        if !prem.renderAndReplace(changeLabel, labelHotkey, dropPreset, dropSource, dropFormat, path, timeout, handles?, inceff?)
            return
        sleep 1000
        getIgnore := prem.__getColourLabelIgnore()
        prem.__remoteUXP('custom/organiseProject',, "ignoreLabelIndices=" getIgnore)
    }

    /** calls premremote func `addMatchedAdjustmentLayer()`. If it's my transform adjust layer, it also adds the transform effect */
    static addAdjustLayer(adjustmentLayerPath, makeSelection) {
        if !prem.__checkPremRemoteFunc(['custom/addMatchedAdjustmentLayer', 'custom/applyEffectOnAllSelectedClips', 'custom/resetSelection']) {
            ;// throw
            errorLog(MethodError("PremiereRemote UXP extension is required for this function"))
            return
        }
        adjustName := SubStr(adjustmentLayerPath, InStr(adjustmentLayerPath, "/",, -1)+1)
        prem.stopPlayback()
        prem.__remoteUXP('custom/addMatchedAdjustmentLayer',, 'adjustmentLayerPath=' adjustmentLayerPath, "makeSelection=" makeSelection)
        if checkBool(makeSelection) != true
            return
        __setScroll() {
            if !effCtrlNN := premUIA_Values.getLivePanel("effectControls") {
                block.Off()
                return
            }
            prem.__setEffContScrollbar(effCtrlNN, 100)
        }

        switch adjustName {
            case "_transform_adjust layer":
                prem.__remoteUXP('custom/applyEffectOnAllSelectedClips',, "effectName=Geometry2")
                prem.__remoteUXP('custom/resetSelection') ;// hotkeys to move between keyframes won't work unless you reset the selection
                prem.__remoteUXP('custom/resetSelection')
                __setScroll()
            case "_colour_adjust layer":
                prem.__remoteUXP('custom/applyEffectOnAllSelectedClips',, "effectName=Lumetri%20Color")
                prem.__remoteUXP('custom/resetSelection') ;// hotkeys to move between keyframes won't work unless you reset the selection
                prem.__remoteUXP('custom/resetSelection')
                __setScroll()
        }
    }

    /** sets up a project using my template project file and desired bin structure */
    static setupProject() {
        if !prem.__checkPremRemoteFunc('custom/setupProjBin') {
            ;// throw
            errorLog(MethodError("PremiereRemote UXP extension is required for this function"))
            return
        }
        templateFile := ptf.Backups "\Adobe Backups\Premiere\Template\v" SubStr(prem.currentSetVer, 1, 2) "_2160p29.97.prproj"
        if !FileExist(templateFile) {
            errorLog(TargetError("template file does not exist", -1))
            return
        }
        prem.__remoteUXP('custom/setupProjBin',, "templateProjectPath=" templateFile, "includeOptionalAssets=true")
    }

    /**
     * add 5 tracks after the desired track, optionally add 2 submixes
     * @param {String} [audioType="Standard"] which type of audio channel to add. Can be `Standard`/`5.1`/`mono`/`adaptive`
     */
    static setupMusicTracks(audioType := "Standard") {
        if !prem.__checkPremRemoteFunc("custom/getAudioTracks") {
            ;// throw
            errorLog(MethodError("PremiereRemote UXP extension is required for this function"))
            return
        }
        audTrackNum := prem.__remoteUXP("custom/getAudioTracks")
        selectedTrack := ""
        index := -1
        afterGUI := tomshiBasic(,,, "After Track")
        afterGUI.AddText(, "After which track:")
        dropDownArr := ["None", "Before First Track"]
        loop audTrackNum {
            dropDownArr.Push("After Audio " A_Index)
        }
        afterGUI.AddDropDownList("Choose1 vdropDwn w200", dropDownArr)
        afterGUI.AddButton("x+5 y+-26", "Ok").OnEvent('Click', __okButt)
        closed := false
        afterGUI.OnEvent("Escape", (*) => (closed := true, afterGUI.Destroy()))
        afterGUI.OnEvent("Close", (*) => (closed := true, afterGUI.Destroy()))
        __okButt(*) {
            selectedTrack := afterGUI["dropDwn"].Text
            index += afterGUI["dropDwn"].value
            afterGUI.Destroy()
        }
        afterGUI.show()
        WinWaitClose("After Track")
        if closed = true
            return
        subMixes := MsgBox("Add submixes?",, 0x4)
        if !WinWaitActive(prem.winTitle,, 1) {
            switchTo.Premiere()
            if !WinWaitActive(prem.winTitle,, 5)
                return
        }
        if selectedTrack = "None" && subMixes = "no"
            return
        locale_AddTracks := premDict.loc("$$$/Premiere/DLG/AddAVTracksDialog/kResDLGAddAVTracksDialogTitle", "zdictionary_PPRO_{locale}.dat", "Add Tracks")
        SendInput(ksa.prem.addTracks)
        if !WinWait(locale_AddTracks,, 5) {
            errorLog(TimeoutError("Timed out waiting for the Add Tracks dialog to open"))
            return
        }
        tracksUIA := UIA.ElementFromHandle(locale_AddTracks " " prem.exeTitle,, false)
        __openEditText(uiaObj, name, value) {
            try {
                edit := uiaObj.FindElement({Type:50004, Name: name})
                edit.select()
                text := uiaObj.FindElement({Type:50004, Name: "OS_EditText" })
                actualText := text.FindElement({Type:50004, Name: name})
                actualText.value := value
            }
        }
        __openEditText(tracksUIA, "videoTracksCountHotTextNumber", 0)
        if selectedTrack != "None"
            __openEditText(tracksUIA, "audioTracksCountHotTextNumber", 5)
        else
            __openEditText(tracksUIA, "audioTracksCountHotTextNumber", 0)

        if subMixes = "yes"
            __openEditText(tracksUIA, "audioSubmixTracksCountHotTextNumber", 2)
        else
            __openEditText(tracksUIA, "audioSubmixTracksCountHotTextNumber", 0)

        try {
            groups := tracksUIA.FindElements({Type:50026}, 4)
            ;// order; vid, aud, submix
            for i, group in groups {
                if i = 1
                    continue
                if i = 2 && selectedTrack != "None" {
                    audBoxes := group.FindElements({Type:50003})
                    listItem := audBoxes[1].FindElement({Type:50007},, index)
                    listItem.select()
                    trackType := audBoxes[2].FindElement({Type:50007, Name: audioType})
                    trackType.select()
                }
                if i = 3 && subMixes = "yes" {
                    locale_beforeFirstTrack := premDict.loc("$$$/Premiere/Libraries/Dialogs/AddAVTracksDialog", "zdictionary_PPRO_{locale}.dat", "Before First Track")
                    locale_Stereo           := premDict.loc("$$$/Premiere/Libraries/Dialogs/ModifyClip/Stereo", "zdictionary_PPRO_{locale}.dat", "Stereo")
                    subBoxes := group.FindElements({Type:50003})
                    placement := subBoxes[1].FindElement({Type:50007, Name: locale_beforeFirstTrack})
                    placement.select()
                    trackType := subBoxes[2].FindElement({Type:50007, Name: locale_Stereo})
                    trackType.select()
                }
            }

            okButt := tracksUIA.FindElement({Type:50000, Name: prem.buttLocale_OK})
            okButt.Invoke()
        } catch as e {
            throw e
        }
        if selectedTrack != "None" {
            added := false
            loop 20 {
                sleep 500
                if (prem.__remoteUXP("custom/getAudioTracks") > audTrackNum) {
                    added := true
                    break
                }
            }
            if !added {
                errorLog(TimeoutError("Timed out waiting for audio tracks to be added"))
                return
            }
        } else {
            ;// submixes only: the audio track count never changes, so just wait for the dialog to close
            WinWaitClose(locale_AddTracks,, 10)
            return
        }
        sleep 250
        timelineObj := premUIA_Values.getLivePanel("timelineWindow",, &uiaEl)
        audIndex := prem.__retrieveAudLayerIndex(uiaEl)
        trackLocks := timelineObj.FindElements({Type:50000, Name:prem.buttLocale_ToggleTrack},,, audIndex.children[audIndex.audIndex])
        trackLocks[index-1].Invoke()
        trackLocks[index+3].Invoke()
    }

    /** determine if any operations are occurring, then attach any missing proxies */
    static attachMissingProxies() {
        notifyExt.showIfNotExist('attachProxiesCheck',, "Checking if operations are currently occurring...")
        op := prem.isOperating()
        if op = null || op = true {
            notifyExt.deleteIfExist('attachProxiesCheck',, 0)
            notifyExt.showIfNotExist('attachProxiesFail',, "Operations are occurring or status could not be determined...",,,, "DUR=5 bdr=red")
            return
        }
        notifyExt.deleteIfExist('attachProxiesCheck')
        notifyExt.showIfNotExist('attachProxiesAttaching',, "Proxies are being attached. This may take a while...")
        prem.__remoteUXP('custom/attachMissingProxies', true)
        notifyExt.deleteIfExist('attachProxiesAttaching',, 0)
        notifyExt.showIfNotExist('attachProxiesDone',, "Proxies successfully attached.",,,, "DUR=5")
        return
    }

    static setKeyframeInterpolation(interpolation*) {
        retStr := ""
        for i, v in interpolation[1]
            retStr := retStr = "" ? v : retStr "," v
        ae.__remoteCEP('setSelectedKeyInterpolation',, "jsonStr=" retStr)
        return
    }
}
