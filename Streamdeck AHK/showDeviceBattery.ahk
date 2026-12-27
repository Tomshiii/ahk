; { \\ #Includes
#Include '%A_Appdata%\tomshi\lib'
#Include Classes\ptf.ahk
#Include Classes\winGet.ahk
#Include Classes\bluetooth.ahk
#Include Classes\USB.ahk
#Include Classes\constants.ahk
;}

;// this little script is designed specifically for my own setup and my own devices

notifyTag := 'm&k_Battery'
mD := ptf.hotkeysDir "\Mouse Stuff"
m := FileExist(md "\getE9ProBatteryPercent.ahk") ? RunWait(md "\getE9ProBatteryPercent.ahk",, "Hide") : CONST.ErrorCode.GENERIC_FAIL
k := usb.isConnected("VID_3434&PID_0A0") ? "USB" : BT.getDeviceTable('Keychron K0 Max')[BT.propKeys["connected"]] = "True" ? BT.getBattery('Keychron K0 Max') : "--"
text := "🖱️" A_Space (m = CONST.ErrorCode.GENERIC_FAIL ? "--" : m) "%`n⌨️" A_Space (k=null ? "--" : k = "USB" ? k : k "%")

if !Notify.Exist(notifyTag) && !(m = CONST.ErrorCode.GENERIC_FAIL && k = null) {
	perc := (m != CONST.ErrorCode.GENERIC_FAIL && m is Integer && m > 20) || (k != null && k is Integer && k > 20) ? true : false
	notifyExt.showIfNotExist(notifyTag,, text,,,, (perc ? 'bdr=Green' : 'bdr=Red') ' iw=20 pad=5,5,4,8,8,8,4,5 dgc=0 dga=1 dur=7 pos=BL show=Fade@250 hide=Fade@250 maxW=400')
}