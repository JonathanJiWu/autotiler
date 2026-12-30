; Sharing a screen between windows: pure arithmetic, no windows involved.
#Include harness.ahk

PORTRAIT := {key: "P1", across: false, x: 2560, y: -255, w: 1080, h: 1920, cap: 2}
BIG := {key: "L1", across: true, x: 0, y: 0, w: 2560, h: 1440, cap: 3}

Test("one window gets the whole length", () => Expect(Parts(Split(2560, [1], [0])), "0+2560"))
Test("thirds of 2560 leave no gap and end at the edge", () => Expect(Parts(Split(2560, [1, 1, 1], [0, 0, 0])), "0+853 853+854 1707+853"))
Test("a 3 to 1 share", () => Expect(Parts(Split(2560, [3, 1], [0, 0])), "0+1920 1920+640"))
Test("an app that needs 1000 px gets it, the others share the rest", () => Expect(Parts(Split(2560, [1, 1, 1], [1000, 0, 0])), "0+1000 1000+780 1780+780"))
Test("one minimum can push the next window below its own", () => Expect(Parts(Split(1000, [1, 1, 1], [500, 260, 0])), "0+500 500+260 760+240"))
Test("minimums that cannot fit are ignored", () => Expect(Parts(Split(1000, [1, 1], [800, 800])), "0+500 500+500"))
Test("a gap goes around and between windows", () => Expect(Parts(Split(100, [1, 1], [0, 0], 10)), "10+35 55+35"))
Test("no windows, no tiles", () => Expect(Split(2560, [], []).Length, 0))
Test("two windows on the big screen stand side by side", () => Expect(Rects(TileRects(BIG, [1, 1], [0, 0])), "(0,0 1280x1440) (1280,0 1280x1440)"))
Test("two windows on the portrait screen lie on top of each other", () => Expect(Rects(TileRects(PORTRAIT, [1, 1], [0, 0])), "(2560,-255 1080x960) (2560,705 1080x960)"))
Finish()

Parts(parts) {
    text := ""
    for part in parts {
        text .= " " part.at "+" part.size
    }
    return LTrim(text)
}

Rects(rects) {
    text := ""
    for r in rects {
        text .= Format(" ({},{} {}x{})", r.x, r.y, r.w, r.h)
    }
    return LTrim(text)
}
