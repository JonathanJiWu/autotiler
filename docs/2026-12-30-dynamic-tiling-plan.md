# Dynamic Tiling Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild `AutoTiler.ahk` so the windows on each screen always share all of it, whatever opens, closes or moves.

**Architecture:** One function, `Tidy()`, compares the windows that are really on screen with the remembered places and corrects the difference. Events only make it run sooner; a 250 ms timer guarantees it runs. System calls that act on the user's session sit in the classes `Desktops` and `Sys`, so tests can replace them.

**Tech Stack:** AutoHotkey 2.0.35 (64-bit), `VirtualDesktopAccessor.dll`, PowerShell 7 for the test runner.

**Spec:** `C:\tool\docs\2026-12-30-dynamic-tiling-design.md`

## Global Constraints

- One script at `C:\tool\AutoTiler.ahk`, started by the existing scheduled task. The task, the path and the DLL do not change.
- At most 3 columns on a landscape screen and 2 rows on a portrait screen. Overflow goes to the next virtual desktop.
- All 16 existing shortcuts keep their keys: `^#p ^#r ^#t $#F1`..`$#F9 #f #Enter #b #c`.
- No error box, focus change, desktop switch or message while a full-screen program is in front.
- `Tidy()` must not call the DLL when nothing changed (1 to 2 ms per call).
- Tests never touch the user's desktop: they run on an invisible one, finish within a minute, and register no shortcuts.
- Work happens in a scratch copy. `C:\tool\AutoTiler.ahk` is replaced only after every test passes.

## Review Focus

- A window closes in the middle of being placed or dragged: no error, the others fill the space. (Task 3)
- An app restores several windows at once: every one gets its own tile, none is lost. (Task 3)
- An app keeps moving itself: the tiler stops correcting it after a few tries. (Task 4)
- An app stops responding: the tiler keeps working for everything else. (Task 7)
- A full-screen game changes the screen resolution: windows behind it keep their places. (Task 4)

## Files

| File | Responsibility |
|---|---|
| `AutoTiler.ahk` | Settings, layout math, window facts, `Tidy()`, commands, start-up. Runs `Main()` only when started directly |
| `tests/run.ps1` | Runs the test files at the same time, each on its own invisible desktop. Exit code 1 on any failure |
| `tests/harness.ahk` | Includes the script, replaces `Desktops` and `Sys`, creates test windows, counts passes and failures |
| `tests/window.ahk` | A resizable window in its own process, like a real app |
| `tests/test_*.ahk` | One file per task below |
| `backup/AutoTiler.2026-12-29.ahk` | The script as it was |

There is no repository in `C:\tool`, so each task ends with a green run of `tests/run.ps1` instead of a commit.

---

### Task 1: Layout math

**Files:** Create `AutoTiler.ahk` (settings and layout section), `tests/run.ps1`, `tests/harness.ahk`, `tests/test_layout.ahk`

**Interfaces:**
- Produces: `Split(length, weights, mins, gap := 0) -> [{at, size}]`; `TileRects(screen, weights, mins, gap := 0) -> [{x, y, w, h}]`, one per weight. A screen is `{key, across, x, y, w, h, cap}`; `across` is true for columns.

- [ ] **Step 1: Write the failing tests**

| Test | Assertion |
|---|---|
| thirds | `Split(2560,[1,1,1],[0,0,0])` is contiguous, sizes differ by at most 1, last edge is 2560 |
| weights | `Split(2560,[3,1],[0,0])` gives 1920 and 640 |
| minimum respected | `Split(2560,[1,1,1],[1000,0,0])` gives 1000, 780, 780 |
| impossible minimums | `Split(1000,[1,1],[800,800])` gives 500 and 500 |
| gap | `Split(100,[1,1],[0,0],10)` gives 10+35 and 55+35 |
| rows | portrait screen (2560,-255) 1080x1920 with two windows gives (2560,-255) 1080x960 and (2560,705) 1080x960 |

- [ ] **Step 2: Run** `tests/run.ps1 -Only layout`. Expected: fails, `Split` has no value.
- [ ] **Step 3: Implement both.** A window whose share is below its minimum gets the minimum, and the rest is shared again until nothing changes. Round the running total, not each size.
- [ ] **Step 4: Run again.** Expected: all pass.

### Task 2: Window facts

**Files:** Modify `AutoTiler.ahk`; create `tests/test_windows.ahk`, `tests/window.ahk`

**Interfaces:**
- Produces: `GetScreens()`, landscapes widest first with keys `L1`, `L2`.., then portraits tallest first with keys `P1`..; `ScreenAt(screens, x, y)`, the nearest screen; `Insets(hwnd) -> {l,t,r,b}`; `VisibleRect(hwnd) -> {x,y,w,h}` or 0; `PlaceVisible(hwnd, rect)`; `SmallestSize(hwnd) -> {w,h}`; `IsFullscreen(hwnd)`; `LooksLikeGame(path, class)`; `CanTile(hwnd)`.

