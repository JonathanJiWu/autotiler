; A window that you drag by its title bar leaves the grid and floats where you drop it. Only that one: the others stay tiled.
#Include harness.ahk

Test("a window you drag stays where you drop it, in front, and the others share its space", StaysWhereDropped)
Test("only that window floats: others come and go in the grid as always", OnlyThatOne)
Test("a floating window can be dragged again, and stays to the pixel", DraggedAgain)
Test("a shaky click on a title bar leaves the window in the grid", ShakyClick)
Test("a window that fills the screen gets smaller, and the pointer keeps its place on the title bar", FromFullSize)
Test("a window that is small enough keeps its size", SmallEnough)
Test("dropped on the other screen, it floats there, in a size that suits that screen", OnOtherScreen)
Test("a maximized window floats too when you drag it away", FromMaximized)
Test("so does a maximized window that has found no tile, and you stay on this desktop", FromMaximizedWithoutTile)
Test("what you see of a window clipped by Frameless is what stays in place", FramelessStays)
Test("a floating window that Windows snaps goes on floating", SnappedWhileFloating)
Test("a window that is never tiled is only moved: a dialog, or one pinned to all desktops", NeverTiled)
Test("Ctrl+Win+T puts it back in the grid, where it was", BackWhereItWas)
Test("on the other screen, it joins the windows there instead", BackOnOtherScreen)
Test("the same after a restart of the tiler", BackAfterRestart)
Test("if that screen is full, it goes where there is room", BackToFullScreen)
Test("on another desktop, it joins the screen it is on over there", BackOnOtherDesktop)
Test("once it is back, it is a window like any other", BackForGood)
Test("Ctrl+Win+R puts all of them back, each on the screen it is on", RetileBringsBack)
Test("one that is minimized meanwhile finds its old place again", RetileMinimized)
Test("a full-screen program covers it, and afterwards it is in front again", BehindFullscreen)
Test("you can use it in front of a full-screen program, until you go back to that", UsedOverFullscreen)
Test("a window dragged in front of a full-screen program stays there until you go back to that", DraggedOverFullscreen)
Test("a full-screen program on the other screen changes nothing", FullscreenElsewhere)
Test("several of them keep their order behind a full-screen program and afterwards", KeepTheirOrder)
Test("the one with Windows' text input helpers comes back in front as well", WithHelpers)
Test("the same while another window is minimized", WithHelpersAndMinimized)
Test("its dialogs stay in front of it, before, behind and after a full-screen program", DialogInFront)
Test("an app that does not answer does not hold up the tiler while its window floats", BusyApp)
Test("while it is maximized, other windows can come in front of it", MaximizedFloat)
Test("the same while it is in full screen itself", FullscreenFloat)
Finish()

StaysWhereDropped() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    Drag(a, 1500, 400)
    Expect(At(a), "(1074,390 853x864)", "A: at the same place, but not taller than 60% of the screen")
    Expect(IsOnTop(a), true, "A on top")
    Expect(At(b) At(c), LEFT RIGHT, "B and C")
}

OnlyThatOne() {
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 1500, 400)
    dropped := At(a)
    c := Open("C"), d := Open("D"), Settle()
    Expect(At(b) At(c) At(d), THIRD1 THIRD2 THIRD3, "B, C and D")
    Expect(IsOnTop(b) IsOnTop(c) IsOnTop(d), "000", "B, C and D on top")
    Close(b), Settle()
    Expect(At(c) At(d), LEFT RIGHT, "C and D without B")
    Expect(At(a), dropped, "A all the while")
}

DraggedAgain() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    Drag(a, 1500, 400), Drag(a, 800, 200)
    Expect(At(a), "(374,190 853x864)", "after the second time")
    Drag(a, 803, 202)
    Expect(At(a), "(377,192 853x864)", "after a few pixels more")
    Expect(At(b) At(c), LEFT RIGHT, "B and C")
}

ShakyClick() {
    a := Open("A"), b := Open("B"), Settle()
    Loop 8 {
        Drag(a, 640 + 20, 10 + 12)
    }
    Expect(At(a) At(b) IsOnTop(a), LEFT RIGHT "0", "after 20 px, again and again")
    Drag(a, 640, 10 + 45)
    Expect(At(a) At(b) IsOnTop(a), "(0,45 1280x864)" FULL "1", "after 45 px")
}

