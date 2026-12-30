; Adding shortcuts: the names of keys, the text file, and the window.
#Include harness.ahk

K_WIN := 0x5B, K_CTRL := 0xA2, K_SHIFT := 0xA0, K_S := 0x53, K_F := 0x46, K_R := 0x52, K_E := 0x45, K_ESC := 0x1B

Test("names of keys are understood, however they are written", KeyNames)
Test("names that make no sense are refused", BadKeyNames)
Test("keys get their name in one fixed order", KeyLabels)
Test("keys that would get in the way of typing are refused", KeysForTyping)
Test("keys that the tiler or Windows needs are refused", KeysInUse)

Test("the first start writes a file with the four shortcuts there were", FirstStart)
Test("the file may contain comments, quotes, arguments and variables", FileSyntax)
Test("a line that makes no sense is reported, and the others still work", FileMistake)
Test("the last line wins when the same keys are there twice", FileTwice)
Test("adding a shortcut leaves the rest of the file as it is", AddKeepsFile)
Test("adding with keys that are taken replaces that shortcut", AddReplaces)
Test("removing a shortcut takes out its line and switches it off", Remove)
Test("changes made by hand are picked up", ChangedByHand)
Test("a file that is being saved right now is not taken for an empty one", SavedRightNow)

Test("the window opens with the app you are in, waiting for keys", WindowForActive)
Test("pressing the keys and then Add is all it takes", WindowAdd)
Test("an app from the Start menu can be chosen as well", WindowChoose)
Test("a web page, file or folder can be typed or pasted", WindowSomethingElse)
Test("the apps of the real Start menu can be read", RealStartMenu)
Test("the keyboard is given back after 15 seconds at the latest", RealListener)
Test("keys that are taken by the tiler cannot be added", WindowReserved)
Test("you are told what your keys do now", WindowTaken)
Test("the keys only count while they are held", WindowHeld)
Test("it waits until the keys that opened it are up, so that Windows does not take them for stuck", WindowWaitsForRelease)
Test("it keeps the keyboard until your keys are up again, for the same reason", WindowKeepsUntilRelease)
Test("you can change your mind while the window is open", WindowSecondThought)
Test("a shortcut can be removed in the window", WindowRemove)
Test("the window stops listening to the keyboard when you leave it", WindowLeft)
Test("Esc closes the window", WindowEscape)
Test("closing the window always gives the keyboard back, whatever comes in between", WindowClosedForGood)
Test("the window does not open over a game", WindowInGame)
Finish()

Labels() {
    text := ""
    for shortcut in appShortcuts {
        text .= KeysLabel(shortcut.keys) "=" shortcut.app.name " "
    }
    return RTrim(text)
}

Bound() {
    text := ""
    for keys in Fake.bound {
        text .= keys " "
    }
    return RTrim(text)
}

; Starts with a file of one's own
WithFile(text) {
    try FileDelete(SHORTCUT_FILE)
    FileAppend(text, SHORTCUT_FILE, "UTF-8")
    LoadShortcuts()
}

KeyNames() {
    for name, keys in Map("Win+S", "#s", "ctrl + alt + t", "^!t", "Shift+Win+S", "+#s", "Win+Enter", "#Enter", "Win+.", "#.", "Ctrl+Win+F5", "^#F5") {
        Expect(ToHotkey(name), keys, name)
    }
}

BadKeyNames() {
    for name in ["Wim+S", "Win+", "Win", "Win+Nonsense", "", "Win+Win+S", "S+Win"] {
        Expect(ToHotkey(name), "", name)
    }
}

KeyLabels() {
    Expect(KeysLabel("+#s") " " KeysLabel("!^#Enter") " " KeysLabel("^!F5"), "Win+Shift+S Ctrl+Win+Alt+Enter Ctrl+Alt+F5")
}

KeysForTyping() {
    Expect((KeysProblem("s") != "") (KeysProblem("^s") != "") (KeysProblem("+s") != "") (KeysProblem("!F4") != ""), "1111", "s, Ctrl+S, Shift+S, Alt+F4")
    Expect(KeysProblem("#s") KeysProblem("^!s") KeysProblem("^+s"), "", "Win+S, Ctrl+Alt+S, Ctrl+Shift+S")
}

