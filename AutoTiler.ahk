/*
 * AutoTiler: dynamic tiling for Windows 11 with virtual desktops
 *
 * The windows on each screen always share all of it:
 *   Big (landscape) screen   one window fills it, two take halves, three take thirds
 *   Portrait screen          one window fills it, two take the top and bottom half
 *   Both full                the next window goes to the next virtual desktop, or the windows here are divided further;
 *                            choose which from the tray icon
 * The layout adjusts itself when a window opens, closes, or is minimized, moved or resized.
 *
 * Shortcuts (press Ctrl+Win+A to see them all)
 *   Ctrl+Win+P    Pause or resume tiling
 *   Ctrl+Win+R    Put every window on this desktop back in the grid, with equal sizes
 *   Ctrl+Win+T    Take the active window out of the grid and keep it in front, or put it back
 *   Ctrl+Win+A    See, add and remove shortcuts. Those for apps are kept in shortcuts.txt, next to this file
 *   Win+F1..F9    Go to virtual desktop 1..9
 *
 * Windows' own shortcuts move a window to another tile
 *   Win+Left, Win+Right                 First or last tile on its screen
 *   Win+Shift+Left, Win+Shift+Right     The other screen
 *
 * Dragging a window by its title bar takes it out of the grid. It floats where you drop it, and only that window does.
 * A middle click on a title bar closes the window, the way it closes a tab in a browser.
 *
 * How it works: Tidy() compares the windows that are really on screen with the places it remembers and corrects
 * the difference. It runs when something happens, and a few times a second anyway, so nothing stays out of step.
 */

#Requires AutoHotkey v2.0
#SingleInstance Force
#HotIfTimeout 300    ; The mouse waits while LookUnderPointer() answers, but never longer than this

VERSION := "1.2.0"

; =========================
; SETTINGS
; =========================

MAX_COLUMNS := 3             ; Windows side by side on a landscape screen
MAX_ROWS := 2                ; Windows on top of each other on a portrait screen
GAP_PX := 0                  ; Space around and between windows
NEW_WINDOW_DELAY_MS := 150   ; Let a new window finish drawing its frame before it is tiled
DESKTOP_SETTLE_MS := 300     ; After a switch to another desktop, wait until its windows have appeared
SCREENS_SETTLE_MS := 800     ; After a screen has come, gone or changed size, wait until Windows is done with it
CHECK_EVERY_MS := 250        ; How often to look, even if Windows has not reported anything
INSIST_MS := 10000           ; An app that leaves its tile again within this time counts as insisting on its place
PULL_OUT_PX := 32            ; How far you have to drag a window to take it out of the grid. Less counts as a shaky click
CLICK_PAUSE_MS := 700        ; A middle click closes a window only this long after the last one, so that closing several tabs
                             ; quickly, or a double click, never closes more than was meant
SCROLL_PAUSE_MS := 10000     ; Nor this soon after one inside the same window: the first may have started automatic scrolling
CLICK_SLACK_PX := 10         ; How far the pointer may move while the button is down
TITLE_ROW_PX := 44           ; A title bar is no further than this from the top of its window. Firefox also calls the empty places
                             ; beside the address bar and the bookmarks a title bar, and a near miss there must not close it

; What happens when every tile on a desktop is taken. Choose it from the tray icon; the choice is kept in settings.ini.
;   "next desktop"    A new window goes to the next virtual desktop
;   "divide"          It stays here, and the windows that are here are divided further
whenFull := "next desktop"
SETTINGS_FILE := A_ScriptDir "\settings.ini"

; Does a middle click on a title bar close the window? Switch it on and off from the tray icon; also kept in settings.ini.
middleCloses := true

; Programs that are never tiled (lowercase)
IGNORED_PROCESSES := [
    "searchhost.exe",
    "startmenuexperiencehost.exe",
    "shellexperiencehost.exe",
    "lockapp.exe",
    "snippingtool.exe",
    "screenclippinghost.exe",
    "taskmgr.exe",
    "powertoys.exe",
    "steamwebhelper.exe"
]

; Window classes that are never tiled: parts of the Windows shell, dialogs, the stand-in for an app that does not respond,
; and a script's own debug window
IGNORED_CLASSES := [
    "Shell_TrayWnd",
    "Shell_SecondaryTrayWnd",
    "Progman",
    "WorkerW",
    "Windows.UI.Core.CoreWindow",
    "Xaml_WindowedPopupClass",
    "ApplicationManager_DesktopShellWindow",
    "#32770",
    "Ghost",
    "AutoHotkey"
]

