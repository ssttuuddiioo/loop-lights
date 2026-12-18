# Runbook: Loop lighting PC

How the lighting PC works, how to check it, and what to do when the lights are off.
Change history and past incidents are in `MAINTENANCE.md`.

## What runs the lights

- **ELM (ENTTEC LED Mapper)** drives the pixels. If ELM is running with the project
  loaded, the lights work. Everything else is optional.
- **Dimly** is the control screen for staff. It talks to ELM and serves a web page on
  port 4200.
- **Watchdog** restarts ELM and Dimly if they stop.
- **Advatek PixLite controllers** receive data from ELM over a dedicated pixel network.

## The PC

- Name `LOOP-LIGHTING`, Windows user `loop`.
- Repo at `C:\Users\loop\loop-lights`, on branch `feature/scene-engine`.
- ELM installed at `C:\Program Files\ENTTEC\ELM`.
- ELM project path is in the `DIMLY_ELM_PROJECT` environment variable.
- Pixel network on the Ethernet port, PC address `2.0.0.11`, controllers `2.0.0.21` to `2.0.0.26`.
- Internet over Wi-Fi.

## What happens every day

1. **5:00 AM** the "Dimly Daily Reboot" task restarts the PC.
2. At login, the Startup folder runs:
   - a shortcut to the ELM project, which opens ELM
   - `Dimly.lnk`, which runs `start.bat`
   - `kiosk.bat`
3. `start.bat` pulls the latest code from GitHub, installs dependencies, builds Dimly,
   copies shaders to ELM, starts the Dimly server, then starts the watchdog.
4. The watchdog checks ELM on port 8057 and Dimly on port 4200 every 30 seconds.

Because of step 3, **anything pushed to `feature/scene-engine` goes live at the next
5 AM reboot.** Only push what has been built and tested.

## Quick health check

Admin PowerShell:

    "ELM count: " + @(Get-Process ELM).Count
    try { $null = Invoke-WebRequest http://localhost:8057 -UseBasicParsing -TimeoutSec 5; "ELM API ok" } catch { if ($_.Exception.Response) { "ELM API ok" } else { "ELM API DOWN" } }
    if (Get-NetTCPConnection -LocalPort 4200 -State Listen -ErrorAction SilentlyContinue) { "Dimly ok" } else { "Dimly DOWN" }
    21..26 | % { "2.0.0.$_ : " + (Test-Connection "2.0.0.$_" -Count 1 -Quiet) }
    (Get-MpComputerStatus).SmartAppControlState
    Get-Content C:\Users\loop\loop-lights\watchdog.log -Tail 10

Healthy: ELM count 1, ELM API ok, Dimly ok, six controllers True, Smart App Control Off.

## Lights are off

Work down the list. Stop at the first thing that is wrong.

1. **Is ELM open?** Look for the ELM window with the project name in the title.
   - Window open, lights dark: check output is on in ELM, then go to step 3.
   - Splash flashes and no window appears: go to step 2.
   - Not running: double-click the ELM project shortcut once and wait a full minute.
     Do not click it repeatedly. Extra copies make it worse.
2. **Is Windows blocking ELM?** See "Smart App Control" below.
3. **Are the controllers reachable?** Run the ping line from the health check.
   - All False: the pixel switch or its power is down, or the Ethernet adapter lost its
     `2.0.0.11` address.
   - Some False: that controller or its power supply.
4. **Check the watchdog log** for `ERROR` lines. It names the file if Windows blocked ELM.

A restart often clears a one-off problem. If a restart does not fix it, do not keep
restarting. Run the health check and read the log.

## Smart App Control must stay Off

Smart App Control blocks ELM's unsigned DLLs. ELM then shows a splash and never opens.
This caused the December 2026 outage.

Check:

    (Get-MpComputerStatus).SmartAppControlState

If it says anything other than `Off`: Windows Security, App & browser control,
Smart App Control settings, select Off.

**After a Windows reset or reinstall, turn it off again before relying on the PC.**

To see whether Windows is blocking ELM right now:

    Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-CodeIntegrity/Operational'; Id=3077} -MaxEvents 20 | ft TimeCreated,Message -Wrap

## Clearing stuck ELM copies

If several ELM processes are running:

    taskkill /F /IM ELM.exe

Then open the project shortcut once. The patched watchdog does this by itself, but the
command is safe to run by hand.

## Watchdog

- Started by `start.bat` at login. Log at `C:\Users\loop\loop-lights\watchdog.log`.
- **Leave the "Dimly Watchdog" scheduled task disabled.** `start.bat` already starts one.
  Two watchdogs running together double every relaunch.
- **Do not run `install-watchdog.bat` again.** It recreates that scheduled task.
- It will close and relaunch an ELM that has not answered for about 90 seconds.

## Remote access

- Parsec and Chrome Remote Desktop are installed.
- The Cloudflare tunnel is not in use. Its launch line in `start.bat` is commented out.

## Changing code on this PC

- Do not edit tracked files on the PC. A local edit makes the morning `git pull` refuse
  and the PC silently stays on old code. Check with `git status --short`.
- Make changes in the repo, push to `feature/scene-engine`, and they deploy at 5 AM.
- To roll back, revert the commit and push. To apply sooner, run `start.bat` by hand.

## After any maintenance

Add an entry to `MAINTENANCE.md`: what was wrong, what changed, how it was confirmed,
what is still open.
