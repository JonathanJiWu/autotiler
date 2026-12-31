; A middle click on a title bar closes the window. The button itself cannot be pressed on an invisible desktop, so the tests
; call what AutoHotkey calls for it. The windows, their answers and the closing are real.
#Include harness.ahk

CLICK_PAUSE_MS := 250
tabs := Map()    ; window -> number of tabs, each 100 px wide. For windows that draw their own title bar, as browsers do
allTitle := 0    ; a window that calls every place its title bar
OnMessage(0x84, BrowserPart)

Test("a middle click on a title bar closes that window and no other", ClosesOne)
Test("inside a window the button keeps its own meaning", InsideNothing)
Test("the window is asked, the way its X does it, and may stay open", MayRefuse)
Test("nothing closes when the pointer is moved away before the button is let go", MovedAway)
Test("in a browser, a tab stays the browser's business, and the empty place beside the tabs is the title bar", TabsAreTabs)
Test("the empty places beside the address bar and the bookmarks are not the title bar, although browsers say so", BesideTheBookmarks)
Test("tabs in a window of their own come first, even if the window around them calls everything its title bar", TabsInside)
Test("closing tabs quickly never takes the window along", QuickTabs)
Test("a second click right after the first does not close the window that has spread out under the pointer", Neighbor)
Test("a click that ends automatic scrolling closes nothing, even if the pointer is on the title bar by then", EndsScrolling)
Test("where Frameless has taken the title bar away, the strip at the top counts as one", LostTitleBar)
Test("tabs stay tabs in a window that Frameless has changed", TabsBesideFrameless)
Test("the top of a window that never had a title bar is not one", NeverHadOne)
Test("a window that opens under the pointer while the button is down stays, and so does the other one", OpensMeanwhile)
Test("games, full-screen programs, the taskbar and the desktop are left alone", LeftAlone)
Test("a window that waits for its own dialog stays, and so does the one behind it", WaitsForDialog)
Test("a window whose X is greyed out stays open", GreyedOut)
Test("a program that does not answer holds up the mouse only briefly", DoesNotAnswer)
Test("if AutoHotkey did not wait for the answer, the click closes nothing", AnswerTooLate)
Test("the mouse is watched only while that is needed: not during a game, and not when this is switched off", Watching)
Test("a press that never ended, because a game came in between, is forgotten", Interrupted)
Test("switching it off is remembered", Remembered)
Test("the tray menu shows what is switched on, and its items work", TrayMenu)
Finish()

; ---------------------------------------------------------------- windows with tabs in their title bar

Browser(title, count) {
    hwnd := Win(title)
    tabs[hwnd] := count
    return hwnd
}

BrowserPart(wParam, lParam, message, hwnd) {
    if (hwnd = allTitle) {
        return 2
    }
    if (!tabs.Has(hwnd)) {
        return
    }
    WinGetPos(&x, &y, &w,, hwnd)
    x := (lParam << 48 >> 48) - x, y := (lParam << 32 >> 48) - y
    if (y < 4) {
        return 12                                                           ; the edge for resizing, also above the tabs
    }
    if (y >= 44) {
        return y < 110 && x > 420 ? 2 : 1                                   ; empty places beside the address bar and the bookmarks, or the page
    }
    if (x < tabs[hwnd] * 100) {
        return 1                                                            ; a tab
    }
    return x >= w - 46 ? 20 : x >= w - 92 ? 9 : x >= w - 138 ? 8 : 2        ; the three buttons, or the empty place
}

IsOpen(hwnd) => DllCall("IsWindowVisible", "Ptr", hwnd) != 0
Pause() => Sleep(CLICK_PAUSE_MS + 60)

; ---------------------------------------------------------------- the tests. Win() opens at 200,200 with 500x400 inside

ClosesOne() {
    a := AppWindow("A",, "x100 y100 w500 h300 NA"), b := AppWindow("B",, "x700 y100 w500 h300 NA")
    MiddleClick(300, 115)
    Expect(Within(() => !IsOpen(a)) < 9999, true, "A closes")
    Expect(IsOpen(b), true, "B is open")
}

InsideNothing() {
    a := AppWindow("A",, "x100 y100 w500 h300 NA")
    MiddleClick(300, 250), Pause()
    Expect(IsOpen(a), true, "after a click inside")
    MiddleClick(1500, 900), Pause()
    Expect(IsOpen(a), true, "after a click on the empty desktop")
}

