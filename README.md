# AutoTiler

Dynamic window tiling for Windows 11 in one AutoHotkey script. The windows on a screen always share all of it, and the layout adjusts itself when a window opens, closes, or is minimized, moved or resized.

| Screen | Layout |
|---|---|
| Landscape | One window fills it, two take halves, three take thirds |
| Portrait | One window fills it, two take the top and bottom half |
| All full | The next window goes to the next virtual desktop, or the windows that are there are divided further. You choose |

Games, full-screen programs, dialogs and always-on-top windows are left alone. While a game fills a screen, nothing takes the focus or switches desktops.

## When a desktop is full

Right-click the tray icon and open **When a desktop is full**:

- **Use the next desktop** (the default): a sixth window goes to the next virtual desktop. You go along if you opened it yourself.
- **Keep dividing this desktop:** everything stays where you are. Each new window goes where it gets the most space: a further row on the portrait screen, or a column of the landscape screen divided into top and bottom, starting on the right. When it closes, its neighbors take the space back.

The choice is kept in `settings.ini`. Switching back to the next desktop sends the extra windows there.

## Floating windows

Drag a window by its title bar to take it out of the grid. It stays where you drop it, in front of the others, and they share the space it leaves. Only that window floats.

- **Back into the grid:** Ctrl+Win+T for the active window, Ctrl+Win+R for all of them. A window that you have taken to the other screen joins the ones there.
- **Size:** a tile can be as tall as the screen, so a window that leaves the grid shrinks to at most 60% of the screen's width and height. After that, any size you give it stays.
- **At an edge of the screen** or on a snap layout, where Windows shows a preview, a window you drop takes the tile there and stays in the grid.
- **Full-screen programs** cover floating windows. When they are done, the floating windows are in front again.
- **No title bar?** If [Frameless](https://github.com/JonathanJiWu/frameless-windows) has removed it, there is nothing to drag. Ctrl+Win+T works there too, and puts the window in the middle of the screen.

## Closing windows with the middle button

Click a title bar with the middle mouse button to close the window, the way you close a tab in a browser. It works in every program and does the same as the X, so programs still ask about unsaved work.

- **Everywhere else** the button does what it always did: on tabs and links, inside windows and in games.
- **No title bar?** If [Frameless](https://github.com/JonathanJiWu/frameless-windows) has removed it, click where it was: on the menu bar, or on the top 27 pixels of a window without one.
- **Store apps** such as Settings may only have a title bar next to their buttons, at the top right.
- **Nothing closes by accident:** a click less than 0.7 seconds after another one closes nothing. So closing several tabs quickly never takes the window along, and a double click never closes two windows. A click that only ends automatic scrolling closes nothing either.

To switch it off, right-click the tray icon and click **Close windows with a middle click**.

## Shortcuts

| Keys | What they do |
|---|---|
| Ctrl+Win+A | See, add and remove shortcuts |
| Ctrl+Win+R | Put every window on this desktop back in the grid, with equal sizes |
| Ctrl+Win+T | Take the active window out of the grid and keep it in front, or put it back |
| Ctrl+Win+P | Pause or resume tiling |
| Win+F1 to Win+F9 | Go to virtual desktop 1 to 9 |
| Win+Left, Win+Right | Move the window to the first or last tile on its screen |
| Win+Shift+Left, Win+Shift+Right | Move the window to the other screen |
| Drag a title bar | Take the window out of the grid and leave it where you drop it |
| Middle click on a title bar | Close the window |

Shortcuts for apps are kept in `shortcuts.txt`, which is written on the first start. A line looks like `Win+F = firefox.exe | Firefox`, and changes work as soon as the file is saved.

## Setting it up

1. Install [AutoHotkey 2.0](https://www.autohotkey.com/), 64-bit.
2. Download `VirtualDesktopAccessor.dll` from its [releases](https://github.com/Ciantic/VirtualDesktopAccessor/releases) and put it next to `AutoTiler.ahk`. Without it, tiling still works, but only on the desktop you are on.
3. Start `AutoTiler.ahk`.

To start it at sign-in, create a task in Task Scheduler that runs `AutoHotkey64.exe` with the path of `AutoTiler.ahk` when you log on. Choose "Run with highest privileges" if windows of programs that run as administrator should be tiled too. The tiler starts apps without those rights either way.

The number of columns and rows, the gap between windows, and the lists of programs and games to leave alone are at the top of the script.

## Tests

`pwsh -File tests\run.ps1` runs them all in about half a minute. They work on invisible desktops, so nothing on the screen moves. One of them also checks the tiler beside [Frameless](https://github.com/JonathanJiWu/frameless-windows), if that is on the PC.

## Releasing

1. Raise `VERSION` in `AutoTiler.ahk`, write at the top of [CHANGELOG.md](CHANGELOG.md) what is new, and commit both on `main`.
2. Run `pwsh -File release.ps1`. It runs all tests and pushes `main`. If a test fails, nothing is pushed.

GitHub then publishes the release by itself, with that text and the script attached. A push without a new version number publishes nothing.

## More

[docs/2026-12-30-dynamic-tiling-design.md](docs/2026-12-30-dynamic-tiling-design.md) describes the behavior in detail, the decisions behind it, and what has not been tested.
