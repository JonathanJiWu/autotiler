; The shortcuts that change the grid.
#Include harness.ahk

Test("re-tiling again and again changes nothing", RetileTwice)
Test("re-tiling evens out a hand-made split", RetileEvensOut)
Test("re-tiling brings back maximized and floating windows, in their old order", RetileGathers)
Test("re-tiling gives an app that insisted on its place another chance", RetileInsisting)
Test("re-tiling seven windows: five stay, two go to the next desktop, and so do not you", RetileSeven)
Test("re-tiling works while paused, also on a desktop you have only just come to", RetilePausedElsewhere)
Test("re-tiling with one screen away uses the screen that is left", RetileOneScreen)
Test("floating takes a window out of the grid and keeps it on top", FloatOut)
Test("floating again puts it back where it was", FloatAndBack)
Test("a floating window stays out after a restart, until you put it back", FloatSurvivesRestart)
Test("stopping the tiler takes floating windows off the top, a reload does not", FloatEndsWithTiler)
Test("an always-on-top window joins the grid when you ask for it", TileTopmost)
Test("a window that cannot be resized stays out, and you are told", FloatDialog)
Test("nothing moves while paused", NothingWhilePaused)
Test("resuming takes the windows in the order they are in now", ResumeInOrder)
Finish()

IsOnTop(hwnd) => (WinGetExStyle(hwnd) & 8) != 0

RetileTwice() {
    w := Five()
    WinMoveTop(w[2]), WinMoveTop(w[4])
    Loop 3 {
        Retile(), Settle()
        Expect(At(w[1]) At(w[2]) At(w[3]) At(w[4]) At(w[5]), THIRD1 THIRD2 THIRD3 TOP BOTTOM, "press " A_Index)
    }
}

RetileEvensOut() {
    a := Open("A"), b := Open("B"), Settle()
    Stretch(a, 0, 0, 1600, 1440)
    Retile(), Settle()
    Expect(At(a) At(b), LEFT RIGHT)
}

RetileGathers() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    WinMaximize(a), Settle()
    Fake.active := b, ToggleFloat(), Settle()
    Retile(), Settle()
    Expect(IsMaximized(a), 0, "A maximized")
    Expect(IsOnTop(b), false, "B on top")
    Expect(At(a) At(b) At(c), THIRD1 THIRD2 THIRD3)
}

RetileInsisting() {
    a := Open("A"), b := Open("B"), Settle()
    places[a].sent := 9
    WinMove(700, 300, 500, 400, a), Settle()
    Expect(At(a), "(700,300 500x400)", "left alone before")
    Retile(), Settle()
    Expect(At(a) At(b), LEFT RIGHT)
}

RetileSeven() {
    w := Five()
    TogglePause()    ; otherwise the extra ones would have gone already
    w.Push(Open("F")), w.Push(Open("G"))
    Fake.active := w[7], Fake.actions := []
    Retile(), Settle()
    Expect(At(w[1]) At(w[2]) At(w[3]) At(w[4]) At(w[5]), THIRD1 THIRD2 THIRD3 TOP BOTTOM, "five")
    Expect(DeskOf(w[6]) At(w[6]) " " DeskOf(w[7]) At(w[7]), "new2" LEFT " new2" RIGHT, "two")
    Expect(Fake.current, 0, "you are on desktop number")
}

RetilePausedElsewhere() {
    global DESKTOP_SETTLE_MS := 300
    Fake.ids.Push("two")
    a := Open("A"), Tidy(), Sleep(350), Settle()
    TogglePause()
    Visit(1)
    b := Open("B"), Retile(), Sleep(50)
    Expect(At(b), FULL)
    DESKTOP_SETTLE_MS := 0
}

RetileOneScreen() {
    global monitors := [BIG_MONITOR]
    a := Open("A"), Settle()
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR], Settle()
    Drag(a, 3000, 500)
    monitors := [BIG_MONITOR], WinMove(300, 300, 600, 600, a), Settle()
    Expect(At(a), "(300,300 600x600)", "left alone before")
    Retile(), Settle()
    Expect(At(a), FULL)
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR]
}

FloatOut() {
    a := Open("A"), b := Open("B"), Settle()
    Fake.active := a, ToggleFloat(), Settle()
    Expect(At(b), FULL, "B")
    Expect(IsOnTop(a), true, "A on top")
    Expect(At(a), "(640,288 1280x864)", "A, at most 60% of the screen, in the middle")
}

FloatAndBack() {
    a := Open("A"), b := Open("B"), Settle()
    Fake.active := a, ToggleFloat(), Settle(), ToggleFloat(), Settle()
    Expect(IsOnTop(a), false, "A on top")
    Expect(At(a) At(b), LEFT RIGHT)
}

FloatSurvivesRestart() {
    a := Open("A"), b := Open("B"), Settle()
    Fake.active := a, ToggleFloat(), Settle()
    Forget(), Settle()
    Expect(At(b), FULL, "B after the restart")
    ToggleFloat(), Settle()
    Expect(IsOnTop(a), false, "A on top")
    Expect(At(b) At(a), LEFT RIGHT, "A is back")
}

FloatEndsWithTiler() {
    a := Open("A"), b := Open("B"), Settle()
    Fake.active := a, ToggleFloat(), Settle()
    ReleaseFloating("Reload")
    Expect(IsOnTop(a), true, "after a reload")
    ReleaseFloating("Menu")
    Expect(IsOnTop(a), false, "after an exit")
}

TileTopmost() {
    a := Open("A"), b := Open("B", "+AlwaysOnTop"), Settle()
    Expect(At(a), FULL, "before")
    Fake.active := b, ToggleFloat(), Settle()
    Expect(At(a) At(b), LEFT RIGHT)
}

FloatDialog() {
    a := Open("A"), dialog := Open("Dialog", "-Resize"), Settle()
    before := OuterRect(dialog)
    Fake.active := dialog, ToggleFloat(), Settle()
    Expect(OuterRect(dialog), before)
    Expect(Actions(), "say This window stays out of the grid")
}

NothingWhilePaused() {
    a := Open("A"), Settle()
    TogglePause()
    b := Open("B"), before := At(b), Settle()
    Expect(At(a) At(b), FULL before)
    Expect(Actions(), "say Tiling is paused")
}

ResumeInOrder() {
    a := Open("A"), b := Open("B"), Settle()
    TogglePause()
    WinMove(1500, 100, 800, 800, a), WinMove(100, 100, 800, 800, b)
    c := Open("C", "", "x3000 y300 w400 h400 NA")
    TogglePause(), Settle()
    Expect(At(b) At(a) At(c), LEFT RIGHT TALL)
}
