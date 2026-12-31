; A plain resizable window in its own process, the way a real app looks to the tiler.
; Arguments: title, extra Gui options, Show options, and either "label" for a text at its top, "hang" to stop responding once
; it is open, or a number: so many ms it is busy loading, before it goes back to the place it remembers three times, as apps do that restore a session
#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
app := Gui("+Resize " (A_Args.Length > 1 ? A_Args[2] : ""), A_Args[1])
app.OnEvent("Close", (*) => ExitApp())
if (A_Args.Length > 3 && A_Args[4] = "label") {
    app.AddText("x0 y0 w400 h24", "A label")
}
app.Show((A_Args.Length > 2 && A_Args[3] != "") ? A_Args[3] : "w500 h400 x200 y200 NA")
SetTimer(() => ExitApp(), -55000)    ; Never outlives a test run
parent := ProcessGetParent()
SetTimer(() => ProcessExist(parent) ? 0 : ExitApp(), 1000)    ; nor its test
if (A_Args.Length > 3 && A_Args[4] = "hang") {
    Sleep(300)
    Critical()
    DllCall("Sleep", "UInt", 50000)
}
if (A_Args.Length > 3 && IsInteger(A_Args[4])) {
    Critical()
    DllCall("Sleep", "UInt", Integer(A_Args[4]))
    Critical("Off")
    for delay in [300, 700, 1100] {
        SetTimer(WinMove.Bind(300, 250, 700, 500, app), -delay)
    }
}
