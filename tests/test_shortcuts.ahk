; The shortcuts that take you to an app or a desktop.
#Include harness.ahk

THIS_PROGRAM := "AutoHotkey64.exe"    ; the program that the test windows belong to

Test("an app shortcut goes to the app's window on another desktop", AppElsewhere)
Test("an app shortcut prefers a window on this desktop", AppHere)
Test("an app shortcut prefers the app's real window to its picture-in-picture video", AppNotVideo)
Test("an app shortcut starts an app that is not open, once, and its window gets the focus", AppNotRunning)
Test("the app you started takes you along when there is no room here", AppNoRoom)
Test("a missing program is reported instead of started", AppMissing)
Test("going to desktop 3 of 1 makes two more, and typing goes to the window in front", GoToThird)
Test("typing goes to a window of the new desktop, even while the old one is still fading out", GoToWhileFading)
Test("going to a desktop returns when the desktop service is dead", GoToDead)
Test("every shortcut has a valid key of its own, and none of the old ones is missing", AllShortcuts)
Finish()

AppElsewhere() {
    Fake.ids.Push("two")
    Visit(1)
    a := Open("A"), Settle()
    Visit(0)
    OpenApp({exe: THIS_PROGRAM, run: "app.exe", name: "App"})
    Expect(Actions(), "go to desktop 2; say Desktop 2; activate A")
}

AppHere() {
    Fake.ids.Push("two")
    Visit(1)
    a := Open("A"), Settle()
    Visit(0)
    b := Open("B"), Settle()
    OpenApp({exe: THIS_PROGRAM, run: "app.exe", name: "App"})
    Expect(Actions(), "activate B")
}

AppNotVideo() {
    Fake.ids.Push("two")
    Visit(1)
    a := Open("A"), Settle()
    Visit(0)
    video := Open("Video", "+AlwaysOnTop"), Settle()
    OpenApp({exe: THIS_PROGRAM, run: "app.exe", name: "App"})
    Expect(Actions(), "go to desktop 2; say Desktop 2; activate A")
    Close(a), Visit(0), Fake.actions := []
    OpenApp({exe: THIS_PROGRAM, run: "app.exe", name: "App"})
    Expect(Actions(), "activate Video", "when there is nothing else")
}

AppNotRunning() {
    OpenApp({exe: THIS_PROGRAM, run: "app.exe", name: "App"})
    Expect(Actions(), "launch app.exe", "at first")
    a := Open("A"), Settle(), b := Open("B"), Settle()
    Expect(Actions(), "launch app.exe; activate A", "only its first window gets the focus")
}

AppNoRoom() {
    Five()
    for hwnd in Fake.desk {
        WinSetTitle("", hwnd)     ; the app has no window yet that could be shown
    }
    OpenApp({exe: THIS_PROGRAM, run: "app.exe", name: "App"})
    for hwnd in Fake.desk {
        WinSetTitle("W", hwnd)
    }
    f := Open("F"), Settle()
    Expect(DeskOf(f) " " Fake.current, "new2 1", "F's desktop, and yours")
    Expect(Actions(), "launch app.exe; go to desktop 2; say Desktop 2; activate F")
}

AppMissing() {
    OpenApp({exe: "missing.exe", run: "C:\no such folder\missing.exe", name: "Missing"})
    Expect(Actions(), "say Missing was not found at C:\no such folder\missing.exe")
}

GoToThird() {
    a := Open("A"), Settle()
    GoToDesktop(3)
    Expect(Fake.ids.Length " " Fake.current, "3 2", "desktops, and the current number")
    Settle(), GoToDesktop(1)
    Expect(Actions(), "go to desktop 3; say Desktop 3; go to desktop 1; say Desktop 1; activate A")
}

GoToWhileFading() {
    Fake.ids.Push("two")
    Visit(1)
    b := Open("B"), Settle()
    Visit(0)
    a := Open("A"), Settle()    ; in front of everything
    Fake.active := a, Fake.fading := true
    GoToDesktop(2)
    Expect(Actions(), "go to desktop 2; say Desktop 2; activate B")
}

GoToDead() {
    Fake.works := false
    GoToDesktop(2)
    Expect(Actions(), "say Windows' desktops do not answer right now")
}

AllShortcuts() {
    keys := ""
    for shortcut in SHORTCUTS {
        Hotkey(shortcut.key, shortcut.run, "Off")    ; throws if the key does not exist; never switched on here
        keys .= shortcut.key " "
    }
    Expect(keys, "^#p ^#r ^#t $#F1 $#F2 $#F3 $#F4 $#F5 $#F6 $#F7 $#F8 $#F9 #f #Enter #b #c ")
}
