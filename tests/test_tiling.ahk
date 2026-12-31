; One desktop: windows open, close, minimize, maximize, and always share their screen.
#Include harness.ahk

Test("windows fill the big screen, then the portrait screen", FillUp)
Test("closing the middle window lets the others spread out", CloseMiddle)
Test("minimizing lets the others spread out, restoring brings the window back to its place", MinimizeAndRestore)
Test("a window that goes to the tray and returns gets its place back", TrayAndBack)
Test("everything minimized and restored in another order ends up as it was", AllMinimizedAndBack)
Test("a returning window whose place is taken goes where there is room", OldPlaceTaken)
Test("a slow app gets its tile once it has a title", SlowTitle)
Test("a window that loses its title for a moment keeps its tile", LosesTitle)
Test("a window that Windows hides because its app hangs keeps its place", HangsAndHidden)
Test("an app that opens maximized gets a normal tile", OpensMaximized)
Test("a window you maximize stays maximized and keeps its place", MaximizeLater)
Test("closing a neighbor of a maximized window: restoring it fills the space", MaximizedNeighborCloses)
Test("a video in full screen leaves its neighbors alone and comes back", FullscreenAndBack)
Test("going in and out of full screen again and again does not use up the tiler's patience", FullscreenOften)
Test("an app that needs 1000 px gets it", WideApp)
Test("after a restart of the tiler, windows keep their places", Restart)
Test("a restart leaves a maximized window maximized", RestartMaximized)
Test("nothing moves when nothing has changed", NothingChanges)
Test("five windows opened at once get five tiles, in the order they opened", FiveAtOnce)
Test("a window that vanishes while it is being placed is no problem", VanishesMidway)
Test("a dialog takes no space", DialogTakesNoSpace)
Test("a game that Windows recognizes late leaves the grid, even in full screen", GameRecognizedLate)
Test("two windows that open at the same moment are placed in the order they opened", SameMoment)
Finish()

FillUp() {
    a := Open("A"), Settle()
    Expect(At(a), FULL, "one: A")
    b := Open("B"), Settle()
    Expect(At(a) At(b), LEFT RIGHT, "two: A, B")
    c := Open("C"), Settle()
    Expect(At(a) At(b) At(c), THIRD1 THIRD2 THIRD3, "three: A, B, C")
    d := Open("D"), Settle()
    Expect(At(d), TALL, "four: D")
    e := Open("E"), Settle()
    Expect(At(d) At(e), TOP BOTTOM, "five: D, E")
    Expect(At(a) At(b) At(c), THIRD1 THIRD2 THIRD3, "five: A, B, C")
}

CloseMiddle() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    Close(b), Settle()
    Expect(At(a) At(c), LEFT RIGHT)
}

MinimizeAndRestore() {
    a := Open("A"), b := Open("B"), Settle()
    WinMinimize(a), Settle()
    Expect(At(b), FULL, "B alone")
    WinRestore(a), Settle()
    Expect(At(a) At(b), LEFT RIGHT, "both")
}

TrayAndBack() {
    a := Open("A"), b := Open("B"), Settle()
    WinHide(a), Settle()
    Expect(At(b), FULL, "B alone")
    WinShow(a), Settle()
    Expect(At(a) At(b), LEFT RIGHT, "both")
}

AllMinimizedAndBack() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    for hwnd in [a, b, c] {
        WinMinimize(hwnd), Settle()
    }
    for hwnd in [c, a, b] {
        WinRestore(hwnd), Settle()
    }
    Expect(At(a) At(b) At(c), THIRD1 THIRD2 THIRD3)
}

OldPlaceTaken() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    WinMinimize(a), Settle()
    d := Open("D"), Settle()
    Expect(At(b) At(c) At(d), THIRD1 THIRD2 THIRD3, "D takes the space")
    WinRestore(a), Settle()
    Expect(At(a), TALL, "A")
}

SlowTitle() {
    a := Open("A"), b := Open(""), Settle()
    Expect(At(a), FULL, "A, while B is not ready")
    WinSetTitle("B", b), Settle()
    Expect(At(a) At(b), LEFT RIGHT, "once B is ready")
}

LosesTitle() {
    a := Open("A"), b := Open("B"), Settle()
    WinSetTitle("", a), Settle()
    Expect(At(a) At(b), LEFT RIGHT)
}

HangsAndHidden() {
    a := Open("A"), b := Open("B"), Settle()
    Fake.hung := a, WinHide(a), Settle()
    Expect(At(b), RIGHT, "while A hangs")
    Fake.hung := 0, Settle()
    Expect(At(b), FULL, "A really is hidden")
}

OpensMaximized() {
    a := Open("A"), Settle()
    b := Open("B"), WinMaximize(b)
    Expect(IsMaximized(b), 1, "it did open maximized")
    Settle()
    Expect(IsMaximized(b), 0, "maximized")
    Expect(At(a) At(b), LEFT RIGHT)
}

