; What the tiler believes about a window, checked against real windows.
#Include harness.ahk

THICKFRAME := 0x40000
CAPTION := 0xC00000

Test("an ordinary resizable window can be tiled", () => Expect(CanTile(Win("App")), true))
Test("a window that cannot be resized is left alone", () => Expect(CanTile(Win("App", "-Resize")), false))
Test("a tool window is left alone", () => Expect(CanTile(Win("App", "+ToolWindow")), false))
Test("an always-on-top window, such as picture-in-picture, is left alone", () => Expect(CanTile(Win("App", "+AlwaysOnTop")), false))
Test("a window that never takes focus is left alone", () => Expect(CanTile(Win("App", "+E0x08000000")), false))
Test("a dialog that belongs to another window is left alone", () => Expect(CanTile(Win("Dialog", "+Owner" Win("App"))), false))
Test("a new window without a title is not ready yet", () => Expect(IsReady(Win(""), "one", true), false))
Test("an app window of any class can be tiled", () => Expect(CanTile(RawWindow("SomeApp", "App")), true))
Test("parts of the Windows shell are left alone", () => Expect(CanTile(RawWindow("Shell_SecondaryTrayWnd", "Bar")), false))
Test("the stand-in that Windows shows for an app that does not respond is left alone", () => Expect(CanTile(RawWindow("Ghost", "App (Not Responding)")), false))
Test("a script's own hidden main window is left alone", () => Expect(CanTile(A_ScriptHwnd), false))
Test("a window that has just closed is no problem", ClosedWindow)
Test("programs on the ignore list are left alone", IgnoredProgram)

Test("a maximized window is not full screen, even without a visible taskbar", MaximizedIsNotFullscreen)
Test("a window whose tile is the whole screen is not full screen", FillingIsNotFullscreen)
Test("a borderless window over a whole monitor is full screen", BorderlessIsFullscreen)
Test("a maximized window that drops its frame, like F11 in a browser, is full screen", F11IsFullscreen)
Test("a game over the whole screen is full screen, even if it kept its resize border", GameIsFullscreen)
Test("the desktop itself is not a full-screen program", DesktopIsNotFullscreen)
Test("an ordinary window is not full screen", () => Expect(IsFullscreen(Win("App")) || IsFullscreen(0), false))

Test("a window without a hidden strip is placed exactly", PlainPlacement)
Test("a window clipped by Frameless is enlarged, so that what you see fills the tile", FramelessPlacement)
Test("File Explorer is not enlarged, as Frameless expects", ExplorerPlacement)
Test("the smallest size is known before a window refuses to shrink", SmallestSizeOfOtherProcess)

Test("a game in a Steam folder", () => Expect(LooksLikeGame("D:\x\steamapps\common\Foo\Foo.exe", "Foo"), true))
Test("a game in the games folder, before Windows knows it", () => Expect(LooksLikeGame("C:\games\Dead Space Remake\Dead Space.exe", "Foo"), true))
Test("a game that Windows has recognized", () => Expect(LooksLikeGame("D:\Games\Wukong\b1.exe", "Foo"), true))
Test("a game engine's window", () => Expect(LooksLikeGame("D:\y\new.exe", "UnrealWindow"), true))
Test("Blender from Steam is not a game", () => Expect(LooksLikeGame("C:\Program Files (x86)\Steam\steamapps\common\Blender\blender.exe", "GHOST_WindowClass"), false))
Test("an ordinary program is not a game", () => Expect(LooksLikeGame("C:\Program Files\Mozilla Firefox\firefox.exe", "MozillaWindowClass"), false))

Test("the big screen comes first with 3 places, then the portrait screen with 2", TheTwoScreens)
Test("the widest landscape screen comes first", WidestFirst)
Test("a lone portrait screen gets rows, not narrow columns", OnlyPortrait)
Test("a visible taskbar takes its space from the screen", TaskbarSpace)
Test("a point belongs to the nearest screen", NearestScreen)
Finish()

ClosedWindow() {
    hwnd := Win("App")
    GuiFromHwnd(hwnd).Destroy()
    Expect(CanTile(hwnd) || IsFullscreen(hwnd) || VisibleRect(hwnd), 0)
}

IgnoredProgram() {
    SplitPath(A_AhkPath, &name)
    IGNORED_PROCESSES.Push(StrLower(name))
    verdicts.Clear()
    hwnd := Win("App")
    Expect(CanTile(hwnd), false)
    IGNORED_PROCESSES.Pop()
    verdicts.Clear()
    Expect(CanTile(hwnd), true, "after removing it from the list")
}

MaximizedIsNotFullscreen() {
    hwnd := Win("App")
    WinMaximize(hwnd)
    Sleep(50)
    Expect(OuterRect(hwnd), "(-4,-4 2568x1448)", "covers the monitor")
    Expect(IsFullscreen(hwnd), false)
}

