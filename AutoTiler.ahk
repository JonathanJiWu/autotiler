/*
 * AutoTiler.ahk — Dual-Monitor 3+2 Automatic Virtual Desktop Tiler (Windows 11)
 *
 * Layout Schema per Virtual Desktop (0px gap, flush edges):
 *   Slots 1-3: Largest landscape monitor split into 3 equal vertical columns.
 *   Slots 4-5: Tallest portrait monitor split into 2 equal horizontal rows.
 *   Overflow:  Once all 5 slots are occupied, automatically creates/opens the next
 *              Virtual Desktop, moves the window there, and places it in Slot 1.
 *
 * Hotkeys (Xbox Game Bar conflict-free):
 *   Ctrl + Win + P  -> Pause or resume automatic tiling
 *   Ctrl + Win + R  -> Re-tile all open windows on the current desktop into the 3+2 grid
 *   Ctrl + Win + T  -> Snap the active window into the first free slot
 */

#Requires AutoHotkey v2.0
#SingleInstance Force
SetWinDelay(10)

; Per-Monitor DPI Awareness v2 keeps pixel coordinates exact across mixed-DPI displays
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")

; Wait for Explorer and Virtual Desktop service to finish initializing after a reboot
WinWait("ahk_class Shell_TrayWnd")
if (A_TickCount < 60000) {
    Sleep(3000)
}

; =========================
; USER CONFIGURATION
; =========================
GAP_PX := 0                  ; 0 = flush edge-to-edge with zero gap between windows
NEW_WINDOW_DELAY_MS := 150   ; Wait briefly so newly launched apps finish creating their frame
SKIP_FULLSCREEN := true      ; Leave fullscreen games/videos untouched

; Process names to never auto-tile (all lowercase)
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

; Window classes to never auto-tile
IGNORED_CLASSES := [
    "Shell_TrayWnd",
    "Shell_SecondaryTrayWnd",
    "Progman",
    "WorkerW",
    "Windows.UI.Core.CoreWindow",
    "Xaml_WindowedPopupClass",
    "ApplicationManager_DesktopShellWindow",
    "#32770"
]

; =========================
; LOAD VIRTUAL DESKTOP DLL
; =========================
VDA_PATH := A_ScriptDir "\VirtualDesktopAccessor.dll"
hVDA := DllCall("LoadLibrary", "Str", VDA_PATH, "Ptr")

if (!hVDA) {
    MsgBox(
        "Could not load VirtualDesktopAccessor.dll from:`n" VDA_PATH
        "`n`nMake sure the DLL is in the same folder, unblocked in Properties, "
        "and that Visual C++ 2015-2022 Redistributable (x64) is installed.",
        "AutoTiler - DLL Error",
        "Icon!"
    )
    ExitApp()
}

pGetDesktopCount           := GetDllFunc(hVDA, "GetDesktopCount")
pGetCurrentDesktopNumber   := GetDllFunc(hVDA, "GetCurrentDesktopNumber")
pGoToDesktopNumber         := GetDllFunc(hVDA, "GoToDesktopNumber")
pMoveWindowToDesktopNumber := GetDllFunc(hVDA, "MoveWindowToDesktopNumber")
pGetWindowDesktopNumber    := GetDllFunc(hVDA, "GetWindowDesktopNumber")
pCreateDesktop             := GetDllFunc(hVDA, "CreateDesktop")

; =========================
; RUNTIME STATE
; =========================
isPaused := false
desktopSlots := Map()        ; desktopIndex (0-based) -> Array of HWNDs (one per slot)
managedWindows := Map()      ; hwnd -> true (prevents double-placing the same window)
pendingQueue := []           ; FIFO queue so simultaneous launches do not race
isProcessingQueue := false

; Register shell hook and re-register automatically if Windows Explorer restarts
RegisterShellHook()
SHELL_HOOK_MSG := DllCall("RegisterWindowMessage", "Str", "SHELLHOOK", "UInt")
OnMessage(SHELL_HOOK_MSG, OnShellMessage)

