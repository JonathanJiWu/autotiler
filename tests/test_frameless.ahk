; Side by side with the real Frameless, which clips and enlarges the same windows. Uses a copy built from its source with
; other names, so the user's running Frameless is not involved. The copy sees only this invisible desktop.
#Include harness.ahk

SOURCE := EnvGet("USERPROFILE") "\Documents\FramelessWindows\Frameless.cs"
if (!FileExist(SOURCE)) {
    Report("skipped: Frameless is not on this PC")
    Finish()
}
Fake.DefineProp("Reset", {Call: (this) => (this.actions := [], this.active := 0, this.works := false)})
Fake.Reset()
NEW_WINDOW_DELAY_MS := 150
own := "FramelessTest" DllCall("GetCurrentProcessId")    ; Frameless runs once per name
folder := A_Temp "\" own
DirCreate(folder)
code := StrReplace(StrReplace(FileRead(SOURCE, "UTF-8"), "Local\Frameless.Running", "Local\" own ".Running"), "Local\Frameless.Stop", "Local\" own ".Stop")
FileAppend(code, folder "\FramelessTest.cs", "UTF-8")
RunWait(Format('"{}\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /platform:x64 /optimize /subsystemversion:6.02 "/out:{}\FramelessTest.exe" "{}\FramelessTest.cs"', A_WinDir, folder, folder),, "Hide")
Run(folder "\FramelessTest.exe",,, &framelessPid)
Sleep(500)
Sys.DefineProp("IsBeingMoved", {Call: RealIsBeingMoved})
StartTiling()

Test("what you see of each window fills its tile", VisibleAreaFillsTile)
Test("the two tools do not undo each other's work", NoTugOfWar)
Test("re-tiling moves nothing that is already in place", RetileIsCalm)
Test("divided tiles are filled as well, although they touch only one edge of the screen", DividedTiles)
ProcessClose(framelessPid), ProcessWaitClose(framelessPid, 3)
try DirDelete(folder, true)
Finish()

; What is really left on the screen after the clip, measured without the tiler's own functions
Seen(hwnd) {
    WinGetPos(&x, &y,,, hwnd)
    box := Buffer(16, 0)
    if (!DllCall("GetWindowRgnBox", "Ptr", hwnd, "Ptr", box)) {
        return "not clipped"
    }
    l := NumGet(box, 0, "Int"), t := NumGet(box, 4, "Int")
    return Format("({},{} {}x{})", x + l, y + t, NumGet(box, 8, "Int") - l, NumGet(box, 12, "Int") - t)
}

VisibleAreaFillsTile() {
    a := AppWindow("A"), b := AppWindow("B"), c := AppWindow("C"), d := AppWindow("D")
    Expect(Within(() => Seen(a) Seen(b) Seen(c) = THIRD1 THIRD2 THIRD3 && Seen(d) = TALL, 4000) < 9999, true
        , "in place: " Seen(a) Seen(b) Seen(c) Seen(d))
}

NoTugOfWar() {
    a := AppWindow("A"), b := AppWindow("B")
    Within(() => Seen(a) = LEFT && Seen(b) = RIGHT, 3000), Sleep(400)
    Moves.Start([a, b])
    c := AppWindow("C")
    Within(() => Seen(a) = THIRD1 && Seen(b) = THIRD2, 3000), Sleep(600)
    Expect(Moves.Most() <= 2, true, "moves of one window when another one opens: " Moves.Most())
    Expect(Seen(a) Seen(b) Seen(c), THIRD1 THIRD2 THIRD3)
    Moves.Start([a, b, c]), Sleep(1000)
    Expect(Moves.Most(), 0, "moves in a calm second")
}

DividedTiles() {
    global whenFull := "divide"
    w := []
    for title in ["A", "B", "C", "D", "E", "F", "G", "H"] {
        w.Push(AppWindow(title))
    }
    All() {
        text := ""
        for hwnd in w {
            text .= Seen(hwnd)
        }
        return text
    }
    wanted := THIRD1 TOP2 TOP3 ROW1 ROW2 ROW3 LOW3 LOW2
    Expect(Within(() => All() = wanted, 5000) < 9999, true, All())
    Sleep(400), Moves.Start(w), Sleep(1000)
    Expect(Moves.Most() " " (All() = wanted), "0 1", "moves in a calm second, and still in place")
    whenFull := "next desktop"
}

RetileIsCalm() {
    a := AppWindow("A"), b := AppWindow("B")
    Within(() => Seen(a) = LEFT && Seen(b) = RIGHT, 3000), Sleep(400)
    Moves.Start([a, b])
    Retile(), Sleep(600)
    Expect(Moves.Most(), 0, "moves")
}