KeysInUse() {
    for keys in ["^#r", "^#a", "#F3", "#l", "#Left", "+#Right"] {
        Expect(KeysProblem(keys) != "", true, KeysLabel(keys))
    }
}

FirstStart() {
    try FileDelete(SHORTCUT_FILE)
    LoadShortcuts()
    Expect(Labels(), "Win+F=Firefox Win+Enter=Terminal Win+B=Blender Win+C=VS Code")
    Expect(Bound(), "#Enter #b #c #f")
    Expect(FileExist(SHORTCUT_FILE) != "", true, "the file is there")
}

FileSyntax() {
    WithFile('; my own`r`n`r`nWin+S = "C:\Some Folder\Spotify.exe" --quiet | Spotify`r`n  win+shift+n=%WinDir%\notepad.exe`r`nWin+W = https://example.org | Example')
    Expect(Labels(), "Win+S=Spotify Win+Shift+N=Notepad Win+W=Example")
    a := appShortcuts[1].app, b := appShortcuts[2].app
    Expect(a.run " / " a.args " / " a.exe, "C:\Some Folder\Spotify.exe / --quiet / Spotify.exe")
    Expect(b.run, A_WinDir "\notepad.exe")
}

FileMistake() {
    Fake.actions := []
    WithFile("Win+S = spotify.exe`nWin+ = calc.exe`nhello`nCtrl+Win+R = calc.exe`nWin+N = notepad.exe")
    Expect(Bound(), "#n #s")
    Expect(Actions(), "say shortcuts.txt: lines 2, 3, 4 do not work")
}

FileTwice() {
    WithFile("Win+S = spotify.exe | One`nWin+S = calc.exe | Two")
    Expect(Labels(), "Win+S=Two")
}

AddKeepsFile() {
    WithFile("; my own`r`nWin+F = firefox.exe | Firefox`r`n`r`n; the end")
    AddShortcut("#s", "C:\x\Spotify.exe", "Spotify")
    Expect(FileRead(SHORTCUT_FILE, "UTF-8"), "; my own`r`nWin+F = firefox.exe | Firefox`r`n`r`n; the end`r`nWin+S = C:\x\Spotify.exe | Spotify`r`n")
    Expect(Bound(), "#f #s")
}

AddReplaces() {
    WithFile("Win+F = firefox.exe | Firefox`r`nWin+B = blender.exe | Blender`r`n")
    AddShortcut("#f", "C:\x\Figma.exe", "Figma")
    Expect(FileRead(SHORTCUT_FILE, "UTF-8"), "Win+F = C:\x\Figma.exe | Figma`r`nWin+B = blender.exe | Blender`r`n")
    Expect(Labels(), "Win+F=Figma Win+B=Blender")
}

Remove() {
    WithFile("; my own`r`nWin+F = firefox.exe | Firefox`r`nWin+B = blender.exe | Blender`r`n")
    RemoveShortcut("#f")
    Expect(FileRead(SHORTCUT_FILE, "UTF-8"), "; my own`r`nWin+B = blender.exe | Blender`r`n")
    Expect(Bound(), "#b")
}

ChangedByHand() {
    WithFile("Win+F = firefox.exe | Firefox")
    FileSetTime(DateAdd(A_Now, -60, "Seconds"), SHORTCUT_FILE), CheckShortcutFile()
    Fake.actions := []
    CheckShortcutFile()
    Expect(Actions(), "", "nothing has changed")
    FileDelete(SHORTCUT_FILE), FileAppend("Win+N = notepad.exe", SHORTCUT_FILE, "UTF-8")
    FileSetTime(DateAdd(A_Now, -30, "Seconds"), SHORTCUT_FILE), CheckShortcutFile()
    Expect(Bound(), "#n")
    Expect(Actions(), "say Shortcuts updated")
}

SavedRightNow() {
    WithFile("Win+F = firefox.exe | Firefox")
    FileSetTime(DateAdd(A_Now, -60, "Seconds"), SHORTCUT_FILE), CheckShortcutFile()
    FileOpen(SHORTCUT_FILE, "w").Close()    ; emptied this very moment; its new text follows
    CheckShortcutFile()
    Expect(Bound(), "#f")
}

