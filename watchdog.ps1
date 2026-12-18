# ============================================================
#  Dimly Watchdog - keeps stage controller + tunnel alive
#  Run manually or via Task Scheduler (see install-watchdog.bat)
#
#  2026-12-14: ELM guard added. The watchdog never stacks ELM
#  copies any more. One launch at a time, stuck copies are
#  killed before a relaunch, and repeated failures back off.
# ============================================================

# --- Configuration -----------------------------------------------------------

$RepoDir        = if ($env:DIMLY_REPO_DIR)    { $env:DIMLY_REPO_DIR }    else { "C:\Users\loop\loop-lights" }
$ServerScript   = Join-Path $RepoDir "serve.cjs"
$CloudflaredExe = if ($env:DIMLY_CLOUDFLARED) { $env:DIMLY_CLOUDFLARED } else { "cloudflared.exe" }
$TunnelName     = "dimly"
$ElmProject     = if ($env:DIMLY_ELM_PROJECT) { $env:DIMLY_ELM_PROJECT } else { "C:\Users\loop\Downloads\LOOP-V2-ALL-HALFED.elm" }
$ElmHealthUrl   = "http://localhost:8057"
$HealthUrl      = "http://localhost:4200/healthz"
$LogFile        = Join-Path $RepoDir "watchdog.log"

$CheckInterval  = 30          # seconds between checks
$HealthTimeout  = 5           # seconds to wait for HTTP response
$ElmStartupWait = 15          # seconds to wait for ELM to initialize
$MaxLogSize     = 1MB         # rotate log when it exceeds this

$ElmGraceSeconds  = 90        # a freshly started ELM gets this long before it is judged stuck
$ElmMissesToAct   = 3         # failed checks in a row before a running ELM is killed and relaunched
$ElmBackoffAfter  = 3         # failed launches in a row before the watchdog slows down
$ElmMaxBackoff    = 900       # longest wait between relaunch attempts (seconds)

# --- Helpers -----------------------------------------------------------------

function Write-Log {
    param([string]$Message)
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "$ts  $Message"
    Write-Host $line
    Add-Content -Path $LogFile -Value $line

    # Rotate: keep last 500 lines when file gets too big
    if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt $MaxLogSize) {
        $tail = Get-Content $LogFile -Tail 500
        Set-Content -Path $LogFile -Value $tail
        Add-Content -Path $LogFile -Value "$ts  [log rotated]"
    }
}

function Get-ServerProcess {
    Get-Process node -ErrorAction SilentlyContinue |
        Where-Object {
            try {
                $cmd = (Get-CimInstance Win32_Process -Filter "ProcessId=$($_.Id)" -ErrorAction SilentlyContinue).CommandLine
                $cmd -and $cmd -like "*serve.cjs*"
            } catch { $false }
        }
}

function Get-TunnelProcess {
    Get-Process cloudflared -ErrorAction SilentlyContinue |
        Where-Object {
            try {
                $cmd = (Get-CimInstance Win32_Process -Filter "ProcessId=$($_.Id)" -ErrorAction SilentlyContinue).CommandLine
                $cmd -and $cmd -like "*tunnel*run*$TunnelName*"
            } catch { $false }
        }
}

function Start-Server {
    Write-Log "Starting node serve.cjs ..."
    $proc = Start-Process -FilePath "node" -ArgumentList "`"$ServerScript`"" `
        -WorkingDirectory $RepoDir -WindowStyle Hidden -PassThru
    Write-Log "Server started (PID $($proc.Id))"
    return $proc
}

function Start-Tunnel {
    if (-not (Test-Path $CloudflaredExe)) {
        Write-Log "ERROR: cloudflared not found at $CloudflaredExe"
        return $null
    }
    Write-Log "Starting cloudflared tunnel ..."
    $proc = Start-Process -FilePath $CloudflaredExe -ArgumentList "tunnel run $TunnelName" `
        -WorkingDirectory $RepoDir -WindowStyle Hidden -PassThru
    Write-Log "Tunnel started (PID $($proc.Id))"
    return $proc
}

function Test-ElmAlive {
    try {
        $null = Invoke-WebRequest -Uri $ElmHealthUrl -TimeoutSec $HealthTimeout `
            -UseBasicParsing -ErrorAction SilentlyContinue
        return $true
    } catch [System.Net.WebException] {
        # 404 or other HTTP error still means ELM is alive
        if ($_.Exception.Response) { return $true }
        return $false
    } catch {
        return $false
    }
}

