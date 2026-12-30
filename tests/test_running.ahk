; The tiler running by itself: real events, real timers, and windows of other programs.
#Include harness.ahk

Fake.DefineProp("Reset", {Call: (this) => (this.actions := [], this.active := 0, this.works := false)})
Fake.Reset()    ; no desktop service: every window counts as being on this desktop
NEW_WINDOW_DELAY_MS := 150
StartTiling()

Test("windows of other programs are tiled soon after they open, and spread out soon after one closes", RealEvents)
Test("minimizing and restoring is noticed soon", RealMinimize)
Test("an app that has stopped responding does not hold up the others", HungApp)
Test("while paused, one press of Ctrl+Win+R also brings back a floating window of another program", RetileOtherProgram)
Test("nothing moves while nothing happens, and looking costs little", Idle)
Test("an error is written down, shows no box, and tiling goes on", ErrorIsLogged)
Test("a message takes no focus, lets clicks through and goes away by itself", MessageBehaves)
Test("a new message replaces the old one and stays its full time", MessageReplaced)
Test("no message appears over a full-screen program", MessageInGame)
Test("there is an icon for tiling and another one for paused", Icons)
Test("the list of shortcuts names every key once", ShortcutList)
Finish()

RealEvents() {
    a := AppWindow("A")
    Expect(Within(() => At(a) = FULL) < 1000, true, "A fills the screen within a second")
    b := AppWindow("B")
    Expect(Within(() => At(a) = LEFT && At(b) = RIGHT) < 1000, true, "A and B share it within a second")
    WinClose(a)
    Expect(Within(() => At(b) = FULL) < 1000, true, "B spreads out within a second")
}

RealMinimize() {
    a := AppWindow("A"), b := AppWindow("B")
    Within(() => At(a) = LEFT && At(b) = RIGHT)
    WinMinimize(a)
    Expect(Within(() => At(b) = FULL) < 1000, true, "B spreads out")
    WinRestore(a)
    Expect(Within(() => At(a) = LEFT && At(b) = RIGHT) < 1000, true, "A is back")
}

HungApp() {
    hung := AppWindow("Hung",,, "hang")
    Sleep(500)
    Expect(DllCall("SendMessageTimeoutW", "Ptr", hung, "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt", 2, "UInt", 100, "Ptr*", 0), 0, "it answers")
    a := AppWindow("A")
    Expect(Within(() => At(a) = RIGHT) < 1000, true, "A gets its tile")
    b := AppWindow("B")
    Expect(Within(() => At(a) = THIRD2 && At(b) = THIRD3) < 1000, true, "A and B make room")
}

RetileOtherProgram() {
    a := AppWindow("A"), b := AppWindow("B")
    Within(() => At(a) = LEFT && At(b) = RIGHT)
    Fake.active := a, ToggleFloat()
    Within(() => At(b) = FULL), TogglePause()
    Retile()
    Expect(Within(() => At(a) = LEFT && At(b) = RIGHT) < 1000, true, At(a) At(b))
    TogglePause()
}

; How long this program has kept the processor busy so far, in ms. Unlike the clock, that does not depend on other programs.
ProcessorTime() {
    DllCall("GetProcessTimes", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "Int64*", 0, "Int64*", 0, "Int64*", &kernel := 0, "Int64*", &user := 0)
    return (kernel + user) / 10000
}

Idle() {
    windows := [AppWindow("A"), AppWindow("B"), AppWindow("C"), AppWindow("D")]
    Expect(Within(() => At(windows[4]) = TALL) < 3000, true, "all are tiled")
    Sleep(400)
    Moves.Start(windows)
    Sleep(2000)
    Expect(Moves.Most(), 0, "moves in 2 seconds")
    before := ProcessorTime()
    Loop 200 {
        Tidy()
    }
    look := (ProcessorTime() - before) / 200
    Expect(look < 2, true, Format("one look takes {:.2f} ms of processor time", look))
}

ErrorIsLogged() {
    log := A_ScriptDir "\AutoTiler-errors.log"
    try FileDelete(log)
    OnError(TimerError, 0), OnError(LogError)
    Fail() => MonitorGet(99)
    SetTimer(() => Fail(), -10), SetTimer(() => Fail(), -40)
    Sleep(200)
    OnError(LogError, 0), OnError(TimerError)
    text := FileExist(log) ? FileRead(log) : ""
    StrReplace(text, "`n",,, &lines)
    Expect(InStr(text, "MonitorGet") > 0, true, "it is in the log")
    Expect(lines, 1, "lines, although it happened twice")
    a := AppWindow("A")
    Expect(Within(() => At(a) = FULL) < 1000, true, "tiling goes on")
    try FileDelete(log)
}

FindMessage(text) => WinExist(text " ahk_class AutoHotkeyGUI ahk_pid " DllCall("GetCurrentProcessId"))

MessageBehaves() {
    RealDraw(Notice, "Hello", GetScreens()[1])
    hwnd := FindMessage("Hello")
    Expect(hwnd != 0, true, "it is there")
    Expect(Format("{:X}", WinGetExStyle(hwnd) & 0x80800A8), "80800A8", "no focus, layered, tool window, click-through, on top")
    Expect(CanTile(hwnd), false, "part of the grid")
    screen := GetScreens()[1], r := VisibleRect(hwnd)
    Expect(r.x > screen.x && r.y > screen.y && r.x + r.w < screen.x + screen.w && r.y + r.h < screen.y + screen.h, true, "on the screen")
    Expect(Within(() => !FindMessage("Hello"), 3000) < 2500, true, "it goes away")
}

MessageReplaced() {
    RealDraw(Notice, "First", GetScreens()[1]), Sleep(1000), RealDraw(Notice, "Second", GetScreens()[1])
    Expect(FindMessage("First"), 0, "the first one")
    Sleep(1000)
    Expect(FindMessage("Second") != 0, true, "the second one after a second")
    Within(() => !FindMessage("Second"), 3000)
}

MessageInGame() {
    Game()
    Notice.Show("Hello")
    Expect(Actions(), "")
    Fake.active := 0
    Notice.Show("Hello")
    Expect(Actions(), "", "after you clicked on something else")
    Fake.pointer := {x: 3000, y: 500}
    Notice.Show("Hello")
    Expect(Actions(), "say Hello", "with the pointer on the other screen")
    Fake.pointer := {x: 0, y: 0}
}

Icons() {
    normal := DrawIcon(false), paused := DrawIcon(true)
    Expect(normal && paused && normal != paused, true)
    for icon in [normal, paused] {
        info := Buffer(32, 0)
        Expect(DllCall("GetIconInfo", "Ptr", icon, "Ptr", info), 1, "a real icon")
        DllCall("DestroyIcon", "Ptr", icon)
    }
}

ShortcutList() {
    list := ShortcutText()
    for label in ["Ctrl+Win+P", "Ctrl+Win+R", "Ctrl+Win+T", "Win+F1 to Win+F9", "Win+Enter", "Win+B", "Win+C", "Win+Shift+Left"] {
        StrReplace(list, label,,, &times)
        Expect(times, 1, label)
    }
}