; Presses keys together, given by their codes, and lets them go
Press(codes*) {
    Hold(codes*)
    for code in codes {
        ShortcutWindow.KeyUp(0, code, 0)
    }
}

Hold(codes*) {
    for code in codes {
        ShortcutWindow.KeyDown(0, code, 0)
    }
}

WindowForActive() {
    WithFile("Win+F = firefox.exe | Firefox")
    Fake.installed := [{name: "Spotify", run: "C:\x\Spotify.exe"}, {name: "Hotkeys", run: A_AhkPath}]
    a := Open("A"), Fake.active := a
    ShortcutWindow.Open(true)
    Expect(ShortcutWindow.choice.Text, "Hotkeys", "chosen, by its Start menu name")
    Expect(Fake.listening, true, "listening")
    ShortcutWindow.Close()
    Expect(Fake.listening, false, "listening after it was closed")
}

WindowAdd() {
    WithFile("Win+F = firefox.exe | Firefox`r`n")
    Fake.installed := [{name: "Hotkeys", run: A_AhkPath}]
    Fake.active := Open("A"), ShortcutWindow.Open(true)
    Press(K_WIN, K_S)
    Expect(ShortcutWindow.keysField.Value, "Win+S", "shown")
    Expect(Fake.listening, false, "listening after the keys were pressed")
    ShortcutWindow.Add()
    Expect(FileRead(SHORTCUT_FILE, "UTF-8"), "Win+F = firefox.exe | Firefox`r`nWin+S = " A_AhkPath " | Hotkeys`r`n")
    Expect(Bound(), "#f #s")
    Expect(ShortcutWindow.list.GetCount(), 2, "rows")
    Expect(ShortcutWindow.message.Text, "Win+S now goes to Hotkeys.")
    ShortcutWindow.Close()
}

WindowChoose() {
    WithFile("")
    Fake.installed := [{name: "Spotify", run: "C:\x\Spotify.exe"}, {name: "Claude", run: "shell:AppsFolder\C_x!Claude"}]
    ShortcutWindow.Open()
    Expect(Fake.listening, false, "listening before an app is chosen")
    ShortcutWindow.choice.Choose("Claude"), ShortcutWindow.Listen(), Press(K_CTRL, K_WIN, K_S), ShortcutWindow.Add()
    Expect(FileRead(SHORTCUT_FILE, "UTF-8"), "Ctrl+Win+S = shell:AppsFolder\C_x!Claude | Claude`r`n")
    ShortcutWindow.Close()
}

WindowSomethingElse() {
    WithFile("")
    ShortcutWindow.Open()
    SetTimer(Answer, -300)
    ShortcutWindow.SomethingElse()
    Expect(ShortcutWindow.choice.Text, "example.org", "chosen")
    Press(K_WIN, K_S), ShortcutWindow.Add()
    Expect(FileRead(SHORTCUT_FILE, "UTF-8"), "Win+S = https://example.org/a?b=c | example.org`r`n")
    Expect(ShortcutWindow.message.Text, "Win+S now opens example.org.")
    ShortcutWindow.Close()
    Answer() {
        box := WinWait("Open something else ahk_class #32770",, 3)
        ControlSetText("https://example.org/a?b=c", "Edit1", box), ControlClick("Button1", box)
    }
}

RealStartMenu() {
    found := ""
    for app in RealInstalledApps(Sys) {
        Expect(app.name != "" && app.run != "", true, "an entry has a name and something to open")
        found .= app.name = "File Explorer" ? app.run : ""
    }
    Expect(found, "explorer.exe", "File Explorer")
}

RealListener() {
    listener := RealListenToKeys(Sys, (*) => 0, (*) => 0, (*) => 0)    ; on this invisible desktop only
    Expect(listener.InProgress " " (listener.Timeout > 0 && listener.Timeout <= 15), "1 1", "running, with a time limit")
    listener.Stop()
    Expect(listener.InProgress, 0, "after it was stopped")
}

WindowReserved() {
    WithFile("")
    Fake.active := Open("A"), ShortcutWindow.Open(true)
    Press(K_CTRL, K_WIN, K_R)
    Expect(ShortcutWindow.addButton.Enabled, 0, "Add")
    Expect(InStr(ShortcutWindow.message.Text, "Ctrl+Win+R") > 0, true, ShortcutWindow.message.Text)
    ShortcutWindow.Add()
    Expect(Bound(), "")
    ShortcutWindow.Close()
}

