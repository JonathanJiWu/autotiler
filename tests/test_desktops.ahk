; More windows than fit on one desktop.
#Include harness.ahk

Test("a sixth window that you open goes to the next desktop, and you go along", SixthOpenedByYou)
Test("a sixth window from the background goes there without you", SixthInBackground)
Test("behind a full-screen game, a sixth window is put away without a sound", SixthBehindGame)
Test("while a game covers the big screen, a new window goes to the portrait screen", PrefersFreeScreen)
Test("a game keeps its screen while you use a window on the other one", GameWithoutFocus)
Test("a window of the grid in front of a game takes the screen back", GridInFrontOfGame)
Test("if only the game's screen has room, the new window waits behind the game", BehindTheGame)
Test("the next desktop's windows make room", NextDesktopInUse)
Test("if the next desktop is full too, a new one is made", NextDesktopFull)
Test("a maximized window that comes back to a full desktop stays here until you restore it", MaximizedComesBack)
Test("a sixth window that opens maximized gets a normal tile over there", SixthMaximized)
Finish()

SixthOpenedByYou() {
    w := Five()
    f := Open("F"), Fake.active := f, Settle()
    Expect(DeskOf(f), "new2", "F's desktop")
    Expect(At(f), FULL, "F")
    Expect(Fake.current, 1, "you are on desktop number")
    Expect(Actions(), "go to desktop 2; say Desktop 2; activate F")
    Expect(At(w[1]) At(w[2]) At(w[3]) At(w[4]) At(w[5]), THIRD1 THIRD2 THIRD3 TOP BOTTOM, "the others")
}

SixthInBackground() {
    w := Five()
    Fake.active := w[1]
    f := Open("F"), Settle()
    Expect(DeskOf(f), "new2", "F's desktop")
    Expect(At(f), FULL, "F")
    Expect(Fake.current, 0, "you are on desktop number")
    Expect(Actions(), "say F is on desktop 2")
}

SixthBehindGame() {
    w := Five()
    Game()
    f := Open("F"), Settle()
    Expect(DeskOf(f), "new2", "F's desktop")
    Expect(At(f), FULL, "F")
    Expect(Actions(), "")
}

PrefersFreeScreen() {
    a := Open("A"), Settle()
    Game()
    b := Open("B"), Settle()
    Expect(At(b), TALL, "B")
    Expect(Actions(), "")
}

GameWithoutFocus() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), Settle()
    Game()
    Fake.active := d
    e := Open("E"), Settle()
    Expect(At(d) At(e), TOP BOTTOM, "E goes to the screen without the game")
    f := Open("F"), Fake.active := f, Settle()
    Expect(Fake.current, 0, "you are not taken away from the game, desktop number")
    Expect(DeskOf(f), "new2", "F's desktop")
    Expect(Actions() " (" Fake.saidOn ")", "say F is on desktop 2 (P1)", "you are told, on the screen without the game")
}

GridInFrontOfGame() {
    a := Open("A"), Settle()
    Game()
    WinMoveTop(a), Fake.active := a
    b := Open("B"), Settle()
    Expect(At(a) At(b), LEFT RIGHT)
}

BehindTheGame() {
    a := Open("A"), b := Open("B"), c := Open("C"), d := Open("D"), e := Open("E"), Settle()
    Close(c), Settle()
    hwnd := Game()
    f := Open("F"), Settle()
    Expect(DeskOf(f), "one", "F's desktop")
    Expect(At(a) At(b), LEFT RIGHT, "nothing moves behind the game")
    Close(hwnd), Fake.active := 0, Settle()
    Expect(At(a) At(b) At(f), THIRD1 THIRD2 THIRD3, "afterwards")
}

NextDesktopInUse() {
    Fake.ids.Push("two")
    w := Five()
    Visit(1)
    x := Open("X"), y := Open("Y"), Settle()
    Visit(0)
    f := Open("F"), Settle()
    Expect(DeskOf(f), "two", "F's desktop")
    Expect(At(x) At(y) At(f), THIRD1 THIRD2 THIRD3)
}

NextDesktopFull() {
    Fake.ids.Push("two")
    w := Five()
    Visit(1)
    Five()
    Visit(0)
    f := Open("F"), Settle(), g := Open("G"), Settle()
    Expect(DeskOf(f) " " DeskOf(g), "new3 new3", "desktops")
    Expect(At(f) At(g), LEFT RIGHT)
    Expect(Fake.ids.Length, 3, "number of desktops")
}

MaximizedComesBack() {
    a := Open("A"), Settle()
    WinMaximize(a), Settle(), WinMinimize(a), Settle()
    Five()
    WinMaximize(a), Fake.active := a, Settle()
    Expect(DeskOf(a) " " IsMaximized(a), "one 1", "its desktop, and maximized")
    Expect(Actions(), "")
    WinRestore(a), Settle()
    Expect(DeskOf(a) At(a), "new2" FULL, "once it is restored")
}

SixthMaximized() {
    Five()
    f := Open("F"), WinMaximize(f), Settle()
    Expect(IsMaximized(f), 0, "maximized")
    Expect(At(f), FULL)
}