FillingIsNotFullscreen() {
    hwnd := Win("App")
    WinMove(0, 0, 2560, 1440, hwnd)
    Expect(OuterRect(hwnd), "(0,0 2560x1440)", "covers the monitor")
    Expect(IsFullscreen(hwnd), false)
}

BorderlessIsFullscreen() {
    hwnd := Win("Game", "-Resize -Caption", "x0 y0 w2560 h1440 NA")
    Expect(IsFullscreen(hwnd), true)
    WinMove(0, 0, 2560, 1400, hwnd)
    Expect(IsFullscreen(hwnd), false, "40 px short")
}

F11IsFullscreen() {
    hwnd := Win("Browser")
    WinMaximize(hwnd)
    WinSetStyle(-(THICKFRAME | CAPTION), hwnd)
    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", 0, "Int", 0, "Int", 2560, "Int", 1440, "UInt", 0x34)
    Expect(IsFullscreen(hwnd), true)
}

GameIsFullscreen() {
    game := RawWindow("UnrealWindow", "Game"), app := RawWindow("SomeApp", "App")
    WinMove(0, 0, 2560, 1440, game), WinMove(0, 0, 2560, 1440, app)
    Expect(IsFullscreen(game) IsFullscreen(app), "10", "game, app")
}

DesktopIsNotFullscreen() {
    hwnd := RawWindow("WorkerW", "Desktop")
    WinMove(0, -255, 3640, 1920, hwnd)
    Expect(IsFullscreen(hwnd), false)
}

PlainPlacement() {
    hwnd := Win("App")
    PlaceVisible(hwnd, {x: 853, y: 0, w: 854, h: 1440})
    Expect(OuterRect(hwnd), "(853,0 854x1440)")
    Expect(Show(VisibleRect(hwnd)), "(853,0 854x1440)")
}

FramelessPlacement() {
    hwnd := Win("App")
    MakeFrameless(hwnd)
    PlaceVisible(hwnd, {x: 853, y: 0, w: 854, h: 1440})
    Expect(OuterRect(hwnd), "(849,-4 862x1448)", "window")
    Expect(Show(VisibleRect(hwnd)), "(853,0 854x1440)", "visible, before Frameless has renewed its clip")
    MakeFrameless(hwnd)
    Expect(Show(VisibleRect(hwnd)), "(853,0 854x1440)", "visible, after")
}

ExplorerPlacement() {
    hwnd := RawWindow("CabinetWClass", "Files")
    MakeFrameless(hwnd)
    PlaceVisible(hwnd, {x: 853, y: 0, w: 854, h: 1440})
    Expect(OuterRect(hwnd), "(853,0 854x1440)", "window")
    Expect(Show(VisibleRect(hwnd)), "(853,0 854x1440)", "visible")
}

SmallestSizeOfOtherProcess() {
    hwnd := AppWindow("Wide", "+MinSize1000x300")
    smallest := SmallestSize(hwnd)
    PlaceVisible(hwnd, {x: 0, y: 0, w: 400, h: 200})
    Sleep(150)
    actual := VisibleRect(hwnd)
    Expect(actual.w > 999, true, "it refused to shrink")
    Expect(smallest.w "x" smallest.h, actual.w "x" actual.h)
}

Describe(screens) {
    text := ""
    for s in screens {
        text .= " " s.key ":" (s.across ? "columns" : "rows") s.cap Show(s)
    }
    return LTrim(text)
}

TheTwoScreens() {
    global monitors := [PORTRAIT_MONITOR, BIG_MONITOR]    ; the order Windows lists them in does not matter
    Expect(Describe(GetScreens(true)), "L1:columns3(0,0 2560x1440) P1:rows2(2560,-255 1080x1920)")
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR]
}

WidestFirst() {
    global monitors := [{full: {l: -1920, t: 0, r: 0, b: 1080}, work: {l: -1920, t: 0, r: 0, b: 1080}}, BIG_MONITOR]
    Expect(Describe(GetScreens(true)), "L1:columns3(0,0 2560x1440) L2:columns3(-1920,0 1920x1080)")
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR]
}

OnlyPortrait() {
    global monitors := [PORTRAIT_MONITOR]
    Expect(Describe(GetScreens(true)), "P1:rows2(2560,-255 1080x1920)")
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR]
}

TaskbarSpace() {
    global monitors := [{full: BIG_MONITOR.full, work: {l: 0, t: 0, r: 2560, b: 1392}}]
    Expect(Describe(GetScreens(true)), "L1:columns3(0,0 2560x1392)")
    monitors := [BIG_MONITOR, PORTRAIT_MONITOR]
}

NearestScreen() {
    list := GetScreens(true)
    Expect(ScreenAt(list, 100, 100).key, "L1", "on the big screen")
    Expect(ScreenAt(list, 2600, 1600).key, "P1", "on the portrait screen")
    Expect(ScreenAt(list, -500, 700).key, "L1", "left of everything")
    Expect(ScreenAt(list, 3000, -900).key, "P1", "above the portrait screen")
}