WindowTaken() {
    WithFile("Win+F = firefox.exe | Firefox")
    Fake.active := Open("A"), ShortcutWindow.Open(true)
    Press(K_WIN, K_F)
    Expect(ShortcutWindow.message.Text, "Win+F goes to Firefox now. Add replaces that.")
    ShortcutWindow.Listen(), Press(K_WIN, K_E)
    Expect(ShortcutWindow.message.Text, "Windows uses Win+E for File Explorer. Add replaces that.")
    ShortcutWindow.Close()
}

WindowHeld() {
    WithFile("")
    Fake.active := Open("A"), ShortcutWindow.Open(true)
    Hold(K_WIN, K_SHIFT)
    Expect(ShortcutWindow.keysField.Value, "Win+Shift+...", "while holding")
    ShortcutWindow.KeyUp(0, K_SHIFT, 0)
    Hold(K_S)
    Expect(ShortcutWindow.keysField.Value, "Win+S", "Shift was let go")
    ShortcutWindow.Close()
}

WindowWaitsForRelease() {
    WithFile("")
    Fake.active := Open("A"), Fake.holding := true
    ShortcutWindow.Open(true), Sleep(100)
    Expect(Fake.listening, false, "while they are down")
    Fake.holding := false
    Expect(Within(() => Fake.listening) < 500, true, "once they are up")
    ShortcutWindow.Close()
}

WindowKeepsUntilRelease() {
    WithFile("")
    Fake.active := Open("A"), ShortcutWindow.Open(true)
    Hold(K_WIN, K_S)
    Expect(Fake.listening " " ShortcutWindow.addButton.Enabled, "1 1", "listening, and Add can be pressed, while Win is down")
    ShortcutWindow.KeyUp(0, K_S, 0)
    Expect(Fake.listening, true, "S is up, Win is not")
    ShortcutWindow.KeyUp(0, K_WIN, 0)
    Expect(Fake.listening, false, "both are up")
    Expect(ShortcutWindow.keysField.Value, "Win+S", "the keys are kept")
    ShortcutWindow.Close()
}

WindowSecondThought() {
    WithFile("")
    Fake.active := Open("A"), ShortcutWindow.Open(true)
    Press(K_WIN, K_S), ShortcutWindow.Listen(), Press(K_WIN, K_F), ShortcutWindow.Add()
    Expect(Bound(), "#f")
    ShortcutWindow.Listen(), Press(K_WIN, K_E), ShortcutWindow.Add()
    Expect(Bound(), "#e #f", "a second one right after")
    ShortcutWindow.Close()
}

WindowRemove() {
    WithFile("Win+F = firefox.exe | Firefox`r`nWin+B = blender.exe | Blender`r`n")
    ShortcutWindow.Open()
    ShortcutWindow.list.Modify(1, "Select"), ShortcutWindow.Remove()
    Expect(Labels(), "Win+B=Blender")
    Expect(ShortcutWindow.list.GetCount(), 1, "rows")
    ShortcutWindow.Close()
}

WindowLeft() {
    WithFile("")
    Fake.active := Open("A"), ShortcutWindow.Open(true)
    SendMessage(0x6, 0, 0,, ShortcutWindow.window)    ; WM_ACTIVATE: another window becomes active
    Expect(Fake.listening, false)
    ShortcutWindow.Close()
}

WindowEscape() {
    WithFile("")
    Fake.active := Open("A"), ShortcutWindow.Open(true)
    Press(K_ESC)
    Expect(ShortcutWindow.window, 0, "the window, while it was listening")
    Expect(Fake.listening, false, "listening")
}

WindowClosedForGood() {
    WithFile("")
    Fake.active := Open("A"), ShortcutWindow.Open(true)
    Fake.whenStopped := () => ShortcutWindow.Listen()    ; Windows reports only now that the field had got the focus
    ShortcutWindow.Close()
    Expect(Fake.listening, false, "listening")
}

WindowInGame() {
    WithFile("")
    Game()
    ShortcutWindow.Open(true)
    Expect(ShortcutWindow.window, 0)
}
