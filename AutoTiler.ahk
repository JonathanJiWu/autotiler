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

; Window classes that are never tiled: parts of the Windows shell, dialogs, and a script's own debug window
IGNORED_CLASSES := [
    "Shell_TrayWnd",
    "Shell_SecondaryTrayWnd",
    "Progman",
    "WorkerW",
    "Windows.UI.Core.CoreWindow",
    "Xaml_WindowedPopupClass",
    "ApplicationManager_DesktopShellWindow",
    "#32770",
    "AutoHotkey"
]

; Games are never tiled. They are recognized by Windows' own list of games, by their engine's window class, or by
; living in a Steam folder. Programs from Steam that are not games go in NOT_GAMES (lowercase).
GAME_CLASSES := ["UnrealWindow", "UnityWndClass", "SDL_app", "Valve001"]
NOT_GAMES := ["blender.exe"]

; =========================
; START
; =========================

if (A_LineFile = A_ScriptFullPath) {    ; Not when the tests include this file
    Main()
}

Main() {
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
Screens() {
    landscape := []
    portrait := []
    for monitor in Sys.Monitors() {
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
            && WinGetTitle(hwnd) != ""
            && !DllCall("GetWindow", "Ptr", hwnd, "UInt", GW_OWNER, "Ptr")
            && !IsIgnored(hwnd)
    } catch {
        return false    ; It has just closed
    }
}

verdicts := Map()    ; "process id|window class" -> {ignored, at}

; Is this window's program or class on one of the lists, or is it a game? Remembered for 10 seconds, because looking
; up a program takes time, and Windows may recognize a new game only after it has started.
IsIgnored(hwnd) {
    class := WinGetClass(hwnd)
    key := WinGetPID(hwnd) "|" class
    if (!verdicts.Has(key) || A_TickCount - verdicts[key].at > 10000) {
        if (verdicts.Count > 200) {
            verdicts.Clear()
        }
        path := WinGetProcessPath(hwnd)
        SplitPath(path, &name)
        ignored := HasItem(IGNORED_CLASSES, class) || HasItem(IGNORED_PROCESSES, StrLower(name)) || LooksLikeGame(path, class)
        verdicts[key] := {ignored: ignored, at: A_TickCount}
    }
    return verdicts[key].ignored
}

LooksLikeGame(path, class) {
    path := StrLower(path)
    SplitPath(path, &name)
    if (HasItem(NOT_GAMES, name)) {
        return false
    }
    return InStr(path, "\steamapps\common\") > 0 || HasItem(GAME_CLASSES, class) || Sys.KnownGames().Has(path)
}

; Does this window cover a whole monitor on purpose? A maximized window does not count, although it covers the monitor
; too when the taskbar hides itself. A program that goes full screen drops its resize border.
IsFullscreen(hwnd) {
    static WS_THICKFRAME := 0x40000
    static SHELL := ["Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd"]

    if (!hwnd) {
        return false
    }
    try {
        if (HasItem(SHELL, WinGetClass(hwnd)) || (IsMaximized(hwnd) && WinGetStyle(hwnd) & WS_THICKFRAME)) {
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
    ; Each monitor's full area, and the part that is not taken up by a taskbar
    static Monitors() {
        list := []
        try {
            Loop MonitorGetCount() {
                MonitorGet(A_Index, &fl, &ft, &fr, &fb)
                MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
                list.Push({full: {l: fl, t: ft, r: fr, b: fb}, work: {l: l, t: t, r: r, b: b}})
            }
        }
        return list    ; Incomplete if a monitor disappeared just now; the next look will be right
    }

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