function Get-ElmProcesses {
    return @(Get-Process ELM -ErrorAction SilentlyContinue)
}

function Get-ElmAgeSeconds {
    # Seconds since the newest ELM start: the watchdog's own last launch or
    # the newest running ELM process, whichever is later. $null if neither.
    param($Procs, $LastLaunch)
    $ref = $LastLaunch
    foreach ($p in $Procs) {
        try {
            $st = $p.StartTime
            if ($st -and (-not $ref -or $st -gt $ref)) { $ref = $st }
        } catch {}
    }
    if ($ref) { return ((Get-Date) - $ref).TotalSeconds }
    return $null
}

function Stop-ElmAll {
    $procs = @(Get-ElmProcesses)
    if ($procs.Count -gt 0) {
        Write-Log "Killing $($procs.Count) ELM process(es) before relaunch"
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 3
        $left = @(Get-ElmProcesses).Count
        if ($left -gt 0) { Write-Log "ERROR: $left ELM process(es) could not be killed" }
    }
}

function Get-ElmBlockHint {
    # If Windows code integrity (Smart App Control) refused one of ELM's
    # files in the last 10 minutes, say which one. $null otherwise.
    try {
        $ev = Get-WinEvent -FilterHashtable @{
                  LogName   = 'Microsoft-Windows-CodeIntegrity/Operational'
                  Id        = 3077
                  StartTime = (Get-Date).AddMinutes(-10)
              } -MaxEvents 50 -ErrorAction Stop |
              Where-Object { $_.Message -like '*ELM.exe*' } |
              Select-Object -First 1
        if ($ev) {
            $m = [regex]::Match($ev.Message, 'attempted to load (.+?) that did not')
            $file = if ($m.Success) { Split-Path $m.Groups[1].Value -Leaf } else { "a file" }
            return "Windows blocked ELM from loading $file (Smart App Control / code integrity)"
        }
    } catch {}
    return $null
}

function Start-Elm {
    if (-not (Test-Path $ElmProject)) {
        Write-Log "ERROR: ELM project not found at $ElmProject"
        return
    }
    Write-Log "Starting ELM (opening project file) ..."
    Start-Process -FilePath $ElmProject
    Write-Log "ELM launch requested - waiting ${ElmStartupWait}s for startup"
    Start-Sleep -Seconds $ElmStartupWait
}

