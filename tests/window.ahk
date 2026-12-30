; A plain resizable window in its own process, the way a real app looks to the tiler.
; Arguments: title, extra Gui options, Show options, and "hang" to stop responding once it is open
#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
app := Gui("+Resize " (A_Args.Length > 1 ? A_Args[2] : ""), A_Args[1])
app.OnEvent("Close", (*) => ExitApp())
app.Show((A_Args.Length > 2 && A_Args[3] != "") ? A_Args[3] : "w500 h400 x200 y200 NA")
SetTimer(() => ExitApp(), -55000)    ; Never outlives a test run
if (A_Args.Length > 3 && A_Args[4] = "hang") {
    Sleep(300)
    Critical()
    DllCall("Sleep", "UInt", 50000)
}