- [ ] **Step 1: Write the failing tests**

| Test | Assertion |
|---|---|
| what can be tiled | resizable titled window: yes. No resize border, tool window, always on top, owned, untitled, ignored class: no |
| maximized is not full screen | maximized resizable window: `IsFullscreen` false. Borderless window covering a monitor: true. Maximized window that dropped its resize border: true |
| Frameless window | with the `Frameless.OriginalStyle` property and a clip 4 px in from each side, placing it at a tile makes the window 4 px larger on each side and `VisibleRect` equals the tile |
| File Explorer with Frameless | class `CabinetWClass`, same clip: the window itself equals the tile |
| smallest size | a window of another process with `+MinSize1000x300` reports at least 1000 |
| games | `D:\x\steamapps\common\Foo\foo.exe`, class `UnrealWindow` and any path in Windows' games list: yes. `...\steamapps\common\Blender\blender.exe`: no |
| screens | big screen first with 3 places, portrait second with 2 |

- [ ] **Step 2: Run** `tests/run.ps1 -Only windows`. Expected: fails.
- [ ] **Step 3: Implement.** Move with `SetWindowPos` and `SWP_NOZORDER | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS`. Ask for the smallest size with `WM_GETMINMAXINFO` through `SendMessageTimeout` (100 ms, abort if hung). Read the games list from `HKCU\System\GameConfigStore\Children\*\MatchedExeFullPath`.
- [ ] **Step 4: Run again.** Expected: all pass.

### Task 3: Keeping one desktop tidy

**Files:** Modify `AutoTiler.ahk`; create `tests/test_tiling.ahk`

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces: `places`, a Map of hwnd to `{desk, screen, order, here, target, rest, tries, strikes, held}`; `shares`, a Map of `desk "|" screenKey` to an array of weights; `Tidy(force := false)`; `Arrange(desk, screens, windows, adopt := false) -> [hwnd]`, the windows without room; `class Sys` with static `Active()`, `Activate(hwnd)`, `Cursor(&x, &y)`, `RecentInput()`, `IsSnapped(hwnd)`, `Launch(file)`; `class Desktops` with static `Works()`, `Count()`, `Current()`, `CurrentId()`, `Id(index)`, `Of(hwnd)`, `Move(hwnd, index)`, `Go(index)`, `Create()`.

- [ ] **Step 1: Write the failing tests**

| Test | Assertion |
|---|---|
| fills up | 1 to 5 windows: big screen full, halves, thirds, then portrait full, halves |
| close | A, B, C open, close B: A left half, C right half |
| minimize and tray | A, B open, minimize (then hide) A: B fills the screen. A returns: A left, B right |
| old place taken | A, B, C open, minimize A, open D, restore A: A gets the portrait screen |
| slow title | untitled window stays put, gets its tile once it has a title |
| opens maximized | gets a normal tile. Maximized later: stays maximized, neighbors do not move, restoring puts it back |
| wide app | minimum 1000 px beside two others: 1000, 780, 780 |
| restart | after `places` is cleared, the same windows keep the same order |
| settled | a further `Tidy()` moves nothing |
| several at once | five windows opened before the first `Tidy()`: five different tiles |
| gone mid-way | a window destroyed between listing and placing: no error, the others fill the space |

- [ ] **Step 2: Run** `tests/run.ps1 -Only tiling`. Expected: fails.
- [ ] **Step 3: Implement.** Order is a number that survives while a window is away, so a returning window sorts back in. A new window must be 150 ms old. Skip everything while the user is dragging. Wait 300 ms after a desktop change and until the screens have been unchanged for 800 ms.
- [ ] **Step 4: Run again.** Expected: all pass.

### Task 4: Moves by hand, and apps that insist

**Files:** Modify `AutoTiler.ahk`; create `tests/test_moves.ahk`

**Interfaces:**
- Consumes: `places`, `shares`, `Arrange`, `Sys`.
- Produces: `OnMoveSize(event, hwnd)` for events `0x000A` (start) and `0x000B` (end).

- [ ] **Step 1: Write the failing tests**

| Test | Assertion |
|---|---|
| swap | A, B, C: drop A on C gives C, B, A |
| join | drop A on the empty portrait screen: it fills it, B and C take halves |
| full screen swaps | portrait has two windows: dropping A on one swaps them |
| snap | A, B: `IsSnapped` true and A on the right half gives B, A |
| other screen by keyboard | active A appears on the portrait screen after recent input: it joins that screen |
| not the user | the same without recent input: A goes back to its tile |
| resize | A, B: A's inner edge to 1600 gives 1600 and 960. A third window resets to thirds |
| insists | a window that moves itself back every time is placed at most 6 times in 10 s |
| screen away | portrait screen disappears and returns: its two windows are untouched meanwhile, then back in place |
| game resolution | big screen shrinks behind a full-screen program: nothing there is moved until the program is gone |