function Test-ServerHealth {
    try {
        $response = Invoke-WebRequest -Uri $HealthUrl -TimeoutSec $HealthTimeout `
            -UseBasicParsing -ErrorAction Stop
        return $response.StatusCode -eq 200
    } catch {
        return $false
    }
}

# --- Main loop ---------------------------------------------------------------

Write-Log "========== Dimly Watchdog started =========="

# Smart App Control can refuse ELM's unsigned DLLs. Log its state once.
try {
    $sac = (Get-MpComputerStatus -ErrorAction Stop).SmartAppControlState
    Write-Log "Smart App Control: $sac"
    if ($sac -eq 'On') {
        Write-Log "WARNING: Smart App Control is On - it can block ELM from starting"
    }
} catch {}

# Detect cloudflared availability once at startup so we don't spam logs every loop
$resolvedCf = $null
if (Test-Path $CloudflaredExe) {
    $resolvedCf = $CloudflaredExe
} else {
    $cmd = Get-Command cloudflared -ErrorAction SilentlyContinue
    if ($cmd) { $resolvedCf = $cmd.Source }
}
$SkipTunnel = -not $resolvedCf
if ($SkipTunnel) {
    Write-Log "cloudflared not found at $CloudflaredExe and not on PATH - tunnel checks disabled"
} else {
    $CloudflaredExe = $resolvedCf
    Write-Log "cloudflared found at $CloudflaredExe"
}

# Initial startup
$serverProc = $null
$tunnelProc = $null
$consecutiveHealthFailures = 0
$maxHealthFailures = 3  # restart server after this many consecutive failures

# ELM guard state
$elmMissCount   = 0          # failed ELM checks in a row
$elmFailCount   = 0          # launches in a row that never answered on 8057
$elmLastLaunch  = $null      # when this watchdog last launched ELM
$elmNextAttempt = Get-Date   # no relaunch before this time (backoff)

while ($true) {
    # --- Check ELM (must be up before server matters) ---
    if (Test-ElmAlive) {
        if ($elmFailCount -gt 0) {
            Write-Log "ELM responding again after $elmFailCount failed launch(es)"
        }
        $elmMissCount   = 0
        $elmFailCount   = 0
        $elmLastLaunch  = $null
        $elmNextAttempt = Get-Date
    } else {
        $elmMissCount++
        $elmProcs = @(Get-ElmProcesses)
        $elmAge   = Get-ElmAgeSeconds -Procs $elmProcs -LastLaunch $elmLastLaunch

        if ($elmProcs.Count -gt 0 -and $elmAge -ne $null -and $elmAge -lt $ElmGraceSeconds) {
            # ELM started recently and may still be loading. Never stack a second copy.
        } elseif ($elmProcs.Count -gt 0 -and $elmMissCount -lt $ElmMissesToAct) {
            # ELM is running but missed a check. Could be a blip. Wait for more misses
            # before killing a copy that may be driving the lights.
        } elseif ((Get-Date) -lt $elmNextAttempt) {
            # Backing off after repeated failed launches.
        } else {
            if ($elmLastLaunch) {
                $elmFailCount++
                Write-Log "ELM did not answer on port 8057 - launch $elmFailCount failed ($($elmProcs.Count) process(es) running)"
                $hint = Get-ElmBlockHint
                if ($hint) { Write-Log "ERROR: $hint" }
            } elseif ($elmProcs.Count -gt 0) {
                Write-Log "ELM running but not responding on port 8057 - restarting it"
            } else {
                Write-Log "ELM not responding on port 8057 - starting"
            }

            Stop-ElmAll
            Start-Elm
            $elmLastLaunch = Get-Date
            $elmMissCount  = 0

            if ($elmFailCount -ge $ElmBackoffAfter) {
                $delay = [math]::Min($ElmMaxBackoff, 60 * [math]::Pow(2, $elmFailCount - $ElmBackoffAfter))
                $elmNextAttempt = (Get-Date).AddSeconds($delay)
                Write-Log "ERROR: ELM failed to start $elmFailCount times in a row - next attempt in $([int]$delay)s"
            }
        }
    }

    # --- Check server process ---
    $alive = Get-ServerProcess
    if (-not $alive) {
        Write-Log "Server process not found - restarting"
        $serverProc = Start-Server
        $consecutiveHealthFailures = 0
        Start-Sleep -Seconds 3  # give it a moment to bind the port
    }

    # --- Check tunnel process (skip entirely if cloudflared isn't installed) ---
    if (-not $SkipTunnel) {
        $tunnelAlive = Get-TunnelProcess
        if (-not $tunnelAlive) {
            Write-Log "Tunnel process not found - restarting"
            $tunnelProc = Start-Tunnel
        }
    }

    # --- HTTP health check (only if server process is running) ---
    $alive = Get-ServerProcess
    if ($alive) {
        if (Test-ServerHealth) {
            $consecutiveHealthFailures = 0
        } else {
            $consecutiveHealthFailures++
            Write-Log "Health check failed ($consecutiveHealthFailures/$maxHealthFailures)"
            if ($consecutiveHealthFailures -ge $maxHealthFailures) {
                Write-Log "Server unresponsive - killing and restarting"
                $alive | Stop-Process -Force -ErrorAction SilentlyContinue
                Start-Sleep -Seconds 2
                $serverProc = Start-Server
                $consecutiveHealthFailures = 0
                Start-Sleep -Seconds 3
            }
        }
    }

    Start-Sleep -Seconds $CheckInterval
}
