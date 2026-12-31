; The user moves and resizes windows by hand, apps move themselves, and screens come and go.
#Include harness.ahk

Test("dropping a window on another one swaps them", DropSwaps)
Test("dropping a window on its own tile puts it back", DropOnItself)
Test("dropping a window on the empty portrait screen fills that screen", JoinEmptyScreen)
Test("dropped on the upper half of the portrait screen, it goes on top", JoinAbove)
Test("dropped on the lower half of the portrait screen, it goes below", JoinBelow)
Test("dropping a window on a full screen swaps it with the one under the pointer", FullScreenSwaps)
Test("a maximized window dragged to the other screen joins that screen", DragMaximized)
Test("a window dropped on a snap layout goes where Windows has put it", DropOnSnapLayout)
Test("a tab torn off onto the portrait screen stays there", TearOffTab)
Test("Win+Right swaps with the last window", SnapRight)
Test("snapping again and again does not use up the tiler's patience", SnapOften)
Test("Win+Left on the portrait screen goes to the top, Win+Right to the bottom", SnapOnPortrait)
Test("Win+Shift+Right moves the window to the other screen", OtherScreenByKeyboard)
Test("a maximized window taken to the other screen takes its place along", MaximizedToOtherScreen)
Test("a maximized window that Windows moves when a screen goes away keeps its place", MaximizedScreenAway)
Test("a window that jumps to the other screen by itself is put back", NotTheUser)
Test("a background window that moves while you type is put back", NotTheActiveWindow)
Test("dragging the edge between two windows resizes both", ResizeRightEdge)
Test("dragging a window's left edge works as well", ResizeLeftEdge)
Test("a hand-made split is reset when a window joins", ResizeThenJoin)
Test("a window that is off by one pixel is put right", OnePixel)
Test("nobody is squeezed away by a resize", ResizeTooFar)
Test("an app that moves itself back at once is left alone after a few tries", () => Insists(30))
Test("an app that moves itself back a little later is left alone too", () => Insists(110))
Test("an app that goes back to its place every now and then is not corrected forever", InsistsSlowly)
Test("windows of a screen that is switched off return when it comes back", ScreenAway)
Test("a game that changes the resolution does not shuffle the windows behind it", GameResolution)
Test("a drop counts even if the tiler looks just before Windows reports it", LookBeforeReport)
Test("a drag that has only just begun is not taken for finished", LookAtTheStart)
Test("a window that closes while you drag it does not stop the tiler", ClosedWhileDragging)
Test("nothing moves while you are dragging", CalmWhileDragging)
Test("a drag is noticed whatever Windows leaves in the unused half of its numbers", UnusedHalf)
Finish()

DropSwaps() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    Drag(a, 2200, 700)
    Expect(At(c) At(b) At(a), THIRD1 THIRD2 THIRD3)
}

DropOnItself() {
    a := Open("A"), b := Open("B"), Settle()
    Loop 8 {
        Drag(a, 500, 100 * A_Index)
    }
    Expect(At(a) At(b), LEFT RIGHT)
}

JoinEmptyScreen() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    Drag(a, 3000, 500)
    Expect(At(a), TALL, "A")
    Expect(At(b) At(c), LEFT RIGHT, "B, C spread out")
}

JoinAbove() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), Settle()
    Drag(a, 3000, 100)
    Expect(At(a) At(d), TOP BOTTOM)
}

JoinBelow() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), Settle()
    Drag(a, 3000, 1500)
    Expect(At(d) At(a), TOP BOTTOM)
}

FullScreenSwaps() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), e := Open("E"), Settle()
    Drag(a, 3000, 1500)
    Expect(At(d) At(a), TOP BOTTOM, "portrait screen: D, A")
    Expect(At(e) At(b) At(c), THIRD1 THIRD2 THIRD3, "big screen: E, B, C")
}

DragMaximized() {
    a := Open("A"), b := Open("B"), Settle()
    WinMaximize(a), Settle()
    OnMoveSize(0xA, a)
    WinRestore(a), WinMove(2700, 300, 600, 500, a)
    Fake.pointer := {x: 3000, y: 310}
    OnMoveSize(0xB, a), Settle()
    Expect(At(a) At(b), TALL FULL)
}

DropOnSnapLayout() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    OnMoveSize(0xA, a)
    WinMove(1280, 0, 1280, 1440, a)
    Fake.pointer := {x: 700, y: 20}, Fake.snapped := true    ; the pointer is still on the menu of layouts at the top
    OnMoveSize(0xB, a), Settle()
    Expect(At(c) At(b) At(a), THIRD1 THIRD2 THIRD3)
}

TearOffTab() {
    a := Open("A"), Settle()
    b := Open("B", "", "x2700 y300 w600 h500 NA")
    OnMoveSize(0xA, b), Fake.pointer := {x: 2900, y: 320}, OnMoveSize(0xB, b), Settle()
    Expect(At(a) At(b), FULL TALL)
}

