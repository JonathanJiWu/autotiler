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
    SetTimer(TidySoon, 0)    ; Nothing left over from this test may run during the next one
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
    try FileDelete(SHORTCUT_FILE)
    try FileDelete(SETTINGS_FILE)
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
    hwnd := WinWait(title " ahk_class AutoHotkeyGUI ahk_pid " pid,, 10)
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

; Stand-ins for AutoHotkey's own functions, so that the tiler's way of reading the monitors is tested too
MonitorGetCount() => monitors.Length
MonitorGet(n, &l, &t, &r, &b) {
    area := monitors[n].full, l := area.l, t := area.t, r := area.r, b := area.b
}
MonitorGetWorkArea(n, &l, &t, &r, &b) {
    area := monitors[n].work, l := area.l, t := area.t, r := area.r, b := area.b
}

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
    static recorded := ""      ; what Windows has written down as the current desktop, if that is out of date
    static fading := false     ; windows of the desktop you left stay visible for a while
    static actions := []       ; what the tiler did to the session
    static active := 0         ; the active window
    static input := false      ; has the user just pressed or moved something?
    static pointer := {x: 0, y: 0}
    static snapped := false    ; does Windows say the window is snapped to an edge?
    static hung := 0           ; a window whose app has stopped responding
    static moving := 0         ; the window that Windows is moving at this moment
    static bound := Map()      ; the app shortcuts that are switched on: keys -> what they do
    static listening := false  ; does the tiler take every key at the moment?
    static holding := false    ; is Ctrl, Alt, Shift or Win down?
    static whenStopped := 0    ; what happens at the very moment the keyboard is given back
    static installed := []     ; the apps in the Start menu: {name, run}
    static appIds := Map()     ; window -> id of its Store app
    static saidOn := ""        ; the screen of the last message

    static Reset() {
        this.ids := ["one"]
        this.current := 0
        this.desk := Map()
        this.works := true
        this.recorded := ""
        this.fading := false
        this.actions := []
        this.active := 0
        this.input := false
        this.snapped := false
        this.hung := 0
        this.moving := 0
        this.listening := false
        this.holding := false
        this.whenStopped := 0
        this.installed := []
        this.appIds := Map()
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
        if (this.fading) {
            return
        }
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
    CurrentId: (this) => Fake.recorded != "" ? Fake.recorded : Fake.ids[Fake.current + 1],
    Id: (this, index) => Fake.ids[index + 1],
    Of: (this, hwnd) => Fake.works && DllCall("IsWindowVisible", "Ptr", hwnd) ? Fake.IndexOf(hwnd) : -1,
    Move: (this, hwnd, index) => Fake.works && (Fake.desk[hwnd] := Fake.ids[index + 1], Fake.Cloak(), true),
    Go: (this, index) => Fake.works && (Fake.current := index, Fake.Cloak(), Fake.Do("go to desktop " index + 1)),
    Create: (this) => Fake.works && (Fake.ids.Push("new" Fake.ids.Length + 1), true)
})

; ---------------------------------------------------------------- running the tiler

SetWinDelay(0)
NEW_WINDOW_DELAY_MS := 20
SHORTCUT_FILE := A_Temp "\AutoTilerTest_shortcuts_" DllCall("GetCurrentProcessId") ".txt"
SETTINGS_FILE := A_Temp "\AutoTilerTest_settings_" DllCall("GetCurrentProcessId") ".ini"
DESKTOP_SETTLE_MS := 0
SCREENS_SETTLE_MS := 0

