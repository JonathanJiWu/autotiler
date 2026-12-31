# AutoTiler: dynamic tiling

Design agreed on 2026-12-30. It replaces the fixed 3+2 slots with a layout that adjusts itself.

## Why

The tiler should keep windows tidy without help. Today it does not: re-tile reverses the order on every press, windows end up stacked on one tile, maximized and slow-starting windows are missed, and new windows interrupt full-screen games.

## Decided by the user

- When a window closes, the others **spread out** to fill the screen, and the layout is **dynamic**.
- The big screen holds up to 3 columns and the portrait screen up to 2 rows. A sixth window goes to the next virtual desktop.
- The existing shortcuts and the single AutoHotkey script stay.
- A middle click closes a window, system-wide, the way it closes a tab in a browser.
- A window that is dragged by its title bar stays where it is dropped and floats. Only that window.
- What happens when every tile is taken is an option: use the next virtual desktop, or keep all windows here and go on dividing the existing ones. The first is the default.

## How it behaves

| Situation | Result |
|---|---|
| 1, 2 or 3 windows on the big screen | Full screen, halves, thirds |
| 1 or 2 windows on the portrait screen | Full screen, top and bottom halves |
| A window opens | It joins the big screen if there is room, then the portrait screen, however slowly it starts. The others make room |
| A window closes, is minimized or goes to the tray | The others on that screen fill the space |
| It comes back | It returns to its old position if there is room, otherwise it is treated like a new window |
| Both screens are full | It goes to the next desktop with room. You go along only if you opened it, never out of a full-screen program |
| You drag a window by its title bar | It stays where you drop it and floats in front of the grid. The others share its space |
| You move a window to the other screen with Win+Shift+Arrow | It joins that screen, or swaps if that screen is full |
| You snap a window with Win+Left or Win+Right, or drop it where Windows snaps it | It swaps with the window there |
| You drag a browser tab out into a window of its own | It joins the screen you drop it on |
| You resize a window by hand | Its neighbors take up the difference until a window joins or leaves |
| You maximize a window | It covers the screen and keeps its place. Restoring it puts it back |
| An app cannot shrink to its share | It gets the size it needs and its neighbors share the rest |
| Ctrl+Win+R | Every resizable window on this desktop goes back into the grid, in the same order and with equal sizes. Pressing it again changes nothing |
| Ctrl+Win+T | Takes the active window out of the grid and keeps it in front, or puts it back |
| Ctrl+Win+P | Pauses. Resuming tidies up whatever changed meanwhile |
| A screen sleeps or is unplugged | Its windows are left alone and return to their places when it comes back |
| The tiler starts or is reloaded | Open windows are adopted where they are, in the order they are in. If there are more than five, the extra ones go to the next desktop without you |
| A game fills one screen while you use the other | New windows go to the screen without the game. Nothing covers the game or takes you to another desktop |
| An app keeps moving itself or refuses its size | After five corrections it is left as it is, until the layout changes or you press Ctrl+Win+R |