TASKBAR_CREATED_MSG := DllCall("RegisterWindowMessage", "Str", "TaskbarCreated", "UInt")
OnMessage(TASKBAR_CREATED_MSG, (*) => RegisterShellHook())

ShowNotice("AutoTiler active (Ctrl+Win+R/P/T)")

; =========================
; HOTKEYS
; =========================

; Ctrl + Win + P: Pause / Resume automatic tiling
^#p:: {
    global isPaused
    isPaused := !isPaused
    ShowNotice(isPaused ? "AutoTiler PAUSED" : "AutoTiler RESUMED")
}

; Ctrl + Win + R: Re-tile all eligible windows currently open on this desktop
^#r:: {
    RetileCurrentDesktop()
}

; Ctrl + Win + T: Manually snap the active window into the first open slot
^#t:: {
    global managedWindows
    activeHwnd := WinExist("A")
    if (!activeHwnd) {
        return
    }
    if (managedWindows.Has(activeHwnd)) {
        managedWindows.Delete(activeHwnd)
    }
    RemoveWindowFromAllSlots(activeHwnd)
    PlaceWindowInSchema(activeHwnd, true)
}

; Win + F1..F9: Switch directly to Virtual Desktop 1..9 ($ blocks Win+F1 Edge Help)
$#F1::SwitchToDesktop(1)
$#F2::SwitchToDesktop(2)
$#F3::SwitchToDesktop(3)
$#F4::SwitchToDesktop(4)
$#F5::SwitchToDesktop(5)
$#F6::SwitchToDesktop(6)
$#F7::SwitchToDesktop(7)
$#F8::SwitchToDesktop(8)
$#F9::SwitchToDesktop(9)

SwitchToDesktop(desktopNum) {
    static CREATE_IF_MISSING := true  ; Auto-creates Desktop 2/3/etc. if not open yet

    targetIndex := desktopNum - 1
    count := GetDesktopCount()

    if (targetIndex >= count) {
        if (!CREATE_IF_MISSING) {
            ShowNotice("Desktop " desktopNum " not open (" count " total)")
            return
        }
        while (GetDesktopCount() <= targetIndex) {
            CreateDesktop()
            Sleep(80)
        }
    }

    if (GetCurrentDesktopNumber() != targetIndex) {
        GoToDesktopNumber(targetIndex)
    }
    ShowNotice("Desktop " desktopNum)
}


#Requires AutoHotkey v2.0

; Focus the app if already running, otherwise launch it
FocusOrRun(exeName, launchCmd) {
    if WinExist("ahk_exe " exeName)
        WinActivate()
    else
        Run(launchCmd)
}

; Win + F -> Firefox (overrides Feedback Hub)
#f::FocusOrRun("firefox.exe", "firefox.exe")

; Win + Enter -> Windows Terminal
#Enter::FocusOrRun("WindowsTerminal.exe", "wt.exe")

; Win + B -> Blender (adjust version folder if needed)
#b::FocusOrRun("blender.exe", "blender.exe")

; Win + C -> VS Code (overrides Copilot if unused)
#c::FocusOrRun("Code.exe", EnvGet("LOCALAPPDATA") "\Programs\Microsoft VS Code\Code.exe")

; =========================
; SHELL EVENT HANDLING
; =========================

RegisterShellHook() {
    DllCall("RegisterShellHookWindow", "Ptr", A_ScriptHwnd)
}

OnShellMessage(wParam, lParam, msg, hwnd) {
    static HSHELL_WINDOWCREATED := 1

    if (isPaused || wParam != HSHELL_WINDOWCREATED) {
        return
    }

    newHwnd := lParam
    SetTimer(() => EnqueueWindow(newHwnd), -NEW_WINDOW_DELAY_MS)
}