; Opens a window on the current desktop. The tiler must not look before the desktop is known, so no timer may come between.
Open(title, options := "", show := "w500 h400 x200 y200 NA") {
    Critical("On")
    hwnd := Win(title, options, show)
    static last := 0
    ; New windows come in front. Without focus, Windows does not always do that. Behind a window that is always on top, the
    ; other one would become like it, so that case is left out
    if (last && DllCall("IsWindow", "Ptr", last) && !((WinGetExStyle(hwnd) | WinGetExStyle(last)) & 0x8)) {
        DllCall("SetWindowPos", "Ptr", last, "Ptr", hwnd, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
    }
    last := hwnd
    Fake.desk[hwnd] := Fake.ids[Fake.current + 1]
    Critical("Off")
    return hwnd
}

Close(hwnd) => GuiFromHwnd(hwnd).Destroy()

; Lets the tiler work until nothing has changed for a while
Settle() {
    calm := 0
    Loop 80 {
        before := AllRects()
        Tidy()
        Sleep(15)
        calm := (AllRects() = before) ? calm + 1 : 0
    } until (calm >= 5)
}

AllRects() {
    text := ""
    for hwnd in Fake.desk {
        text .= At(hwnd) IsMaximized(hwnd)
    }
    return text
}

At(hwnd) => Show(VisibleRect(hwnd))

IsOnTop(hwnd) => (WinGetExStyle(hwnd) & 8) != 0

; Is a window in front of another one?
IsInFront(hwnd, other) {
    for each in WinGetList() {
        if (each = hwnd || each = other) {
            return each = hwnd
        }
    }
}

; The user goes on with this window, so it comes to the front
Use(hwnd) {
    Fake.active := hwnd
    WinMoveTop(hwnd)
    Settle()
}

; Forgets everything, as a restart of the script does
Forget() {
    places.Clear()
    shares.Clear()
    layouts.Clear()
    waiting.Clear()
    visited.Clear()
    landed.Clear()
    global serviceRetryAt := 0, paused := false, expected := 0, dragged := 0, dropped := 0, whenFull := "next desktop"
    global middleCloses := true, pressed := 0, lastClick := {at: 0, scrolling: 0}
}

; The tiles on the user's screens
FULL := "(0,0 2560x1440)"
LEFT := "(0,0 1280x1440)", RIGHT := "(1280,0 1280x1440)"
THIRD1 := "(0,0 853x1440)", THIRD2 := "(853,0 854x1440)", THIRD3 := "(1707,0 853x1440)"
TALL := "(2560,-255 1080x1920)"
TOP := "(2560,-255 1080x960)", BOTTOM := "(2560,705 1080x960)"

; With "divide": columns of the big screen cut in half, and three or four rows on the portrait screen
TOP1 := "(0,0 853x720)", LOW1 := "(0,720 853x720)"
TOP2 := "(853,0 854x720)", LOW2 := "(853,720 854x720)"
TOP3 := "(1707,0 853x720)", LOW3 := "(1707,720 853x720)"
ROW1 := "(2560,-255 1080x640)", ROW2 := "(2560,385 1080x640)", ROW3 := "(2560,1025 1080x640)"

; ---------------------------------------------------------------- what the user does

RealIsSnapped := Sys.GetOwnPropDesc("IsSnapped").Call
RealIsBeingMoved := Sys.GetOwnPropDesc("IsBeingMoved").Call

Replace(Sys, {
    Active: (this) => Fake.active,
    Cursor: (this, &x, &y) => (x := Fake.pointer.x, y := Fake.pointer.y),
    RecentInput: (this) => Fake.input,
    IsSnapped: (this, hwnd) => Fake.snapped,
    IsHung: (this, hwnd) => Fake.hung = hwnd,
    IsBeingMoved: (this, hwnd) => Fake.moving = hwnd
})

; Drags a window by its title bar and lets go with the pointer at a point. It is grabbed at this share of its width
Drag(hwnd, x, y, grabbed := 0.5) {
    rect := VisibleRect(hwnd)
    OnMoveSize(0xA, hwnd)
    WinMove(x - Integer(rect.w * grabbed), y - 10,,, hwnd)
    Fake.pointer := {x: x, y: y}
    OnMoveSize(0xB, hwnd)
    Settle()
}

; Drags a window to an edge of the screen or onto a snap layout, where Windows gives it this area. The pointer is not there yet
SnapTo(hwnd, x, y, w, h) {
    OnMoveSize(0xA, hwnd)
    WinMove(x, y, w, h, hwnd)
    Fake.pointer := {x: 700, y: 20}, Fake.snapped := true
    OnMoveSize(0xB, hwnd)
    Settle()
    Fake.snapped := false
}

; Sends a window to the other screen with Win+Shift+Arrow, where its middle comes to be at a point
SendTo(hwnd, x, y) {
    MoveByKeyboard(hwnd, x - 300, y - 100, 600, 200)
    Fake.active := 0, Fake.input := false
}

; Drags an edge of a window until the window covers the given area
Stretch(hwnd, x, y, w, h) {
    OnMoveSize(0xA, hwnd)
    WinMove(x, y, w, h, hwnd)
    Fake.pointer := {x: x + w, y: y + h // 2}
    OnMoveSize(0xB, hwnd)
    Settle()
}

; Presses the middle button at a point and lets it go there or somewhere else, the way AutoHotkey reports it
MiddleClick(x, y, toX := x, toY := y) {
    Fake.pointer := {x: x, y: y}
    LookUnderPointer(), OnMiddleDown()
    Fake.pointer := {x: toX, y: toY}
    OnMiddleUp()
}

; Moves the active window with a keyboard shortcut of Windows, such as Win+Shift+Right
MoveByKeyboard(hwnd, x, y, w, h, snapped := false) {
    Fake.active := hwnd
    Fake.input := true
    Fake.snapped := snapped
    WinMove(x, y, w, h, hwnd)
    Settle()
}

Replace(Sys, {Activate: (this, hwnd) => DllCall("IsWindow", "Ptr", hwnd) && Fake.Do("activate " WinGetTitle(hwnd))})
RealDraw := Notice.GetOwnPropDesc("Draw").Call
Replace(Notice, {Draw: (this, text, screen) => (Fake.saidOn := screen.key, Fake.Do("say " text))})
RealTrayUpdate := Tray.GetOwnPropDesc("Update").Call
Replace(Tray, {Update: (this) => 0})

; Everything the tiler did to the session so far, in order
Actions() {
    Sleep(150)    ; Activating a window waits for the desktop switch
    text := ""
    for action in Fake.actions {
        text .= (A_Index > 1 ? "; " : "") action
    }
    return text
}

; The user goes to another desktop
Visit(index) {
    Fake.current := index
    Fake.Cloak()
    Settle()
}

DeskOf(hwnd) => Fake.desk[hwnd]

; Five windows, A to E: as many as fit on one desktop
Five() {
    list := []
    for title in ["A", "B", "C", "D", "E"] {
        list.Push(Open(title))
        Settle()
    }
    return list
}

; A full-screen program in front, on the big screen
Game() {
    hwnd := Win("Game", "-Resize -Caption", "x0 y0 w2560 h1440 NA")
    Fake.active := hwnd
    return hwnd
}

RealInstalledApps := Sys.GetOwnPropDesc("InstalledApps").Call
RealListenToKeys := Sys.GetOwnPropDesc("ListenToKeys").Call

Replace(Sys, {
    Launch: (this, file, arguments := "") => Fake.Do("launch " file (arguments = "" ? "" : " with " arguments)),
    Bind: (this, keys, action) => Fake.bound[keys] := action,
    Unbind: (this, keys) => Fake.bound.Delete(keys),
    ListenToKeys: (this, down, up, ended) => (Fake.listening := true, {Stop: (*) => (Fake.listening := false, Fake.whenStopped ? Fake.whenStopped.Call() : 0)}),
    InstalledApps: (this) => Fake.installed.Clone(),
    IsHoldingKeys: (this) => Fake.holding,
    AppIdOf: (this, hwnd) => Fake.appIds.Get(hwnd, "")
})

; ---------------------------------------------------------------- the tiler running by itself

; Waits until a condition holds, and returns how many ms that took (9999 if it never did)
Within(condition, limit := 2000) {
    start := A_TickCount
    while (A_TickCount - start < limit) {
        if (condition()) {
            return A_TickCount - start
        }
        Sleep(10)
    }
    return 9999
}

; Counts how often the test windows really move or change size, by window
class Moves {
    static counts := Map(), last := Map(), hook := 0

    static Start(windows) {
        this.counts := Map(), this.last := Map()
        for hwnd in windows {
            this.counts[hwnd] := 0, this.last[hwnd] := OuterRect(hwnd)
        }
        if (!this.hook) {
            this.hook := DllCall("SetWinEventHook", "UInt", 0x800B, "UInt", 0x800B, "Ptr", 0
                , "Ptr", CallbackCreate(ObjBindMethod(this, "Seen"), "F", 7), "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
        }
    }

    static Seen(hook, event, hwnd, object, *) {
        if (object = 0 && this.counts.Has(hwnd) && (rect := OuterRect(hwnd)) != this.last[hwnd]) {
            this.last[hwnd] := rect, this.counts[hwnd] += 1
        }
    }

    static Most() {
        most := 0
        for hwnd, count in this.counts {
            most := Max(most, count)
        }
        return most
    }
}
