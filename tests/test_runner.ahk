; The test runner itself. Whatever a test starts has to end with it, also when the test takes too long and is stopped:
; nobody would notice programs that stay behind on an invisible desktop.
#Include harness.ahk

folder := A_Temp "\AutoTilerRunner" DllCall("GetCurrentProcessId"), STARTED := folder "\pids.txt"
DirCreate(folder)
FileCopy(A_ScriptDir "\run.ps1", folder)
FileAppend("
(
    #Requires AutoHotkey v2.0
    #NoTrayIcon
    Run("ping -n 60 127.0.0.1",, "Hide", &pid)
    FileAppend(DllCall("GetCurrentProcessId") " " pid, A_ScriptDir "\pids.txt")
    Sleep(50000)
)", folder "\test_stuck.ahk")

Test("what a stopped test had started is stopped as well", StoppedTest)
Test("so is everything when the runner itself is stopped", StoppedRunner)
try DirDelete(folder, true)
Finish()

StoppedTest() {
    RunWait('pwsh -NoProfile -File "' folder '\run.ps1" -TimeoutSec 3',, "Hide")
    Expect(StillRunning(), "", "still running")
}

StoppedRunner() {
    FileDelete(STARTED)
    Run('pwsh -NoProfile -File "' folder '\run.ps1" -TimeoutSec 30',, "Hide", &runner)
    Within(() => FileExist(STARTED) && FileRead(STARTED) != "", 15000)
    ProcessClose(runner)
    Within(() => StillRunning() = "", 3000)
    Expect(StillRunning(), "", "still running")
}

StillRunning() {
    pids := StrSplit(FileRead(STARTED), " ")
    return (ProcessExist(pids[1]) ? "the test " : "") (ProcessExist(pids[2]) ? "the program it started" : "")
}