SnapRight() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    MoveByKeyboard(a, 1280, 0, 1280, 1440, true)
    Expect(At(c) At(b) At(a), THIRD1 THIRD2 THIRD3)
}

SnapOften() {
    a := Open("A"), Settle()
    Loop 7 {
        MoveByKeyboard(a, 1280, 0, 1280, 1440, true)
    }
    Expect(At(a), FULL)
}

SnapOnPortrait() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), e := Open("E"), Settle()
    MoveByKeyboard(e, 2560, -255, 540, 1920, true)
    Expect(At(e) At(d), TOP BOTTOM, "Win+Left on the bottom window")
    MoveByKeyboard(e, 2560, -255, 540, 1920, true)
    Expect(At(e) At(d), TOP BOTTOM, "Win+Left on the top window")
    MoveByKeyboard(e, 3100, -255, 540, 1920, true)
    Expect(At(d) At(e), TOP BOTTOM, "Win+Right on the top window")
}

OtherScreenByKeyboard() {
    a := Open("A"), b := Open("B"), Settle()
    MoveByKeyboard(a, 2700, 100, 600, 500)
    Expect(At(a) At(b), TALL FULL)
}

; Maximizes a window on the portrait screen in one go, as Windows does it
MaximizeOnPortrait(hwnd) {
    Critical("On")
    WinRestore(hwnd), WinMove(2700, 100, 600, 500, hwnd), WinMaximize(hwnd)
    Critical("Off")
}

MaximizedToOtherScreen() {
    a := Open("A"), b := Open("B"), Settle()
    WinMaximize(a), Settle()
    Fake.active := a, Fake.input := true, MaximizeOnPortrait(a), Settle()
    Expect(IsMaximized(a) At(b), "1" FULL, "A is still maximized, B spreads out")
    WinRestore(a), Settle()
    Expect(At(a), TALL, "A once it is restored")
}

MaximizedScreenAway() {
    global monitors
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 3000, 500), WinMaximize(a), Settle()
    monitors := [BIG_MONITOR]
    Critical("On"), WinRestore(a), WinMove(300, 300, 700, 600, a), WinMaximize(a), Critical("Off")
    Fake.active := a, Fake.input := true, Settle()
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR], Settle(), WinRestore(a), Settle()
    Expect(At(a) At(b), TALL FULL)
}

NotTheUser() {
    a := Open("A"), b := Open("B"), Settle()
    Fake.active := a
    WinMove(2700, 100, 600, 500, a), Settle()
    Expect(At(a) At(b), LEFT RIGHT)
}

NotTheActiveWindow() {
    a := Open("A"), b := Open("B"), Settle()
    Fake.active := b, Fake.input := true
    WinMove(2700, 100, 600, 500, a), Settle()
    Expect(At(a) At(b), LEFT RIGHT)
}

ResizeRightEdge() {
    a := Open("A"), b := Open("B"), Settle()
    Stretch(a, 0, 0, 1600, 1440)
    Expect(At(a) At(b), "(0,0 1600x1440)(1600,0 960x1440)")
}

ResizeLeftEdge() {
    a := Open("A"), b := Open("B"), Settle()
    Stretch(b, 1000, 0, 1560, 1440)
    Expect(At(a) At(b), "(0,0 1000x1440)(1000,0 1560x1440)")
}

ResizeThenJoin() {
    a := Open("A"), b := Open("B"), Settle()
    Stretch(a, 0, 0, 1600, 1440)
    c := Open("C"), Settle()
    Expect(At(a) At(b) At(c), THIRD1 THIRD2 THIRD3)
}

OnePixel() {
    a := Open("A"), b := Open("B"), Settle()
    WinMove(0, 0, 1281, 1440, a), Settle()
    Expect(At(a) At(b), LEFT RIGHT)
}

ResizeTooFar() {
    a := Open("A"), b := Open("B", "+MinSize" (400 - 2 * (SysGet(32) + SysGet(92))) "x200"), Settle()
    Stretch(a, 0, 0, 2550, 1440)
    Expect(At(a) At(b), "(0,0 2160x1440)(2160,0 400x1440)")
}

Insists(pause) {
    a := Open("A"), b := Open("B"), Settle()
    back := 0
    MoveBack() {
        if (!IsSame(VisibleRect(a), {x: 700, y: 300, w: 500, h: 400})) {
            back += 1
            WinMove(700, 300, 500, 400, a)
        }
    }
    SetTimer(MoveBack, pause)
    Loop 100 {
        Tidy(), Sleep(15)
    }
    SetTimer(MoveBack, 0)
    Expect(back >= 2 && back <= 6, true, "it had to move itself back " back " times")
    Expect(At(b), RIGHT, "its neighbor stays put")
}

