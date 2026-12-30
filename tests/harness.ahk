; Shared by all tests: loads the tiler without starting it, and records passes and failures.
#Requires AutoHotkey v2.0
#Warn All, StdOut
#Warn LocalSameAsGlobal, Off
#NoTrayIcon
#Include ..\AutoTiler.ahk

problems := []

; An error inside a timer would open a box and block the test, so it is recorded instead
OnError(TimerError)
TimerError(e, *) {
    problems.Push("error in a timer: " e.Message " in " e.What ", line " e.Line " of " RegExReplace(e.File, ".*\\"))
    return 1
}

Test(name, body) {
    global problems := []
    try {
        body()
    } catch as e {
        problems.Push("error: " e.Message (e.Extra ? " (" e.Extra ")" : "") " in " e.What ", line " e.Line " of " RegExReplace(e.File, ".*\\"))
    }
    CloseWindows()
    Forget()
    Fake.Reset()
    Report((problems.Length ? "FAIL " : "ok ") name)
    for problem in problems {
        Report("       " problem)
    }
}

Expect(actual, expected, what := "") {
    if (actual != expected) {
        problems.Push((what ? what ": " : "") "expected " expected ", got " actual)
    }
}

Report(line) {
    FileAppend(line "`n", A_Args.Length ? A_Args[1] : "*", "UTF-8-RAW")
}

Finish() {
    Report("done")
    ExitApp()
}

; ---------------------------------------------------------------- windows

opened := []    ; test windows and processes to clean up

; A resizable window of this process
Win(title, options := "", show := "w500 h400 x200 y200 NA") {
    g := Gui("+Resize " options, title)
    g.Show(show)
    opened.Push(g)
    return g.Hwnd
}

; A window of any class, for classes that a Gui cannot have
RawWindow(class, title, exStyle := 0) {
    static proc := DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandle", "Str", "user32", "Ptr"), "AStr", "DefWindowProcW", "Ptr")
    static names := Map()
    if (!names.Has(class)) {
        names[class] := Buffer(StrPut(class))
        StrPut(class, names[class])
        wc := Buffer(80, 0)
        NumPut("UInt", 80, wc, 0), NumPut("Ptr", proc, wc, 8), NumPut("Ptr", names[class].Ptr, wc, 64)
        DllCall("RegisterClassExW", "Ptr", wc)
    }
    hwnd := DllCall("CreateWindowExW", "UInt", exStyle, "Str", class, "Str", title, "UInt", 0x10CF0000
        , "Int", 200, "Int", 200, "Int", 500, "Int", 400, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")
    opened.Push({Destroy: (*) => DllCall("DestroyWindow", "Ptr", hwnd)})
    return hwnd
}

; A window of another process
AppWindow(title, options := "", show := "", mode := "") {
    Run(Format('"{}" "{}\window.ahk" "{}" "{}" "{}" "{}"', A_AhkPath, A_ScriptDir, title, options, show, mode),,, &pid)
    hwnd := WinWait(title " ahk_pid " pid,, 10)
    opened.Push({Destroy: (*) => ProcessClose(pid)})
    return hwnd
}

CloseWindows() {
    for item in opened {
        try item.Destroy()
    }
    opened.Length := 0
}

; What Frameless does to a window: marks it and clips a strip off every side
MakeFrameless(hwnd, strip := 4) {
    DllCall("SetPropW", "Ptr", hwnd, "Str", "Frameless.OriginalStyle", "Ptr", 1)
    WinGetPos(,, &w, &h, hwnd)
    DllCall("SetWindowRgn", "Ptr", hwnd, "Ptr", DllCall("CreateRectRgn", "Int", strip, "Int", strip, "Int", w - strip, "Int", h - strip, "Ptr"), "Int", 1)
}

OuterRect(hwnd) {
    WinGetPos(&x, &y, &w, &h, hwnd)
    return Show({x: x, y: y, w: w, h: h})
}

Show(r) => r ? Format("({},{} {}x{})", r.x, r.y, r.w, r.h) : "none"

; ---------------------------------------------------------------- monitors: the user's two screens

BIG_MONITOR := {full: {l: 0, t: 0, r: 2560, b: 1440}, work: {l: 0, t: 0, r: 2560, b: 1440}}
PORTRAIT_MONITOR := {full: {l: 2560, t: -255, r: 3640, b: 1665}, work: {l: 2560, t: -255, r: 3640, b: 1665}}
monitors := [BIG_MONITOR, PORTRAIT_MONITOR]
Sys.DefineProp("Monitors", {Call: (this) => monitors})

knownGames := Map("d:\games\wukong\b1.exe", true)
Sys.DefineProp("KnownGames", {Call: (this) => knownGames})

; ---------------------------------------------------------------- virtual desktops
; The real ones belong to the user's session, so every call is replaced. Windows on another desktop are cloaked, as
; Windows does it.

class Fake {
    static ids := ["one"]      ; the desktops, by id
    static current := 0        ; number of the current one, from 0
    static desk := Map()       ; window -> id of its desktop
    static works := true       ; false: the desktop service does not answer
    static actions := []       ; what the tiler did to the session

    static Reset() {
        this.ids := ["one"]
        this.current := 0
        this.desk := Map()
        this.works := true
        this.actions := []
    }

    static IndexOf(hwnd) {
        for i, id in this.ids {
            if (this.desk.Get(hwnd, "") = id) {
                return i - 1
            }
        }
        return -1
    }

    static Cloak() {
        for hwnd, id in this.desk {
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 13, "Int*", id != this.ids[this.current + 1], "UInt", 4)
        }
    }

    static Do(action) {
        this.actions.Push(action)
        return true
    }
}