; Games are never tiled. They are recognized by Windows' own list of games, by their folder, or by the window class of their
; engine. Programs in those folders that are not games go in NOT_GAMES. (Folders and programs in lowercase)
GAME_FOLDERS := ["\steamapps\common\", "c:\games\"]
GAME_CLASSES := ["UnrealWindow", "UnityWndClass", "SDL_app", "Valve001"]
NOT_GAMES := ["blender.exe"]

; The tiler's own shortcuts. Those for apps are in shortcuts.txt; press Ctrl+Win+A to add one. ^ is Ctrl, # is Win, and $
; stops Win+F1 from opening Windows' help.
SHORTCUTS := [
    {key: "^#p", label: "Ctrl+Win+P", does: "Pause or resume tiling", run: TogglePause},
    {key: "^#r", label: "Ctrl+Win+R", does: "Put every window on this desktop back in the grid", run: Retile},
    {key: "^#t", label: "Ctrl+Win+T", does: "Take the active window out of the grid, or put it back", run: ToggleFloat},
    {key: "^#a", label: "Ctrl+Win+A", does: "See, add and remove shortcuts", run: (*) => ShortcutWindow.Open(true)}
]
Loop 9 {
    SHORTCUTS.Push({key: "$#F" A_Index, label: "Win+F" A_Index, does: "Go to desktop " A_Index, run: GoToDesktop.Bind(A_Index)})
}

; =========================
; WHAT THE SHORTCUTS DO
; =========================

paused := false
expected := 0    ; {app, until}: an app that was started with a shortcut, and whose window has not opened yet

; Puts every window on this desktop back in the grid, in the same order and with equal sizes. Extra windows go to the
; next desktop, but you stay here.
Retile(*) {
    UsePixels()
    screens := GetScreens(true)
    desk := Desktops.CurrentId()
    ForgetShares(desk)
    for hwnd in WinGetList() {
        if (IsFloating(hwnd)) {
            StopFloating(hwnd)
        }
        if (IsInGrid(hwnd, desk)) {
            place := places[hwnd]
            place.target := 0    ; Also gives an app that insisted on its own place another chance
            if (IsMaximized(hwnd) && CanTile(hwnd)) {
                Unmaximize(hwnd)
                place.restoring := true
            }
            if (!ScreenByKey(screens, place.screen)) {
                places.Delete(hwnd)    ; Its screen is away: use the ones that are left
            }
        }
    }
    Tidy(true, false, true)
}

; Takes the active window out of the grid and keeps it in front of the others, or puts it back
ToggleFloat(*) {
    static WS_EX_TOPMOST := 0x8

    UsePixels()
    hwnd := Sys.Active()
    if (!hwnd) {
        return
    }
    if (IsFloating(hwnd) || (IsResizable(hwnd) && WinGetExStyle(hwnd) & WS_EX_TOPMOST)) {
        StopFloating(hwnd)
    } else if (IsInGrid(hwnd, Desktops.CurrentId()) && !IsFullscreen(hwnd)) {
        StartFloating(hwnd, ScreenOf(hwnd, GetScreens(true)))
    } else if (!CanTile(hwnd)) {
        Notice.Show("This window stays out of the grid")
        return
    }
    Tidy(true)
}

IsResizable(hwnd) => (WinGetStyle(hwnd) & 0x40000) != 0

; A floating window carries a mark, so it is still known after a restart of the tiler
IsFloating(hwnd) => DllCall("GetPropW", "Ptr", hwnd, "Str", "AutoTiler.Float", "Ptr") != 0

; Takes a window out of the grid, to the middle of the screen. If the user has just dropped it, it stays there instead. A tile
; can be as tall or as wide as the screen, so it may have to shrink; then the pointer keeps its place on the title bar.
StartFloating(hwnd, screen, pointer := 0) {
    static SHARE := 0.6    ; Of the screen, at most

    rect := VisibleRect(hwnd)
    if (!rect) {
        return
    }
    if (IsMaximized(hwnd)) {
        Unmaximize(hwnd)
    }
    w := Min(rect.w, Round(screen.w * SHARE))
    h := Min(rect.h, Round(screen.h * SHARE))
    if (pointer) {
        along := Max(0, Min((pointer.x - rect.x) / rect.w, 1))
        spot := {x: rect.x + Round(along * (rect.w - w)), y: rect.y, w: w, h: h}
    } else {
        spot := {x: screen.x + (screen.w - w) // 2, y: screen.y + (screen.h - h) // 2, w: w, h: h}
    }
    if (places.Has(hwnd)) {
        places[hwnd].here := false
    }
    DllCall("SetPropW", "Ptr", hwnd, "Str", "AutoTiler.Float", "Ptr", 1)    ; LayerFloating() brings it to the front
    PlaceVisible(hwnd, spot)
}

; Lets a window back into the grid. If it has been taken to another screen meanwhile, it joins the windows there.
StopFloating(hwnd) {
    DllCall("RemovePropW", "Ptr", hwnd, "Str", "AutoTiler.Float", "Ptr")
    KeepOnTop(hwnd, false)
    screens := GetScreens()
    rect := VisibleRect(hwnd)
    if (rect && screens.Length && !IsMinimized(hwnd)) {
        landed[hwnd] := {x: rect.x + rect.w // 2, y: rect.y + rect.h // 2}
        if (places.Has(hwnd) && places[hwnd].screen != ScreenOf(hwnd, screens).key) {
            places.Delete(hwnd)
        }
    }
    Kick(80)
}

KeepOnTop(hwnd, on) {
    static HWND_TOPMOST := -1, HWND_NOTOPMOST := -2

    PutBehind(hwnd, on ? HWND_TOPMOST : HWND_NOTOPMOST)
}

; Moves a window behind another one, with its dialogs and whatever else belongs to it. If that other one is not always on top,
; they are not any more either. Each is moved by itself: when Windows moves them as a group, it can put a dialog behind its
; window, or leave the window where it is.
PutBehind(hwnd, other) {
    static SWP_NOSIZE := 0x1, SWP_NOMOVE := 0x2, SWP_NOACTIVATE := 0x10, SWP_NOOWNERZORDER := 0x200, SWP_ASYNCWINDOWPOS := 0x4000

    group := []
    before := DetectHiddenWindows(true)    ; Windows' own helpers for text input are hidden
    for each in WinGetList() {             ; From front to back
        if (IsOwnedBy(each, hwnd)) {
            group.InsertAt(1, each)
        }
    }
    DetectHiddenWindows(before)
    group.InsertAt(1, hwnd)    ; It comes first, and each of the others in front of the last one
    noWait := Responds(hwnd) ? 0 : SWP_ASYNCWINDOWPOS    ; An app that is busy cannot hold up the tiler
    for each in group {
        DllCall("SetWindowPos", "Ptr", each, "Ptr", other, "Int", 0, "Int", 0, "Int", 0, "Int", 0
            , "UInt", SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE | SWP_NOOWNERZORDER | noWait)
    }
}

; Does a window belong to that other one, like a dialog, or a dialog of a dialog?
IsOwnedBy(hwnd, other) {
    static GW_OWNER := 4

    while (hwnd := DllCall("GetWindow", "Ptr", hwnd, "UInt", GW_OWNER, "Ptr")) {
        if (hwnd = other) {
            return true
        }
    }
    return false
}

; Keeps the floating windows in front of the grid, but not of everything. The full-screen program you are using covers them, as
; it covers any window. And one that covers its screen itself is not kept on top, or you could not get to the others.
LayerFloating(screens, covered) {
    static WS_EX_TOPMOST := 0x8

    active := Sys.Active()
    windows := WinGetList()    ; From front to back
    Loop windows.Length {
        at := windows.Length + 1 - A_Index    ; The last one first, so that they keep their order
        hwnd := windows[at]
        if (!IsFloating(hwnd) || IsMinimized(hwnd)) {
            continue
        }
        cover := covered.Get(ScreenOf(hwnd, screens).key, 0)
        if (cover && cover != hwnd) {
            if (cover = active && at < IndexOf(windows, cover)) {
                PutBehind(hwnd, cover)
            }
            continue
        }
        try {
            onTop := (WinGetExStyle(hwnd) & WS_EX_TOPMOST) != 0
            if (onTop = (IsMaximized(hwnd) || IsFullscreen(hwnd))) {
                KeepOnTop(hwnd, !onTop)
            }
        }    ; Otherwise it has just closed
    }
}

; Chooses what happens when every tile is taken, and remembers it
SetWhenFull(choice) {
    global whenFull := choice

    try {
        IniWrite(choice, SETTINGS_FILE, "AutoTiler", "WhenFull")
    }
    Tray.Update()
    Notice.Show(choice = "divide" ? "When full: keep dividing this desktop" : "When full: use the next desktop")
    if (!paused) {
        Tidy(true, false)
    }
}

; Chooses whether a middle click on a title bar closes the window, and remembers it
SetMiddleClick(closes) {
    global middleCloses := closes

    try {
        IniWrite(closes ? "yes" : "no", SETTINGS_FILE, "AutoTiler", "MiddleClickCloses")
    }
    WatchMiddleButton()
    Tray.Update()
    Notice.Show(closes ? "A middle click on a title bar closes the window" : "A middle click closes no windows")
}

LoadSettings() {
    global whenFull, middleCloses

    choice := IniRead(SETTINGS_FILE, "AutoTiler", "WhenFull", "")
    whenFull := choice = "divide" ? "divide" : "next desktop"
    middleCloses := IniRead(SETTINGS_FILE, "AutoTiler", "MiddleClickCloses", "") != "no"
}

TogglePause(*) {
    global paused := !paused, dropped := 0

    Tray.Update()
    Notice.Show(paused ? "Tiling is paused" : "Tiling is on")
    if (!paused) {
        places.Clear()     ; Windows may have moved meanwhile: take them over as they are now
        shares.Clear()
        visited.Clear()
        Tidy()
    }
}

; Goes to a virtual desktop, counted from 1. Makes the ones that are missing.
GoToDesktop(number, *) {
    count := Desktops.Count()
    while (count > 0 && count < number && Desktops.Create()) {
        count += 1
    }
    if (count < number) {
        Notice.Show("Windows' desktops do not answer right now")
        return
    }
    SwitchTo(number - 1)
    SetTimer(FocusFrontWindow, -120)
}

SwitchTo(index) {
    if (Desktops.Current() != index) {
        Desktops.Go(index)
    }
    Notice.Show("Desktop " index + 1)
}

; After a switch, what you type has to go to the window you see in front, not to the one you left. Windows of the old
; desktop can still be visible, and activating one of them would take you back, so every window is asked for its desktop.
FocusFrontWindow() {
    current := Desktops.Current()
    active := Sys.Active()
    if (active && Desktops.Of(active) = current) {
        return
    }
    before := DetectHiddenWindows(true)    ; The new ones may not be visible yet
    front := 0
    for hwnd in WinGetList() {
        if (IsAppWindow(hwnd) && !IsMinimized(hwnd) && Desktops.Of(hwnd) = current) {
            front := hwnd
            break
        }
    }
    DetectHiddenWindows(before)
    if (front || (front := WinExist("ahk_class Progman"))) {    ; On an empty desktop, the background
        Sys.Activate(front)
    }
}

; Is this a window that a person would call a window: with a title, not a tool or part of another one?
IsAppWindow(hwnd) {
    static WS_EX_TOOLWINDOW := 0x80, WS_EX_NOACTIVATE := 0x8000000, GW_OWNER := 4

    try {
        return DllCall("IsWindowVisible", "Ptr", hwnd) && WinGetTitle(hwnd) != ""
            && !(WinGetExStyle(hwnd) & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE))
            && !DllCall("GetWindow", "Ptr", hwnd, "UInt", GW_OWNER, "Ptr")
    }
    return false
}

; Goes to an app's window, on whatever desktop it is, or starts the app
OpenApp(app, *) {
    global expected

    if (hwnd := FindAppWindow(app)) {
        index := Desktops.Of(hwnd)
        if (index >= 0 && index != Desktops.Current()) {
            SwitchTo(index)
            SetTimer(() => Sys.Activate(hwnd), -120)    ; Its desktop has to appear first
        } else {
            Sys.Activate(hwnd)
        }
    } else if (RegExMatch(app.run, "i)^[a-z]:\\|^\\\\") && !FileExist(app.run)) {
        Notice.Show(app.name " was not found at " app.run)
    } else if (Sys.Launch(app.run, app.args)) {
        expected := {app: app, until: A_TickCount + 20000}
    } else {
        Notice.Show(app.name " could not be started")
    }
}

; The front window of an app, preferably on this desktop. A window that is always on top, like a picture-in-picture
; video, is the last choice.
FindAppWindow(app) {
    static WS_EX_TOPMOST := 0x8

    before := DetectHiddenWindows(true)    ; Windows on other desktops count as hidden
    best := 0
    bestScore := 0
    for hwnd in WinGetList() {
        if (!IsAppWindow(hwnd) || !BelongsTo(hwnd, app)) {
            continue
        }
        here := !IsCloaked(hwnd)
        onTop := (WinGetExStyle(hwnd) & WS_EX_TOPMOST) && !IsFloating(hwnd)
        score := 1 + here + (onTop ? 0 : 2)
        if (score > bestScore && (here || Desktops.Of(hwnd) >= 0)) {
            best := hwnd
            bestScore := score
        }
    }
    DetectHiddenWindows(before)
    return best
}

; Is this the first window of the app that was started with a shortcut? You asked for it, so it may take the focus.
IsExpected(hwnd) {
    global expected

    if (!expected || A_TickCount > expected.until) {
        return false
    }
    if (BelongsTo(hwnd, expected.app)) {
        expected := 0
        return true
    }
    return false
}

; =========================
; SHORTCUTS FOR APPS
; =========================

SHORTCUT_FILE := A_ScriptDir "\shortcuts.txt"
FIRST_SHORTCUTS := "
(
; Shortcuts of the tiler, one per line:   keys = what to open | name
; Keys: Win, Ctrl, Alt and Shift joined by +, then one more key.
; What to open: a program, file, folder or web address. If a program is already open, the shortcut goes to its window.
; The easy way to add one is Ctrl+Win+A. Changes made here work as soon as the file is saved.

Win+F = firefox.exe | Firefox
Win+Enter = wt.exe | Terminal
Win+B = C:\Program Files (x86)\Steam\steamapps\common\Blender\blender.exe | Blender
Win+C = %LOCALAPPDATA%\Programs\Microsoft VS Code\Code.exe | VS Code
)"

appShortcuts := []      ; What the file says: {keys, app}. Keys are written the way AutoHotkey does it, like "#f"
shortcutFileAt := ""    ; When the file was changed last, as far as the tiler knows

; Reads the file and switches its shortcuts on. Writes the file first if there is none.
LoadShortcuts(announce := false) {
    global appShortcuts, shortcutFileAt

    try {
        if (!FileExist(SHORTCUT_FILE)) {
            FileAppend(StrReplace(FIRST_SHORTCUTS, "`n", "`r`n") "`r`n", SHORTCUT_FILE, "UTF-8")
        }
        changedAt := FileGetTime(SHORTCUT_FILE)
        wanted := ReadShortcuts(FileRead(SHORTCUT_FILE, "UTF-8"), &mistakes)
        shortcutFileAt := changedAt
    } catch {
        return    ; Another program is using the file just now. The next look at it will do
    }
    for shortcut in appShortcuts {
        if (!FindShortcut(wanted, shortcut.keys)) {
            Sys.Unbind(shortcut.keys)
        }
    }
    for shortcut in wanted {
        try {
            Sys.Bind(shortcut.keys, OpenApp.Bind(shortcut.app))
        }
    }
    appShortcuts := wanted
    ShortcutWindow.ShowList()

    if (mistakes != "") {
        Notice.Show("shortcuts.txt: " (InStr(mistakes, ",") ? "lines " mistakes " do not work" : "line " mistakes " does not work"))
    } else if (announce) {
        Notice.Show("Shortcuts updated")
    }
}

; Notices when the file has been changed by hand. A file that changed this very second may not be complete yet.
CheckShortcutFile() {
    changedAt := FileExist(SHORTCUT_FILE) ? FileGetTime(SHORTCUT_FILE) : ""
    if (changedAt != shortcutFileAt && (changedAt = "" || DateDiff(A_Now, changedAt, "Seconds") >= 1)) {
        LoadShortcuts(true)
    }
}

; The shortcuts in a text. Mistakes gets the numbers of the lines that make no sense. The last line for the same keys wins.
ReadShortcuts(text, &mistakes) {
    list := []
    mistakes := ""
    Loop Parse, text, "`n", "`r" {
        line := Trim(A_LoopField)
        if (line = "" || SubStr(line, 1, 1) = ";") {
            continue
        }
        shortcut := ReadShortcut(line)
        if (!shortcut || KeysProblem(shortcut.keys) != "") {
            mistakes .= (mistakes = "" ? "" : ", ") A_Index
        } else if (at := FindShortcut(list, shortcut.keys)) {
            list[at] := shortcut
        } else {
            list.Push(shortcut)
        }
    }
    return list
}

; "Win+F = firefox.exe | Firefox" -> {keys, app}, or 0
ReadShortcut(line) {
    if (RegExMatch(line, "^((?:\+\s*=|[^=])+?)\s*=\s*([^|]+?)\s*(?:\|\s*(.*?)\s*)?$", &part) && (keys := ToHotkey(part[1])) != "") {
        return {keys: keys, app: AppFrom(part[2], part[3])}
    }
    return 0
}

FindShortcut(list, keys) {
    for i, shortcut in list {
        if (shortcut.keys = keys) {
            return i
        }
    }
    return 0
}

AddShortcut(keys, what, name) => ChangeShortcutFile(keys, KeysLabel(keys) " = " what " | " name)
RemoveShortcut(keys) => ChangeShortcutFile(keys, "")

; Replaces the line for these keys, adds one if there is none, or takes it out if the new line is empty. Everything else
; in the file stays as it is.
ChangeShortcutFile(keys, line) {
    text := ""
    Loop Parse, RTrim(FileRead(SHORTCUT_FILE, "UTF-8"), "`r`n"), "`n", "`r" {
        old := ReadShortcut(Trim(A_LoopField))
        if (!old || old.keys != keys) {
            text .= A_LoopField "`r`n"
        } else if (line != "") {
            text .= line "`r`n"
            line := ""
        }
    }
    if (line != "") {
        text .= line "`r`n"
    }
    file := FileOpen(SHORTCUT_FILE, "w", "UTF-8")
    file.Write(text)
    file.Close()
    LoadShortcuts()
}

; What to open, taken apart: {name, run, args, exe, id}. The program file (exe) or the id of a Store app says which
; windows belong to it. Files, folders and web addresses have neither.
AppFrom(what, name := "") {
    what := ExpandVariables(Trim(what))
    args := ""
    if (RegExMatch(what, '^"([^"]+)"\s*(.*)$', &part) || RegExMatch(what, "i)^(.+?\.exe)\s+(.+)$", &part)) {
        what := part[1]
        args := part[2]
    }
    exe := ""
    id := ""
    if (RegExMatch(what, "i)^shell:AppsFolder\\(.+!.+)$", &store)) {
        id := store[1]
    } else if (RegExMatch(what, "i)([^\\/]+\.exe)$", &file)) {
        exe := file[1] = "wt.exe" ? "WindowsTerminal.exe" : file[1]    ; wt.exe only starts the Terminal
    }
    return {name: name != "" ? name : NameOf(what), run: what, args: args, exe: exe, id: id}
}

; A name for something that is listed without one
NameOf(what) {
    if (RegExMatch(what, "i)^\w+://([^/]+)", &site)) {
        return site[1]
    }
    SplitPath(RTrim(what, "\"),,,, &name)
    return ProgramName(what) || StrTitle(name)
}

; What a program calls itself, for example "Firefox", or "" if it does not say
ProgramName(path) {
    size := DllCall("version\GetFileVersionInfoSizeW", "Str", path, "UInt*", 0, "UInt")
    info := Buffer(Max(size, 1))
    if (size && DllCall("version\GetFileVersionInfoW", "Str", path, "UInt", 0, "UInt", size, "Ptr", info)
        && DllCall("version\VerQueryValueW", "Ptr", info, "Str", "\VarFileInfo\Translation", "Ptr*", &language := 0, "UInt*", 0)) {
        entry := Format("\StringFileInfo\{:04X}{:04X}\FileDescription", NumGet(language, 0, "UShort"), NumGet(language, 2, "UShort"))
        if (DllCall("version\VerQueryValueW", "Ptr", info, "Str", entry, "Ptr*", &text := 0, "UInt*", 0)) {
            return Trim(StrGet(text))
        }
    }
    return ""
}

; %WinDir% -> C:\Windows
ExpandVariables(text) {
    size := DllCall("ExpandEnvironmentStringsW", "Str", text, "Ptr", 0, "UInt", 0, "UInt")
    expanded := Buffer(size * 2)
    DllCall("ExpandEnvironmentStringsW", "Str", text, "Ptr", expanded, "UInt", size)
    return StrGet(expanded)
}

; Does this window belong to an app?
BelongsTo(hwnd, app) {
    try {
        return (app.exe != "" && WinGetProcessName(hwnd) = app.exe) || (app.id != "" && Sys.AppIdOf(hwnd) = app.id)
    }
    return false
}

; =========================
; NAMES OF KEYS
; =========================

; "Win+Shift+S" -> "+#s", the way AutoHotkey writes it, or "" if that makes no sense
ToHotkey(name) {
    static SYMBOLS := Map("ctrl", "^", "alt", "!", "shift", "+", "win", "#")

    parts := StrSplit(name, "+", " `t")
    key := parts.Length ? parts.Pop() : ""
    held := ""
    for part in parts {
        symbol := SYMBOLS.Get(StrLower(part), "")
        if (symbol = "" || InStr(held, symbol)) {
            return ""
        }
        held .= symbol
    }
    if (key = "" || !(GetKeyVK(key) || GetKeySC(key))) {
        return ""
    }
    return InOrder(held) GetKeyName(key)
}

; "+#s" -> "Win+Shift+S"
KeysLabel(keys) {
    RegExMatch(keys, "^([$^!+#]*)(.+)$", &part)
    label := ""
    for modifier in [["^", "Ctrl"], ["#", "Win"], ["!", "Alt"], ["+", "Shift"]] {
        if (InStr(part[1], modifier[1])) {
            label .= modifier[2] "+"
        }
    }
    return label (StrLen(part[2]) = 1 ? StrUpper(part[2]) : part[2])
}

; Modifiers always in the same order, so that equal keys are written equally
InOrder(held) {
    ordered := ""
    for symbol in ["^", "!", "+", "#"] {
        if (InStr(held, symbol)) {
            ordered .= symbol
        }
    }
    return ordered
}

; Why these keys cannot be used for an app, or ""
KeysProblem(keys) {
    RegExMatch(keys, "^([$^!+#]*)(.+)$", &part)
    if (!InStr(part[1], "#") && StrLen(part[1]) < 2) {
        return "Hold the Win key too, or two of Ctrl, Alt and Shift."    ; Otherwise it would get in the way of typing
    }
    for shortcut in SHORTCUTS {
        if (LTrim(shortcut.key, "$") = keys) {
            return shortcut.label " belongs to the tiler: " shortcut.does "."
        }
    }
    if (keys = "#l") {
        return "Windows always uses Win+L to lock the PC."
    }
    if (RegExMatch(keys, "^\+?#(Left|Right|Up|Down)$")) {
        return KeysLabel(keys) " moves windows from tile to tile."
    }
    return ""
}

; What Windows itself uses these keys for, or "". They can be used for an app all the same.
WindowsUse(keys) {
    static USES := Map("#a", "quick settings", "#d", "showing the desktop", "#e", "File Explorer", "#g", "the Game Bar"
        , "#h", "voice typing", "#i", "Settings", "#k", "casting", "#m", "minimizing everything", "#n", "notifications"
        , "#p", "choosing a screen", "#q", "Search", "#r", "Run", "#s", "Search", "#t", "the taskbar", "#u", "accessibility"
        , "#v", "the clipboard history", "#w", "widgets", "#x", "its power menu", "#z", "snap layouts", "#Tab", "Task View"
        , "#Space", "the input language", "#.", "emoji", "#;", "emoji", "+#s", "screenshots", "#PrintScreen", "screenshots"
        , "^#d", "a new desktop", "^#F4", "closing a desktop", "^#q", "Quick Assist", "^#c", "color filters")

    return RegExMatch(keys, "^#\d$") ? "the apps on the taskbar" : USES.Get(keys, "")
}

; =========================
; KEEPING THE GRID TIDY
; =========================

; Where each window belongs: window -> {
;   desk, screen    its desktop (id) and screen (key)
;   order           its column, or its row on a portrait screen. They are sorted by this number, and windows with the same
;                   number share a column. Kept while a window is away, so it finds its place again
;   part            its position in that column, from top to bottom
;   here            is it in the grid right now? Not while it is minimized, hidden or floating
;   target          the tile it was last sent to, or 0
;   rest            where it came to rest, or 0 while it is on its way
;   sent, sentAt    how often it has been sent to this tile, and when it was sent last
;   sentFrom        where it was then
;   cloakedAt       since when it has been invisible without being hidden, or 0
;   restoring       it opened maximized and is being returned to its normal size
;   coveredOn       the screen (key) it was last seen covering, or ""
; }
places := Map()
shares := Map()     ; "desktop|screen" and "desktop|screen|order" -> sizes, after a window has been resized by hand
layouts := Map()    ; "desktop|screen" -> {of, tiles}: the tiles worked out last, and for which windows
waiting := Map()    ; window -> {since, next, desk}: windows that are not in the grid yet
visited := Map()    ; desktops that have been tidied since the tiler started

; Compares what is on the screen with the places it remembers, and corrects the difference. Costs little when nothing
; has changed, so it can run often. With force it also runs while tiling is paused. Without follow you stay on this
; desktop, even if your window has to go to another one. With even the columns get equal numbers of windows.
Tidy(force := false, follow := true, even := false) {
    static lastDesk := "", deskSince := 0, lastScreens := "", screensSince := 0

    if (paused && !force) {
        return
    }

    wasCritical := Critical()    ; A shortcut pressed meanwhile waits until this is done
    try {
        UsePixels()
        if (IsDragging()) {
            return    ; Its end calls again
        }
        screens := GetScreens(true)    ; Always the latest: with old ones, windows would be sent to a screen that is gone
        if (!screens.Length) {
            return    ; All of them are off or changing just now
        }
        layout := ""
        for screen in screens {
            layout .= Format("{}:{},{},{},{} ", screen.key, screen.x, screen.y, screen.w, screen.h)
        }
        if (layout != lastScreens) {
            lastScreens := layout
            screensSince := A_TickCount
            for hwnd, place in places {
                place.rest := 0    ; Windows moves windows around now. That does not count as the user's doing
                place.coveredOn := ""
            }
        }
        desk := Desktops.CurrentId()
        if (desk != lastDesk) {
            lastDesk := desk
            deskSince := A_TickCount
        }
        calmAt := Max(screensSince + SCREENS_SETTLE_MS, deskSince + DESKTOP_SETTLE_MS)
        if (!force && A_TickCount < calmAt) {
            Kick(calmAt - A_TickCount + 10)
            return
        }

        ForgetClosed()
        adopt := !visited.Has(desk)
        noRoom := Arrange(desk, screens, WindowsHere(desk, adopt || force), adopt,, even)
        visited[desk] := true
        if (noRoom.Length) {
            Overflow(noRoom, follow && !adopt && !noRoom.evicted)
        }
    } finally {
        Critical(wasCritical)
    }
}

; Runs Tidy() soon. Several reasons in a row lead to one run.
Kick(delay := 60) {
    SetTimer(TidySoon, -delay)
}

TidySoon() => Tidy()

ForgetClosed() {
    for list in [places, waiting, landed] {
        closed := []
        for hwnd in list {
            if (!DllCall("IsWindow", "Ptr", hwnd)) {
                closed.Push(hwnd)
            }
        }
        for hwnd in closed {
            list.Delete(hwnd)
        }
    }
}

IsInGrid(hwnd, desk) => places.Has(hwnd) && places[hwnd].here && places[hwnd].desk = desk

; The windows on the current desktop that belong in the grid, front to back. At once means that new windows do not have to
; wait.
WindowsHere(desk, atOnce := false) {
    now := A_TickCount    ; The same for all of them, so that windows which open together are ready together, in their order
    list := []
    visible := Map()
    for hwnd in WinGetList() {    ; Leaves out hidden windows and other desktops
        visible[hwnd] := true
        if (IsMinimized(hwnd)) {
            continue
        }
        if (IsInGrid(hwnd, desk)) {
            places[hwnd].cloakedAt := 0
            ; It stays in the grid when it goes full screen, although it drops its frame then
            if (CanTile(hwnd) || (IsFullscreen(hwnd) && !IsGame(hwnd))) {
                list.Push(hwnd)
            }
        } else if (IsReady(hwnd, desk, atOnce, now)) {
            list.Push(hwnd)
        }
    }
    for hwnd, place in places {
        ; Windows also hides the window of an app that does not respond, and shows a stand-in
        if (IsInGrid(hwnd, desk) && !visible.Has(hwnd) && (IsBrieflyCloaked(hwnd, place) || Sys.IsHung(hwnd))) {
            list.Push(hwnd)
        }
    }
    return list
}

; Is a window that is not in the grid ready to join it? A new one first gets a moment to finish drawing its frame; one
; that comes back does not need that.
IsReady(hwnd, desk, atOnce, now) {
    if (!CanTile(hwnd) || IsFullscreen(hwnd) || !HasTitle(hwnd)) {    ; Without a title it is not finished
        return false
    }
    if (!waiting.Has(hwnd)) {
        waiting[hwnd] := {since: now, next: 0, desk: ""}
    }
    age := now - waiting[hwnd].since
    if (age < NEW_WINDOW_DELAY_MS && !atOnce && !places.Has(hwnd)) {
        Kick(NEW_WINDOW_DELAY_MS - age + 10)
        return false
    }
    if (now < waiting[hwnd].next) {
        return false
    }
    if (waiting[hwnd].desk != desk) {    ; Asking Windows is slow, so once it is known to be here, that is remembered
        if (!Desktops.IsOn(hwnd, desk)) {
            waiting[hwnd].next := now + (age < 3000 ? 200 : 5000)
            return false
        }
        waiting[hwnd].desk := desk
    }
    return true
}

; While Windows switches desktops, a window can be invisible for a moment although it has not gone anywhere
IsBrieflyCloaked(hwnd, place) {
    if (!IsCloaked(hwnd) || IsMinimized(hwnd) || !DllCall("IsWindowVisible", "Ptr", hwnd)) {
        return false
    }
    if (!place.cloakedAt) {
        place.cloakedAt := A_TickCount
    }
    return A_TickCount - place.cloakedAt < 500
}

; Puts the given windows of a desktop into the grid, and returns the ones there is no room for. With adopt, windows
; keep the screen they are on and the order they are in; that is how the tiler takes over a desktop it has not seen yet.
; Elsewhere means that it is not the desktop you are looking at.
Arrange(desk, screens, windows, adopt := false, elsewhere := false, even := false) {
    present := Map()
    for hwnd in windows {
        present[hwnd] := true
    }
    groups := GroupsOf(desk, screens, present)
    covered := Map()
    if (!elsewhere) {
        if (FollowTheUser(desk, screens, groups)) {
            groups := GroupsOf(desk, screens, present)
        }
        covered := CoveredScreens(screens, desk)
    }
    evicted := Evict(screens, groups)
    if (even) {
        EvenOut(screens, groups)
    }
    noRoom := PlaceNewcomers(desk, screens, groups, windows, adopt, covered)
    noRoom.evicted := evicted
    for screen in screens {
        group := groups[screen.key]
        if (covered.Has(screen.key)) {
            for hwnd in group {
                if (IsFullscreen(hwnd)) {
                    places[hwnd].target := 0    ; When it is done, it goes back to its tile like any other window
                }
            }
        } else if (group.Length) {
            tiles := TilesFor(desk, screen, group)
            for i, hwnd in group {
                PutInPlace(hwnd, places[hwnd], tiles[i])
            }
        }
    }
    if (!elsewhere) {
        LayerFloating(screens, covered)
    }
    return noRoom
}

; The screens that a full-screen program covers: key -> its window. It need not be the active window: you may be using the other
; screen while a game waits on this one. Windows behind it are left alone until it is gone, because a game may change the
; resolution. A window of the grid in front of it takes the screen back.
CoveredScreens(screens, desk) {
    covered := Map()
    decided := Map()
    active := Sys.Active()
    if (IsFullscreen(active)) {
        key := ScreenOf(active, screens).key
        covered[key] := active
        decided[key] := true
    }
    for hwnd in WinGetList() {    ; From front to back
        if (IsMinimized(hwnd)) {
            continue
        }
        full := IsFullscreen(hwnd)
        if (full || IsInGrid(hwnd, desk)) {
            key := ScreenOf(hwnd, screens).key
            if (full && !decided.Has(key)) {
                covered[key] := hwnd
            }
            decided[key] := true
        }
    }
    return covered
}

; The windows that are in the grid now, in order, for each screen: screen key -> [window]
GroupsOf(desk, screens, present) {
    groups := Map()
    for screen in screens {
        groups[screen.key] := []
    }
    for hwnd, place in places {
        if (IsInGrid(hwnd, desk)) {
            if (!present.Has(hwnd)) {
                place.here := false
            } else if (groups.Has(place.screen)) {
                AddInOrder(groups[place.screen], hwnd)
            }    ; Otherwise its screen is away, and it is left alone until the screen returns
        }
    }
    return groups
}

; A strip is a column on a landscape screen, or a row on a portrait one. Only columns can hold more than one window.
; Returns the strips of a screen: [[window]]
StripsOf(group) {
    strips := []
    for i, hwnd in group {
        if (i = 1 || places[hwnd].order != places[group[i - 1]].order) {
            strips.Push([])
        }
        strips[strips.Length].Push(hwnd)
    }
    return strips
}

; Is there room for one more column or row? When windows are divided, a portrait screen takes any number of rows.
CanAddStrip(screen, strips) => strips.Length < screen.cap || (whenFull = "divide" && !screen.across)

; When windows are not to be divided any more, those that share a column or are in one too many lose their place. Returns
; whether there were any.
Evict(screens, groups) {
    evicted := false
    if (whenFull = "divide") {
        return false
    }
    for screen in screens {
        stay := []
        for i, strip in StripsOf(groups[screen.key]) {
            for j, hwnd in strip {
                if (i <= screen.cap && j = 1) {
                    stay.Push(hwnd)
                } else {
                    places.Delete(hwnd)
                    evicted := true
                }
            }
        }
        groups[screen.key] := stay
    }
    return evicted
}

; Gives every column of a landscape screen the same number of windows, or one more in the last ones, in the same order
EvenOut(screens, groups) {
    for screen in screens {
        group := groups[screen.key]
        if (!screen.across || group.Length <= StripsOf(group).Length) {
            continue
        }
        columns := Min(group.Length, screen.cap)
        at := 0
        Loop columns {
            order := NextOrder()
            Loop group.Length // columns + (A_Index > columns - Mod(group.Length, columns)) {
                place := places[group[++at]]
                place.order := order
                place.part := NextOrder()
            }
        }
    }
}

; Finds a place for the windows that are not in the grid yet
PlaceNewcomers(desk, screens, groups, windows, adopt, covered) {
    newcomers := []
    Loop windows.Length {
        hwnd := windows[windows.Length + 1 - A_Index]    ; From back to front: the oldest first
        if (!IsInGrid(hwnd, desk) && !IsFloating(hwnd)) {    ; The user may have taken it out of the grid just now
            newcomers.Push(hwnd)
        }
    }
    if (adopt) {
        newcomers := ByPosition(newcomers, screens)
        standing := SpotsAsTheyStand(newcomers, screens)
    }

    undecided := []
    for hwnd in newcomers {
        place := places.Get(hwnd, 0)
        spot := 0
        if (place && place.desk = desk) {
            spot := {key: place.screen, order: place.order, part: place.part}    ; It is back
        } else if (adopt) {
            spot := standing[hwnd]
        } else if (landed.Has(hwnd)) {
            spot := FindRoom([ScreenAt(screens, landed[hwnd].x, landed[hwnd].y)], groups, Map())
        } else if (IsMaximized(hwnd)) {
            Unmaximize(hwnd)    ; It opened that way because it was closed that way
        }
        if (spot && HasRoom(spot, screens, groups)) {
            Join(hwnd, desk, spot, groups, !adopt && !place)
        } else {
            undecided.Push(hwnd)
        }
    }

    noRoom := []
    for hwnd in undecided {
        if (spot := FindRoom(screens, groups, covered)) {
            Join(hwnd, desk, spot, groups, !adopt)
        } else if (!IsMaximized(hwnd)) {    ; A maximized window needs no tile until it is restored
            noRoom.Push(hwnd)
        }
    }
    return noRoom
}

; Can a window go to this spot? It may have been taken while the window was away.
HasRoom(spot, screens, groups) {
    screen := ScreenByKey(screens, spot.key)
    if (!screen) {
        return false
    }
    strips := StripsOf(groups[spot.key])
    for strip in strips {
        if (places[strip[1]].order = spot.order) {
            return whenFull = "divide" && screen.across
        }
    }
    return CanAddStrip(screen, strips)
}

Join(hwnd, desk, spot, groups, opened) {
    if (desk = Desktops.CurrentId() && IsExpected(hwnd) && !Quiet()) {
        Sys.Activate(hwnd)
    }
    places[hwnd] := {desk: desk, screen: spot.key, order: spot.order, part: spot.HasOwnProp("part") ? spot.part : NextOrder()
        , here: true, target: 0, rest: 0, sent: 0, sentAt: 0, sentFrom: 0, cloakedAt: 0
       , restoring: IsMaximized(hwnd) && opened, coveredOn: ""}
    AddInOrder(groups[spot.key], hwnd)
    for list in [waiting, landed] {
        if (list.Has(hwnd)) {
            list.Delete(hwnd)
        }
    }
}

; Where a new window goes: {key, order}, or 0. First into a column or row of its own; after that, if windows are to be
; divided, where it gets the most space. A screen that a full-screen program covers is the last choice.
FindRoom(screens, groups, covered) {
    for behind in [0, 1] {
        most := 0
        best := 0
        for screen in screens {
            if (covered.Has(screen.key) != behind) {
                continue
            }
            strips := StripsOf(groups[screen.key])
            if (strips.Length < screen.cap) {
                return {key: screen.key, order: NextOrder()}
            }
            if (whenFull != "divide") {
                continue
            }
            if (!screen.across) {
                space := screen.w * screen.h / (strips.Length + 1)
                if (space >= most) {
                    most := space
                    best := {key: screen.key, order: NextOrder()}
                }
                continue
            }
            for strip in strips {
                space := screen.w / strips.Length * screen.h / (strip.Length + 1)
                if (space >= most) {    ; Of equal ones the last, so that the first column stays whole the longest
                    most := space
                    best := {key: screen.key, order: places[strip[1]].order}
                }
            }
        }
        if (best) {
            return best
        }
    }
    return 0
}

AddInOrder(group, hwnd) {
    at := 1
    mine := places[hwnd]
    while (at <= group.Length) {
        other := places[group[at]]
        if (other.order > mine.order || (other.order = mine.order && other.part > mine.part)) {
            break
        }
        at += 1
    }
    group.InsertAt(at, hwnd)
}

NextOrder() {
    static last := 0
    return ++last
}

; Sorts windows by where they are on their screen: left to right, or top to bottom. Equal ones keep their order.
ByPosition(windows, screens) {
    sorted := []
    positions := []
    for hwnd in windows {
        rect := VisibleRect(hwnd)
        position := !rect ? 0 : ScreenOf(hwnd, screens).across ? rect.x + rect.w / 2 : rect.y + rect.h / 2
        at := sorted.Length + 1
        while (at > 1 && positions[at - 1] > position) {
            at -= 1
        }
        sorted.InsertAt(at, hwnd)
        positions.InsertAt(at, position)
    }
    return sorted
}

; The place each window has now, judged by where it stands: window -> {key, order, part}. Windows that stand on top of each
; other without overlapping share a column. Expects them sorted by position.
SpotsAsTheyStand(windows, screens) {
    spots := Map()
    columns := []
    for hwnd in windows {
        screen := ScreenOf(hwnd, screens)
        rect := VisibleRect(hwnd)
        column := 0
        if (whenFull = "divide" && screen.across && rect && !IsMaximized(hwnd)) {
            for other in columns {
                if (other.key = screen.key && IsStacked(rect, other.rects)) {
                    column := other
                }
            }
        }
        if (!column) {
            column := {key: screen.key, order: NextOrder(), windows: [], rects: []}
            columns.Push(column)
        }
        at := 1
        while (rect && at <= column.rects.Length && column.rects[at].y <= rect.y) {
            at += 1
        }
        column.windows.InsertAt(at, hwnd)
        column.rects.InsertAt(at, rect || {x: 0, y: 0, w: 0, h: 0})
    }
    for column in columns {
        for hwnd in column.windows {
            spots[hwnd] := {key: column.key, order: column.order, part: NextOrder()}
        }
    }
    return spots
}

; Does a window stand above or below these, in the same column?
IsStacked(rect, others) {
    for other in others {
        if (Abs(rect.x - other.x) > 40 || Abs(rect.w - other.w) > 80 || (rect.y < other.y + other.h - 4 && other.y < rect.y + rect.h - 4)) {
            return false
        }
    }
    return true
}

; The tiles for the windows on a screen. Worked out again only when the windows, their shares or the screen have
; changed, because every window is asked for its smallest size.
TilesFor(desk, screen, group) {
    key := desk "|" screen.key
    strips := StripsOf(group)
    widths := SharesOf(key, strips.Length)
    of := Format("{},{},{},{}", screen.x, screen.y, screen.w, screen.h)
    for i, strip in strips {
        of .= "/" widths[i]
        for j, hwnd in strip {
            of .= "|" hwnd "*" SharesOf(key "|" places[strip[1]].order, strip.Length)[j]
        }
    }
    if (!layouts.Has(key) || layouts[key].of != of) {
        alone := group.Length = 1
        along := []      ; The smallest width of each column, or height of each row
        inside := []     ; For each of them, the smallest height of its windows
        for strip in strips {
            least := 0
            heights := []
            for hwnd in strip {
                size := alone ? {w: 0, h: 0} : SmallestSize(hwnd)
                least := Max(least, screen.across ? size.w : size.h)
                heights.Push(size.h)
            }
            along.Push(least)
            inside.Push(heights)
        }
        tiles := []
        for i, bar in TileRects(screen, widths, along, GAP_PX) {
            if (strips[i].Length = 1) {
                tiles.Push(bar)
            } else {
                tiles.Push(Divide(bar, SharesOf(key "|" places[strips[i][1]].order, strips[i].Length), inside[i], GAP_PX)*)
            }
        }
        layouts[key] := {of: of, tiles: tiles}
    }
    return layouts[key].tiles
}

; How a length is shared: equally, unless a window has been resized by hand and their number is still the same
SharesOf(key, count) {
    if (shares.Has(key)) {
        if (shares[key].Length = count) {
            return shares[key]
        }
        shares.Delete(key)
    }
    equal := []
    Loop count {
        equal.Push(1)
    }
    return equal
}

ForgetShares(desk) {
    mine := []
    for key in shares {
        if (InStr(key, desk "|") = 1) {
            mine.Push(key)
        }
    }
    for key in mine {
        shares.Delete(key)
    }
}

; Brings a window to its tile and keeps it there. An app that insists on its own size or place gets its way after a few
; tries, until the layout changes.
PutInPlace(hwnd, place, tile) {
    static LIMIT := 5, REFUSED := 3

    if (IsFullscreen(hwnd) || (IsMaximized(hwnd) && !place.restoring)) {
        place.target := 0    ; It covers the screen for now, and goes to its tile afterwards
        place.coveredOn := ScreenOf(hwnd, GetScreens()).key
        return
    }
    place.coveredOn := ""
    rect := VisibleRect(hwnd)
    if (!rect) {
        return
    }
    if (!IsSame(place.target, tile, 0)) {
        place.target := tile
        place.rest := 0
        place.sent := 0
    }
    if (IsSame(rect, tile, 0) || (place.rest && IsSame(rect, place.rest, 0))) {
        place.rest := rect
        return
    }

    now := A_TickCount
    if (!place.rest && place.sent && IsSame(rect, place.sentFrom, 0)) {    ; It is still where it was when it was sent
        if (now - place.sentAt < 1000) {
            return
        }
        if (!Responds(hwnd)) {
            place.sentAt := now    ; Its app is busy and will get to it, so that does not count
            return
        }
        if (place.sent >= REFUSED) {
            place.rest := rect
            return
        }
    }
    if (place.sent < LIMIT && now - place.sentAt > INSIST_MS) {
        place.sent := 0
    }
    if (place.sent < LIMIT) {
        place.sent += 1
        place.sentAt := now
        place.sentFrom := rect
        place.rest := 0
        place.restoring := false
        if (Sys.IsSnapped(hwnd)) {
            Unmaximize(hwnd)    ; Otherwise Windows goes on treating it as snapped, and the next Win+Arrow only undoes that
        }
        PlaceVisible(hwnd, tile)
        Kick(80)
    } else {
        place.rest := rect
    }
}

; =========================
; WHEN THE USER MOVES A WINDOW
; =========================

dragged := 0    ; {hwnd, from, since, seen}: the window the user is moving or resizing right now, where it was, since when, and
                ; whether it has been seen moving
dropped := 0    ; {hwnd, from, since, x, y}: the window the user has just let go, where it was, since when it was dragged, and
                ; where the pointer is
landed := Map() ; window -> {x, y}: where the user has put a window that is about to join the grid, like a browser tab that was
                ; dragged out, or a floating window that goes back

; Windows reports that the user starts (0xA) or stops (0xB) moving or resizing a window
OnMoveSize(event, hwnd) {
    static EVENT_SYSTEM_MOVESIZESTART := 0xA
    global dragged, dropped

    UsePixels()
    if (event = EVENT_SYSTEM_MOVESIZESTART) {
        dragged := {hwnd: hwnd, from: VisibleRect(hwnd), since: A_TickCount, seen: false}
    } else if (dragged && dragged.hwnd = hwnd) {
        Sys.Cursor(&x, &y)
        dropped := {hwnd: hwnd, from: dragged.from, since: dragged.since, x: x, y: y}
        dragged := 0
        Kick(10)
    }
}

; Is a move or resize still going on? Windows' own reports can come a moment later than the tiler looks, and the last one
; never comes if the window closes.
IsDragging() {
    static MOVESIZEEND := 0xB, BEGINNING := 500
    global dragged

    if (!dragged) {
        return false
    }
    if (Sys.IsBeingMoved(dragged.hwnd)) {
        dragged.seen := true
        return true
    }
    if (!DllCall("IsWindow", "Ptr", dragged.hwnd)) {
        dragged := 0
        return false
    }
    if (!dragged.seen && A_TickCount - dragged.since < BEGINNING) {
        return true
    }
    OnMoveSize(MOVESIZEEND, dragged.hwnd)    ; It is over. Without this, the window would be put back where it was
    return false
}

; If the user has moved or resized a window of the grid, changes the places to match. Returns whether it did.
FollowTheUser(desk, screens, groups) {
    global dropped

    if (dropped) {
        done := dropped
        dropped := 0
        hwnd := done.hwnd
        rect := VisibleRect(hwnd)
        if (!IsInGroups(hwnd, desk, groups)) {
            landed[hwnd] := {x: done.x, y: done.y}
            if (HasNoTile(hwnd, desk, done.since) && IsPulledOut(hwnd, done.from, rect)) {
                StartFloating(hwnd, ScreenAt(screens, done.x, done.y), done)
            }
            return false
        }
        if (!rect || IsSame(rect, done.from)) {
            return false
        }
        if (IsMaximized(hwnd)) {
            return TakePlaceAlong(hwnd, desk, screens, groups)
        }
        places[hwnd].rest := 0    ; Unless it leaves the grid now, it has to be put in its tile
        places[hwnd].sent := 0
        if (IsResize(done.from, rect)) {
            return ShareOut(hwnd, rect, desk, screens, groups)
        }
        if (Sys.IsSnapped(hwnd)) {    ; Dropped where Windows gives it a part of the screen, so it gets the tile there
            SnapPoint(rect, places[hwnd].target, screens, &x, &y)
            return MoveInGrid(hwnd, x, y, desk, screens, groups)
        }
        if (!IsPulledOut(hwnd, done.from, rect)) {
            return false
        }
        StartFloating(hwnd, ScreenAt(screens, done.x, done.y), done)
        return true
    }

    ; Win+Arrow and Win+Shift+Arrow move the active window without reporting it. Other moves are the app's own doing.
    hwnd := Sys.Active()
    if (!hwnd || !IsInGroups(hwnd, desk, groups) || IsFullscreen(hwnd) || !Sys.RecentInput()) {
        return false
    }
    place := places[hwnd]
    if (IsMaximized(hwnd)) {
        return place.coveredOn && place.coveredOn != ScreenOf(hwnd, screens).key && TakePlaceAlong(hwnd, desk, screens, groups)
    }
    rect := VisibleRect(hwnd)
    if (!rect || !place.rest || IsSame(rect, place.rest)) {
        return false
    }
    x := rect.x + rect.w // 2
    y := rect.y + rect.h // 2
    if (Sys.IsSnapped(hwnd)) {
        SnapPoint(rect, place.target, screens, &x, &y)
    } else if (ScreenAt(screens, x, y).key = place.screen) {
        return false
    }
    place.rest := 0
    place.sent := 0
    return MoveInGrid(hwnd, x, y, desk, screens, groups)
}

; Which tile a snapped window is meant for: the one in its middle. On a portrait screen, Win+Left and Win+Right give a
; window the left or right half at full height. That means the top and the bottom tile there. In a divided column, it stays
; at the height it had.
SnapPoint(rect, tile, screens, &x, &y) {
    x := rect.x + rect.w // 2
    y := rect.y + rect.h // 2
    screen := ScreenAt(screens, x, y)
    if (rect.h > screen.h * 0.75) {
        if (!screen.across) {
            y := x < screen.x + screen.w // 2 ? screen.y : screen.y + screen.h - 1
        } else if (tile) {
            y := tile.y + tile.h // 2
        }
    }
}

; A maximized window that is taken to another screen takes its place along, so that the others can use the space it leaves
TakePlaceAlong(hwnd, desk, screens, groups) {
    rect := VisibleRect(hwnd)
    if (!rect || ScreenOf(hwnd, screens).key = places[hwnd].screen) {
        return false
    }
    return MoveInGrid(hwnd, rect.x + rect.w // 2, rect.y + rect.h // 2, desk, screens, groups)
}

IsInGroups(hwnd, desk, groups) => IsInGrid(hwnd, desk) && groups.Has(places[hwnd].screen)

; Has the user moved this window far enough to take it out of the grid?
IsPulledOut(hwnd, from, to) {
    return from && to && !IsMaximized(hwnd) && !IsResize(from, to) && Max(Abs(to.x - from.x), Abs(to.y - from.y)) >= PULL_OUT_PX
}

; Was there no tile for this window when the user began to drag it, although it belongs on this desktop? One that has only just
; opened does not count, such as a browser tab that is being dragged out.
HasNoTile(hwnd, desk, since) {
    return !IsFloating(hwnd) && waiting.Has(hwnd) && waiting[hwnd].desk = desk && since - waiting[hwnd].since > 500
}

; A resize leaves the opposite edges where they are; a move does not
IsResize(from, to) {
    sameX := Abs(from.x - to.x) <= 2 || Abs(from.x + from.w - to.x - to.w) <= 2
    sameY := Abs(from.y - to.y) <= 2 || Abs(from.y + from.h - to.y - to.h) <= 2
    return sameX && sameY
}

; Gives a window the tile at a point. On its own screen, or on one without room, it swaps with the window there.
MoveInGrid(hwnd, x, y, desk, screens, groups) {
    place := places[hwnd]
    screen := ScreenAt(screens, x, y)
    group := groups[screen.key]
    layout := layouts.Get(desk "|" screen.key, 0)
    at := TileAt(layout, group, x, y)
    strips := StripsOf(group)
    free := CanAddStrip(screen, strips)
    if (screen.key = place.screen || (!free && whenFull != "divide")) {
        other := places[group[at]]
        for name in ["screen", "order", "part"] {
            mine := place.%name%
            place.%name% := other.%name%
            other.%name% := mine
        }
        return true
    }

    place.screen := screen.key
    place.order := NextOrder()
    place.part := NextOrder()
    if (!at) {
        return true    ; Nothing else is there
    }
    other := places[group[at]]
    tile := layout && at <= layout.tiles.Length ? layout.tiles[at] : 0
    if (free) {
        ; Before or behind the window at that point, in a column or row of its own
        past := tile && (screen.across ? x > tile.x + tile.w // 2 : y > tile.y + tile.h // 2)
        orders := []
        for strip in strips {
            orders.Push(places[strip[1]].order)
        }
        place.order := tile ? NumberAt(orders, IndexOf(orders, other.order) + past) : place.order
    } else {
        ; Above or below it, in the same column
        place.order := other.order
        parts := []
        for member in group {
            if (member != hwnd && places[member].order = other.order) {
                parts.Push(places[member].part)
            }
        }
        place.part := NumberAt(parts, IndexOf(parts, other.part) + (tile && y > tile.y + tile.h // 2))
    }
    return true
}

; A number that comes at this position among sorted numbers
NumberAt(numbers, at) {
    if (at > numbers.Length) {
        return NextOrder()
    }
    return at > 1 ? (numbers[at - 1] + numbers[at]) / 2 : numbers[1] - 0.5
}

IndexOf(list, item) {
    for i, entry in list {
        if (entry = item) {
            return i
        }
    }
    return 0
}

; The number of the window whose tile is at a point, or nearest to it. 0 if there are none.
TileAt(layout, group, x, y) => layout && layout.tiles.Length = group.Length ? Nearest(layout.tiles, x, y) : group.Length

; The user has resized a window: its neighbors take up the difference, beside it as well as above and below
ShareOut(hwnd, rect, desk, screens, groups) {
    screen := ScreenByKey(screens, places[hwnd].screen)
    key := desk "|" screen.key
    group := groups[screen.key]
    if (group.Length < 2 || !layouts.Has(key) || layouts[key].tiles.Length != group.Length) {
        return false
    }
    tile := layouts[key].tiles[IndexOf(group, hwnd)]
    left := rect.x - tile.x
    right := rect.x + rect.w - tile.x - tile.w
    top := rect.y - tile.y
    bottom := rect.y + rect.h - tile.y - tile.h

    sizes := []
    first := 1    ; The number of the strip's first window in the group
    for i, strip in StripsOf(group) {
        sizes.Push(screen.across ? layouts[key].tiles[first].w : layouts[key].tiles[first].h)
        if (places[strip[1]].order = places[hwnd].order) {
            mine := i
            if (strip.Length > 1) {
                heights := []
                for j in strip {
                    heights.Push(layouts[key].tiles[first + A_Index - 1].h)
                }
                shares[key "|" places[hwnd].order] := MoveEdges(heights, IndexOf(strip, hwnd), top, bottom)
            }
        }
        first += strip.Length
    }
    shares[key] := screen.across ? MoveEdges(sizes, mine, left, right) : MoveEdges(sizes, mine, top, bottom)
    return true
}

; Moves the edges of one part by so many pixels. Its neighbors give or get them, but everyone keeps at least 100.
MoveEdges(sizes, at, start, end) {
    static LEAST := 100

    if (at > 1) {
        start := Max(LEAST - sizes[at - 1], Min(start, sizes[at] - LEAST))
        sizes[at - 1] += start
        sizes[at] -= start
    }
    if (at < sizes.Length) {
        end := Max(LEAST - sizes[at], Min(end, sizes[at + 1] - LEAST))
        sizes[at] += end
        sizes[at + 1] -= end
    }
    return sizes
}

; =========================
; MORE WINDOWS THAN FIT
; =========================

serviceRetryAt := 0    ; After the desktop service has failed, when to try it again

; Moves windows that have no room here to the next desktop that has, or to a new one. If you opened one of them
; yourself, you go along, unless follow is off or a full-screen program is on one of your screens.
Overflow(windows, follow := true) {
    global serviceRetryAt

    if (A_TickCount < serviceRetryAt) {
        return
    }
    screens := GetScreens()
    room := 0
    for screen in screens {
        room += screen.cap
    }
    count := Desktops.Count()
    here := Desktops.Current()
    if (count < 1 || here < 0) {
        serviceRetryAt := A_TickCount + 5000    ; Until then the windows are left alone
        return
    }
    active := Sys.Active()
    playing := CoveredScreens(screens, Desktops.CurrentId()).Count > 0
    elsewhere := WindowsByDesktop()
    moved := 0
    yours := 0
    for hwnd in windows {
        index := here + 1
        while (elsewhere.Has(index) && elsewhere[index].Length >= room) {
            index += 1
        }
        if ((index >= count && !Desktops.Create()) || !Desktops.Move(hwnd, index)) {
            serviceRetryAt := A_TickCount + 5000
            break
        }
        count := Max(count, index + 1)
        if (!elsewhere.Has(index)) {
            elsewhere[index] := []
        }

        ; Its new neighbors make room now, not when you get there
        desk := Desktops.Id(index)
        if (!visited.Has(desk)) {
            Arrange(desk, screens, elsewhere[index], true, true)
            visited[desk] := true
        }
        elsewhere[index].InsertAt(1, hwnd)
        Arrange(desk, screens, elsewhere[index], false, true)

        moved += 1
        last := {hwnd: hwnd, index: index}
        if (hwnd = active || IsExpected(hwnd)) {
            yours := last
        }
    }

    if (yours && follow && !playing) {
        SwitchTo(yours.index)
        SetTimer(() => Sys.Activate(yours.hwnd), -120)    ; Its desktop has to appear first
    } else if (moved) {
        Notice.Show(moved = 1 ? ShortTitle(last.hwnd) " is on desktop " last.index + 1 : moved " windows are on the next desktop")
    }
}

; The windows of every desktop that belong in the grid: number -> [window]. Slow, because Windows is asked about each.
WindowsByDesktop() {
    byDesktop := Map()
    before := DetectHiddenWindows(true)    ; Windows on other desktops count as hidden
    for hwnd in WinGetList() {
        if (DllCall("IsWindowVisible", "Ptr", hwnd) && !IsMinimized(hwnd) && CanTile(hwnd) && HasTitle(hwnd)) {
            index := Desktops.Of(hwnd)
            if (!byDesktop.Has(index)) {
                byDesktop[index] := []
            }
            byDesktop[index].Push(hwnd)
        }
    }
    DetectHiddenWindows(before)
    return byDesktop
}

; Is a full-screen program in front? Then nothing may take the focus, switch desktops or show a message.
Quiet() => IsFullscreen(Sys.Active())

ShortTitle(hwnd) {
    title := "A window"
    try {
        title := WinGetTitle(hwnd)
    }
    return StrLen(title) > 40 ? RTrim(SubStr(title, 1, 38)) "..." : title
}

; =========================
; CLOSING WITH THE MIDDLE BUTTON
; =========================

underPointer := 0                     ; {at, x, y, hwnd, title, inside}: what was under the pointer when the button went down
pressed := 0                          ; The same, from then until the button is let go
lastClick := {at: 0, scrolling: 0}    ; When the last middle click was, and the window it may have set scrolling

; Has AutoHotkey report the middle button only while that is needed. During a game the mouse is left completely alone.
WatchMiddleButton() {
    static watching := false
    global pressed

    active := Sys.Active()
    wanted := middleCloses && !IsGame(active) && !IsFullscreen(active)
    if (wanted != watching) {
        watching := wanted
        pressed := 0
        Sys.WatchMiddleButton(wanted)
    }
}

; AutoHotkey asks this when the button goes down, and waits before it passes the click on. So this sees what the user saw. A
; moment later a tab may be gone, with the empty title bar in its place.
LookUnderPointer(*) {
    global underPointer

    UsePixels()
    Sys.Cursor(&x, &y)
    part := PartAt(x, y, &hwnd)
    rect := VisibleRect(hwnd)
    underPointer := {at: A_TickCount, x: x, y: y, hwnd: hwnd, title: IsTitleBar(hwnd, part, x, y)
        , inside: rect && y >= rect.y + TITLE_ROW_PX}
    return true
}

; Comes right after that, unless the answer took too long
OnMiddleDown(*) {
    global pressed := underPointer
}

; The program under the pointer gets every click as well. This only closes the window if the click was on its title bar.
OnMiddleUp(*) {
    global pressed, lastClick

    press := pressed
    pressed := 0
    if (!press) {
        return
    }
    Sys.Cursor(&x, &y)
    still := Abs(x - press.x) <= CLICK_SLACK_PX && Abs(y - press.y) <= CLICK_SLACK_PX
    before := lastClick
    lastClick := {at: A_TickCount, scrolling: still && press.inside ? press.hwnd : 0}
    pause := press.at - before.at
    if (!still || !press.title || pause < CLICK_PAUSE_MS || (pause < SCROLL_PAUSE_MS && before.scrolling = press.hwnd)) {
        return
    }
    part := PartAt(x, y, &hwnd)
    if (hwnd = press.hwnd && IsTitleBar(hwnd, part, x, y)) {
        Sys.AskToClose(hwnd)
    }
}

; Which part of a window is at this point? 1 is the inside, 2 the title bar, and so on (see WM_NCHITTEST). hwnd is that
; window, or 0 if there is none or it does not answer.
PartAt(x, y, &hwnd) {
    static GA_ROOT := 2

    hwnd := DllCall("GetAncestor", "Ptr", DllCall("WindowFromPoint", "Int64", (y << 32) | (x & 0xFFFFFFFF), "Ptr"), "UInt", GA_ROOT, "Ptr")
    part := hwnd ? AskForPart(hwnd, x, y) : 0
    if (!part) {
        hwnd := 0
    }
    return part
}

; Asks the way Windows does for a real click: first what is inside the window, from front to back, and the window itself only
; if nothing in there wants the click. WindowFromPoint does not find everything inside. In Windows Terminal it misses the
; tabs, and the window around them calls every place its title bar.
AskForPart(hwnd, x, y) {
    static WM_NCHITTEST := 0x84, HTTRANSPARENT := 0xFFFF, SMTO_ABORTIFHUNG := 0x2, GW_CHILD := 5, GW_HWNDNEXT := 2
    static GWL_STYLE := -16, WS_VISIBLE := 0x10000000, WS_DISABLED := 0x8000000
    static GWL_EXSTYLE := -20, LETS_CLICKS_THROUGH := 0x80020    ; WS_EX_LAYERED and WS_EX_TRANSPARENT together

    inner := DllCall("GetWindow", "Ptr", hwnd, "UInt", GW_CHILD, "Ptr")
    while (inner) {
        if ((DllCall("GetWindowLongW", "Ptr", inner, "Int", GWL_STYLE, "UInt") & (WS_VISIBLE | WS_DISABLED)) = WS_VISIBLE
            && (DllCall("GetWindowLongW", "Ptr", inner, "Int", GWL_EXSTYLE, "UInt") & LETS_CLICKS_THROUGH) != LETS_CLICKS_THROUGH
            && IsInside(inner, x, y)) {
            part := AskForPart(inner, x, y)
            if (part != HTTRANSPARENT) {
                return part
            }
        }
        inner := DllCall("GetWindow", "Ptr", inner, "UInt", GW_HWNDNEXT, "Ptr")
    }
    answered := DllCall("SendMessageTimeoutW", "Ptr", hwnd, "UInt", WM_NCHITTEST, "Ptr", 0
        , "Ptr", (y & 0xFFFF) << 16 | (x & 0xFFFF), "UInt", SMTO_ABORTIFHUNG, "UInt", 100, "Ptr*", &part := 0)
    return answered ? part & 0xFFFF : 0
}

IsInside(hwnd, x, y) {
    rect := Buffer(16, 0)
    return DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rect) && x >= NumGet(rect, 0, "Int") && y >= NumGet(rect, 4, "Int")
        && x < NumGet(rect, 8, "Int") && y < NumGet(rect, 12, "Int")
}

; Is this part of this window its title bar?
IsTitleBar(hwnd, part, x, y) {
    static HTCAPTION := 2, HTSYSMENU := 3, HTTOP := 12, HTCLOSE := 20

    try {
        if (!hwnd || HasItem(SHELL_CLASSES, WinGetClass(hwnd)) || IsGame(hwnd) || IsFullscreen(hwnd) || !CanClose(hwnd)) {
            return false
        }
    } catch {
        return false    ; It has just closed
    }
    rect := VisibleRect(hwnd)
    if (!rect || y >= rect.y + TITLE_ROW_PX) {
        return false
    }
    if (part = HTTOP) {    ; The edge for resizing. It belongs to what is just below, which can be a tab
        part := PartAt(x, rect.y + TitleHeight() // 2, &below)
        if (below != hwnd) {
            return false
        }
    }
    return part = HTCAPTION || part = HTSYSMENU || part = HTCLOSE || HadTitleBarAt(hwnd, part, y, rect)
}

; Would the X of this window work? Not while the window waits for a dialog of its own, and not if the X is greyed out.
CanClose(hwnd) {
    static SC_CLOSE := 0xF060, MF_GRAYED := 1, MF_DISABLED := 2, MISSING := 0xFFFFFFFF

    menu := DllCall("GetSystemMenu", "Ptr", hwnd, "Int", false, "Ptr")
    state := menu ? DllCall("GetMenuState", "Ptr", menu, "UInt", SC_CLOSE, "UInt", 0, "UInt") : 0
    return DllCall("IsWindowEnabled", "Ptr", hwnd) && state != MISSING && !(state & (MF_GRAYED | MF_DISABLED))
}

; Has Frameless taken a title bar away that was here? What is at the top of the window now, such as the menu bar, then counts
; as one. This is not about programs that draw their own: there, Frameless leaves the title bar alone, and what is beside it
; can be a tab.
HadTitleBarAt(hwnd, part, y, rect) {
    static HTCLIENT := 1, HTMENU := 5, WS_CAPTION := 0xC00000

    return (part = HTMENU || (part = HTCLIENT && !DllCall("GetMenu", "Ptr", hwnd, "Ptr")))
        && (DllCall("GetPropW", "Ptr", hwnd, "Str", "Frameless.OriginalStyle", "Ptr") & WS_CAPTION) = WS_CAPTION
        && y < rect.y + TitleHeight() && !DrawsTitleBar(hwnd, rect)
}

; Does the program draw a title bar of its own, with an empty place to drag it by or with buttons? If it does not answer in
; time, the click is left to the program.
DrawsTitleBar(hwnd, rect) {
    static HTCAPTION := 2, HTMINBUTTON := 8, HTMAXBUTTON := 9, HTCLOSE := 20, STEPS := 48

    start := A_TickCount
    Loop STEPS {
        part := PartAt(rect.x + rect.w * (2 * A_Index - 1) // (2 * STEPS), rect.y + TitleHeight() // 2, &at)
        if (!part || A_TickCount - start > 100
            || (at = hwnd && (part = HTCAPTION || part = HTMINBUTTON || part = HTMAXBUTTON || part = HTCLOSE))) {
            return true
        }
    }
    return false
}

; How tall Windows draws a title bar
TitleHeight() {
    static SM_CYCAPTION := 4, SM_CYSIZEFRAME := 33, SM_CXPADDEDBORDER := 92

    return SysGet(SM_CYCAPTION) + SysGet(SM_CYSIZEFRAME) + SysGet(SM_CXPADDEDBORDER)
}

; =========================
; VIRTUAL DESKTOPS
; =========================

; Windows has no public way to manage its virtual desktops, so this goes through VirtualDesktopAccessor.dll. A Windows
; update can break it. Everything then works as if there were only one desktop. A call takes 1 to 2 ms.
class Desktops {
    static calls := Map()    ; function name -> address

    static Load() {
        library := DllCall("LoadLibrary", "Str", A_ScriptDir "\VirtualDesktopAccessor.dll", "Ptr")
        for name in ["GetDesktopCount", "GetCurrentDesktopNumber", "GetDesktopIdByNumber", "GetWindowDesktopNumber"
            , "MoveWindowToDesktopNumber", "GoToDesktopNumber", "CreateDesktop"] {
            address := library ? DllCall("GetProcAddress", "Ptr", library, "AStr", name, "Ptr") : 0
            if (address) {
                this.calls[name] := address
            }
        }
    }

    static Ask(name, arguments*) => this.calls.Has(name) ? DllCall(this.calls[name], arguments*) : -1    ; -1: failed

    ; Desktops are numbered from 0
    static Count() => this.Ask("GetDesktopCount", "Int")
    static Current() => this.Ask("GetCurrentDesktopNumber", "Int")
    static Of(hwnd) => this.Ask("GetWindowDesktopNumber", "Ptr", hwnd, "Int")
    static Move(hwnd, index) => this.Ask("MoveWindowToDesktopNumber", "Ptr", hwnd, "Int", index, "Int") != -1
    static Go(index) => this.Ask("GoToDesktopNumber", "Int", index, "Int") != -1
    static Create() => this.Ask("CreateDesktop", "Int") != -1
    static Works() => this.Count() > 0

    ; Right after a switch, windows of the other desktop can still be visible, so being visible is not enough. Windows
    ; that are pinned to all desktops have no number and do not count.
    static IsOn(hwnd, id) {
        index := this.Of(hwnd)
        return index >= 0 ? this.Id(index) = id : !this.Works()
    }

    ; A desktop's id stays the same when desktops before it are removed. This one is quick, because Windows keeps it in
    ; the registry.
    static CurrentId() {
        id := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VirtualDesktops", "CurrentVirtualDesktop", "")
        return id != "" ? id : this.Id(this.Current())
    }

    static Id(index) {
        bytes := Buffer(16, 0)
        this.Ask("GetDesktopIdByNumber", "Ptr", bytes, "Int", index, "Ptr")
        id := ""
        Loop 16 {
            id .= Format("{:02X}", NumGet(bytes, A_Index - 1, "UChar"))
        }
        return id
    }
}

; =========================
; LAYOUT
; =========================

; Divides a length between windows according to their weights. A window whose share would be smaller than its minimum
; gets the minimum, and the others share the rest. Returns {at, size} for each window.
Split(length, weights, mins, gap := 0) {
    usable := length - gap * (weights.Length + 1)
    needed := 0
    for least in mins {
        needed += least
    }

    fixed := Map()    ; index -> size, for windows that need more than their share
    Loop {
        rest := usable
        totalWeight := 0
        for i, weight in weights {
            if (fixed.Has(i)) {
                rest -= fixed[i]
            } else {
                totalWeight += weight
            }
        }
        changed := false
        for i, weight in weights {
            if (needed <= usable && !fixed.Has(i) && rest * weight / totalWeight < mins[i]) {
                fixed[i] := mins[i]
                changed := true
            }
        }
    } until (!changed)

    parts := []
    exact := 0
    edge := 0
    for i, weight in weights {
        exact += fixed.Has(i) ? fixed[i] : rest * weight / totalWeight
        nextEdge := Round(exact)    ; Rounding the running total keeps the edges touching
        parts.Push({at: edge + gap * i, size: nextEdge - edge})
        edge := nextEdge
    }
    return parts
}

; The tile of each window on a screen: columns on a landscape screen, rows on a portrait one.
TileRects(screen, weights, mins, gap := 0) {
    rects := []
    for part in Split(screen.across ? screen.w : screen.h, weights, mins, gap) {
        if (screen.across) {
            rects.Push({x: screen.x + part.at, y: screen.y + gap, w: part.size, h: screen.h - gap * 2})
        } else {
            rects.Push({x: screen.x + gap, y: screen.y + part.at, w: screen.w - gap * 2, h: part.size})
        }
    }
    return rects
}

; Divides a column between the windows in it, from top to bottom
Divide(column, weights, mins, gap := 0) {
    tiles := []
    for part in Split(column.h + gap * 2, weights, mins, gap) {
        tiles.Push({x: column.x, y: column.y - gap + part.at, w: column.w, h: part.size})
    }
    return tiles
}

; =========================
; SCREENS
; =========================

; The screens that windows can be tiled on. The widest landscape screen comes first, portrait screens last. The key
; stays the same when Windows renumbers its displays.
GetScreens(fresh := false) {
    landscape := []
    portrait := []
    for monitor in Sys.Monitors(fresh) {
        area := monitor.work
        screen := {x: area.l, y: area.t, w: area.r - area.l, h: area.b - area.t, full: monitor.full}
        screen.across := screen.w >= screen.h
        screen.cap := screen.across ? MAX_COLUMNS : MAX_ROWS
        group := screen.across ? landscape : portrait
        size := screen.across ? "w" : "h"
        place := 1
        while (place <= group.Length && group[place].%size% >= screen.%size%) {
            place += 1
        }
        group.InsertAt(place, screen)
    }

    list := []
    for i, screen in landscape {
        screen.key := "L" i
        list.Push(screen)
    }
    for i, screen in portrait {
        screen.key := "P" i
        list.Push(screen)
    }
    return list
}

; The screen that contains a point, or the nearest one
ScreenAt(screens, x, y) => screens.Length ? screens[Nearest(screens, x, y)] : 0

; The number of the rectangle that contains a point, or is nearest to it
Nearest(rects, x, y) {
    nearest := 0
    least := 0
    for i, rect in rects {
        dx := Max(rect.x - x, 0, x - (rect.x + rect.w - 1))
        dy := Max(rect.y - y, 0, y - (rect.y + rect.h - 1))
        distance := dx * dx + dy * dy
        if (!nearest || distance < least) {
            nearest := i
            least := distance
        }
    }
    return nearest
}

; The screen a window is on, judged by its middle
ScreenOf(hwnd, screens) {
    rect := VisibleRect(hwnd)
    return rect ? ScreenAt(screens, rect.x + rect.w / 2, rect.y + rect.h / 2) : screens[1]
}

ScreenByKey(screens, key) {
    for screen in screens {
        if (screen.key = key) {
            return screen
        }
    }
    return 0
}

; =========================
; WINDOWS
; =========================

; Can this window be part of the grid at all? Says nothing about whether it is minimized or on another desktop.
CanTile(hwnd) {
    static WS_THICKFRAME := 0x40000
    static WS_EX_TOPMOST := 0x8, WS_EX_TOOLWINDOW := 0x80, WS_EX_NOACTIVATE := 0x8000000
    static GW_OWNER := 4

    try {
        return (WinGetStyle(hwnd) & WS_THICKFRAME)
            && !(WinGetExStyle(hwnd) & (WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE))
            && !DllCall("GetWindow", "Ptr", hwnd, "UInt", GW_OWNER, "Ptr")
            && !IsFloating(hwnd)
            && !IsIgnored(hwnd)
    } catch {
        return false    ; It has just closed
    }
}

HasTitle(hwnd) {
    try {
        return WinGetTitle(hwnd) != ""
    }
    return false
}

verdicts := Map()    ; "process id|window class" -> {ignored, game, at}

; Is this window's program or class on one of the lists, or is it a game?
IsIgnored(hwnd) => Verdict(hwnd).ignored
IsGame(hwnd) => Verdict(hwnd).game

; Remembered for 10 seconds, because looking up a program takes time, and Windows may recognize a new game only after it
; has started
Verdict(hwnd) {
    try {
        class := WinGetClass(hwnd)
        key := WinGetPID(hwnd) "|" class
        if (!verdicts.Has(key) || A_TickCount - verdicts[key].at > 10000) {
            if (verdicts.Count > 200) {
                verdicts.Clear()
            }
            path := WinGetProcessPath(hwnd)
            SplitPath(path, &name)
            listed := HasItem(IGNORED_CLASSES, class) || HasItem(IGNORED_PROCESSES, StrLower(name))
            game := !listed && LooksLikeGame(path, class)
            verdicts[key] := {ignored: listed || game, game: game, at: A_TickCount}
        }
        return verdicts[key]
    } catch {
        return {ignored: true, game: false}    ; It has just closed
    }
}

LooksLikeGame(path, class) {
    path := StrLower(path)
    SplitPath(path, &name)
    if (HasItem(NOT_GAMES, name)) {
        return false
    }
    for folder in GAME_FOLDERS {
        if (InStr(path, folder)) {
            return true
        }
    }
    return HasItem(GAME_CLASSES, class) || Sys.KnownGames().Has(path)
}

; The taskbars and the desktop
SHELL_CLASSES := ["Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd"]

; Is this window in full screen, like a game or a video? Covering the monitor is not enough: when the taskbar hides itself, a
; maximized window does that too, and so does a window that has the screen to itself. But a program that goes full screen
; drops its resize border. Some games keep it.
IsFullscreen(hwnd) {
    static WS_THICKFRAME := 0x40000

    if (!hwnd) {
        return false
    }
    try {
        if ((WinGetStyle(hwnd) & WS_THICKFRAME && !IsGame(hwnd)) || HasItem(SHELL_CLASSES, WinGetClass(hwnd))) {
            return false
        }
        WinGetPos(&x, &y, &w, &h, hwnd)
    } catch {
        return false
    }
    for monitor in Sys.Monitors() {
        full := monitor.full
        if (x <= full.l && y <= full.t && x + w >= full.r && y + h >= full.b) {
            return true
        }
    }
    return false
}

IsMaximized(hwnd) => DllCall("IsZoomed", "Ptr", hwnd)
IsMinimized(hwnd) => DllCall("IsIconic", "Ptr", hwnd)

; Windows hides the windows of other desktops, and those of sleeping Store apps, without calling them hidden
IsCloaked(hwnd) {
    static DWMWA_CLOAKED := 14

    cloaked := 0
    DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", DWMWA_CLOAKED, "UInt*", &cloaked, "UInt", 4)
    return cloaked != 0
}

; Returns a maximized or snapped window to its normal size without giving it the focus
Unmaximize(hwnd) {
    static SW_SHOWNOACTIVATE := 4

    DllCall("ShowWindowAsync", "Ptr", hwnd, "Int", SW_SHOWNOACTIVATE)
}

; The strip along each edge of a window that cannot be seen: the invisible border of an ordinary theme, or the frame
; that Frameless clips off. Frameless never enlarges File Explorer, so its strip counts as visible.
Insets(hwnd) {
    static DWMWA_EXTENDED_FRAME_BOUNDS := 9

    none := {l: 0, t: 0, r: 0, b: 0}
    box := Buffer(16, 0)
    if (DllCall("GetPropW", "Ptr", hwnd, "Str", "Frameless.OriginalStyle", "Ptr")) {
        if (WinGetClass(hwnd) = "CabinetWClass" || !DllCall("GetWindowRgnBox", "Ptr", hwnd, "Ptr", box)) {
            return none
        }
        ; Only the top left corner of the clip is reliable: right after a resize, the rest still has the old size
        side := NumGet(box, 0, "Int")
        return {l: side, t: NumGet(box, 4, "Int"), r: side, b: side}
    }

    outer := Buffer(16, 0)
    if (!DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", outer)
        || DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", DWMWA_EXTENDED_FRAME_BOUNDS, "Ptr", box, "UInt", 16)) {
        return none
    }
    return {
        l: NumGet(box, 0, "Int") - NumGet(outer, 0, "Int"),
        t: NumGet(box, 4, "Int") - NumGet(outer, 4, "Int"),
        r: NumGet(outer, 8, "Int") - NumGet(box, 8, "Int"),
        b: NumGet(outer, 12, "Int") - NumGet(box, 12, "Int")
    }
}

; Where the visible part of a window is, or 0 if it has just closed
VisibleRect(hwnd) {
    outer := Buffer(16, 0)
    if (!DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", outer)) {
        return 0
    }
    try {
        hidden := Insets(hwnd)
    } catch {
        return 0
    }
    x := NumGet(outer, 0, "Int") + hidden.l
    y := NumGet(outer, 4, "Int") + hidden.t
    return {x: x, y: y, w: NumGet(outer, 8, "Int") - hidden.r - x, h: NumGet(outer, 12, "Int") - hidden.b - y}
}

; Moves a window so that its visible part fills the tile. Does not wait for the window, so an app that has stopped
; responding cannot hold up the tiler.
PlaceVisible(hwnd, tile) {
    static SWP_NOZORDER := 0x4, SWP_NOACTIVATE := 0x10, SWP_ASYNCWINDOWPOS := 0x4000

    try {
        hidden := Insets(hwnd)
    } catch {
        return
    }
    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0
        , "Int", tile.x - hidden.l, "Int", tile.y - hidden.t
        , "Int", tile.w + hidden.l + hidden.r, "Int", tile.h + hidden.t + hidden.b
        , "UInt", SWP_NOZORDER | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS)
}

; Does the window's app answer at the moment?
Responds(hwnd) {
    static WM_NULL := 0, SMTO_ABORTIFHUNG := 0x2

    return DllCall("SendMessageTimeoutW", "Ptr", hwnd, "UInt", WM_NULL, "Ptr", 0, "Ptr", 0
        , "UInt", SMTO_ABORTIFHUNG, "UInt", 50, "Ptr*", 0) != 0
}

; The smallest visible size that a window accepts, according to the window itself
SmallestSize(hwnd) {
    static WM_GETMINMAXINFO := 0x24, SMTO_ABORTIFHUNG := 0x2

    info := Buffer(40, 0)
    DllCall("SendMessageTimeoutW", "Ptr", hwnd, "UInt", WM_GETMINMAXINFO, "Ptr", 0, "Ptr", info
        , "UInt", SMTO_ABORTIFHUNG, "UInt", 100, "Ptr*", 0)
    try {
        hidden := Insets(hwnd)
    } catch {
        return {w: 0, h: 0}
    }
    return {w: Max(0, NumGet(info, 24, "Int") - hidden.l - hidden.r), h: Max(0, NumGet(info, 28, "Int") - hidden.t - hidden.b)}
}

; Are two rectangles the same, give or take a few pixels?
IsSame(a, b, slack := 2) {
    return a && b && Abs(a.x - b.x) <= slack && Abs(a.y - b.y) <= slack && Abs(a.w - b.w) <= slack && Abs(a.h - b.h) <= slack
}

; Makes positions exact when screens have different scaling
UsePixels() {
    static PER_MONITOR_AWARE_V2 := -4

    DllCall("SetThreadDpiAwarenessContext", "Ptr", PER_MONITOR_AWARE_V2, "Ptr")
}

HasItem(list, item) {
    for entry in list {
        if (entry = item) {
            return true
        }
    }
    return false
}

; =========================
; THE USER'S SESSION
; =========================

; Everything the tiler reads from or does to the session as a whole. Kept in one place so the tests can replace it.
class Sys {
    ; Each monitor's full area, and the part that is not taken up by a taskbar. Unless a fresh list is asked for, one that
    ; is up to a second old will do.
    static Monitors(fresh := false) {
        static list := [], readAt := 0
        if (!fresh && list.Length && A_TickCount - readAt < 1000) {
            return list
        }
        list := []
        readAt := A_TickCount
        try {
            Loop MonitorGetCount() {
                MonitorGet(A_Index, &fl, &ft, &fr, &fb)
                MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
                list.Push({full: {l: fl, t: ft, r: fr, b: fb}, work: {l: l, t: t, r: r, b: b}})
            }
        }
        return list    ; Incomplete if a monitor disappeared just now; the next look will be right
    }

    static Active() => WinExist("A")

    static Activate(hwnd) {
        try {
            WinActivate(hwnd)
        }
    }

    ; Starts a program the way a double-click does. Windows Explorer does it, so that the program does not inherit the
    ; tiler's administrator rights.
    static Launch(file, arguments := "") {
        static VT_UI4 := 0x13, SWC_DESKTOP := 8, ASFW_ANY := 0xFFFFFFFF

        DllCall("AllowSetForegroundWindow", "UInt", ASFW_ANY)
        try {
            ComObject("Shell.Application").Windows.Item(ComValue(VT_UI4, SWC_DESKTOP)).Document.Application.ShellExecute(file, arguments)
            return true
        }
        return false
    }

    ; Switches a shortcut on or off. With $ it comes before Windows' own use of the same keys.
    static Bind(keys, action) => Hotkey("$" keys, action, "On")
    static Unbind(keys) => Hotkey("$" keys, "Off")

    ; Has the middle button reported, or stops that. Programs get the clicks as well (~). While it is off, AutoHotkey does not
    ; watch the mouse at all.
    static WatchMiddleButton(on) {
        HotIf(LookUnderPointer)
        Hotkey("~MButton", OnMiddleDown, on ? "On" : "Off")
        HotIf()
        Hotkey("~MButton Up", OnMiddleUp, on ? "On" : "Off")
    }

    ; The same as a click on the X: the program may ask whether to save, or refuse
    static AskToClose(hwnd) {
        static WM_SYSCOMMAND := 0x112, SC_CLOSE := 0xF060

        DllCall("PostMessageW", "Ptr", hwnd, "UInt", WM_SYSCOMMAND, "Ptr", SC_CLOSE, "Ptr", 0)
    }

    static IsHoldingKeys() {
        for key in ["LCtrl", "RCtrl", "LAlt", "RAlt", "LShift", "RShift", "LWin", "RWin"] {
            if (GetKeyState(key) || GetKeyState(key, "P")) {
                return true
            }
        }
        return false
    }

    ; Gives every key to these functions instead of to Windows, until it is stopped or 15 seconds are over
    static ListenToKeys(down, up, ended) {
        listener := InputHook("L0 T15")
        listener.KeyOpt("{All}", "+N +S")
        listener.OnKeyDown := down
        listener.OnKeyUp := up
        listener.OnEnd := ended
        listener.Start()
        return listener
    }

    ; The apps of the Start menu: [{name, run}], without uninstallers, manuals and web pages
    static InstalledApps() {
        apps := []
        try {
            for item in ComObject("Shell.Application").NameSpace("shell:AppsFolder").Items {
                target := item.ExtendedProperty("System.Link.TargetParsingPath")
                if (item.Name = "" || RegExMatch(item.Name, "i)^uninstall") || RegExMatch(target, "i)\.(chm|html?|txt|pdf|url)$|^https?:")) {
                    continue
                }
                run := "shell:AppsFolder\" item.Path
                if (item.Path = "Microsoft.Windows.Explorer") {
                    run := "explorer.exe"
                } else if (!InStr(item.Path, "!") && (RegExMatch(target, "i)^\w+://") || (RegExMatch(target, "i)\.exe$") && FileExist(target)))) {
                    run := target
                }
                apps.Push({name: item.Name, run: run})
            }
        }
        return apps
    }

    ; The id of the Store app that a window belongs to, or ""
    static AppIdOf(hwnd) {
        static PROCESS_QUERY_LIMITED_INFORMATION := 0x1000

        ; The frame of a Store app belongs to Windows. The app itself is inside
        inner := WinGetClass(hwnd) = "ApplicationFrameWindow"
            ? DllCall("FindWindowExW", "Ptr", hwnd, "Ptr", 0, "Str", "Windows.UI.Core.CoreWindow", "Ptr", 0, "Ptr") : 0
        process := DllCall("OpenProcess", "UInt", PROCESS_QUERY_LIMITED_INFORMATION, "Int", 0, "UInt", WinGetPID(inner || hwnd), "Ptr")
        if (!process) {
            return ""
        }
        length := 260
        id := Buffer(length * 2, 0)
        failed := DllCall("GetApplicationUserModelId", "Ptr", process, "UInt*", &length, "Ptr", id)
        DllCall("CloseHandle", "Ptr", process)
        return failed ? "" : StrGet(id)
    }

    static Cursor(&x, &y) {
        point := Buffer(8, 0)
        DllCall("GetCursorPos", "Ptr", point)
        x := NumGet(point, 0, "Int")
        y := NumGet(point, 4, "Int")
    }

    ; Has the user pressed a key or moved the mouse in the last second or so?
    static RecentInput() => A_TimeIdle < 1500

    ; Has a window been snapped to an edge, for example with Win+Left?
    static IsSnapped(hwnd) {
        try {
            return DllCall("IsWindowArranged", "Ptr", hwnd)
        }
        return false    ; This Windows version cannot tell
    }

    ; Is the user moving or resizing a window at this moment?
    static IsBeingMoved(hwnd) {
        static GUI_INMOVESIZE := 0x2

        info := Buffer(72, 0)
        NumPut("UInt", info.Size, info)
        thread := DllCall("GetWindowThreadProcessId", "Ptr", hwnd, "Ptr", 0, "UInt")
        return thread && DllCall("GetGUIThreadInfo", "UInt", thread, "Ptr", info) && (NumGet(info, 4, "UInt") & GUI_INMOVESIZE) != 0
    }

    static IsHung(hwnd) => DllCall("IsHungAppWindow", "Ptr", hwnd)

    ; The programs that Windows itself has recognized as games on this PC (lowercase paths)
    static KnownGames() {
        static games := Map(), readAt := 0
        if (!readAt || A_TickCount - readAt > 5000) {
            games := Map()
            readAt := A_TickCount
            Loop Reg, "HKCU\System\GameConfigStore\Children", "K" {
                games[StrLower(RegRead(A_LoopRegKey "\" A_LoopRegName, "MatchedExeFullPath", ""))] := true
            }
        }
        return games
    }
}

; =========================
; WHAT YOU SEE
; =========================

; A short message at the bottom of the screen that the pointer is on, in the colors of the theme
class Notice {
    static window := 0

    ; Never over a full-screen program, and not at all while you are using one
    static Show(text) {
        if (Quiet()) {
            return
        }
        screens := GetScreens()
        covered := CoveredScreens(screens, Desktops.CurrentId())
        Sys.Cursor(&x, &y)
        screen := ScreenAt(screens, x, y)
        if (screen && covered.Has(screen.key)) {
            screen := 0
            for other in screens {
                if (!covered.Has(other.key)) {
                    screen := other
                }
            }
        }
        if (screen) {
            this.Draw(text, screen)
        }
    }

    static Draw(text, screen) {
        static COLOR_HIGHLIGHT := 13, COLOR_HIGHLIGHTTEXT := 14
        static WS_EX_TRANSPARENT := 0x20, WS_EX_NOACTIVATE := 0x8000000    ; Lets clicks through, takes no focus
        static hide := ObjBindMethod(this, "Hide")

        this.Hide()
        this.window := Gui("-Caption +AlwaysOnTop +ToolWindow +E" (WS_EX_TRANSPARENT | WS_EX_NOACTIVATE), text)
        this.window.BackColor := SysColor(COLOR_HIGHLIGHT)
        this.window.MarginX := 20
        this.window.MarginY := 10
        this.window.SetFont("s12 c" SysColor(COLOR_HIGHLIGHTTEXT), "Segoe UI")
        this.window.AddText(, text)
        WinSetTransparent(235, this.window)
        this.window.Show("Hide")
        this.window.GetPos(,, &w, &h)
        this.window.Show(Format("NA x{} y{}", screen.x + (screen.w - w) // 2, screen.y + screen.h - h - 60))
        SetTimer(hide, -1600)
    }

    static Hide() {
        if (this.window) {
            this.window.Destroy()
            this.window := 0
        }
    }
}

; The window to see, add and remove shortcuts
class ShortcutWindow {
    static window := 0, list := 0, choice := 0, keysField := 0, addButton := 0, message := 0
    static apps := []       ; What can be chosen: {name, run}
    static keys := ""       ; The keys you have pressed, like "#s"
    static held := ""       ; The ones of Ctrl, Alt, Shift and Win that are down
    static listener := 0    ; Takes every key while you press yours

    ; For the active app, or without one chosen. Not while you are in a full-screen program.
    static Open(forActive := false) {
        if (Quiet()) {
            return
        }
        active := Sys.Active()
        if (this.window && active = this.window.Hwnd) {    ; It is open already
            this.Listen()
            return
        }
        this.Close()
        chosen := this.Offer(forActive && active ? AppOfWindow(active) : 0)
        this.Build()
        this.ShowList()
        this.Place()
        if (chosen) {
            this.choice.Choose(chosen)
            this.Listen()
        } else {
            this.choice.Focus()
            this.Say("Choose what to open. Then click on Keys and press the ones you want.")
        }
    }

    static Close() {
        window := this.window
        this.window := 0    ; First of all: from now on nothing can start listening again, and the keyboard is yours
        this.StopListening()
        if (window) {
            window.Destroy()
        }
    }

    ; Fills the choice with the apps of the Start menu by name, and with the given one if it is not among them. Returns the
    ; number of the given one.
    static Offer(current) {
        this.apps := []
        mine := 0
        for app in Sys.InstalledApps() {
            this.Insert(app)
            if (current && !mine && IsSameApp(app.run, current.run)) {
                mine := app
            }
        }
        if (current && !mine) {
            this.Insert(mine := current)
        }
        for i, app in this.apps {
            if (app = mine) {
                return i
            }
        }
        return 0
    }

    static Insert(app) {
        at := 1
        while (at <= this.apps.Length && StrCompare(this.apps[at].name, app.name) <= 0) {
            at += 1
        }
        this.apps.InsertAt(at, app)
    }

    static Build() {
        static COLOR_WINDOW := 5, COLOR_WINDOWTEXT := 8, COLOR_HIGHLIGHT := 13, COLOR_HIGHLIGHTTEXT := 14
        static WM_ACTIVATE := 0x6, SS_CENTERIMAGE := 0x200
        static watching := false

        if (!watching) {
            OnMessage(WM_ACTIVATE, ObjBindMethod(this, "Activated"))
            watching := true
        }
        window := this.window := Gui("-Caption +AlwaysOnTop", "Shortcuts")
        window.OnEvent("Escape", (*) => this.Close())
        window.OnEvent("Close", (*) => this.Close())
        window.BackColor := SysColor(COLOR_WINDOW)
        window.SetFont("s11 c" SysColor(COLOR_HIGHLIGHTTEXT), "Segoe UI")
        bar := "h36 +" SS_CENTERIMAGE " Background" SysColor(COLOR_HIGHLIGHT)
        window.AddText("x0 y0 w16 " bar)
        window.AddText("x16 y0 w444 " bar, "Shortcuts").OnEvent("Click", (*) => this.Drag())
        window.AddText("x460 y0 w40 Center " bar, Chr(0x2715)).OnEvent("Click", (*) => this.Close())

        window.SetFont("s10 c" SysColor(COLOR_WINDOWTEXT))
        this.list := window.AddListView("x16 y50 w468 r7 -Multi", ["Keys", "What it opens"])
        this.list.ModifyCol(1, 140)
        this.list.ModifyCol(2, 300)
        window.AddButton("x16 y+8 w120", "Edit as text").OnEvent("Click", (*) => (Sys.Launch(SHORTCUT_FILE), this.Close()))
        window.AddButton("x364 yp w120", "Remove").OnEvent("Click", (*) => this.Remove())

        window.SetFont("Bold")
        window.AddText("x16 y+20", "Add a shortcut")
        window.SetFont("Norm")
        window.AddText("x16 y+12 w44", "Open")
        names := []
        for app in this.apps {
            names.Push(app.name)
        }
        this.choice := window.AddDropDownList("x64 yp-3 w290 r16", names)
        window.AddButton("x364 yp-1 w120", "Something else").OnEvent("Click", (*) => this.SomethingElse())
        window.AddText("x16 y+14 w44", "Keys")
        this.keysField := window.AddEdit("x64 yp-3 w290 ReadOnly Center")
        this.keysField.OnEvent("Focus", (*) => this.KeysFieldFocused())
        this.addButton := window.AddButton("x364 yp-1 w120 Default Disabled", "Add")
        this.addButton.OnEvent("Click", (*) => this.Add())
        this.message := window.AddText("x16 y+12 w468 h40")

        window.SetFont("s9")
        window.AddText("x16 y+10 w468", "Always there:`n" ShortcutText())
        window.MarginY := 16
    }

    ; In the middle of the screen the pointer is on
    static Place() {
        this.window.Show("Hide w500")
        this.window.GetPos(,, &w, &h)
        Sys.Cursor(&x, &y)
        screen := ScreenAt(GetScreens(), x, y)
        if (screen) {
            this.window.Show(Format("x{} y{}", screen.x + (screen.w - w) // 2, screen.y + (screen.h - h) // 2))
        } else {
            this.window.Show()
        }
    }

    static Drag() {
        static WM_NCLBUTTONDOWN := 0xA1, HTCAPTION := 2

        PostMessage(WM_NCLBUTTONDOWN, HTCAPTION, 0,, this.window)
    }

    static ShowList() {
        if (this.window) {
            this.list.Delete()
            for shortcut in appShortcuts {
                this.list.Add("", KeysLabel(shortcut.keys), shortcut.app.name)
            }
        }
    }

    static Say(text) {
        this.message.Text := text
    }

    ; Windows reports this a moment late. By then you may have gone on
    static KeysFieldFocused() {
        if (this.window && WinActive(this.window) && this.window.FocusedCtrl = this.keysField) {
            this.Listen()
        }
    }

    ; Takes the next keys you press, even those that Windows uses itself. Starts only when Ctrl, Alt, Shift and Win are up:
    ; if one that Windows has seen going down were taken on its way up, Windows would go on as if it were held.
    static Listen() {
        static again := ObjBindMethod(this, "Listen")

        if (this.listener || !this.window) {
            return
        }
        if (Sys.IsHoldingKeys()) {
            SetTimer(again, -30)
            return
        }
        this.keys := ""
        this.held := ""
        this.addButton.Enabled := false
        this.listener := Sys.ListenToKeys(ObjBindMethod(this, "KeyDown"), ObjBindMethod(this, "KeyUp"), ObjBindMethod(this, "Ended"))
        this.keysField.Value := "..."
        this.keysField.Focus()
        this.Say("Press the keys you want" (this.choice.Value ? " for " this.choice.Text : "") ", for example Win+S.")
    }

    ; The time is up. An earlier one that ends late does not count.
    static Ended(listener) {
        if (listener = this.listener) {
            this.StopListening()
        }
    }

    static StopListening() {
        if (this.listener) {
            listener := this.listener
            this.listener := 0
            listener.Stop()
            if (this.window && this.keys = "") {
                this.keysField.Value := ""
                this.Say("Click on Keys, then press the ones you want.")
            }
        }
    }

    ; Another window has become active: the keyboard belongs to that one
    static Activated(wParam, lParam, msg, hwnd) {
        if (this.window && hwnd = this.window.Hwnd && !(wParam & 0xFFFF)) {
            this.StopListening()
        }
    }

    static Modifier(vk) {
        static SYMBOLS := Map(0x10, "+", 0xA0, "+", 0xA1, "+", 0x11, "^", 0xA2, "^", 0xA3, "^", 0x12, "!", 0xA4, "!", 0xA5, "!"
            , 0x5B, "#", 0x5C, "#")

        return SYMBOLS.Get(vk, "")
    }

    static KeyUp(hook, vk, sc) {
        if (this.listener && (symbol := this.Modifier(vk)) != "") {
            this.held := StrReplace(this.held, symbol)
            if (this.held = "" && this.keys != "") {
                this.StopListening()    ; You have pressed your keys, and Windows has not missed any of them going up
                this.addButton.Focus()  ; So that Enter adds it
            }
        }
    }

    static KeyDown(hook, vk, sc) {
        if (!this.listener) {
            return
        }
        if ((symbol := this.Modifier(vk)) != "") {
            this.held .= InStr(this.held, symbol) ? "" : symbol
            this.keysField.Value := KeysLabel(InOrder(this.held) "...")
            return
        }
        name := GetKeyName(sc ? Format("vk{:x}sc{:x}", vk, sc) : Format("vk{:x}", vk))
        if (this.held = "" && name = "Escape") {
            this.Close()
            return
        }
        if (this.held = "" && name = "Tab") {
            this.StopListening()
            this.choice.Focus()
            return
        }

        keys := InOrder(this.held) name
        this.keysField.Value := KeysLabel(keys)
        problem := KeysProblem(keys)
        this.keys := problem = "" ? keys : ""    ; After a problem it goes on listening, so you can try others at once
        this.addButton.Enabled := problem = ""
        if (problem != "") {
            this.Say(problem)
            return
        }
        if (at := FindShortcut(appShortcuts, keys)) {
            this.Say(KeysLabel(keys) " goes to " appShortcuts[at].app.name " now. Add replaces that.")
        } else if ((use := WindowsUse(keys)) != "") {
            this.Say("Windows uses " KeysLabel(keys) " for " use ". Add replaces that.")
        } else {
            this.Say(KeysLabel(keys) " is free.")
        }
    }

    static Add() {
        this.StopListening()
        if (this.keys = "") {
            return
        }
        if (!this.choice.Value) {
            this.Say("Choose what to open first.")
            return
        }
        label := KeysLabel(this.keys)
        chosen := this.apps[this.choice.Value]
        AddShortcut(this.keys, chosen.run, chosen.name)
        this.keys := ""
        this.keysField.Value := ""
        this.choice.Focus()
        this.addButton.Enabled := false
        app := AppFrom(chosen.run, chosen.name)
        this.Say(label " now " (app.exe != "" || app.id != "" ? "goes to " : "opens ") app.name ".")
    }

    static Remove() {
        row := this.list.GetNext()
        if (!row) {
            this.Say("Click on the shortcut in the list that you want to remove.")
            return
        }
        keys := appShortcuts[row].keys
        RemoveShortcut(keys)
        this.Say(KeysLabel(keys) " is free again.")
    }

    static SomethingElse() {
        this.StopListening()
        this.window.Opt("+OwnDialogs")    ; The question appears in front of this window
        answer := InputBox("A program, file, folder or web address.`n`nIn File Explorer, Ctrl+Shift+C copies the path of what is selected."
            , "Open something else", "w460 h150")
        what := Trim(answer.Value)
        if (answer.Result = "OK" && what != "" && this.window) {
            this.apps.Push({name: AppFrom(what).name, run: what})
            this.choice.Add([this.apps[this.apps.Length].name])
            this.choice.Choose(this.apps.Length)
            this.Listen()
        }
    }
}

; The app a window belongs to: {name, run}, or 0
AppOfWindow(hwnd) {
    if (!IsAppWindow(hwnd)) {
        return 0
    }
    try {
        id := Sys.AppIdOf(hwnd)
        path := WinGetProcessPath(hwnd)
        return {name: NameOf(path), run: id != "" ? "shell:AppsFolder\" id : path}
    }
    return 0
}

; Do two entries open the same app?
IsSameApp(what, other) {
    a := AppFrom(what, "-")
    b := AppFrom(other, "-")
    if (a.id != "" || a.run = b.run) {
        return a.id = b.id
    }
    return a.exe != "" && a.exe = b.exe && !(InStr(a.run, "\") && InStr(b.run, "\"))    ; explorer.exe and C:\Windows\explorer.exe
}

; The icon in the taskbar and its menu
class Tray {
    static PAUSE := "Pause tiling`tCtrl+Win+P", NEXT := "Use the next desktop", DIVIDE := "Keep dividing this desktop"
    static CLOSES := "Close windows with a middle click"
    static full := Menu()    ; What happens when every tile is taken

    static SetUp() {
        static MSGFLT_ALLOW := 1

        menu := A_TrayMenu
        menu.Delete()
        menu.Add(this.PAUSE, TogglePause)
        menu.Add("Re-tile this desktop`tCtrl+Win+R", Retile)
        this.full.Add(this.NEXT, (*) => SetWhenFull("next desktop"), "Radio")
        this.full.Add(this.DIVIDE, (*) => SetWhenFull("divide"), "Radio")
        menu.Add("When a desktop is full", this.full)
        menu.Add(this.CLOSES, (*) => SetMiddleClick(!middleCloses))
        menu.Add()
        menu.Add("Shortcuts", (*) => ShortcutWindow.Open())
        menu.Add("Reload", (*) => Reload())
        menu.Add("Exit", (*) => ExitApp())
        menu.Default := "Shortcuts"    ; On a double-click
        ; When Explorer restarts, programs have to add their icons again. Without this, a program that runs as
        ; administrator is not told.
        DllCall("ChangeWindowMessageFilterEx", "Ptr", A_ScriptHwnd
            , "UInt", DllCall("RegisterWindowMessage", "Str", "TaskbarCreated", "UInt"), "UInt", MSGFLT_ALLOW, "Ptr", 0)
        this.Update()
    }

    static Update() {
        for item, on in Map(this.PAUSE, paused, this.CLOSES, middleCloses) {
            if (on) {
                A_TrayMenu.Check(item)
            } else {
                A_TrayMenu.Uncheck(item)
            }
        }
        this.full.Uncheck(whenFull = "divide" ? this.NEXT : this.DIVIDE)
        this.full.Check(whenFull = "divide" ? this.DIVIDE : this.NEXT)
        A_IconTip := "AutoTiler " VERSION (paused ? " (paused)" : "")
        icon := DrawIcon(paused)
        TraySetIcon("HICON:*" icon,, true)    ; * makes a copy
        DllCall("DestroyIcon", "Ptr", icon)
    }
}

; The icon: three columns next to two rows, in the theme's color, or grey while paused
DrawIcon(paused) {
    static SM_CXSMICON := 49, COLOR_HIGHLIGHT := 13
    static TILES := [[0, 3, 3, 10], [4, 3, 3, 10], [8, 3, 3, 10], [12, 0, 4, 7], [12, 8, 4, 8]]    ; x, y, w, h in 16ths

    size := SysGet(SM_CXSMICON)
    color := Integer("0xFF" (paused ? "808080" : SysColor(COLOR_HIGHLIGHT)))
    header := Buffer(40, 0)
    NumPut("UInt", header.Size, "Int", size, "Int", -size, "UShort", 1, "UShort", 32, header)
    picture := DllCall("CreateDIBSection", "Ptr", 0, "Ptr", header, "UInt", 0, "Ptr*", &pixels := 0, "Ptr", 0, "UInt", 0, "Ptr")
    for tile in TILES {
        left := tile[1] * size // 16
        top := tile[2] * size // 16
        Loop (tile[2] + tile[4]) * size // 16 - top {
            y := top + A_Index - 1
            Loop (tile[1] + tile[3]) * size // 16 - left {
                NumPut("UInt", color, pixels, (y * size + left + A_Index - 1) * 4)
            }
        }
    }
    mask := DllCall("CreateBitmap", "Int", size, "Int", size, "UInt", 1, "UInt", 1, "Ptr", Buffer(size * size, 0), "Ptr")
    info := Buffer(32, 0)
    NumPut("Int", 1, info, 0), NumPut("Ptr", mask, info, 16), NumPut("Ptr", picture, info, 24)
    icon := DllCall("CreateIconIndirect", "Ptr", info, "Ptr")
    DllCall("DeleteObject", "Ptr", mask)
    DllCall("DeleteObject", "Ptr", picture)
    return icon
}

; A color of the current theme, as RRGGBB
SysColor(index) {
    color := DllCall("GetSysColor", "Int", index, "UInt")
    return Format("{:02X}{:02X}{:02X}", color & 0xFF, color >> 8 & 0xFF, color >> 16 & 0xFF)
}

ShortcutText() {
    text := ""
    for shortcut in SHORTCUTS {
        if (shortcut.label = "Win+F1") {
            text .= "Win+F1 to Win+F9:  Go to desktop 1 to 9`n"
        } else if (!RegExMatch(shortcut.label, "^Win\+F\d$")) {
            text .= shortcut.label ":  " shortcut.does "`n"
        }
    }
    text .= "Dragging a title bar:  Take that window out of the grid`n"
    if (middleCloses) {
        text .= "Middle click on a title bar:  Close that window`n"
    }
    return text "`nWindows' own shortcuts move a window to another tile:`n"
        . "Win+Left or Win+Right:  First or last tile on its screen`n"
        . "Win+Shift+Left or Win+Shift+Right:  The other screen"
}

; =========================
; START
; =========================

Main() {
    Persistent()
    OnError(LogError)
    OnExit(ReleaseFloating)
    UsePixels()
    WinWait("ahk_class Shell_TrayWnd",, 60)    ; At sign-in, Windows Explorer may not be ready yet
    Desktops.Load()
    LoadSettings()
    Tray.SetUp()
    for shortcut in SHORTCUTS {
        Hotkey(shortcut.key, shortcut.run)
    }
    StartTiling()
    Notice.Show("Tiling is on")
    LoadShortcuts()
}

; Events only make Tidy() run sooner. The timer makes sure that it runs, even if Windows does not report something.
StartTiling() {
    static WM_DISPLAYCHANGE := 0x7E, WM_SYSCOLORCHANGE := 0x15
    static MOVESIZESTART := 0xA, MOVESIZEEND := 0xB, MINIMIZESTART := 0x16, MINIMIZEEND := 0x17

    DllCall("RegisterShellHookWindow", "Ptr", A_ScriptHwnd)
    OnMessage(DllCall("RegisterWindowMessage", "Str", "SHELLHOOK", "UInt"), OnShellEvent)
    OnMessage(WM_DISPLAYCHANGE, (*) => Kick(100))
    OnMessage(WM_SYSCOLORCHANGE, (*) => Tray.Update())
    callback := CallbackCreate(OnWindowEvent, "F", 7)
    for events in [[MOVESIZESTART, MOVESIZEEND], [MINIMIZESTART, MINIMIZEEND]] {
        DllCall("SetWinEventHook", "UInt", events[1], "UInt", events[2], "Ptr", 0, "Ptr", callback
            , "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
    }
    SetTimer(Look, CHECK_EVERY_MS)
}

Look() {
    static count := 0

    Tidy()
    WatchMiddleButton()
    if (Mod(++count, 8) = 0) {    ; About every 2 seconds
        CheckShortcutFile()
    }
}

; A window has opened, closed or become active
OnShellEvent(code, *) {
    static CREATED := 1, DESTROYED := 2, ACTIVATED := 4

    code &= 0x7FFF    ; The highest bit only says that a full-screen program is involved
    if (code = CREATED || code = DESTROYED || code = ACTIVATED) {
        Kick()
    }
}

; Windows writes only the lower half of these numbers. The other half is whatever was in memory before.
OnWindowEvent(hook, event, hwnd, object, child, *) {
    static LOWER_HALF := 0xFFFFFFFF

    event &= LOWER_HALF
    if (!((object | child) & LOWER_HALF)) {    ; The window itself, not something inside it
        if (event <= 0xB) {
            OnMoveSize(event, hwnd)
        } else {
            Kick()
        }
    }
}

; Without the tiler nobody could take floating windows off the top again. After a reload it still knows them.
ReleaseFloating(reason, *) {
    if (reason != "Reload" && reason != "Single") {
        before := DetectHiddenWindows(true)
        for hwnd in WinGetList() {
            if (IsFloating(hwnd)) {
                StopFloating(hwnd)
            }
        }
        DetectHiddenWindows(before)
    }
    return 0
}

; Writes an error down instead of showing a box, which could cover a game. Tiling goes on at the next look. The same
; error is written once a minute at most.
LogError(error, *) {
    static last := "", at := 0

    entry := Format("line {} ({}): {} {}", error.Line, error.What, error.Message, error.Extra)
    if (entry != last || A_TickCount - at > 60000) {
        last := entry
        at := A_TickCount
        try {
            log := A_ScriptDir "\AutoTiler-errors.log"
            if (FileExist(log) && FileGetSize(log) > 100000) {
                FileDelete(log)
            }
            FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " entry "`n", log, "UTF-8")
        }
    }
    return 1
}

if (A_LineFile = A_ScriptFullPath) {    ; Not when the tests include this file
    Main()
}
