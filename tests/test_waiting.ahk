; The tiler running by itself, with slow apps, real moves, and screens that go to sleep.
#Include harness.ahk

Fake.DefineProp("Reset", {Call: (this) => (this.actions := [], this.active := 0, this.works := false)})
Fake.Reset()    ; no desktop service: every window counts as being on this desktop
NEW_WINDOW_DELAY_MS := 150
StartTiling()

Test("a slow app ends up in its tile, even if it goes back to the place it remembers a few times first", SlowApp)
Test("a real move in another program is followed", RealMove)
Test("in its tile, a window no longer counts as snapped, so the next Win+Arrow works at once", NotSnappedAnyMore)
Test("windows of a screen that goes to sleep stay in sight, and return when it wakes", ScreenSleeps)
Test("the same when Windows minimizes them meanwhile", ScreenSleepsMinimized)
Finish()

SlowApp() {
    a := AppWindow("A")
    Within(() => At(a) = FULL)
    slow := AppWindow("Slow",,, 1500)
    Expect(Within(() => At(slow) = "(300,250 700x500)", 4000) < 9999, true, "it does go back to its own place")
    Sleep(1000)
    Expect(Within(() => At(a) = LEFT && At(slow) = RIGHT, 2000) < 9999, true, At(a) At(slow))
}

RealMove() {
    a := AppWindow("A"), b := AppWindow("B"), c := AppWindow("C")
    Within(() => At(a) = THIRD1 && At(c) = THIRD3, 3000), Sleep(300)
    Fake.pointer := {x: 2200, y: 700}
    PostMessage(0x112, 0xF010, 0,, a)    ; Alt+Space, Move
    Expect(Within(() => dragged != 0) < 9999, true, "the tiler hears that a move has begun")
    Sleep(50)
    DllCall("PostMessageW", "Ptr", a, "UInt", 0x100, "Ptr", 0x27, "Ptr", 0), Sleep(50)    ; right arrow
    DllCall("PostMessageW", "Ptr", a, "UInt", 0x100, "Ptr", 0x0D, "Ptr", 0)               ; Enter
    Expect(Within(() => At(c) = THIRD1 && At(a) = THIRD3) < 9999, true, At(a) At(b) At(c))
    Fake.pointer := {x: 0, y: 0}
}

NotSnappedAnyMore() {
    Sys.DefineProp("IsSnapped", {Call: RealIsSnapped})
    a := AppWindow("A"), b := AppWindow("B")
    Within(() => At(a) = LEFT && At(b) = RIGHT)
    WinMove(300, 200, 600, 500, a), PostMessage(0xA3, 12, (202 << 16) | 500,, a)    ; a double-click on its top edge snaps it to the full height
    Expect(Within(() => DllCall("IsWindowArranged", "Ptr", a), 1000) < 9999, true, "it is snapped")
    Expect(Within(() => At(a) = LEFT && !DllCall("IsWindowArranged", "Ptr", a)) < 9999, true, At(a) " snapped: " DllCall("IsWindowArranged", "Ptr", a))
    Sys.DefineProp("IsSnapped", {Call: (this, hwnd) => Fake.snapped})
}

ScreenSleeps() {
    global monitors, SCREENS_SETTLE_MS := 800
    Fake.works := true
    w := Five()
    Within(() => At(w[4]) = TOP && At(w[5]) = BOTTOM), Sleep(400)
    monitors := [BIG_MONITOR]
    WinMove(300, 300, 700, 600, w[4]), WinMove(400, 400, 700, 600, w[5])    ; Windows moves them to the screen that is left
    Sleep(1500)
    Expect(At(w[4]) At(w[5]), "(300,300 700x600)(400,400 700x600)", "while it sleeps")
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR]
    Expect(Within(() => At(w[4]) = TOP && At(w[5]) = BOTTOM, 3000) < 9999, true, At(w[4]) At(w[5]))
    SCREENS_SETTLE_MS := 0
}

ScreenSleepsMinimized() {
    global monitors, SCREENS_SETTLE_MS := 800
    Fake.works := true
    w := Five()
    Within(() => At(w[4]) = TOP && At(w[5]) = BOTTOM), Sleep(400)
    monitors := [BIG_MONITOR]
    WinMinimize(w[4]), WinMinimize(w[5]), Sleep(1500)
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR]
    WinRestore(w[4]), WinRestore(w[5])
    Expect(Within(() => At(w[4]) = TOP && At(w[5]) = BOTTOM, 3000) < 9999, true, At(w[4]) DeskOf(w[4]) " " At(w[5]) DeskOf(w[5]))
    SCREENS_SETTLE_MS := 0
}