Replace(class, methods) {
    for name, method in methods.OwnProps() {
        class.DefineProp(name, {Call: method})
    }
}

Replace(Desktops, {
    Load: (this) => 0,
    Count: (this) => Fake.works ? Fake.ids.Length : -1,
    Current: (this) => Fake.works ? Fake.current : -1,
    CurrentId: (this) => Fake.ids[Fake.current + 1],
    Id: (this, index) => Fake.ids[index + 1],
    Of: (this, hwnd) => Fake.works && DllCall("IsWindowVisible", "Ptr", hwnd) ? Fake.IndexOf(hwnd) : -1,
    Move: (this, hwnd, index) => Fake.works && (Fake.desk[hwnd] := Fake.ids[index + 1], Fake.Cloak(), true),
    Go: (this, index) => Fake.works && (Fake.current := index, Fake.Cloak(), Fake.Do("go to desktop " index + 1)),
    Create: (this) => Fake.works && (Fake.ids.Push("new" Fake.ids.Length + 1), true)
})

; ---------------------------------------------------------------- running the tiler

SetWinDelay(0)
NEW_WINDOW_DELAY_MS := 20
DESKTOP_SETTLE_MS := 0
SCREENS_SETTLE_MS := 0

; Opens a window on the current desktop
Open(title, options := "", show := "w500 h400 x200 y200 NA") {
    hwnd := Win(title, options, show)
    Fake.desk[hwnd] := Fake.ids[Fake.current + 1]
    return hwnd
}

Close(hwnd) => GuiFromHwnd(hwnd).Destroy()

; Lets the tiler work until nothing has changed for a while
Settle() {
    calm := 0
    Loop 50 {
        before := AllRects()
        Tidy()
        Sleep(30)
        calm := (AllRects() = before) ? calm + 1 : 0
    } until (calm >= 4)
}

AllRects() {
    text := ""
    for hwnd in Fake.desk {
        text .= At(hwnd) IsMaximized(hwnd)
    }
    return text
}

At(hwnd) => Show(VisibleRect(hwnd))

; Forgets everything, as a restart of the script does
Forget() {
    places.Clear()
    shares.Clear()
    layouts.Clear()
    waiting.Clear()
    visited.Clear()
}

; The tiles on the user's screens
FULL := "(0,0 2560x1440)"
LEFT := "(0,0 1280x1440)", RIGHT := "(1280,0 1280x1440)"
THIRD1 := "(0,0 853x1440)", THIRD2 := "(853,0 854x1440)", THIRD3 := "(1707,0 853x1440)"
TALL := "(2560,-255 1080x1920)"
TOP := "(2560,-255 1080x960)", BOTTOM := "(2560,705 1080x960)"
