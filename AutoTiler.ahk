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