MayRefuse() {
    asked := 0
    a := Win("A"), GuiFromHwnd(a).OnEvent("Close", (*) => (asked += 1, true))
    MiddleClick(400, 215), Sleep(100)
    Expect(asked " " IsOpen(a), "1 1", "asked, and still open")
}

MovedAway() {
    a := Win("A")
    MiddleClick(400, 215, 460, 215), Pause()
    Expect(IsOpen(a), true, "let go further along the title bar")
    MiddleClick(400, 215, 400, 500), Pause()
    Expect(IsOpen(a), true, "let go inside")
    MiddleClick(400, 215, 405, 218), Sleep(100)
    Expect(IsOpen(a), false, "let go almost at the same place: open")
}

TabsAreTabs() {
    a := Browser("Browser", 2)
    MiddleClick(350, 220), Pause()
    Expect(IsOpen(a), true, "after a click on a tab")
    MiddleClick(350, 201), Pause()
    Expect(IsOpen(a), true, "after a click on the edge above a tab")
    MiddleClick(500, 201), Sleep(100)
    Expect(IsOpen(a), false, "after a click on the edge above the empty place: open")
    b := Browser("Other", 2), Pause()
    MiddleClick(500, 220), Sleep(100)
    Expect(IsOpen(b), false, "after a click on the empty place: open")
}

BesideTheBookmarks() {
    a := Browser("Browser", 2)
    for y in [246, 262, 300] {
        Expect(PartAt(650, y, &hwnd), 2, "what the browser says " y - 200 " px below its top")
        MiddleClick(650, y), Pause()
        Expect(IsOpen(a), true, "after a click there")
    }
}

; Windows Terminal is built like this: WindowFromPoint misses its tabs. Here a layered window does the same.
TabsInside() {
    global allTitle := Win("Terminal")
    strip := Gui("-Caption +E0x80000 +Parent" allTitle, "Tabs"), strip.Show("x0 y0 w250 h40 NA")
    WinGetPos(&x, &y,,, strip)
    Expect(DllCall("WindowFromPoint", "Int64", (y + 10) << 32 | (x + 100), "Ptr"), allTitle, "what WindowFromPoint finds")
    Expect(PartAt(x + 100, y + 10, &hwnd) " " (hwnd = allTitle), "1 1", "on a tab")
    MiddleClick(x + 100, y + 10), Pause()
    Expect(IsOpen(allTitle), true, "after a click on a tab")
    WinSetEnabled(false, strip)
    Expect(PartAt(x + 100, y + 10, &hwnd), 2, "where something inside is switched off, the window itself")
    WinSetEnabled(true, strip), WinSetExStyle("+0x20", strip)
    Expect(PartAt(x + 100, y + 10, &hwnd), 2, "where something inside lets clicks through")
    MiddleClick(x + 300, y + 10), Sleep(100)
    Expect(IsOpen(allTitle), false, "after a click beside the tabs: open")
    allTitle := 0
}

QuickTabs() {
    a := Browser("Browser", 2)
    MiddleClick(350, 220), tabs[a] := 1    ; The browser closes that tab
    Loop 3 {
        Sleep(60), MiddleClick(350, 220)
    }
    Sleep(100)
    Expect(IsOpen(a), true, "after three more clicks at the same place")
    Pause(), MiddleClick(350, 220), Sleep(100)
    Expect(IsOpen(a), false, "after a pause: open")
}

Neighbor() {
    global CLICK_PAUSE_MS := 700    ; The other window needs a moment to spread out
    a := Open("A"), b := Open("B")
    Settle()
    Expect(At(a) At(b), LEFT RIGHT, "before")
    MiddleClick(640, 15)
    Expect(Within(() => (Tidy(), At(b) = FULL)) < 400, true, "A closes and B spreads out")
    MiddleClick(640, 15), Sleep(100)
    Expect(IsOpen(a) " " IsOpen(b), "0 1", "A and B after a second click")
    Pause(), MiddleClick(640, 15), Sleep(100)
    Expect(IsOpen(b), false, "B after a pause: open")
    CLICK_PAUSE_MS := 250
}

EndsScrolling() {
    a := Win("A")
    MiddleClick(400, 450), Pause()
    MiddleClick(400, 215), Pause()
    Expect(IsOpen(a), true, "after the click that ends it")
    MiddleClick(400, 215), Sleep(100)
    Expect(IsOpen(a), false, "after the next one: open")
    b := Win("B"), Pause()
    MiddleClick(400, 450, 430, 500), Pause()    ; Held down and moved, for example to turn a model: nothing is left to end
    MiddleClick(400, 215), Sleep(100)
    Expect(IsOpen(b), false, "after dragging inside: open")
}

