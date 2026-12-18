# Maintenance log

Newest entry on top. One entry per visit, incident or change.
Each entry: what was wrong, what changed, how to confirm, what is still open.
See `RUNBOOK.md` for how the system works and what to do when it breaks.

---

## 2026-12-18 Follow-up check and hardening

**Status:** lights running, no issues since the Dec 14 fix.

**Checked (Dec 14 11:15 to Dec 18 09:48)**

- One boot per day, all the scheduled 5:00 AM reboot. No hard shutdowns, no staff restarts.
- No low-memory warnings, no ELM crashes, no Smart App Control blocks.
- One ELM process, started about 30 seconds after boot, API answering on 8057.
- Dimly listening on 4200. All six controllers reachable.

**Changed**

- `watchdog.ps1`: added the ELM guard (commit `9ec3a8c`). It never stacks ELM copies.
  One launch at a time, 90 second grace for a fresh ELM, stuck copies killed before a
  relaunch, back off up to 15 minutes after repeated failures.
- `start.bat`: no longer launches the Cloudflare tunnel (commit `f903df6`). It failed on
  every boot because this PC has no tunnel credentials, and it is not in use.

**Found**

- The "Dimly Watchdog" scheduled task and `start.bat` were both starting a watchdog,
  so two ran at once. The task is now disabled and should stay disabled.
- The venue PC runs the `feature/scene-engine` branch, not `main`.

**Confirm after the next 5 AM reboot**

    Get-Content C:\Users\loop\loop-lights\watchdog.log -Tail 6
    "ELM count: " + @(Get-Process ELM).Count

Expect a `Smart App Control: Off` line and an ELM count of 1.

**Still open (optional)**

- Parsec Virtual Display Adapter is disabled (left over from Dec 14 testing).
- ELM project file lives in `Downloads`. Moving it means updating `DIMLY_ELM_PROJECT`
  and the Startup shortcut.
- No alert when ELM fails to start. Someone has to notice the lights are off.
- The PC runs `git pull`, `npm install` and a build on every boot.

---

## 2026-12-14 Outage: lights off, ELM would not open

**Reported:** staff arrived Monday morning to no lights. Restarting did not help.
Parsec showed "Parsec is either out of date or corrupt".

**Cause**

Windows Smart App Control was On and refused to load ELM's unsigned DLLs.
ELM showed its splash screen, never opened its window, and sat idle with no error.

The watchdog saw ELM was not answering and launched another copy about every 25 seconds.
On Sunday Dec 13 that was 1,093 launches between 5:02 AM and 12:56 PM. The PC ran out of
memory and went down hard. It stayed down until it was powered on Monday at 9:18 AM.
Parsec's files were damaged in that crash.

**Evidence**

- Code Integrity log, event 3077: `ELM.exe` blocked from loading `License.dll` (Dec 14),
  `Common.dll` (Dec 13), `Acn.dll` (Dec 10).
- Not hardware. Controllers, pixel network and GPU drivers were all healthy.
- Not new. The same pattern shows on Oct 31, Nov 13 and Nov 25, and staff restarts
  became frequent in December (Dec 2, 4, 5, 8, 10). A restart usually cleared it
  because the blocking was intermittent.

**Fix**

- Turned Smart App Control off (Windows Security, App & browser control,
  Smart App Control settings).
- Reinstalled Parsec.
- Disabled the "Dimly Watchdog" scheduled task while diagnosing.

**Confirmed**

ELM opened with the project loaded, API answering, lights on.

**If this ever comes back**

Run this in an admin PowerShell. Any ELM lines mean Windows is blocking it again.

    (Get-MpComputerStatus).SmartAppControlState
    Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-CodeIntegrity/Operational'; Id=3077} -MaxEvents 20 | ft TimeCreated,Message -Wrap

---

## Entry template

    ## YYYY-MM-DD Short title

    **Status:**
    **Reported / reason for visit:**
    **Cause:**
    **Changed:**
    **Confirmed by:**
    **Still open:**
