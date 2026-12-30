; The shortcuts that take you to an app or a desktop.
#Include harness.ahk

APP := {name: "App", run: "app.exe", args: "", exe: "AutoHotkey64.exe", id: ""}    ; the test windows belong to this program

Test("an app shortcut goes to the app's window on another desktop", AppElsewhere)
Test("an app shortcut prefers a window on this desktop", AppHere)
Test("an app shortcut prefers the app's real window to its picture-in-picture video", AppNotVideo)
Test("an app shortcut starts an app that is not open, once, and its window gets the focus", AppNotRunning)
Test("the app you started takes you along when there is no room here", AppNoRoom)
Test("a missing program is reported instead of started", AppMissing)
Test("going to desktop 3 of 1 makes two more, and typing goes to the window in front", GoToThird)
Test("typing goes to a window of the new desktop, even while the old one is still fading out", GoToWhileFading)
Test("going to a desktop returns when the desktop service is dead", GoToDead)
Test("every shortcut of the tiler itself has a valid key", AllShortcuts)
Test("a shortcut for a Store app finds its window by the app's id", StoreApp)
Test("a shortcut for a folder or a web page just opens it", OpensOnly)
Finish()

AppElsewhere() {
    Fake.ids.Push("two")
    Visit(1)
    a := Open("A"), Settle()
    Visit(0)
    OpenApp(APP)
    Expect(Actions(), "go to desktop 2; say Desktop 2; activate A")
}

AppHere() {
    Fake.ids.Push("two")
    Visit(1)
    a := Open("A"), Settle()
    Visit(0)
    b := Open("B"), Settle()
    OpenApp(APP)
    Expect(Actions(), "activate B")
}

AppNotVideo() {
    Fake.ids.Push("two")
    Visit(1)
    a := Open("A"), Settle()
    Visit(0)
    video := Open("Video", "+AlwaysOnTop"), Settle()
    OpenApp(APP)
    Expect(Actions(), "go to desktop 2; say Desktop 2; activate A")
    Close(a), Visit(0), Fake.actions := []
    OpenApp(APP)
    Expect(Actions(), "activate Video", "when there is nothing else")
}

AppNotRunning() {
    OpenApp(APP)
    Expect(Actions(), "launch app.exe", "at first")
    a := Open("A"), Settle(), b := Open("B"), Settle()
    Expect(Actions(), "launch app.exe; activate A", "only its first window gets the focus")
}

AppNoRoom() {
    Five()
    for hwnd in Fake.desk {
        WinSetTitle("", hwnd)     ; the app has no window yet that could be shown
    }
    OpenApp(APP)
    for hwnd in Fake.desk {
        WinSetTitle("W", hwnd)
    }
    f := Open("F"), Settle()
    Expect(DeskOf(f) " " Fake.current, "new2 1", "F's desktop, and yours")
    Expect(Actions(), "launch app.exe; go to desktop 2; say Desktop 2; activate F")
}

AppMissing() {
    OpenApp(AppFrom("C:\no such folder\missing.exe", "Missing"))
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
    Expect(keys, "^#p ^#r ^#t ^#a $#F1 $#F2 $#F3 $#F4 $#F5 $#F6 $#F7 $#F8 $#F9 ")
}

StoreApp() {
    a := Open("A"), Settle()
    Fake.appIds[a] := "Maker.Claude_x!Claude"
    OpenApp(AppFrom("shell:AppsFolder\Maker.Claude_x!Claude", "Claude"))
    OpenApp(AppFrom("shell:AppsFolder\Maker.Other_x!App", "Other"))
    Expect(Actions(), "activate A; launch shell:AppsFolder\Maker.Other_x!App")
}

OpensOnly() {
    a := Open("A"), Settle()
    OpenApp(AppFrom("https://example.org/a?b=c")), OpenApp(AppFrom(A_WinDir)), OpenApp(AppFrom('"C:\Windows\notepad.exe" /p "a b.txt"'))
    Expect(Actions(), "launch https://example.org/a?b=c; launch " A_WinDir '; launch C:\Windows\notepad.exe with /p "a b.txt"')
}