; What Frameless does to a window that can be resized
LoseTitleBar(hwnd) {
    DllCall("SetPropW", "Ptr", hwnd, "Str", "Frameless.OriginalStyle", "Ptr", WinGetStyle(hwnd))
    WinSetStyle("-0x400000", hwnd)
    WinGetPos(,, &w, &h, hwnd)
    DllCall("SetWindowRgn", "Ptr", hwnd, "Ptr", DllCall("CreateRectRgn", "Int", 4, "Int", 4, "Int", w - 4, "Int", h - 4, "Ptr"), "Int", 1)
    return hwnd
}

LostTitleBar() {
    a := LoseTitleBar(Win("A"))
    MiddleClick(400, 240), Pause()
    Expect(IsOpen(a), true, "36 px below the top")
    MiddleClick(400, 214), Sleep(100)
    Expect(IsOpen(a), false, "10 px below the top: open")

    labeled := LoseTitleBar(AppWindow("L",, "x200 y200 w500 h400 NA", "label")), Pause()
    Expect(WinGetClass(DllCall("WindowFromPoint", "Int64", 214 << 32 | 400, "Ptr")), "Static", "there is a label")
    MiddleClick(400, 214), Sleep(100)
    Expect(Within(() => !IsOpen(labeled)) < 9999, true, "on a label at the top: closes")

    bar := MenuBar(), bar.Add("File", Menu())
    b := Win("B"), GuiFromHwnd(b).MenuBar := bar, LoseTitleBar(b), Pause()
    Expect(PartAt(400, 214, &hwnd), 5, "the menu bar")
    MiddleClick(400, 229), Pause()
    Expect(PartAt(400, 229, &hwnd) " " IsOpen(b), "1 1", "just below a menu bar")
    MiddleClick(400, 214), Sleep(100)
    Expect(IsOpen(b), false, "on the menu bar: open")
}

TabsBesideFrameless() {
    a := LoseTitleBar(Browser("Browser", 3))
    MiddleClick(350, 214), Pause()
    Expect(IsOpen(a), true, "after a click on a tab")
    MiddleClick(530, 214), Sleep(100)
    Expect(IsOpen(a), false, "after a click on the empty place: open")
}

NeverHadOne() {
    a := Win("A", "-Caption"), WinGetPos(&x, &y,,, a)
    DllCall("SetPropW", "Ptr", a, "Str", "Frameless.OriginalStyle", "Ptr", WinGetStyle(a))
    Expect(PartAt(x + 100, y + 15, &hwnd), 1, "the inside")
    MiddleClick(x + 100, y + 15), Sleep(100)
    Expect(IsOpen(a), true)
}

OpensMeanwhile() {
    a := Win("A")
    Fake.pointer := {x: 400, y: 215}
    LookUnderPointer(), OnMiddleDown()
    b := Win("B", "+AlwaysOnTop")
    OnMiddleUp(), Sleep(100)
    Expect(IsOpen(a) " " IsOpen(b), "1 1", "the one that was pressed and the new one")
}

LeftAlone() {
    for class in ["Shell_SecondaryTrayWnd", "WorkerW", "UnrealWindow"] {
        hwnd := RawWindow(class, "X")
        Expect(PartAt(400, 215, &at) " " (at = hwnd), "2 1", class " has a title bar there")
        MiddleClick(400, 215), Pause()
        Expect(IsOpen(hwnd), true, class)
        CloseWindows()
    }
    video := Game()
    DllCall("SetPropW", "Ptr", video, "Str", "Frameless.OriginalStyle", "Ptr", 0xCF0000)
    MiddleClick(400, 5), Pause()
    Expect(IsOpen(video), true, "a video that Frameless had seen before it went full screen")
}

WaitsForDialog() {
    behind := Win("Behind"), front := Win("Front")
    WinSetEnabled(false, front)
    MiddleClick(400, 215), Pause()
    Expect(IsOpen(front) " " IsOpen(behind), "1 1", "the window and the one behind it")
    WinSetEnabled(true, front)
    MiddleClick(400, 215), Sleep(100)
    Expect(IsOpen(front) " " IsOpen(behind), "0 1", "when the dialog is gone")
}

GreyedOut() {
    a := Win("A")
    DllCall("EnableMenuItem", "Ptr", DllCall("GetSystemMenu", "Ptr", a, "Int", 0, "Ptr"), "UInt", 0xF060, "UInt", 1)
    MiddleClick(400, 215), Sleep(100)
    Expect(IsOpen(a), true)
}