- [ ] **Step 2: Run** `tests/run.ps1 -Only moves`. Expected: fails.
- [ ] **Step 3: Implement.** The drop point is the mouse position. A resize is a drag that leaves one vertical and one horizontal edge in place. Without a drag, only the active window within 1.5 s of input counts as moved by the user.
- [ ] **Step 4: Run again.** Expected: all pass.

### Task 5: Virtual desktops

**Files:** Modify `AutoTiler.ahk`; create `tests/test_desktops.ahk`

**Interfaces:**
- Produces: `Overflow(windows, fromIndex, follow)`; `Quiet() -> bool`, true while a full-screen program is in front.

- [ ] **Step 1: Write the failing tests**

| Test | Assertion |
|---|---|
| sixth window, opened by you | on desktop 2, full big screen, you are on desktop 2, it is active |
| sixth window, background | on desktop 2, you are still on desktop 1, nothing was activated |
| behind a game | sixth window: no switch, no activation, no message. With room left, a new window prefers the screen without the game |
| next desktop in use | joins its windows; if that desktop is full too, desktop 3 is created |
| desktop removed | the windows you are looking at stay, the ones that joined move on |
| service dead | every DLL call gives -1: five windows tiled, the sixth left alone, `Tidy()` returns |
| pinned | service works but `Of()` gives -1: the window is left alone |

- [ ] **Step 2: Run** `tests/run.ps1 -Only desktops`. Expected: fails.
- [ ] **Step 3: Implement.** Identify desktops by id, not number. Read the current id from the registry, and use the DLL only for windows that are new here or have to move.
- [ ] **Step 4: Run again.** Expected: all pass.

### Task 6: Shortcuts

**Files:** Modify `AutoTiler.ahk`; create `tests/test_commands.ahk`

**Interfaces:**
- Produces: `Retile()`, `ToggleFloat()`, `TogglePause()`, `GoToDesktop(number)`, `OpenApp(app)`; `SHORTCUTS`, an array of `{key, label, does, run}` that is also the list shown in the tray menu.

- [ ] **Step 1: Write the failing tests**

| Test | Assertion |
|---|---|
| re-tile twice | same order and equal sizes after each press |
| re-tile gathers | loose, floated and maximized windows are back in the grid |
| re-tile seven | five here, two on desktop 2, you are still on desktop 1 |
| float | Ctrl+Win+T: window on top and out of the grid, others spread. Again: old place, not on top |
| pause | nothing moves while paused; resuming tiles what opened meanwhile |
| app elsewhere | window on desktop 2: you go there and it is active, nothing is launched |
| app not running | the configured file is launched once |
| go to desktop 3 of 1 | two are created. With a dead service it returns |
| shortcut list | all 16 keys present, unique and accepted by `Hotkey(key, fn, "Off")` |

- [ ] **Step 2: Run** `tests/run.ps1 -Only commands`. Expected: fails.
- [ ] **Step 3: Implement.** Launch through Explorer's `ShellExecute` so apps do not inherit administrator rights. A floated window is marked with the property `AutoTiler.Float` and kept always on top.
- [ ] **Step 4: Run again.** Expected: all pass.

### Task 7: Events, start-up and looks

**Files:** Modify `AutoTiler.ahk`; create `tests/test_running.ahk`, `tests/test_frameless.ahk`

**Interfaces:**
- Produces: `StartTiling()`, `Main()`, `class Notice` with static `Show(text)`, `DrawIcon(paused) -> HICON`, `LogError(error, mode)`.

- [ ] **Step 1: Write the failing tests**

| Test | Assertion |
|---|---|
| real events | windows of other processes are tiled within 1 s of opening, and the rest spread within 1 s of a close |
| hung app | one app stops responding: the others are still arranged within 1 s |
| idle | 2 s without changes: no moves, and `Tidy()` takes under 2 ms on average |
| error | an exception inside a timer is written to the log, no box appears, tiling goes on |
| beside Frameless | with a renamed copy of the real `Frameless.exe`: visible areas equal the tiles, at most 2 moves per window per change, none when idle |
| message | takes no focus, lets clicks through, disappears by itself |

- [ ] **Step 2: Run** `tests/run.ps1 -Only running,frameless`. Expected: fails.
- [ ] **Step 3: Implement.** Shell hook, move/size and minimize events, `WM_DISPLAYCHANGE`, and the 250 ms timer. Allow `TaskbarCreated` through to the elevated window so the icon survives an Explorer restart.
- [ ] **Step 4: Run every test file.** Expected: all pass. Look at a picture of the message and of both icons.

### Task 8: Put it in place

- [ ] **Step 1:** Copy the current script to `backup/AutoTiler.2026-12-29.ahk` and check that both hashes match.
- [ ] **Step 2:** Copy the new script and `tests/` to `C:\tool`, then run all tests from there. Expected: all pass.
- [ ] **Step 3:** Load the installed file with `/validate`. Expected: exit code 0, no warnings.
- [ ] **Step 4:** Ask the user to pick Reload Script from the tray icon. The task can only be read from a normal session, so this is the one step that needs them.
