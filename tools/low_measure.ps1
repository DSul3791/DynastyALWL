# Low-settings measure on Lane A (Windows, PowerShell): a local server and three client plays held to chosen cores.
# Plays: m8 (the Measure this machine table, client on 4 cores with both threads), m4 (the table, 4 cores one thread each),
# r4 (the robot route at Low, 4 cores one thread each). The server runs on two other cores (a tester's server is remote).
# Run from the lane's own clone, with Dave's Godot and installed game closed:
#   powershell -ExecutionPolicy Bypass -File tools\low_measure.ps1 -Exe C:\DynastyLane\godot\godot_lane_a.exe
# -Plays m8 runs only that play. -ServerExtra adds server arguments, e.g. a grown town round the spawn for the GPU probe:
#   -ServerExtra "--dev-place=plan:inn@~45,~0,0;--dev-place=plan:town_hall@~0,~50,0" (";" between them; server_items.gd dev_place).
# A play that has not joined within -JoinLimit seconds, or runs past -PlayLimit, stops the WHOLE run at once. Every process
# this script started is closed on exit, also on an error or Ctrl+C. Logs: $Out\<play>.log, server.log, machine_run_<play>.txt.
# The server and clients get their own APPDATA, LOCALAPPDATA, TEMP and TMP under -UserHome (C:\DynastyLane\logs, R-TEAM-LANE-C-DRIVE):
# the default ones wrote a Robot_1 character and active.txt into Dave's real game folder (Lane A, 22 Dec 2026). -UserHome is kept
# between runs, so the shader cache is warm as for a returning player; delete it for a first-launch measure.

param(
	[Parameter(Mandatory = $true)][string]$Exe,
	[string]$Out = "C:\DynastyLane\lane_low",
	[int]$Port = 24710,
	[int]$JoinLimit = 240,
	[int]$PlayLimit = 900,
	[string[]]$Plays = @("m8", "m4", "r4"),
	[string[]]$ServerExtra = @(),
	[string]$UserHome = "C:\DynastyLane\logs\low_measure_user"
)