FromFullSize() {
    a := Open("A"), Settle()
    Drag(a, 1000, 300, 0.25)
    Expect(At(a), "(616,290 1536x864)", "grabbed at a quarter of its width")
    Fake.active := a, ToggleFloat(), Settle()
    Drag(a, 2400, 300, 0.9)
    Expect(At(a), "(1018,290 1536x864)", "grabbed far to the right")
}

SmallEnough() {
    global whenFull := "divide"
    w := []
    Loop 7 {
        w.Push(Open(Chr(64 + A_Index))), Settle()
    }
    Expect(At(w[3]) At(w[7]), TOP3 LOW3, "before")
    Drag(w[3], 1000, 300)
    Expect(At(w[3]), "(574,290 853x720)", "C")
    Expect(At(w[7]), THIRD3, "G gets the whole column")
}

OnOtherScreen() {
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 3000, 500)
    Expect(At(a), "(2676,490 648x1152)", "A")
    Expect(At(b), FULL, "B")
    Drag(b, 2700, 300, 0.9)
    Expect(At(b), "(2117,290 648x1152)", "B, which is on that screen only with the pointer")
}

FromMaximized() {
    a := Open("A"), b := Open("B"), Settle()
    WinMaximize(a), Settle()
    DragMaximized(a)
    Expect(At(a) At(b), "(700,300 600x500)" FULL)
}

; Windows returns a maximized window to its normal size as soon as it is dragged
DragMaximized(hwnd) {
    OnMoveSize(0xA, hwnd)
    WinRestore(hwnd), WinMove(700, 300, 600, 500, hwnd)
    Fake.pointer := {x: 1000, y: 310}
    OnMoveSize(0xB, hwnd), Settle()
}

FromMaximizedWithoutTile() {
    w := Five()
    WinMaximize(w[1]), Settle(), WinMinimize(w[1]), Settle()
    f := Open("F"), Settle()    ; Takes the free place
    WinRestore(w[1]), Settle(), Sleep(600)
    Expect(IsMaximized(w[1]) IsInGrid(w[1], "one"), "10", "A is maximized, and has no tile")
    Fake.active := w[1], DragMaximized(w[1])
    Expect(At(w[1]) IsOnTop(w[1]), "(700,300 600x500)1", "A")
    Expect(DeskOf(w[1]) " " Fake.current, "one 0", "its desktop, and yours")
    WinMove(100, 100, 2000, 1200, w[1]), Drag(w[1], 1300, 210)
    Expect(At(w[1]), "(300,200 2000x1200)", "A after you have made it bigger and dragged it again")
}

FramelessStays() {
    a := Open("A"), b := Open("B"), Settle()
    MakeFrameless(a), Settle(), MakeFrameless(a)
    Expect(At(a) OuterRect(a), LEFT "(-4,-4 1288x1448)", "before")
    Drag(a, 1000, 300)
    Expect(At(a), "(364,294 1280x864)", "what you see of it")    ; Drag() puts the outer corner at 360,290. What you see begins 4 px further in
}

SnappedWhileFloating() {
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 1500, 400)
    OnMoveSize(0xA, a), WinMove(0, 0, 1280, 1440, a), Fake.snapped := true, Fake.pointer := {x: 5, y: 700}
    OnMoveSize(0xB, a), Settle()
    Expect(At(a) At(b) IsOnTop(a), LEFT FULL "1")
}

BackWhereItWas() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    Drag(b, 700, 400)
    Expect(At(a) At(c), LEFT RIGHT, "A and C meanwhile")
    Fake.active := b, ToggleFloat(), Settle()
    Expect(At(a) At(b) At(c), THIRD1 THIRD2 THIRD3)
    Expect(IsOnTop(b), false, "B on top")
}

BackOnOtherScreen() {
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 3000, 500)
    Fake.active := a, ToggleFloat(), Settle()
    Expect(At(a) At(b), TALL FULL)
}

BackAfterRestart() {
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 3000, 500), Forget(), Settle()
    Expect(At(a) At(b), "(2676,490 648x1152)" FULL, "A goes on floating")
    Fake.active := a, ToggleFloat(), Settle()
    Expect(At(a) At(b), TALL FULL, "back in the grid")
}

BackToFullScreen() {
    w := Five()
    Drag(w[1], 3000, 500)
    Expect(At(w[2]) At(w[3]) At(w[4]) At(w[5]), LEFT RIGHT TOP BOTTOM, "the others meanwhile")
    Fake.active := w[1], ToggleFloat(), Settle()
    Expect(At(w[2]) At(w[3]) At(w[1]), THIRD1 THIRD2 THIRD3, "B, C and A")
    Expect(At(w[4]) At(w[5]), TOP BOTTOM, "D and E")
}