EnqueueWindow(hwnd) {
    global pendingQueue, isProcessingQueue

    pendingQueue.Push(hwnd)
    if (isProcessingQueue) {
        return
    }

    isProcessingQueue := true
    while (pendingQueue.Length > 0) {
        nextHwnd := pendingQueue.RemoveAt(1)
        try {
            PlaceWindowInSchema(nextHwnd, false)
        }
    }
    isProcessingQueue := false
}

; =========================
; CORE TILING SCHEMA
; =========================

PlaceWindowInSchema(hwnd, forcePlacement, startDesktop := -1) {
    global managedWindows

    if (!forcePlacement && managedWindows.Has(hwnd)) {
        return
    }
    if (!IsTileableWindow(hwnd)) {
        return
    }

    slotRects := BuildSlotRects()
    totalSlots := slotRects.Length
    if (totalSlots == 0) {
        return
    }

    targetDesktop := (startDesktop >= 0) ? startDesktop : GetCurrentDesktopNumber()
    targetSlot := FindFreeSlot(targetDesktop, totalSlots)

    while (targetSlot == 0) {
        targetDesktop += 1
        if (targetDesktop >= GetDesktopCount()) {
            CreateDesktop()
            Sleep(120)
        }
        targetSlot := FindFreeSlot(targetDesktop, totalSlots)
    }

    if (GetWindowDesktopNumber(hwnd) != targetDesktop) {
        MoveWindowToDesktopNumber(hwnd, targetDesktop)
    }
    if (GetCurrentDesktopNumber() != targetDesktop) {
        GoToDesktopNumber(targetDesktop)
        Sleep(120)
    }

    MoveWindowExact(hwnd, slotRects[targetSlot])
    AssignSlot(targetDesktop, targetSlot, totalSlots, hwnd)
    managedWindows[hwnd] := true

    try {
        WinActivate(hwnd)
    }
}

RetileCurrentDesktop() {
    global desktopSlots, managedWindows

    startDesktop := GetCurrentDesktopNumber()
    slotRects := BuildSlotRects()
    totalSlots := slotRects.Length
    if (totalSlots == 0) {
        return
    }

    desktopSlots[startDesktop] := CreateEmptySlotArray(totalSlots)

    windowsToTile := []
    for hwnd in WinGetList() {
        if (GetWindowDesktopNumber(hwnd) != startDesktop) {
            continue
        }
        if (!IsTileableWindow(hwnd)) {
            continue
        }
        windowsToTile.Push(hwnd)
    }

    for hwnd in windowsToTile {
        if (managedWindows.Has(hwnd)) {
            managedWindows.Delete(hwnd)
        }
        RemoveWindowFromAllSlots(hwnd)
        PlaceWindowInSchema(hwnd, true, startDesktop)
    }

    ShowNotice("Re-tiled " windowsToTile.Length " window(s)")
}

; =========================
; MONITOR & SLOT GEOMETRY
; =========================

