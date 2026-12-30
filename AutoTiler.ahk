/*
 * AutoTiler: dynamic tiling for Windows 11 with virtual desktops
 *
 * The windows on each screen always share all of it:
 *   Big (landscape) screen   one window fills it, two take halves, three take thirds
 *   Portrait screen          one window fills it, two take the top and bottom half
 *   Both full                the next window goes to the next virtual desktop
 * The layout adjusts itself when a window opens, closes, or is minimized, moved or resized.
 *
 * Shortcuts (the tray menu lists them too)
 *   Ctrl+Win+P    Pause or resume tiling
 *   Ctrl+Win+R    Put every window on this desktop back in the grid, with equal sizes
 *   Ctrl+Win+T    Take the active window out of the grid and keep it on top, or put it back
 *   Win+F1..F9    Go to virtual desktop 1..9
 *   Win+F, Win+Enter, Win+B, Win+C    Firefox, Terminal, Blender, VS Code
 *
 * Windows' own shortcuts move a window to another tile
 *   Win+Left, Win+Right                 First or last tile on its screen
 *   Win+Shift+Left, Win+Shift+Right     The other screen
 *
 * How it works: Tidy() compares the windows that are really on screen with the places it remembers and corrects
 * the difference. It runs when something happens, and a few times a second anyway, so nothing stays out of step.
 */

#Requires AutoHotkey v2.0
#SingleInstance Force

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

; Apps with a shortcut. exe is the program that owns the app's window; run is what starts it.
APPS := [
    {key: "#f", label: "Win+F", name: "Firefox", exe: "firefox.exe", run: "firefox.exe"},
    {key: "#Enter", label: "Win+Enter", name: "Terminal", exe: "WindowsTerminal.exe", run: "wt.exe"},
    {key: "#b", label: "Win+B", name: "Blender", exe: "blender.exe"
        , run: "C:\Program Files (x86)\Steam\steamapps\common\Blender\blender.exe"},
    {key: "#c", label: "Win+C", name: "VS Code", exe: "Code.exe"
        , run: EnvGet("LOCALAPPDATA") "\Programs\Microsoft VS Code\Code.exe"}
]

; All shortcuts. The tray menu shows this list. ^ is Ctrl, # is Win; $ stops Win+F1 from opening Windows' help.
SHORTCUTS := [
    {key: "^#p", label: "Ctrl+Win+P", does: "Pause or resume tiling", run: TogglePause},
    {key: "^#r", label: "Ctrl+Win+R", does: "Put every window on this desktop back in the grid", run: Retile},
    {key: "^#t", label: "Ctrl+Win+T", does: "Take the active window out of the grid, or put it back", run: ToggleFloat}
]
Loop 9 {
    SHORTCUTS.Push({key: "$#F" A_Index, label: "Win+F" A_Index, does: "Go to desktop " A_Index, run: GoToDesktop.Bind(A_Index)})
}
for app in APPS {
    SHORTCUTS.Push({key: app.key, label: app.label, does: "Go to " app.name ", or start it", run: OpenApp.Bind(app)})
}

; =========================
; WHAT THE SHORTCUTS DO
; =========================

paused := false
expected := 0    ; {exe, until}: an app that was started with a shortcut, and whose window has not opened yet

; Puts every window on this desktop back in the grid, in the same order and with equal sizes. Extra windows go to the
; next desktop, but you stay here.
Retile(*) {
    UsePixels()
    screens := GetScreens(true)
    desk := Desktops.CurrentId()
    for screen in screens {
        if (shares.Has(desk "|" screen.key)) {
            shares.Delete(desk "|" screen.key)
        }
    }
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
    Tidy(true, false)
}

; Takes the active window out of the grid and keeps it on top of the others, or puts it back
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
        StartFloating(hwnd)
    } else if (!CanTile(hwnd)) {
        Notice.Show("This window stays out of the grid")
        return
    }
    Tidy(true)
}

IsResizable(hwnd) => (WinGetStyle(hwnd) & 0x40000) != 0

; A floating window carries a mark, so it is still known after a restart of the tiler
IsFloating(hwnd) => DllCall("GetPropW", "Ptr", hwnd, "Str", "AutoTiler.Float", "Ptr") != 0