BackOnOtherDesktop() {
    Fake.ids.Push("two")
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 3000, 500)
    Fake.desk[a] := "two", Visit(1)
    c := Open("C"), Settle()
    Fake.active := a, ToggleFloat(), Settle()
    Expect(At(a) At(c), TALL FULL)
}

RetileBringsBack() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), Settle()
    Drag(a, 3000, 500), Drag(d, 900, 300)
    Expect(IsOnTop(a) IsOnTop(d) At(b) At(c), "11" LEFT RIGHT, "before")
    Retile(), Settle()
    Expect(At(b) At(c) At(d), THIRD1 THIRD2 THIRD3, "B, C and D")
    Expect(At(a), TALL, "A")
    Expect(IsOnTop(a) IsOnTop(d), "00", "A and D on top")
}
BehindFullscreen() {
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 1500, 400)
    playing := Game(), Use(playing)
    Expect(IsInFront(playing, a), true, "the game in front of A")
    Expect(At(a), "(860,390 1280x864)", "A meanwhile")
    Fake.active := 0, Settle()
    Expect(IsInFront(playing, a), true, "the same while you use the other screen")
    Close(playing), Settle()
    Expect(IsOnTop(a) " " At(a), "1 (860,390 1280x864)", "A after the game")
}

UsedOverFullscreen() {
    w := Five()
    Drag(w[1], 1500, 400)
    playing := Game(), Use(playing)
    Use(w[1])
    Expect(IsInFront(w[1], playing), true, "A while you use it")
    Use(w[5])
    Expect(IsInFront(w[1], playing), true, "A while you use the other screen")
    Use(playing)
    Expect(IsInFront(playing, w[1]), true, "the game once you go on playing")
}

DraggedOverFullscreen() {
    w := Five()
    playing := Game(), Use(playing)
    Use(w[1]), Drag(w[1], 1500, 400)
    Expect(IsInFront(w[1], playing) At(w[1]), "1(1074,390 853x864)", "A where you dropped it")
    Use(w[5])
    Expect(IsInFront(w[1], playing), true, "A while you use the other screen")
    Use(playing)
    Expect(IsInFront(playing, w[1]), true, "the game once you go on playing")
}

FullscreenElsewhere() {
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 3000, 500)
    playing := Game(), Use(playing)
    Expect(IsOnTop(a), true)
}

KeepTheirOrder() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    Drag(b, 1400, 300), Drag(a, 1500, 400)
    Expect(IsInFront(a, b), true, "A in front of B before")
    playing := Game(), Use(playing)
    Expect(IsInFront(playing, a) IsInFront(a, b), "11", "the game in front of A, and A in front of B")
    Close(playing), Fake.active := 0, Settle()
    Expect(IsOnTop(b) IsInFront(a, b), "11", "B on top, and A in front of B afterwards")
}

MaximizedFloat() {
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 1500, 400), Use(a)
    WinMaximize(a), Settle()
    Expect(IsInFront(a, b) IsMaximized(a), "11", "A in front of B while you use it")
    Use(b)
    Expect(IsInFront(b, a) IsMaximized(a), "11", "B in front of A once you go to it")
    WinRestore(a), Settle()
    Expect(IsOnTop(a) " " At(a), "1 (860,390 1280x864)", "A at its normal size")
}

FullscreenFloat() {
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 1500, 400), Use(a)
    WinSetStyle("-0xC40000", a), WinMove(0, 0, 2560, 1440, a), Settle()
    Expect(IsInFront(a, b) " " At(a), "1 " FULL, "A in front of B while you use it")
    Use(b)
    Expect(IsInFront(b, a), true, "B in front of A once you go to it")
    WinSetStyle("+0xC40000", a), WinMove(700, 300, 800, 600, a), Settle()
    Expect(IsOnTop(a) " " At(a), "1 (700,300 800x600)", "A afterwards")
}
; Windows attaches hidden helpers for text input to the window you click on. When it moves a window together with those that
; belong to it, some of them can end up in the wrong place, or the window itself.
ClickOn(hwnd) {
    WinHide(hwnd), WinRestore(hwnd), Settle()    ; On an invisible desktop, this makes it the active one
    helper := DllCall("imm32\ImmGetDefaultIMEWnd", "Ptr", hwnd, "Ptr")
    Expect(DllCall("GetWindow", "Ptr", helper, "UInt", 4, "Ptr"), hwnd, "the window with the helpers")
    return helper
}

