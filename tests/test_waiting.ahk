; The tiler running by itself, with slow apps, real moves, and screens that go to sleep.
#Include harness.ahk

Fake.DefineProp("Reset", {Call: (this) => (this.actions := [], this.active := 0, this.works := false)})
Fake.Reset()    ; no desktop service: every window counts as being on this desktop
NEW_WINDOW_DELAY_MS := 150
Sys.DefineProp("IsBeingMoved", {Call: RealIsBeingMoved})
StartTiling()

Test("a slow app ends up in its tile, even if it goes back to the place it remembers a few times first", SlowApp)
Test("a real move in another program takes its window out of the grid, unless it is a very short one", RealMove)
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
    released := 0    ; where the window is when it is let go
    watch := CallbackCreate((hook, event, hwnd, object, *) => (object = 0 && hwnd = a) ? released := VisibleRect(a) : 0, "F", 7)
    hook := DllCall("SetWinEventHook", "UInt", 0xB, "UInt", 0xB, "Ptr", 0, "Ptr", watch, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    MoveRight(presses) {    ; Each press of the arrow key moves the window 11 px
        Loop 6 {    ; On an invisible desktop, they do not always move it
            released := 0, before := VisibleRect(a)
            PostMessage(0x112, 0xF010, 0,, a)    ; Alt+Space, Move
            Expect(Within(() => dragged != 0) < 9999, true, "the tiler hears that a move has begun")
            Sleep(50)
            Loop presses {
                DllCall("PostMessageW", "Ptr", a, "UInt", 0x100, "Ptr", 0x27, "Ptr", 0), Sleep(15)    ; right arrow
            }
            DllCall("PostMessageW", "Ptr", a, "UInt", 0x100, "Ptr", 0x0D, "Ptr", 0)                   ; Enter
            Within(() => released, 3000)
        } until (released && released.x != before.x)
        Expect(released && released.x - before.x, presses * 11, "px that the window has moved")
    }
    MoveRight(1)
    Expect(Within(() => At(a) = THIRD1) < 9999, true, "after a very short move it is back in its tile: " At(a))
    MoveRight(6)
    Expect(Within(() => At(b) = LEFT && At(c) = RIGHT) < 9999, true, "B and C share the space: " At(b) At(c))
    Expect(At(a), "(66,0 853x864)", "A stays where it was let go")
    DllCall("UnhookWinEvent", "Ptr", hook)
}

NotSnappedAnyMore() {
    Sys.DefineProp("IsSnapped", {Call: RealIsSnapped})
    a := AppWindow("A"), b := AppWindow("B")
    Within(() => At(a) = LEFT && At(b) = RIGHT)
    Critical("On")    ; The tiler is so quick that the test would not see it otherwise
    WinMove(300, 200, 600, 500, a), SendMessage(0xA3, 12, (202 << 16) | 500,, a)    ; a double-click on its top edge snaps it to the full height
    snapped := DllCall("IsWindowArranged", "Ptr", a)
    Critical("Off")
    Expect(snapped, 1, "it is snapped")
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