MaximizeLater() {
    a := Open("A"), b := Open("B"), Settle()
    WinMaximize(b), Settle()
    Expect(IsMaximized(b), 1, "still maximized")
    Expect(At(a), LEFT, "A has not moved")
    WinRestore(b), Settle()
    Expect(At(a) At(b), LEFT RIGHT, "restored")
}

MaximizedNeighborCloses() {
    a := Open("A"), b := Open("B"), Settle()
    WinMaximize(b), Settle()
    Close(a), Settle()
    Expect(IsMaximized(b), 1, "still maximized")
    WinRestore(b), Settle()
    Expect(At(b), FULL)
}

FullscreenAndBack() {
    a := Open("A"), b := Open("B"), Settle()
    WinSetStyle("-0xC40000", b), WinMove(0, 0, 2560, 1440, b), Settle()
    Expect(At(b), FULL, "B stays full screen")
    Expect(At(a), LEFT, "A has not moved")
    WinSetStyle("+0xC40000", b), WinMove(300, 300, 700, 500, b), Settle()
    Expect(At(a) At(b), LEFT RIGHT, "back")
}

FullscreenOften() {
    a := Open("A"), Settle()
    Loop 7 {
        WinSetStyle("-0xC40000", a), WinMove(0, 0, 2560, 1440, a), Fake.active := a, Settle()
        WinSetStyle("+0xC40000", a), WinMove(300, 300, 700, 500, a), Fake.active := 0, Settle()
    }
    Expect(At(a), FULL)
}

WideApp() {
    border := SysGet(32) + SysGet(92)    ; the limit below is for the inside of the window
    a := Open("A", "+MinSize" (1000 - 2 * border) "x300"), Settle()
    b := Open("B"), c := Open("C"), Settle()
    Expect(At(a) At(b) At(c), "(0,0 1000x1440)(1000,0 780x1440)(1780,0 780x1440)")
}

Restart() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), e := Open("E"), Settle()
    WinMoveTop(a), WinMoveTop(c), WinMoveTop(e)    ; which one is in front must not matter
    Forget(), Settle()
    Expect(At(a) At(b) At(c), THIRD1 THIRD2 THIRD3, "A, B, C")
    Expect(At(d) At(e), TOP BOTTOM, "D, E")
}

RestartMaximized() {
    a := Open("A"), b := Open("B"), Settle()
    WinMaximize(b), Forget(), Settle()
    Expect(IsMaximized(b), 1, "B still maximized")
    Expect(At(a), LEFT, "A")
}

NothingChanges() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    moved := 0
    watch := CallbackCreate((hook, event, hwnd, object, *) => (object = 0 && Fake.desk.Has(hwnd)) ? moved += 1 : 0, "F", 7)
    hook := DllCall("SetWinEventHook", "UInt", 0x800B, "UInt", 0x800B, "Ptr", 0, "Ptr", watch, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    Loop 10 {
        Tidy(), Sleep(15)
    }
    Expect(moved, 0, "moves while calm")
    WinMove(300, 300, 500, 500, a), Sleep(60)
    Expect(moved > 0, true, "the counter works")
    DllCall("UnhookWinEvent", "Ptr", hook)
}

FiveAtOnce() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), e := Open("E"), Settle()
    Expect(At(a) At(b) At(c), THIRD1 THIRD2 THIRD3, "A, B, C")
    Expect(At(d) At(e), TOP BOTTOM, "D, E")
}

VanishesMidway() {
    a := Open("A"), gone := Open("Gone"), b := Open("B")
    Close(gone)
    Arrange("one", GetScreens(), [b, gone, a])    ; the list was made just before it closed
    Settle()
    Expect(At(a) At(b), LEFT RIGHT)
}

DialogTakesNoSpace() {
    a := Open("A"), dialog := Open("Dialog", "-Resize"), Settle()
    Expect(At(a), FULL, "A")
    Expect(At(dialog) != FULL, true, "the dialog is left alone")
}

GameRecognizedLate() {
    a := Open("A"), Settle()
    Expect(IsInGrid(a, "one"), true, "before")
    WinSetStyle("-0xC40000", a), WinMove(0, 0, 2560, 1440, a)
    path := StrLower(A_AhkPath)
    knownGames[path] := true, verdicts.Clear(), Settle()
    Expect(IsInGrid(a, "one"), false, "after")
    knownGames.Delete(path), verdicts.Clear()
}

SameMoment() {
    Settle()    ; At its first look at a desktop, the tiler takes over what is there without waiting
    a := Open("A"), b := Open("B")
    slow := a
    AnswerSlowly(wParam, lParam, message, hwnd) {    ; During the first look, time passes after looking at B and before looking at A
        if (hwnd = slow && waiting.Has(b)) {
            slow := 0, DllCall("Sleep", "UInt", 3 * NEW_WINDOW_DELAY_MS)
        }
    }
    OnMessage(0xD, AnswerSlowly)    ; WM_GETTEXT, when the tiler asks for the title
    Tidy(), Tidy(), Settle()
    OnMessage(0xD, AnswerSlowly, 0)
    Expect(slow, 0, "the title was asked for")
    Expect(At(a) At(b), LEFT RIGHT)
}
