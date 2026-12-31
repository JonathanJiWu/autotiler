; The option to keep all windows on one desktop: when every tile is taken, the existing ones are divided further.
#Include harness.ahk

Test("the first five windows stand as always", FirstFive)
Test("the sixth gets a third row on the portrait screen, and no desktop is added", Sixth)
Test("the next ones divide the columns of the big screen, from right to left, and nothing else moves", SeventhToNinth)
Test("a window you open keeps you where you are", KeepsYouHere)
Test("closing one half gives the other the whole column", CloseHalf)
Test("when a whole column is gone, the others widen, and the next window gets a column again", CloseColumn)
Test("a minimized window comes back to its half", BackToHalf)
Test("a window whose column is gone comes back all the same", ColumnGone)
Test("snapping a window to where another one is swaps them, halves as well", SwapHalves)
Test("a window sent to the portrait screen gets a row there, where it lands", SendToPortrait)
Test("a window sent to the full big screen divides the one it lands on", SendToBig)
Test("dragging the edge between two halves resizes both", ResizeHalves)
Test("resizing a column resizes both of its halves", ResizeColumn)
Test("Win+Left keeps the height a window is at", SnapHalf)
Test("an app that needs more height gets it", TallApp)
Test("after a restart, divided windows keep their places", RestartDivided)
Test("windows that lie on top of each other at the start are not taken for halves", RestartOverlapping)
Test("re-tiling evens the columns out, and pressing it again changes nothing", RetileDivided)
Test("a game keeps its screen; new windows divide the other one", GameWhileDividing)
Test("a gap goes between halves as well", GapBetweenHalves)
Test("switching to dividing moves nothing by itself", SwitchOn)
Test("switching back sends the extra windows to the next desktop, without you", SwitchOff)
Test("choosing while paused moves nothing until you resume", SwitchWhilePaused)
Test("another desktop that was divided gives its extra windows away when you visit it, and you stay", SwitchOffElsewhere)
Test("the choice is remembered", Remembered)
Test("a choice that makes no sense counts as the usual one", Garbled)
Finish()

; Opens windows A, B, C... one after the other, with the option switched on
Divided(count) {
    global whenFull := "divide"
    list := []
    Loop count {
        list.Push(Open(Chr(64 + A_Index)))
        Settle()
    }
    return list
}

; Where windows stand, one after the other
All(windows*) {
    text := ""
    for hwnd in windows {
        text .= At(hwnd)
    }
    return text
}

FirstFive() {
    w := Divided(5)
    Expect(All(w*), THIRD1 THIRD2 THIRD3 TOP BOTTOM)
}

Sixth() {
    w := Divided(6)
    Expect(All(w*), THIRD1 THIRD2 THIRD3 ROW1 ROW2 ROW3)
    Expect(Fake.ids.Length " " Actions(), "1 ", "desktops, and what was done")
}

SeventhToNinth() {
    w := Divided(7)
    Expect(All(w*), THIRD1 THIRD2 TOP3 ROW1 ROW2 ROW3 LOW3, "seven")
    w.Push(Open("H")), Settle()
    Expect(All(w*), THIRD1 TOP2 TOP3 ROW1 ROW2 ROW3 LOW3 LOW2, "eight")
    w.Push(Open("I")), Settle()
    Expect(All(w*), TOP1 TOP2 TOP3 ROW1 ROW2 ROW3 LOW3 LOW2 LOW1, "nine")
}

KeepsYouHere() {
    Divided(5)
    f := Open("F"), Fake.active := f, Settle()
    Expect(DeskOf(f) " " Fake.current " " Actions(), "one 0 ")
}

CloseHalf() {
    w := Divided(7)
    Close(w[3]), Settle()
    Expect(All(w[1], w[2], w[7]), THIRD1 THIRD2 THIRD3)
}