StartFloating(hwnd) {
    static SHARE := 0.6    ; Of the screen, at most

    screen := ScreenOf(hwnd, GetScreens(true))
    rect := VisibleRect(hwnd)
    if (!rect) {
        return
    }
    if (IsMaximized(hwnd)) {
        Unmaximize(hwnd)
    }
    w := Min(rect.w, Round(screen.w * SHARE))
    h := Min(rect.h, Round(screen.h * SHARE))
    places[hwnd].here := false
    DllCall("SetPropW", "Ptr", hwnd, "Str", "AutoTiler.Float", "Ptr", 1)
    PlaceVisible(hwnd, {x: screen.x + (screen.w - w) // 2, y: screen.y + (screen.h - h) // 2, w: w, h: h})
    KeepOnTop(hwnd, true)
}

StopFloating(hwnd) {
    DllCall("RemovePropW", "Ptr", hwnd, "Str", "AutoTiler.Float", "Ptr")
    KeepOnTop(hwnd, false)
    Kick(80)
}

KeepOnTop(hwnd, on) {
    static HWND_TOPMOST := -1, HWND_NOTOPMOST := -2
    static SWP_NOSIZE := 0x1, SWP_NOMOVE := 0x2, SWP_NOACTIVATE := 0x10, SWP_ASYNCWINDOWPOS := 0x4000

    wait := DllCall("IsHungAppWindow", "Ptr", hwnd) ? SWP_ASYNCWINDOWPOS : 0    ; Only wait for an app that responds
    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", on ? HWND_TOPMOST : HWND_NOTOPMOST, "Int", 0, "Int", 0, "Int", 0, "Int", 0
        , "UInt", SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE | wait)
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

    if (hwnd := FindAppWindow(app.exe)) {
        index := Desktops.Of(hwnd)
        if (index >= 0 && index != Desktops.Current()) {
            SwitchTo(index)
            SetTimer(() => Sys.Activate(hwnd), -120)    ; Its desktop has to appear first
        } else {
            Sys.Activate(hwnd)
        }
    } else if (InStr(app.run, "\") && !FileExist(app.run)) {
        Notice.Show(app.name " was not found at " app.run)
    } else if (Sys.Launch(app.run)) {
        expected := {exe: app.exe, until: A_TickCount + 20000}
    } else {
        Notice.Show(app.name " could not be started")
    }
}

; The front window of a program, preferably on this desktop. A window that is always on top, like a picture-in-picture
; video, is the last choice.
FindAppWindow(exe) {
    static WS_EX_TOPMOST := 0x8

    before := DetectHiddenWindows(true)    ; Windows on other desktops count as hidden
    best := 0
    bestScore := 0
    for hwnd in WinGetList("ahk_exe " exe) {
        if (!IsAppWindow(hwnd)) {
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
    try {
        if (WinGetProcessName(hwnd) = expected.exe) {
            expected := 0
            return true
        }
    }
    return false
}

; =========================
; KEEPING THE GRID TIDY
; =========================

; Where each window belongs: window -> {
;   desk, screen    its desktop (id) and screen (key)
;   order           windows on a screen are sorted by this number; kept while a window is away, so it finds its place again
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
shares := Map()     ; "desktop|screen" -> sizes, after a window has been resized by hand
layouts := Map()    ; "desktop|screen" -> {of, tiles}: the tiles worked out last, and for which windows
waiting := Map()    ; window -> {since, next, desk}: windows that are not in the grid yet
visited := Map()    ; desktops that have been tidied since the tiler started

; Compares what is on the screen with the places it remembers, and corrects the difference. Costs little when nothing
; has changed, so it can run often. With force it also runs while tiling is paused. Without follow you stay on this
; desktop, even if your window has to go to another one.
Tidy(force := false, follow := true) {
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
        noRoom := Arrange(desk, screens, WindowsHere(desk, adopt || force), adopt)
        visited[desk] := true
        if (noRoom.Length) {
            Overflow(noRoom, follow && !adopt)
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
    for list in [places, waiting] {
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
        } else if (IsReady(hwnd, desk, atOnce)) {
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
IsReady(hwnd, desk, atOnce) {
    if (!CanTile(hwnd) || IsFullscreen(hwnd) || !HasTitle(hwnd)) {    ; Without a title it is not finished
        return false
    }
    now := A_TickCount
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
Arrange(desk, screens, windows, adopt := false, elsewhere := false) {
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
    noRoom := PlaceNewcomers(desk, screens, groups, windows, adopt, covered)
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
    return noRoom
}

; The screens that a full-screen program covers: key -> true. It need not be the active window: you may be using the other
; screen while a game waits on this one. Windows behind it are left alone until it is gone, because a game may change the
; resolution. A window of the grid in front of it takes the screen back.
CoveredScreens(screens, desk) {
    covered := Map()
    decided := Map()
    active := Sys.Active()
    if (IsFullscreen(active)) {
        key := ScreenOf(active, screens).key
        covered[key] := true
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
                covered[key] := true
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

; Finds a place for the windows that are not in the grid yet
PlaceNewcomers(desk, screens, groups, windows, adopt, covered) {
    newcomers := []
    Loop windows.Length {
        hwnd := windows[windows.Length + 1 - A_Index]    ; From back to front: the oldest first
        if (!IsInGrid(hwnd, desk)) {
            newcomers.Push(hwnd)
        }
    }
    if (adopt) {
        newcomers := ByPosition(newcomers, screens)
    }

    undecided := []
    for hwnd in newcomers {
        place := places.Get(hwnd, 0)
        key := ""
        if (place && place.desk = desk) {
            key := place.screen          ; It is back
            order := place.order
        } else {
            order := NextOrder()
            if (adopt) {
                key := ScreenOf(hwnd, screens).key
            } else if (landed && landed.hwnd = hwnd) {
                key := ScreenAt(screens, landed.x, landed.y).key
            } else if (IsMaximized(hwnd)) {
                Unmaximize(hwnd)         ; It opened that way because it was closed that way
            }
        }
        screen := ScreenByKey(screens, key)
        if (screen && groups[key].Length < screen.cap) {
            Join(hwnd, desk, key, order, groups, !adopt && !place)
        } else {
            undecided.Push(hwnd)
        }
    }

    noRoom := []
    for hwnd in undecided {
        screen := FindRoom(screens, groups, covered)
        if (screen) {
            Join(hwnd, desk, screen.key, NextOrder(), groups, !adopt)
        } else if (!IsMaximized(hwnd)) {    ; A maximized window needs no tile until it is restored
            noRoom.Push(hwnd)
        }
    }
    return noRoom
}

Join(hwnd, desk, key, order, groups, opened) {
    if (desk = Desktops.CurrentId() && IsExpected(hwnd) && !Quiet()) {
        Sys.Activate(hwnd)
    }
    places[hwnd] := {desk: desk, screen: key, order: order, here: true, target: 0, rest: 0, sent: 0, sentAt: 0, sentFrom: 0
        , cloakedAt: 0, restoring: IsMaximized(hwnd) && opened, coveredOn: ""}
    AddInOrder(groups[key], hwnd)
    if (waiting.Has(hwnd)) {
        waiting.Delete(hwnd)
    }
}

; The first screen with room. One that a full-screen program covers is the last choice.
FindRoom(screens, groups, covered) {
    behind := 0
    for screen in screens {
        if (groups[screen.key].Length < screen.cap) {
            if (!covered.Has(screen.key)) {
                return screen
            }
            behind := screen
        }
    }
    return behind
}

AddInOrder(group, hwnd) {
    at := 1
    while (at <= group.Length && places[group[at]].order <= places[hwnd].order) {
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

; The tiles for the windows on a screen. Worked out again only when the windows, their shares or the screen have
; changed, because every window is asked for its smallest size.
TilesFor(desk, screen, group) {
    key := desk "|" screen.key
    if (!shares.Has(key) || shares[key].Length != group.Length) {
        shares[key] := []
        Loop group.Length {
            shares[key].Push(1)
        }
    }
    of := Format("{},{},{},{}", screen.x, screen.y, screen.w, screen.h)
    for i, hwnd in group {
        of .= "|" hwnd "*" shares[key][i]
    }
    if (!layouts.Has(key) || layouts[key].of != of) {
        smallest := []
        for hwnd in group {
            size := group.Length > 1 ? SmallestSize(hwnd) : {w: 0, h: 0}
            smallest.Push(screen.across ? size.w : size.h)
        }
        layouts[key] := {of: of, tiles: TileRects(screen, shares[key], smallest, GAP_PX)}
    }
    return layouts[key].tiles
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

dragged := 0    ; {hwnd, from}: the window the user is moving or resizing right now, and where it was
dropped := 0    ; {hwnd, from, x, y}: the window the user has just let go, where it was, and where the pointer is
landed := 0     ; The same for a window that is not in the grid yet, like a browser tab that was dragged out

; Windows reports that the user starts (0xA) or stops (0xB) moving or resizing a window
OnMoveSize(event, hwnd) {
    static EVENT_SYSTEM_MOVESIZESTART := 0xA
    global dragged, dropped

    UsePixels()
    if (event = EVENT_SYSTEM_MOVESIZESTART) {
        dragged := {hwnd: hwnd, from: VisibleRect(hwnd)}
    } else if (dragged && dragged.hwnd = hwnd) {
        Sys.Cursor(&x, &y)
        dropped := {hwnd: hwnd, from: dragged.from, x: x, y: y}
        dragged := 0
        Kick(10)
    }
}

; Is a move or resize still going on? Asks Windows, because the report that it has ended never comes if the window closes.
IsDragging() {
    static GUI_INMOVESIZE := 0x2
    global dragged

    if (dragged) {
        info := Buffer(72, 0)
        NumPut("UInt", info.Size, info)
        thread := DllCall("GetWindowThreadProcessId", "Ptr", dragged.hwnd, "Ptr", 0, "UInt")
        if (thread && DllCall("GetGUIThreadInfo", "UInt", thread, "Ptr", info) && NumGet(info, 4, "UInt") & GUI_INMOVESIZE) {
            return true
        }
        dragged := 0
    }
    return false
}

; If the user has moved or resized a window of the grid, changes the places to match. Returns whether it did.
FollowTheUser(desk, screens, groups) {
    global dropped, landed

    if (dropped) {
        done := dropped
        dropped := 0
        hwnd := done.hwnd
        if (!IsInGroups(hwnd, desk, groups)) {
            landed := done
            return false
        }
        rect := VisibleRect(hwnd)
        if (!rect || IsSame(rect, done.from)) {
            return false
        }
        if (IsMaximized(hwnd)) {
            return TakePlaceAlong(hwnd, desk, screens, groups)
        }
        if (Sys.IsSnapped(hwnd)) {    ; Windows has put it somewhere else than where the pointer is
            SnapPoint(rect, screens, &x, &y)
            done.x := x
            done.y := y
        }
        places[hwnd].rest := 0    ; Wherever it goes now, it has to be put in its tile
        places[hwnd].sent := 0
        if (IsResize(done.from, rect)) {
            return ShareOut(hwnd, rect, desk, screens, groups)
        }
        return MoveInGrid(hwnd, done.x, done.y, desk, screens, groups)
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
        SnapPoint(rect, screens, &x, &y)
    } else if (ScreenAt(screens, x, y).key = place.screen) {
        return false
    }
    place.rest := 0
    place.sent := 0
    return MoveInGrid(hwnd, x, y, desk, screens, groups)
}

; Which tile a snapped window is meant for: the one in its middle. On a portrait screen, Win+Left and Win+Right give a
; window the left or right half at full height. That means the top and the bottom tile there.
SnapPoint(rect, screens, &x, &y) {
    x := rect.x + rect.w // 2
    y := rect.y + rect.h // 2
    screen := ScreenAt(screens, x, y)
    if (!screen.across && rect.h > screen.h * 0.75) {
        y := x < screen.x + screen.w // 2 ? screen.y : screen.y + screen.h - 1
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

; A resize leaves the opposite edges where they are; a move does not
IsResize(from, to) {
    sameX := Abs(from.x - to.x) <= 2 || Abs(from.x + from.w - to.x - to.w) <= 2
    sameY := Abs(from.y - to.y) <= 2 || Abs(from.y + from.h - to.y - to.h) <= 2
    return sameX && sameY
}

; Gives a window the tile at a point. On its own screen, or on one that is full, it swaps with the window there.
MoveInGrid(hwnd, x, y, desk, screens, groups) {
    place := places[hwnd]
    screen := ScreenAt(screens, x, y)
    group := groups[screen.key]
    at := TileAt(layouts.Get(desk "|" screen.key, 0), group, screen, x, y)
    if (screen.key = place.screen || group.Length >= screen.cap) {
        other := places[group[at]]
        order := place.order, key := place.screen
        place.order := other.order, place.screen := other.screen
        other.order := order, other.screen := key
        return true
    }

    place.screen := screen.key
    place.order := NextOrder()
    layout := layouts.Get(desk "|" screen.key, 0)
    if (layout && at && at <= layout.tiles.Length) {
        tile := layout.tiles[at]
        if (screen.across ? x > tile.x + tile.w // 2 : y > tile.y + tile.h // 2) {
            at += 1    ; Past the middle of that window, so behind it
        }
        if (at <= group.Length) {
            after := places[group[at]].order
            place.order := at > 1 ? (places[group[at - 1]].order + after) / 2 : after - 0.5
        }
    }
    return true
}

; The number of the window whose tile contains a point
TileAt(layout, group, screen, x, y) {
    if (layout && layout.tiles.Length = group.Length) {
        for i, tile in layout.tiles {
            if (screen.across ? x < tile.x + tile.w : y < tile.y + tile.h) {
                return i
            }
        }
    }
    return group.Length
}

; The user has resized a window: its neighbors take up the difference
ShareOut(hwnd, rect, desk, screens, groups) {
    static LEAST := 100

    screen := ScreenByKey(screens, places[hwnd].screen)
    key := desk "|" screen.key
    group := groups[screen.key]
    if (group.Length < 2 || !layouts.Has(key) || layouts[key].tiles.Length != group.Length) {
        return false
    }
    sizes := []
    at := 0
    for i, tile in layouts[key].tiles {
        sizes.Push(screen.across ? tile.w : tile.h)
        if (group[i] = hwnd) {
            at := i
            start := screen.across ? rect.x - tile.x : rect.y - tile.y
            end := screen.across ? rect.x + rect.w - tile.x - tile.w : rect.y + rect.h - tile.y - tile.h
        }
    }
    if (at > 1) {
        start := Max(LEAST - sizes[at - 1], Min(start, sizes[at] - LEAST))
        sizes[at - 1] += start
        sizes[at] -= start
    }
    if (at < group.Length) {
        end := Max(LEAST - sizes[at], Min(end, sizes[at + 1] - LEAST))
        sizes[at] += end
        sizes[at + 1] -= end
    }
    shares[key] := sizes
    return true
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
ScreenAt(screens, x, y) {
    nearest := 0
    best := 0
    for screen in screens {
        dx := Max(screen.x - x, 0, x - (screen.x + screen.w - 1))
        dy := Max(screen.y - y, 0, y - (screen.y + screen.h - 1))
        distance := dx * dx + dy * dy
        if (!nearest || distance < best) {
            nearest := screen
            best := distance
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

; Is this window in full screen, like a game or a video? Covering the monitor is not enough: when the taskbar hides itself, a
; maximized window does that too, and so does a window that has the screen to itself. But a program that goes full screen
; drops its resize border. Some games keep it.
IsFullscreen(hwnd) {
    static WS_THICKFRAME := 0x40000
    static SHELL := ["Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd"]

    if (!hwnd) {
        return false
    }
    try {
        if ((WinGetStyle(hwnd) & WS_THICKFRAME && !IsGame(hwnd)) || HasItem(SHELL, WinGetClass(hwnd))) {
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
    static Launch(file) {
        static VT_UI4 := 0x13, SWC_DESKTOP := 8, ASFW_ANY := 0xFFFFFFFF

        DllCall("AllowSetForegroundWindow", "UInt", ASFW_ANY)
        try {
            ComObject("Shell.Application").Windows.Item(ComValue(VT_UI4, SWC_DESKTOP)).Document.Application.ShellExecute(file)
            return true
        }
        return false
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

; The icon in the taskbar and its menu
class Tray {
    static PAUSE := "Pause tiling`tCtrl+Win+P"

    static SetUp() {
        static MSGFLT_ALLOW := 1

        menu := A_TrayMenu
        menu.Delete()
        menu.Add(this.PAUSE, TogglePause)
        menu.Add("Re-tile this desktop`tCtrl+Win+R", Retile)
        menu.Add()
        menu.Add("Shortcuts", (*) => MsgBox(ShortcutText(), "AutoTiler shortcuts"))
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
        if (paused) {
            A_TrayMenu.Check(this.PAUSE)
        } else {
            A_TrayMenu.Uncheck(this.PAUSE)
        }
        A_IconTip := paused ? "AutoTiler (paused)" : "AutoTiler"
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
    Tray.SetUp()
    for shortcut in SHORTCUTS {
        Hotkey(shortcut.key, shortcut.run)
    }
    StartTiling()
    Notice.Show("Tiling is on")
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

Look() => Tidy()

; A window has opened, closed or become active
OnShellEvent(code, *) {
    static CREATED := 1, DESTROYED := 2, ACTIVATED := 4

    code &= 0x7FFF    ; The highest bit only says that a full-screen program is involved
    if (code = CREATED || code = DESTROYED || code = ACTIVATED) {
        Kick()
    }
}

OnWindowEvent(hook, event, hwnd, object, child, *) {
    if (object = 0 && child = 0) {    ; The window itself, not something inside it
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
        DetectHiddenWindows(true)
        for hwnd in WinGetList() {
            if (IsFloating(hwnd)) {
                StopFloating(hwnd)
            }
        }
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
