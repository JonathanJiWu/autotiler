; Going from desktop to desktop, windows that go elsewhere, and a desktop service that fails.
#Include harness.ahk

Test("going back and forth between desktops moves nothing", BackAndForth)
Test("a window you send to another desktop: its neighbors spread out, and it gets a tile over there", SentElsewhere)
Test("a neighbor that is invisible for a moment keeps its place", BrieflyInvisible)
Test("when a desktop is removed, the windows you are looking at stay", DesktopRemoved)
Test("without a working desktop service, five windows are tiled and the sixth is left alone", ServiceDead)
Test("without a working desktop service, the sixth window moves in when there is room", ServiceDeadThenRoom)
Test("a window pinned to all desktops is left alone", Pinned)
Test("if Windows is slow to write down a switch, nothing is mixed up", SwitchRecordedLate)
Test("a moment without any screen is no problem", NoScreens)
Finish()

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
    Tidy(), Sleep(600), Settle()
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

SwitchRecordedLate() {
    Fake.ids.Push("two")
    w := Five()
    Visit(1)
    x := Open("X"), y := Open("Y"), Settle()
    Visit(0)
    Fake.recorded := "one", Visit(1)    ; you are on desktop 2, but Windows still says 1
    Expect(DeskOf(x) DeskOf(y), "twotwo", "X and Y are still where you are")
    Fake.recorded := "", Settle()
    Expect(At(x) At(y), LEFT RIGHT, "X and Y")
    Visit(0)
    Expect(At(w[1]) At(w[2]) At(w[3]) At(w[4]) At(w[5]), THIRD1 THIRD2 THIRD3 TOP BOTTOM, "the first desktop")
}

NoScreens() {
    global monitors := []
    a := Open("A"), Tidy(), Notice.Show("Hello"), Tidy()
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR], Settle()
    Expect(At(a), FULL)
}