$ErrorActionPreference = "Stop"
# powershell -File passes "-Plays m8,m4" as one string: split it here.
$Plays = @($Plays | ForEach-Object { $_ -split "," } | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
# The server arguments are split on ";" (a --dev-place spec has commas of its own).
$ServerExtra = @($ServerExtra | ForEach-Object { $_ -split ";" } | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
$known = @("m8", "m4", "r4")

if (@($Plays | Where-Object { $known -notcontains $_ }).Count -gt 0 -or $Plays.Count -eq 0) {
	Write-Output "LOW MEASURE STOPPED: -Plays must be some of m8, m4, r4 (got: $($Plays -join ', '))"
	exit 1
}
$started = @()
$savedEnv = @($env:APPDATA, $env:LOCALAPPDATA, $env:TEMP, $env:TMP)

function Stop-Started {
	foreach ($p in $script:started) {
		if ($p -and -not $p.HasExited) {
			Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
		}
	}
}

try {
	$Out = [IO.Path]::GetFullPath($Out)
	$Exe = [IO.Path]::GetFullPath($Exe)

	# Fresh folders every run: an old cache or store would change what is measured.
	if ((Split-Path $Out -Leaf) -notmatch '^lane_[A-Za-z0-9_]+$') { throw "-Out must be a lane folder named lane_... (it is emptied first): $Out" }

	if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
	New-Item -ItemType Directory -Force "$Out\store", "$Out\cache" | Out-Null
	# Own user folders for every process started below (Start-Process passes this script's environment on).
	$UserHome = [IO.Path]::GetFullPath($UserHome)
	if (-not $UserHome.StartsWith("C:\DynastyLane\", [StringComparison]::OrdinalIgnoreCase)) { throw "-UserHome must be under C:\DynastyLane (R-TEAM-LANE-C-DRIVE): $UserHome" }
	New-Item -ItemType Directory -Force "$UserHome\Roaming", "$UserHome\Local", "$UserHome\Temp" | Out-Null
	$env:APPDATA = "$UserHome\Roaming"; $env:LOCALAPPDATA = "$UserHome\Local"; $env:TEMP = "$UserHome\Temp"; $env:TMP = "$UserHome\Temp"
	$cache = ($Out + "\cache") -replace "\\", "/"
	$store = ($Out + "\store") -replace "\\", "/"

	$srv = Start-Process $Exe -ArgumentList (@('--headless', '--path', '.', 'res://scenes/terrain_server/terrain_server.tscn', '--', "--port=$Port", "--store=$store", '--open-admin') + $ServerExtra) -RedirectStandardOutput "$Out\server.log" -RedirectStandardError "$Out\server_err.log" -PassThru
	$started += $srv
	$srv.ProcessorAffinity = 0xF00
	Start-Sleep 60

	if ($srv.HasExited) { throw "the server stopped while starting (see $Out\server_err.log)" }

	$playList = @(
		@{ Name = "m8"; Mask = 0x0FF; Args = @('--robot-plan=measure') },
		@{ Name = "m4"; Mask = 0x055; Args = @('--robot-plan=measure') },
		@{ Name = "r4"; Mask = 0x055; Args = @('--robot-plan=route', '--quality=0') }
	)

	foreach ($play in ($playList | Where-Object { $Plays -contains $_.Name })) {
		$n = $play.Name
		$log = "$Out\$n.log"
		$all = @('--path', '.', '--resolution', '1920x1080', 'res://scenes/terrain_client/terrain_client.tscn', '--', '--server=127.0.0.1', "--port=$Port", "--cache=$cache", '--robot=Robot_1', '--robot-admin', "--timeout=$PlayLimit") + $play.Args
		$c = Start-Process $Exe -ArgumentList $all -RedirectStandardOutput $log -RedirectStandardError "$Out\${n}_err.log" -PassThru
		$started += $c
		$c.ProcessorAffinity = $play.Mask
		$t0 = Get-Date
		$joined = $false

		$threadLog = "$Out\${n}_threads.txt"

		while (-not $c.HasExited) {
			Start-Sleep 5
			$age = ((Get-Date) - $t0).TotalSeconds

			# Every 5 s, from outside the client: each of its threads' state, wait reason and CPU time, and the log's size. A whole-client stall
			# (Lane A 26 Nov 2026, 98617e37: every thread silent 216 s, nothing in the Windows logs) then shows whether the threads were
			# suspended (WaitReason Suspended), all waiting (no CPU growing) or one busy (its CPU time growing, e.g. the main thread in the driver).
			try {
				$c.Refresh()
				$size = if (Test-Path $log) { (Get-Item $log).Length } else { 0 }
				$rows = @("{0:HH:mm:ss} cpu {1:F1} s, log {2} bytes, threads {3}" -f (Get-Date), $c.TotalProcessorTime.TotalSeconds, $size, $c.Threads.Count)

				foreach ($th in $c.Threads) {
					try { $rows += "  {0} {1} {2} cpu {3:F2} s" -f $th.Id, $th.ThreadState, $(if ($th.ThreadState -eq 'Wait') { $th.WaitReason } else { '-' }), $th.TotalProcessorTime.TotalSeconds } catch { }
				}

				Add-Content -LiteralPath $threadLog -Value $rows
			} catch { }

			if (-not $joined -and (Test-Path $log) -and (Select-String -Path $log -Pattern "step joined" -Quiet)) { $joined = $true }

			if (-not $joined -and $age -gt $JoinLimit) { throw "play $n did not join within $JoinLimit s (see $log)" }

			if ($age -gt $PlayLimit + 60) { throw "play $n ran past $PlayLimit s (see $log)" }
		}

		if (-not $joined) { throw "play $n ended without joining (see $log)" }

		$run = Join-Path $env:APPDATA "Godot\app_userdata\Dynasty a life well lived\machine_run.txt"

		if ($n -like "m*") {
			if (-not (Test-Path -LiteralPath $run) -or (Get-Item -LiteralPath $run).LastWriteTime -lt $t0) { throw "play $n ended without a new measure table (see $log)" }

			Copy-Item -LiteralPath $run "$Out\machine_run_$n.txt" -Force
			$gpuRun = Join-Path (Split-Path $run) "gpu_probe.txt"

			if ((Test-Path -LiteralPath $gpuRun) -and (Get-Item -LiteralPath $gpuRun).LastWriteTime -ge $t0) { Copy-Item -LiteralPath $gpuRun "$Out\gpu_probe_$n.txt" -Force }
		}

		Write-Output "play $n done ($([int]((Get-Date) - $t0).TotalSeconds) s)"
	}

	Write-Output "LOW MEASURE DONE: logs in $Out"
}
catch {
	Write-Output "LOW MEASURE STOPPED: $_"
	exit 1
}
finally {
	Stop-Started
	$env:APPDATA = $savedEnv[0]; $env:LOCALAPPDATA = $savedEnv[1]; $env:TEMP = $savedEnv[2]; $env:TMP = $savedEnv[3]
}
