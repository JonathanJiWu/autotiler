; Random actions in random order. After each one, no window may be lost, no two may overlap, and each screen must be full.
; The same seed gives the same actions. Another seed can be given on the command line, after the output file.
#Include harness.ahk

seed := A_Args.Length > 1 ? Integer(A_Args[2]) : 20261230
steps := A_Args.Length > 2 ? Integer(A_Args[3]) : 60
history := []

Test("random actions, seed " seed, () => RandomActions("next desktop"))
Test("random actions while windows are divided, seed " seed, () => RandomActions("divide"))
Finish()

; A number from 1 to n
Pick(n) {
    global seed := Mod(seed * 1103515245 + 12345, 2147483648)
    return Mod(seed >> 8, n) + 1
}

RandomActions(mode) {
    global whenFull := mode
    windows := []
    history.Length := 0
    Loop steps {
        here := []
        for hwnd in windows {
            if (DeskOf(hwnd) = Fake.ids[Fake.current + 1]) {
                here.Push(hwnd)
            }
        }
        hwnd := here.Length ? here[Pick(here.Length)] : 0
        name := hwnd ? WinGetTitle(hwnd) : ""
        action := (!hwnd || (windows.Length < 9 && Pick(3) = 1)) ? "open" : ["close", "minimize", "restore", "maximize", "hide", "show", "drag", "stretch", "snap", "other screen", "float", "retile", "go", "video", "restore", "drop on edge", "option"][Pick(17)]
        Fake.input := false, Fake.snapped := false, Fake.active := 0
        switch action {
            case "open":
                name := "W" steps "." A_Index
                hwnd := Open(name, "", Format("x{} y{} w{} h{} NA", Pick(2400), Pick(900), 300 + Pick(900), 200 + Pick(700)))
                windows.Push(hwnd)
                Fake.active := Pick(2) = 1 ? hwnd : 0
            case "close":
                for i, other in windows {
                    if (other = hwnd) {
                        windows.RemoveAt(i)
                        break
                    }
                }
                Close(hwnd)
            case "minimize": WinMinimize(hwnd)
            case "restore": WinRestore(hwnd)
            case "maximize": WinMaximize(hwnd)
            case "hide": WinHide(hwnd)
            case "show": WinShow(hwnd)
            case "drag":
                if (Usable(hwnd)) {
                    Drag(hwnd, Pick(3640), Pick(1400))
                }
            case "drop on edge":
                if (Usable(hwnd)) {
                    WinRestore(hwnd), SnapTo(hwnd, Pick(2) = 1 ? 0 : 1280, 0, 1280, 1440)
                }
            case "stretch":
                if (Usable(hwnd) && !IsMaximized(hwnd)) {
                    r := VisibleRect(hwnd), Stretch(hwnd, r.x, r.y, Max(200, r.w - 400 + Pick(800)), r.h)
                }
            case "snap", "other screen":
                if (Usable(hwnd) && !IsMaximized(hwnd)) {
                    left := Pick(2) = 1
                    if (action = "snap") {
                        MoveByKeyboard(hwnd, left ? 0 : 1280, 0, 1280, 1440, true)
                    } else {
                        MoveByKeyboard(hwnd, left ? 300 : 2700, 200, 700, 600)
                    }
                }
            case "float":
                if (Usable(hwnd)) {
                    Fake.active := hwnd, ToggleFloat()
                }
            case "retile": Retile()
            case "go": GoToDesktop(Pick(3))
            case "option":
                if (Pick(3) = 1) {
                    SetWhenFull(whenFull = "divide" ? "next desktop" : "divide")
                }
            case "video":
                if (Usable(hwnd) && !IsMaximized(hwnd)) {
                    WinSetStyle("-0xC40000", hwnd), WinMove(0, 0, 2560, 1440, hwnd), Fake.active := hwnd, Settle()
                    WinSetStyle("+0xC40000", hwnd), WinMove(300, 300, 700, 500, hwnd), Fake.active := 0
                }
        }
        history.Push(action " " name)
        Settle()
        if (!Check(windows)) {
            text := ""
            Loop Min(8, history.Length) {
                text := history[history.Length + 1 - A_Index] (text ? " > " : "") text
            }
            problems.Push("after step " A_Index " of " steps ": " text)
            return
        }
    }
}

; Can the user do something with this window with the mouse or keyboard?
Usable(hwnd) => DllCall("IsWindowVisible", "Ptr", hwnd) && !IsMinimized(hwnd)

IsFull(desk) {
    count := 0
    for hwnd in places {
        count += IsInGrid(hwnd, desk)
    }
    return count = 5
}

Check(windows) {
    before := problems.Length
    for hwnd in windows {
        name := WinGetTitle(hwnd)
        if (!Usable(hwnd)) {
            continue
        }
        if (IsFloating(hwnd)) {
            if (IsInGrid(hwnd, DeskOf(hwnd))) {
                problems.Push(name " floats and is in the grid")
            }
            if (IsOnTop(hwnd) = IsMaximized(hwnd)) {
                problems.Push(name " floats, is " (IsMaximized(hwnd) ? "" : "not ") "maximized, and is " (IsOnTop(hwnd) ? "" : "not ") "kept on top")
            }
            continue
        }
        if (!IsInGrid(hwnd, DeskOf(hwnd)) && !(IsMaximized(hwnd) && IsFull(DeskOf(hwnd)))) {    ; needs no tile until it is restored
            problems.Push(name " is not in the grid")
        }
    }
    for i, desk in Fake.ids {
        for screen in GetScreens() {
            area := 0, count := 0, covering := 0, rects := []
            for hwnd in windows {
                if (!places.Has(hwnd) || places[hwnd].desk != desk || !places[hwnd].here || places[hwnd].screen != screen.key) {
                    continue
                }
                count += 1
                if (IsMaximized(hwnd)) {
                    covering += 1
                    continue
                }
                r := VisibleRect(hwnd), area += r.w * r.h
                for other in rects {
                    if (r.x < other.x + other.w && other.x < r.x + r.w && r.y < other.y + other.h && other.y < r.y + r.h) {
                        problems.Push(WinGetTitle(hwnd) " at " Show(r) " overlaps " other.name " at " Show(other))
                    }
                }
                r.name := WinGetTitle(hwnd), rects.Push(r)
                if (r.x < screen.x || r.y < screen.y || r.x + r.w > screen.x + screen.w || r.y + r.h > screen.y + screen.h) {
                    problems.Push(r.name " at " Show(r) " sticks out of screen " screen.key)
                }
            }
            if (count > screen.cap && whenFull != "divide" && desk = Fake.ids[Fake.current + 1]) {
                problems.Push(count " windows on screen " screen.key)
            }
            if (count && !covering && area != screen.w * screen.h) {
                problems.Push("screen " screen.key " of desktop " desk " is not full: " Round(100 * area / (screen.w * screen.h)) "%")
            }
        }
    }
    return problems.Length = before
}