CloseColumn() {
    w := Divided(8)
    Close(w[1]), Settle()
    Expect(All(w[2], w[8], w[3], w[7]), "(0,0 1280x720)(0,720 1280x720)(1280,0 1280x720)(1280,720 1280x720)", "two columns")
    i := Open("I"), Settle()
    Expect(All(w[2], w[8], w[3], w[7], i), TOP1 LOW1 TOP2 LOW2 THIRD3, "a third one")
}

BackToHalf() {
    w := Divided(7)
    WinMinimize(w[3]), Settle()
    Expect(At(w[7]), THIRD3, "G alone")
    WinRestore(w[3]), Settle()
    Expect(All(w[3], w[7]), TOP3 LOW3, "C is back on top")
}

ColumnGone() {
    w := Divided(5)
    WinMinimize(w[1]), Settle()
    f := Open("F"), Settle()
    Expect(All(w[2], w[3], f), THIRD1 THIRD2 THIRD3, "F takes the space")
    WinRestore(w[1]), Settle()
    Expect(All(w[4], w[5], w[1]), ROW1 ROW2 ROW3, "A gets a row")
}

SwapHalves() {
    w := Divided(7)
    SnapTo(w[1], 1280, 720, 1280, 720)    ; The lower right quarter of the screen
    Expect(All(w[7], w[2], w[3], w[1]), THIRD1 THIRD2 TOP3 LOW3, "A and G")
    SnapTo(w[3], 1280, 720, 1280, 720)
    Expect(All(w[1], w[3]), TOP3 LOW3, "A and C, in the same column")
}

SendToPortrait() {
    w := Divided(5)
    SendTo(w[1], 3000, 600)
    Expect(All(w[4], w[1], w[5]), ROW1 ROW2 ROW3, "between D and E")
    Expect(All(w[2], w[3]), LEFT RIGHT, "B and C spread out")
}

SendToBig() {
    w := Divided(5)
    SendTo(w[4], 400, 1200)
    Expect(All(w[1], w[4], w[2], w[3]), TOP1 LOW1 THIRD2 THIRD3, "below A")
    Expect(At(w[5]), TALL, "E alone")
    SendTo(w[5], 1200, 100)
    Expect(All(w[5], w[2]), TOP2 LOW2, "above B")
}

ResizeHalves() {
    w := Divided(7)
    Stretch(w[3], 1707, 0, 853, 1000)
    Expect(All(w[3], w[7]), "(1707,0 853x1000)(1707,1000 853x440)")
    Expect(All(w[1], w[2]), THIRD1 THIRD2, "the other columns")
}

ResizeColumn() {
    w := Divided(7)
    Stretch(w[7], 1507, 720, 1053, 720)
    Expect(All(w[2], w[3], w[7]), "(853,0 654x1440)(1507,0 1053x720)(1507,720 1053x720)")
}

SnapHalf() {
    w := Divided(9)
    MoveByKeyboard(w[7], 0, 0, 1280, 1440, true)
    Expect(All(w[7], w[9]), LOW1 LOW3, "the lower right one goes to the lower left")
    MoveByKeyboard(w[3], 0, 0, 1280, 1440, true)
    Expect(All(w[3], w[1]), TOP1 TOP3, "the upper right one to the upper left")
}

TallApp() {
    border := SysGet(32) + SysGet(92)
    w := Divided(6)
    tall := Open("Tall", "+MinSize300x" (1000 - border * 2 - SysGet(4))), Settle()
    Expect(All(w[3], tall), "(1707,0 853x440)(1707,440 853x1000)")
}

RestartDivided() {
    w := Divided(9)
    for hwnd in [w[7], w[1], w[8], w[4]] {
        WinMoveTop(hwnd)    ; which one is in front must not matter
    }
    before := All(w*)
    Forget()
    global whenFull := "divide"    ; A real restart reads it from the file
    Settle()
    Expect(All(w*), before)
    j := Open("J"), Settle()
    Expect(At(j), "(2560,1185 1080x480)", "the next one goes below, not above")
}