BuildSlotRects() {
    global GAP_PX

    bigMonitor := 0
    bigWidth := 0
    portraitMonitor := 0
    portraitHeight := 0

    Loop MonitorGetCount() {
        MonitorGetWorkArea(A_Index, &left, &top, &right, &bottom)
        width := right - left
        height := bottom - top

        if (width >= height) {
            if (width > bigWidth) {
                bigWidth := width
                bigMonitor := A_Index
            }
        } else {
            if (height > portraitHeight) {
                portraitHeight := height
                portraitMonitor := A_Index
            }
        }
    }

    if (bigMonitor == 0) {
        bigMonitor := MonitorGetPrimary()
    }

    rects := []

    ; Slots 1, 2, 3 -> Landscape Big Screen (3 equal flush columns)
    MonitorGetWorkArea(bigMonitor, &bL, &bT, &bR, &bB)
    bW := bR - bL
    bH := bB - bT
    colW := Floor((bW - (GAP_PX * 4)) / 3)
    slotH := bH - (GAP_PX * 2)

    col1X := bL + GAP_PX
    col2X := col1X + colW + GAP_PX
    col3X := col2X + colW + GAP_PX
    col3W := (bR - GAP_PX) - col3X

    rects.Push({ x: col1X, y: bT + GAP_PX, w: colW,  h: slotH })
    rects.Push({ x: col2X, y: bT + GAP_PX, w: colW,  h: slotH })
    rects.Push({ x: col3X, y: bT + GAP_PX, w: col3W, h: slotH })

    ; Slots 4, 5 -> Portrait Monitor (Top & Bottom flush halves)
    if (portraitMonitor != 0 && portraitMonitor != bigMonitor) {
        MonitorGetWorkArea(portraitMonitor, &pL, &pT, &pR, &pB)
        pW := pR - pL
        pH := pB - pT
        rowW := pW - (GAP_PX * 2)
        rowH := Floor((pH - (GAP_PX * 3)) / 2)

        row1Y := pT + GAP_PX
        row2Y := row1Y + rowH + GAP_PX
        row2H := (pB - GAP_PX) - row2Y

        rects.Push({ x: pL + GAP_PX, y: row1Y, w: rowW, h: rowH })
        rects.Push({ x: pL + GAP_PX, y: row2Y, w: rowW, h: row2H })
    }

    return rects
}

; =========================
; SLOT TRACKING HELPERS
; =========================

FindFreeSlot(desktopNum, totalSlots) {
    global desktopSlots

    if (!desktopSlots.Has(desktopNum)) {
        desktopSlots[desktopNum] := CreateEmptySlotArray(totalSlots)
    }

    slots := desktopSlots[desktopNum]
    while (slots.Length < totalSlots) {
        slots.Push(0)
    }

    Loop totalSlots {
        slotHwnd := slots[A_Index]
        if (slotHwnd == 0) {
            return A_Index
        }
        if (!WinExist(slotHwnd) || GetWindowDesktopNumber(slotHwnd) != desktopNum) {
            slots[A_Index] := 0
            return A_Index
        }
        try {
            if (WinGetMinMax(slotHwnd) == -1) {
                slots[A_Index] := 0
                return A_Index
            }
        }
    }

    return 0
}

AssignSlot(desktopNum, slotIndex, totalSlots, hwnd) {
    global desktopSlots

    if (!desktopSlots.Has(desktopNum)) {
        desktopSlots[desktopNum] := CreateEmptySlotArray(totalSlots)
    }
    desktopSlots[desktopNum][slotIndex] := hwnd
}

RemoveWindowFromAllSlots(hwnd) {
    global desktopSlots

    for desktopNum, slots in desktopSlots {
        Loop slots.Length {
            if (slots[A_Index] == hwnd) {
                slots[A_Index] := 0
            }
        }
    }
}

CreateEmptySlotArray(count) {
    arr := []
    Loop count {
        arr.Push(0)
    }
    return arr
}

; =========================
; WINDOW FILTERING & MOVING
; =========================

IsTileableWindow(hwnd) {
    global IGNORED_PROCESSES, IGNORED_CLASSES, SKIP_FULLSCREEN

    if (!WinExist(hwnd)) {
        return false
    }

    try {
        if (WinGetMinMax(hwnd) == -1) {
            return false
        }
        style := WinGetStyle(hwnd)
        exStyle := WinGetExStyle(hwnd)
        winClass := WinGetClass(hwnd)
        procName := StrLower(WinGetProcessName(hwnd))
        title := WinGetTitle(hwnd)
    } catch {
        return false
    }

    WS_VISIBLE := 0x10000000
    WS_THICKFRAME := 0x00040000
    WS_EX_TOOLWINDOW := 0x00000080
    WS_EX_NOACTIVATE := 0x08000000

    if (!(style & WS_VISIBLE) || !(style & WS_THICKFRAME)) {
        return false
    }
    if ((exStyle & WS_EX_TOOLWINDOW) || (exStyle & WS_EX_NOACTIVATE)) {
        return false
    }
    if (title == "") {
        return false
    }

    GW_OWNER := 4
    if (DllCall("GetWindow", "Ptr", hwnd, "UInt", GW_OWNER, "Ptr") != 0) {
        return false
    }

    cloaked := Buffer(4, 0)
    DWMWA_CLOAKED := 14
    if (DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", DWMWA_CLOAKED, "Ptr", cloaked, "UInt", 4) == 0) {
        if (NumGet(cloaked, 0, "UInt") != 0) {
            return false
        }
    }

    if (ArrayContains(IGNORED_CLASSES, winClass) || ArrayContains(IGNORED_PROCESSES, procName)) {
        return false
    }

    if (SKIP_FULLSCREEN && IsWindowFullscreen(hwnd)) {
        return false
    }

    return true
}