InsistsSlowly() {
    global INSIST_MS := 600
    a := Open("A"), b := Open("B"), Settle()
    back := 0
    SetTimer(MoveBack, 200)
    Loop 200 {
        Tidy(), Sleep(15)
    }
    SetTimer(MoveBack, 0)
    INSIST_MS := 10000
    Expect(back <= 6, true, "it had to move itself back " back " times in 3 seconds")
    MoveBack() {
        if (!IsSame(VisibleRect(a), {x: 700, y: 300, w: 500, h: 400})) {
            back += 1
            WinMove(700, 300, 500, 400, a)
        }
    }
}

ScreenAway() {
    global monitors
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), e := Open("E"), Settle()
    monitors := [BIG_MONITOR]
    WinMove(300, 300, 700, 600, d), WinMove(400, 400, 700, 600, e)    ; Windows moves them to the screen that is left
    Fake.active := d, Fake.input := true, Settle()
    Expect(At(d) At(e), "(300,300 700x600)(400,400 700x600)", "left alone meanwhile")
    Expect(At(a) At(b) At(c), THIRD1 THIRD2 THIRD3, "the others keep their tiles")
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR], Settle()
    Expect(At(d) At(e), TOP BOTTOM, "back again")
}

GameResolution() {
    global monitors
    a := Open("A"), b := Open("B"), Settle()
    game := Win("Game", "-Resize -Caption", "x0 y0 w2560 h1440 NA"), Fake.active := game, Settle()
    small := {l: 0, t: 0, r: 1920, b: 1080}
    monitors := [{full: small, work: small}, PORTRAIT_MONITOR], WinMove(0, 0, 1920, 1080, game), Settle()
    Expect(At(a) At(b), LEFT RIGHT, "while the game runs")
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR], Close(game), Fake.active := 0, Settle()
    Expect(At(a) At(b), LEFT RIGHT, "afterwards")
}

LookBeforeReport() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    Fake.moving := a, OnMoveSize(0xA, a), Tidy()
    WinMove(1800, 300,,, a), Fake.pointer := {x: 2200, y: 310}
    Fake.moving := 0, Tidy()       ; you have let go, and the tiler looks
    OnMoveSize(0xB, a), Settle()   ; only now does the report arrive
    Expect(At(c) At(b) At(a), THIRD1 THIRD2 THIRD3)
}

LookAtTheStart() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    OnMoveSize(0xA, a), Tidy()     ; reported, but Windows does not call it moving yet
    Fake.moving := a, WinMove(1800, 300,,, a), Tidy()
    Expect(At(a), "(1800,300 853x1440)", "left alone while it is dragged")
    Fake.pointer := {x: 2200, y: 310}, Fake.moving := 0
    OnMoveSize(0xB, a), Settle()
    Expect(At(c) At(b) At(a), THIRD1 THIRD2 THIRD3)
}

ClosedWhileDragging() {
    a := Open("A"), b := Open("B"), Settle()
    OnMoveSize(0xA, a), Close(a), Settle()
    Expect(At(b), FULL)
}

CalmWhileDragging() {
    Sys.DefineProp("IsBeingMoved", {Call: RealIsBeingMoved})    ; a real move this time
    a := AppWindow("A"), Fake.desk[a] := "one", b := Open("B"), Settle()
    before := At(b)
    PostMessage(0x112, 0xF010, 0,, a), Sleep(100)    ; Alt+Space, Move: a real move, in another program
    OnMoveSize(0xA, a)
    c := Open("C"), Settle()
    Expect(At(b), before, "B while A is being moved")
    PostMessage(0x1F, 0, 0,, a), Sleep(100)          ; done
    OnMoveSize(0xB, a), Settle()
    Expect(At(b) != before, true, "B makes room afterwards")
    Sys.DefineProp("IsBeingMoved", {Call: (this, hwnd) => Fake.moving = hwnd})
}

UnusedHalf() {
    a := Open("A"), b := Open("B")
    Settle()
    Fake.moving := a
    OnWindowEvent(0, 0xA, a, 0, 7 << 32, 0, 0)    ; The part of the window is 0. Windows writes only the lower 32 bits of it
    Expect(dragged != 0, true, "the start of a drag is noticed")
    WinMove(700, 300,,, a), Fake.pointer := {x: 1900, y: 700}, Fake.moving := 0
    OnWindowEvent(0, (5 << 32) | 0xB, a, 3 << 32, 7 << 32, 0, 0)
    Expect(dragged, 0, "its end as well")
    Settle()
    Expect(At(a) At(b), RIGHT LEFT)
    OnWindowEvent(0, 0xA, a, 0, 1, 0, 0)
    Expect(dragged, 0, "a part of the window does not count")
}
