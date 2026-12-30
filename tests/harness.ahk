; Shared by all tests: loads the tiler without starting it, and records passes and failures.
#Requires AutoHotkey v2.0
#Warn All, StdOut
#Warn LocalSameAsGlobal, Off
#NoTrayIcon
#Include ..\AutoTiler.ahk

problems := []

Test(name, body) {
    global problems := []
    try {
        body()
    } catch as e {
        problems.Push("error: " e.Message (e.Extra ? " (" e.Extra ")" : "") " in " e.What ", line " e.Line " of " RegExReplace(e.File, ".*\\"))
    }
    Report((problems.Length ? "FAIL " : "ok ") name)
    for problem in problems {
        Report("       " problem)
    }
}

Expect(actual, expected, what := "") {
    if (actual != expected) {
        problems.Push((what ? what ": " : "") "expected " expected ", got " actual)
    }
}

Report(line) {
    FileAppend(line "`n", A_Args.Length ? A_Args[1] : "*", "UTF-8-RAW")
}

Finish() {
    Report("done")
    ExitApp()
}
