; A plain resizable window in its own process, the way a real app looks to the tiler.
; Arguments: title, extra Gui options, Show options, and either "hang" to stop responding once it is open, or a number: so
; many ms it is busy loading, before it goes back to the place it remembers, like many apps do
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
if (A_Args.Length > 3 && IsInteger(A_Args[4])) {
    Critical()
    DllCall("Sleep", "UInt", Integer(A_Args[4]))
    Critical("Off")
    SetTimer(() => WinMove(300, 250, 700, 500, app), -300)
}