RestartOverlapping() {
    global whenFull := "divide"
    a := Open("A"), b := Open("B"), c := Open("C"), Settle()
    Expect(All(a, b, c), THIRD1 THIRD2 THIRD3)
}

RetileDivided() {
    w := Divided(9)
    Close(w[1]), Close(w[9]), Settle()    ; the first column is gone
    Close(w[8]), Settle()                 ; B | C over G
    SendTo(w[4], 2000, 1300)              ; D comes from the portrait screen
    Stretch(w[2], 0, 0, 900, 1440)
    Loop 3 {
        Retile(), Settle()
        Expect(All(w[2], w[3], w[7], w[4]), THIRD1 THIRD2 TOP3 LOW3, "press " A_Index)
    }
}

GameWhileDividing() {
    w := Divided(5)
    Game()
    f := Open("F"), Settle(), g := Open("G"), Settle()
    Expect(All(w[4], w[5], f, g), "(2560,-255 1080x480)(2560,225 1080x480)(2560,705 1080x480)(2560,1185 1080x480)")
    Expect(All(w[1], w[2], w[3]), THIRD1 THIRD2 THIRD3, "nothing moves behind the game")
}

GapBetweenHalves() {
    global GAP_PX := 10
    w := Divided(7)
    GAP_PX := 0
    Expect(All(w[3], w[7]), "(1710,10 840x705)(1710,725 840x705)")
}

SwitchOn() {
    w := Five()
    SetWhenFull("divide"), Settle()
    Expect(All(w*), THIRD1 THIRD2 THIRD3 TOP BOTTOM)
    f := Open("F"), Settle()
    Expect(DeskOf(f) At(f), "one" ROW3)
}

SwitchOff() {
    w := Divided(8)
    Fake.active := w[8], Fake.actions := []
    SetWhenFull("next desktop"), Settle()
    Expect(All(w[1], w[2], w[3], w[4], w[5]), THIRD1 THIRD2 THIRD3 TOP BOTTOM, "five stay")
    Expect(DeskOf(w[6]) DeskOf(w[7]) DeskOf(w[8]), "new2new2new2", "three go")
    Expect(All(w[6], w[7], w[8]), THIRD1 THIRD2 THIRD3, "and share the next desktop")
    Expect(Fake.current, 0, "you are on desktop number")
}

SwitchWhilePaused() {
    w := Divided(7)
    TogglePause(), before := All(w*)
    SetWhenFull("next desktop"), Settle()
    Expect(All(w*) Fake.ids.Length, before "1", "paused")
    TogglePause(), Settle()
    Expect(DeskOf(w[6]) DeskOf(w[7]), "new2new2", "resumed")
}

SwitchOffElsewhere() {
    Fake.ids.Push("two")
    Visit(1)
    w := Divided(7)
    Visit(0)
    SetWhenFull("next desktop"), Settle()
    Fake.active := w[7], Visit(1)
    Expect(DeskOf(w[6]) DeskOf(w[7]), "new3new3", "the extra ones")
    Expect(All(w[1], w[2], w[3], w[4], w[5]), THIRD1 THIRD2 THIRD3 TOP BOTTOM, "the others")
    Expect(Fake.current, 1, "you are on desktop number")
}

Remembered() {
    global whenFull
    SetWhenFull("divide")
    whenFull := "", LoadSettings()
    Expect(whenFull, "divide", "after a restart")
    SetWhenFull("next desktop")
    whenFull := "", LoadSettings()
    Expect(whenFull, "next desktop", "and back")
}

Garbled() {
    global whenFull
    IniWrite("sideways", SETTINGS_FILE, "AutoTiler", "WhenFull"), LoadSettings()
    Expect(whenFull, "next desktop")
    FileDelete(SETTINGS_FILE), whenFull := "", LoadSettings()
    Expect(whenFull, "next desktop", "without a file")
}