IsWindowFullscreen(hwnd) {
    try {
        WinGetPos(&x, &y, &w, &h, hwnd)
    } catch {
        return false
    }

    Loop MonitorGetCount() {
        MonitorGet(A_Index, &mL, &mT, &mR, &mB)
        if (x <= mL && y <= mT && (x + w) >= mR && (y + h) >= mB) {
            return true
        }
    }
    return false
}

MoveWindowExact(hwnd, rect) {
    try {
        if (WinGetMinMax(hwnd) == 1) {
            WinRestore(hwnd)
        }
    }

    ApplyBorderCompensatedMove(hwnd, rect)
    Sleep(20)
    ApplyBorderCompensatedMove(hwnd, rect)
}

ApplyBorderCompensatedMove(hwnd, rect) {
    padLeft := 0
    padTop := 0
    padRight := 0
    padBottom := 0

    winRect := Buffer(16, 0)
    frameRect := Buffer(16, 0)
    DWMWA_EXTENDED_FRAME_BOUNDS := 9

    hasWinRect := DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", winRect)
    hasFrameRect := (DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", DWMWA_EXTENDED_FRAME_BOUNDS, "Ptr", frameRect, "UInt", 16) == 0)

    if (hasWinRect && hasFrameRect) {
        padLeft   := NumGet(frameRect, 0,  "Int") - NumGet(winRect, 0,  "Int")
        padTop    := NumGet(frameRect, 4,  "Int") - NumGet(winRect, 4,  "Int")
        padRight  := NumGet(winRect,   8,  "Int") - NumGet(frameRect, 8,  "Int")
        padBottom := NumGet(winRect,   12, "Int") - NumGet(frameRect, 12, "Int")
    }

    try {
        WinMove(
            rect.x - padLeft,
            rect.y - padTop,
            rect.w + padLeft + padRight,
            rect.h + padTop + padBottom,
            hwnd
        )
    }
}

; =========================
; UTILITY & DLL WRAPPERS
; =========================

GetDllFunc(hModule, funcName) {
    ptr := DllCall("GetProcAddress", "Ptr", hModule, "AStr", funcName, "Ptr")
    if (!ptr) {
        MsgBox("Missing DLL export: " funcName, "AutoTiler - DLL Error", "Icon!")
        ExitApp()
    }
    return ptr
}

GetDesktopCount() => DllCall(pGetDesktopCount, "Int")
GetCurrentDesktopNumber() => DllCall(pGetCurrentDesktopNumber, "Int")
GoToDesktopNumber(num) => DllCall(pGoToDesktopNumber, "Int", num, "Int")
MoveWindowToDesktopNumber(hwnd, num) => DllCall(pMoveWindowToDesktopNumber, "Ptr", hwnd, "Int", num, "Int")
GetWindowDesktopNumber(hwnd) => DllCall(pGetWindowDesktopNumber, "Ptr", hwnd, "Int")
CreateDesktop() => DllCall(pCreateDesktop, "Int")

ArrayContains(list, target) {
    for item in list {
        if (item == target) {
            return true
        }
    }
    return false
}

ShowNotice(message) {
    ToolTip(message)
    SetTimer(() => ToolTip(), -1500)
}