WithHelpers() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), Settle()
    Drag(a, 1500, 400), Drag(b, 1400, 300), helper := ClickOn(b)
    WinSetStyle("-0xC40000", c), WinMove(0, 0, 2560, 1440, c), Use(c)
    Expect(IsInFront(c, a) IsInFront(c, b) IsOnTop(helper), "110", "a video in front of A, B and the helper")
    Use(d)    ; It is on the other screen
    WinSetStyle("+0xC40000", c), WinMove(300, 300, 700, 500, c), Settle()
    Expect(IsOnTop(a) IsOnTop(b) IsInFront(b, a) IsOnTop(helper), "1111", "A, B and the helper on top after the video, and B in front of A")
}

; Here Windows does not bring it back at all, if it moves it together with its helpers
WithHelpersAndMinimized() {
    a := Open("A"), b := Open("B"), Settle()
    WinMinimize(b), Settle()
    Drag(a, 1500, 400)
    c := Open("C"), Settle(), ClickOn(a)
    WinSetStyle("-0xC40000", c), WinMove(0, 0, 2560, 1440, c), Fake.active := c, Settle()
    Expect(IsInFront(c, a), true, "a video in front of A")
    WinSetStyle("+0xC40000", c), WinMove(300, 300, 700, 500, c), Fake.active := 0, Settle()
    Expect(IsOnTop(a) IsInFront(a, c), "11", "A in front again after the video")
}

DialogInFront() {
    a := Open("A"), b := Open("B"), Settle(), ClickOn(a)
    find := Open("Find", "-Resize +Owner" a, "x300 y300 w300 h100 NA")
    Drag(a, 1500, 400)
    Expect(IsInFront(find, a) IsInFront(a, b), "11", "when A floats")
    playing := Game(), Use(playing)
    Expect(IsInFront(playing, find) IsInFront(find, a), "11", "behind a game")
    Close(playing), Fake.active := 0, Settle()
    Expect(IsInFront(find, a) IsInFront(a, b), "11", "after it")
    Fake.active := a, ToggleFloat(), Settle()
    Expect(IsInFront(find, a) IsOnTop(find) IsOnTop(a), "100", "back in the grid")
}
BackForGood() {
    Fake.ids.Push("two"), Visit(1), Visit(0)    ; On its first visit, the tiler leaves windows on the screen they are on
    a := Open("A"), b := Open("B"), Settle()
    Drag(a, 3000, 500)
    Fake.active := a, ToggleFloat(), Settle()
    Fake.desk[a] := "two", Visit(1)
    Expect(At(a), FULL, "A on another desktop: on the big screen first, as always")
}

RetileMinimized() {
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    SendTo(c, 3000, 500)
    Expect(At(a) At(b) At(c), LEFT RIGHT TALL, "before")
    Drag(c, 3000, 500), WinMinimize(c), Settle()
    Retile(), Settle(), WinRestore(c), Settle()
    Expect(At(a) At(b) At(c), LEFT RIGHT TALL, "after")
}
BusyApp() {
    a := Open("A"), busy := AppWindow("Busy",,, "hang"), Fake.desk[busy] := "one"
    Sleep(500), Settle()
    Expect(DllCall("IsHungAppWindow", "Ptr", busy), 0, "Windows has noticed already")
    Fake.active := busy, start := A_TickCount
    ToggleFloat()
    Expect(A_TickCount - start < 400, true, "it took " A_TickCount - start " ms")
    Expect(IsFloating(busy), true, "it floats")
}
NeverTiled() {
    a := Open("A"), dialog := Open("Dialog", "-Resize", "w1700 h300 x200 y200 NA")
    pinned := Win("Pinned", "", "w1700 h1000 x200 y200 NA")    ; The desktop service has no desktop for it
    Settle(), Sleep(600)
    for name, hwnd in Map("the dialog", dialog, "the pinned one", pinned) {
        size := RegExReplace(At(hwnd), ".* "), Drag(hwnd, 1500, 300)
        Expect(RegExReplace(At(hwnd), ".* ") " " IsFloating(hwnd) IsOnTop(hwnd), size " 00", name)
    }
    Expect(At(a), FULL, "A")
}