DoesNotAnswer() {
    hung := AppWindow("Hung",, "x100 y100 w500 h300 NA", "hang")
    Sleep(500)
    Fake.pointer := {x: 300, y: 115}
    start := A_TickCount
    LookUnderPointer()
    Expect(A_TickCount - start < 250, true, "it took " A_TickCount - start " ms")
    MiddleClick(300, 115), Sleep(100)
    Expect(IsOpen(hung), true)
}

AnswerTooLate() {
    a := Win("A")
    Fake.pointer := {x: 400, y: 215}
    LookUnderPointer(), OnMiddleUp(), Sleep(100)
    Expect(IsOpen(a), true)
}

Watching() {
    MouseHook() {
        KeyHistory()
        return RegExReplace(ControlGetText("Edit1", A_ScriptHwnd), "s).*Mouse hook: (\w+).*", "$1")
    }
    WatchMiddleButton()
    Expect(MouseHook(), "yes", "normally")
    playing := Game(), WatchMiddleButton()
    Expect(MouseHook(), "no", "while a game fills the screen")
    Fake.active := RawWindow("UnrealWindow", "X"), WatchMiddleButton()
    Expect(MouseHook(), "no", "while a game in a window is in front")
    Fake.active := Win("A"), WatchMiddleButton()
    Expect(MouseHook(), "yes", "after it")
    SetMiddleClick(false)
    Expect(MouseHook(), "no", "switched off")
    SetMiddleClick(true)
    Expect(MouseHook(), "yes", "switched on again")
    WinHide(A_ScriptHwnd)
}

Interrupted() {
    a := Win("A")
    Fake.active := a, WatchMiddleButton()
    Fake.pointer := {x: 400, y: 215}
    LookUnderPointer(), OnMiddleDown()
    playing := Game(), WatchMiddleButton()
    GuiFromHwnd(playing).Hide(), Fake.active := a, WatchMiddleButton()
    OnMiddleUp(), Sleep(100)
    Expect(IsOpen(a), true)
}

TrayMenu() {
    static MF_BYPOSITION := 0x400, WM_COMMAND := 0x111, CLOSES := "Close windows with a middle click", PAUSE := "Pause tiling"
    Tray.DefineProp("Update", {Call: RealTrayUpdate}), Tray.SetUp()
    Find(text) {    ; Position of the item whose text starts like this
        Loop DllCall("GetMenuItemCount", "Ptr", A_TrayMenu.Handle) {
            label := Buffer(200, 0), DllCall("GetMenuStringW", "Ptr", A_TrayMenu.Handle, "UInt", A_Index - 1, "Ptr", label, "Int", 99, "UInt", MF_BYPOSITION)
            if (InStr(StrGet(label), text) = 1) {
                return A_Index - 1
            }
        }
        return -1
    }
    IsChecked(text) => (DllCall("GetMenuState", "Ptr", A_TrayMenu.Handle, "UInt", Find(text), "UInt", MF_BYPOSITION, "UInt") & 8) != 0
    Click(text) => (PostMessage(WM_COMMAND, DllCall("GetMenuItemID", "Ptr", A_TrayMenu.Handle, "Int", Find(text), "UInt"),, A_ScriptHwnd), Sleep(100))
    Expect(IsChecked(CLOSES) " " IsChecked(PAUSE), "1 0", "at first")
    Click(CLOSES)
    Expect(middleCloses " " IsChecked(CLOSES), "0 0", "after a click on it")
    Click(CLOSES)
    Expect(middleCloses " " IsChecked(CLOSES), "1 1", "after another one")
    Click(PAUSE)
    Expect(paused " " IsChecked(PAUSE) " " IsChecked(CLOSES), "1 1 1", "paused")
    Click(PAUSE)
    Expect(paused " " IsChecked(PAUSE), "0 0", "resumed")
    Tray.DefineProp("Update", {Call: (this) => 0})
}

Remembered() {
    global middleCloses
    SetMiddleClick(false)
    middleCloses := "", LoadSettings()
    Expect(middleCloses, false, "after a restart")
    SetMiddleClick(true)
    middleCloses := "", LoadSettings()
    Expect(middleCloses, true, "and back")
    IniWrite("perhaps", SETTINGS_FILE, "AutoTiler", "MiddleClickCloses"), LoadSettings()
    Expect(middleCloses, true, "something else in the file")
    FileDelete(SETTINGS_FILE), middleCloses := "", LoadSettings()
    Expect(middleCloses, true, "without a file")
}
