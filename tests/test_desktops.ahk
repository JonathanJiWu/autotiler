; More windows than fit, several desktops, and a desktop service that fails.
#Include harness.ahk

Test("a sixth window that you open goes to the next desktop, and you go along", SixthOpenedByYou)
Test("a sixth window from the background goes there without you", SixthInBackground)
Test("behind a full-screen game, a sixth window is put away without a sound", SixthBehindGame)
Test("while a game covers the big screen, a new window goes to the portrait screen", PrefersFreeScreen)
Test("if only the game's screen has room, the new window waits behind the game", BehindTheGame)
Test("the next desktop's windows make room", NextDesktopInUse)
Test("if the next desktop is full too, a new one is made", NextDesktopFull)
Test("a sixth window that opens maximized gets a normal tile over there", SixthMaximized)
Test("going back and forth between desktops moves nothing", BackAndForth)
Test("a window you send to another desktop: its neighbors spread out, and it gets a tile over there", SentElsewhere)
Test("a neighbor that is invisible for a moment keeps its place", BrieflyInvisible)
Test("when a desktop is removed, the windows you are looking at stay", DesktopRemoved)
Test("without a working desktop service, five windows are tiled and the sixth is left alone", ServiceDead)
Test("without a working desktop service, the sixth window moves in when there is room", ServiceDeadThenRoom)
Test("a window pinned to all desktops is left alone", Pinned)
Finish()

Five() {
    list := []
    for title in ["A", "B", "C", "D", "E"] {
        list.Push(Open(title))
        Settle()
    }
    return list
}

Game() {
    hwnd := Win("Game", "-Resize -Caption", "x0 y0 w2560 h1440 NA")
    Fake.active := hwnd
    return hwnd
}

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
    f := Open("F"), g := Open("G"), Settle()
    Expect(DeskOf(f) " " DeskOf(g), "new3 new3", "desktops")
    Expect(At(f) At(g), LEFT RIGHT)
    Expect(Fake.ids.Length, 3, "number of desktops")
}

SixthMaximized() {
    Five()
    f := Open("F"), WinMaximize(f), Settle()
    Expect(IsMaximized(f), 0, "maximized")
    Expect(At(f), FULL)
}

BackAndForth() {
    Fake.ids.Push("two")
    a := Open("A"), b := Open("B"), Settle()
    Visit(1)
    c := Open("C"), d := Open("D"), Settle()
    moved := 0
    watch := CallbackCreate((hook, event, hwnd, object, *) => (object = 0 && Fake.desk.Has(hwnd)) ? moved += 1 : 0, "F", 7)
    hook := DllCall("SetWinEventHook", "UInt", 0x800B, "UInt", 0x800B, "Ptr", 0, "Ptr", watch, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    Loop 3 {
        Visit(0), Visit(1)
    }
    DllCall("UnhookWinEvent", "Ptr", hook)
    Expect(moved, 0, "moves")
    Expect(At(a) At(b) At(c) At(d), LEFT RIGHT LEFT RIGHT)
}

SentElsewhere() {
    Fake.ids.Push("two")
    a := Open("A"), b := Open("B"), Settle()
    Fake.desk[b] := "two", Fake.Cloak()
    Sleep(600), Settle()
    Expect(At(a), FULL, "A")
    Visit(1)
    Expect(At(b), FULL, "B")
}

BrieflyInvisible() {
    a := Open("A"), b := Open("B"), Settle()
    Fake.desk[b] := "elsewhere", Fake.Cloak(), Settle()
    Expect(At(a), LEFT, "while B is invisible")
    Fake.desk[b] := "one", Fake.Cloak(), Settle()
    Expect(At(a) At(b), LEFT RIGHT, "B is back")
}

DesktopRemoved() {
    Fake.ids.Push("two")
    old := Five()
    Visit(1)
    seen := Five()
    Fake.active := seen[1]
    Fake.ids := ["two"], Fake.current := 0    ; desktop 1 is removed, and its windows join the one you are on
    for hwnd in old {
        Fake.desk[hwnd] := "two"
    }
    Fake.Cloak(), Settle()
    Expect(At(seen[1]) At(seen[2]) At(seen[3]) At(seen[4]) At(seen[5]), THIRD1 THIRD2 THIRD3 TOP BOTTOM, "the ones you see")
    where := ""
    for hwnd in old {
        where .= DeskOf(hwnd) At(hwnd) " "
    }
    Expect(where, "new2" THIRD1 " new2" THIRD2 " new2" THIRD3 " new2" TOP " new2" BOTTOM " ", "the ones that joined")
    Expect(Fake.current, 0, "you are on desktop number")
}

ServiceDead() {
    Fake.works := false
    w := Five()
    f := Open("F"), Fake.active := f, before := At(f), Settle()
    Expect(At(w[1]) At(w[2]) At(w[3]) At(w[4]) At(w[5]), THIRD1 THIRD2 THIRD3 TOP BOTTOM, "five")
    Expect(At(f), before, "F")
    Expect(Actions(), "")
}

ServiceDeadThenRoom() {
    Fake.works := false
    w := Five()
    f := Open("F"), Settle()
    Close(w[5]), Settle()
    Expect(At(w[4]) At(f), TOP BOTTOM)
}

Pinned() {
    a := Open("A")
    pinned := Win("Pinned")    ; the service works, but has no desktop for it
    Settle()
    Expect(At(a), FULL, "A")
    Expect(OuterRect(pinned) != FULL, true, "the pinned window is left alone")
}