Left alone: games (from Windows' own list of games, a Steam folder, or a known game engine), full-screen programs, always-on-top windows such as picture-in-picture, dialogs, windows that cannot be resized, and anything pinned to all desktops.

App shortcuts go to the app's window on any desktop, or start the app without administrator rights. They are kept in `shortcuts.txt`; see "Adding shortcuts".

A small on-screen message in the theme's colors replaces the tooltip. The tray icon shows whether tiling is paused, and its menu lists the shortcuts.

## What would make this a failure

- Taking focus from, resizing or leaving a full-screen game.
- Two windows on one tile, or a window that is silently forgotten.
- Fighting: with Frameless, with an app that insists on its own size, or with the user.
- An error box over whatever the user is doing.

## Constraints

- The tiler runs as administrator through the scheduled task `AutoTiler`, which starts `C:\tool\AutoTiler.ahk`. Neither the task nor the path changes.
- `Frameless.exe` enlarges tiled windows by the strip it clips off, except File Explorer. Positions are therefore calculated from the visible area.
- Both taskbars auto-hide, so a maximized window covers the whole monitor.
- Calls to `VirtualDesktopAccessor.dll` take 1 to 2 ms each, and a Windows update can break it. Tiling on the current desktop must work without it.

## Approaches

1. **Rebuild the core around what is on screen** (chosen). A few times a second, and at once when a window opens or closes, the script compares the real windows with the layout and corrects the difference. A missed event cannot leave it out of step for long.
2. **Patch the existing functions.** Less new code, but the remembered slot list, which causes most of the faults, would stay.
3. **Switch to another tiler such as GlazeWM or komorebi.** These bring their own workspaces instead of Windows' virtual desktops, and the 3+2 layout and shortcuts would have to be rebuilt in their settings.

## Left to the builder

- How often to check, how windows are recognized as ready, and the look of the message and icon.
- Tests run on a separate invisible desktop, so the user's screen is never touched. They live in `C:\tool\tests`.

## Not included

- New shortcuts for moving windows from tile to tile. Windows' own Win+Arrow and Win+Shift+Arrow do this with the dynamic layout.
- Restricting who can edit the script. It runs as administrator, but any program on this PC can change it.

## When every tile is taken

The option "When a desktop is full" in the tray menu, kept in `settings.ini`.

| | Use the next desktop | Keep dividing this desktop |
|---|---|---|
| A sixth window | Goes to the next desktop with room | Goes where it gets the most space here |
| Portrait screen | At most 2 rows | Any number of rows |
| Big screen | 3 columns | 3 columns, each divided from top to bottom. The last column first |
| A window closes | The others spread out | Its column takes the space back; an empty column is given to the others |
| A window is sent to a full screen | It swaps with the one it lands on | It gets a row there, or divides the one it lands on |
| Ctrl+Win+R | Equal sizes | Equal sizes, and columns with equally many windows |

Nothing moves when dividing is switched on. When it is switched off, the windows that are too many go to the next desktop, without you. Other desktops follow when you visit them.

There is no lower limit for the size of a tile. Apps that need more get it at the expense of their neighbors, as long as it fits.

## Adding shortcuts

Added on 2026-12-30 at the user's request for "an easy way to add new shortcuts".

- **Ctrl+Win+A** in any app opens a small window with that app chosen. Press the keys, then Enter. Any other app can be picked by its Start menu name, and "Something else" takes a file, folder or web address. The tray icon opens the same window.
- **`shortcuts.txt`** next to the script holds them, one per line: `Win+S = C:\...\Spotify.exe | Spotify`. Changes made by hand work within a few seconds of saving. If the file is deleted, the four original shortcuts come back.
- Keys need Win, or two of Ctrl, Alt and Shift, so that typing is never affected. The tiler's own keys, Win+L and Win+Arrow cannot be used. If Windows uses a combination itself, the window says so and lets you replace it.
- While it waits for your keys, the window takes the whole keyboard. It gives it back as soon as your keys are up, when you go to another window, and after 15 seconds at the latest.

## Closing with the middle button

Added on 2026-12-31. A middle click on a title bar does what a click on the X does. Inside a window the button stays with the program: middle clicks there open links, close tabs, start scrolling, paste or turn a model.

- **What counts as the title bar** is what the window itself says (`WM_NCHITTEST`), so an empty place beside the tabs counts and a tab does not. Windows is asked the way it handles a real click, from the innermost window outwards. `WindowFromPoint` alone misses the tabs of Windows Terminal, and the window around them calls every place its title bar.
- **Store apps** answer for themselves too. Some only have a title bar beside their buttons.
- **Only the top 44 pixels count.** Firefox also calls the empty places beside the address bar and the bookmarks a title bar, and a near miss there would close the browser.
- **The top edge** belongs to what is just below it, so the pointer can be thrown against the top of the screen.
- **Where Frameless has removed a title bar,** the menu bar or the top 27 pixels count, unless the program draws a title bar of its own.
- **Left alone:** games, full-screen programs, the taskbar and the desktop, windows that wait for a dialog of their own, and windows whose X is greyed out.

The program gets every click as well, so nothing that uses the button stops working. AutoHotkey asks the tiler before it passes the press on. The answer therefore describes what the user saw, not what is there after a tab has closed. While a game is in front, or when this is switched off, AutoHotkey does not watch the mouse at all.

## Floating by dragging

Added on 2026-12-31 at the user's request. Until then, dragging a window onto another one swapped them.

- **The window leaves the grid** the way it does with Ctrl+Win+T, and Ctrl+Win+T or Ctrl+Win+R puts it back. If it is on another screen by then, it joins that one.
- **Its size** is at most 60% of the screen's width and height, also as with Ctrl+Win+T. Tiles are as tall as the screen, so a window that kept its size would nearly always hang out of sight at the bottom. The pointer keeps its place on the title bar, as it does when Windows restores a maximized window.
- **Less than 32 pixels** count as a shaky click, and the window goes back to its tile.
- **Dropped where Windows snaps it,** at an edge or on a snap layout, the window gets the tile there. Together with Win+Arrow, this is how tiles are rearranged.
- **New windows are tiled,** also a browser tab that is dragged out.
- **In front of what?** Of the grid, but not of the full-screen program you are using. A floating window that covers its screen itself is not kept in front either. Otherwise it would cover a game, or hide every window you switch to.
- **Dialogs, and Windows' hidden helpers for text input,** go to the front or back with their window, but each by a call of its own. When Windows moves them as a group, it can put a dialog behind its window or leave the window where it is.

Other ways that were considered:

1. **Floating only while a key is held,** and swapping otherwise. Keeps the old way of swapping, but is not what the user asked for.
2. **Shrinking the window when the drag begins.** Nicer to look at, but it would mean interrupting and restarting the drag inside other programs.

## Decisions made while building

What was decided along the way, and what it costs if it turns out to be wrong.

| Decision | If it is wrong |
|---|---|
| Ctrl+Win+T is a switch: out of the grid, or back in. The old meaning, "first free slot", has no effect without empty slots | One extra press |
| Full screen means: covers a monitor and has no resize border. A single tile covers the monitor too, so size alone says nothing | An unusual full-screen program that keeps its border is tiled. Games are recognized separately |
| A game counts as in front while it fills a screen, even if you are using the other one | While a video fills one screen, a sixth window goes to the next desktop without taking you along |
| Extra windows at start-up, after a pause or after Ctrl+Win+R go to the next desktop without you | You have to go there yourself |
| A maximized window that comes back to a full desktop stays, without a tile, until you restore it | It moves to the next desktop when you restore it |
| When you send a window to another desktop, its neighbors wait half a second before they spread out. Otherwise they would move during every desktop switch | A short delay |
| A split you made by hand belongs to the places, not the windows | Swapping two windows of different width swaps the widths |
| Dragging does not swap windows any more. Dropping one where Windows snaps it does, and so does Win+Arrow | Swapping with the mouse needs a longer way to the edge |
| A window that is dragged out of the grid shrinks to at most 60% of the screen | You have to make it bigger yourself |
| Full-screen programs cover every floating window, also one from Ctrl+Win+T | A note that has to stay over a game needs a program that is always on top by itself |
| An app that insists on its place is corrected at most 5 times, one that refuses its size at most 3 times | It stays where it wants until the layout changes |
| A middle click closes nothing in the first 0.7 seconds after another one. Without that, closing tabs quickly at the same place would end with the whole window, and a double click would also close the neighbor that spreads out under the pointer | You have to wait a moment before you close the next window |
| After a middle click inside a window, the next one on its title bar closes nothing for 10 seconds, because it may only end automatic scrolling | A second click is needed if you were not scrolling |
| The button closes a window only on its title bar, not everywhere in it | A window needs a more exact click. Everywhere would break links, tabs, scrolling and Blender |
| A release starts with a push of `main` that has a new version number. The tests run on this PC before the push, because GitHub's machines have neither these screens nor Frameless | A push that bypasses `release.ps1` is published without tests |
| Everything in `C:\games` and in Steam folders counts as a game, except the programs in `NOT_GAMES` | A normal program from there is not tiled until it is added to that list |

Not tested, because it needs a real desktop session: the actual Win+Arrow keys with Windows' snap suggestions, start at sign-in, and an Explorer restart.
