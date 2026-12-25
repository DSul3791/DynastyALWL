# Puts a Dynasty build out in one go: web page + tester site + new game server (Dave 4 Dec 2026: "one script that will do everything to
# deploy the website and the new server"; the steps of deploy/server/SERVER.md). Run on Dave's PC in Windows PowerShell.
# No passwords or keys in this file. ssh/scp ask for your password: -DryRun once; a real run three times (two copies, one run), and
# sudo on the server may ask once more.
#   1. powershell -ExecutionPolicy Bypass -File deploy_release.ps1 -Build 12104 -World Fresh -InstallerSha256 <hash> -ServerSha256 <hash> -DryRun
#   2. the same without -DryRun
# -World Fresh : new world (old world deleted, prebuilt ground installed). -World Keep : world kept. No default: you must pick.
# -Ground (Fresh only; Dave 4 Dec 2026: "allow for pre-building the ground"):
#    Use      (default) copy and install the pack already in -GroundPack (install_ground refuses a pack not built for this build's tiles)
#    Prebuild build the pack first in C:\DynastyBuild from the release clone of this build (C:\DynastyBuild\release_<build>), then copy and
#             install it: about 25 minutes when only the plants changed (the ground part is kept), about an hour from nothing. Refused
#             while any Godot runs from C:\DynastyLane (the test lane) or from the release clone.
#    Skip     no pack: the server makes the ground as players walk
# -World Keep -DryRun also reads the world near Edda and Hob's camp (keep-world risk R1, 22 Dec 2026): the camp's ground is camp.json "area" in the
#    release clone (-Release, default C:\DynastyBuild\release_<build>); a player's piece inside it stops the dry run, so the box's real run never starts.
# -DryRun : only the harmless checks (files, hashes, server reachable, disk space, current server state) and the plan; changes nothing.
# Order on the server: every file arrives and is checked, the new image is loaded and verified, and only then is the old server
# stopped and (Fresh) the world deleted. It stops with a plain message at the first failed step.
param(
	[Parameter(Mandatory = $true)][int]$Build,
	[Parameter(Mandatory = $true)][ValidateSet("Fresh", "Keep")][string]$World,
	[Parameter(Mandatory = $true)][string]$InstallerSha256,
	[Parameter(Mandatory = $true)][string]$ServerSha256,
	[switch]$DryRun,
	[string]$Server = "dave@192.168.0.108",
	[string]$Export = "C:\DynastyBuild\dynasty_export",
	[string]$GroundPack = "C:\DynastyBuild\ground_pack_3_4_p24",
	[ValidateSet("Use", "Prebuild", "Skip")][string]$Ground = "Use",
	[string]$Release = "",   # -World Keep: the release clone of this build (its data\npcs\camp.json gives the camp's ground); default C:\DynastyBuild\release_<build>
	[string]$Godot = ""   # for -Ground Prebuild: a Godot console exe; default: the first Godot*console*.exe under C:\DynastyLane\godot
)
$ErrorActionPreference = "Stop"
$World = if ($World -ieq "Fresh") { "Fresh" } else { "Keep" }   # the server side compares the exact word
$Ground = (Get-Culture).TextInfo.ToTitleCase($Ground.ToLower())
function Step($text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan }
function Stop-Here($text) { Write-Host ""; Write-Host "STOPPED: $text" -ForegroundColor Red; Write-Host "Nothing after this step was done."; exit 1 }

$dir = Join-Path $Export "build-$Build"
$installer = Join-Path $dir "DynastySetup-$Build.exe"
$tar = Join-Path $dir "dynasty-server-build-$Build.tar"
$compose = Join-Path $dir "compose.yaml"
$site = Join-Path $dir "site"
$withGround = ($World -eq "Fresh" -and $Ground -ne "Skip")
$packName = Split-Path $GroundPack -Leaf
$incoming = "dynasty_incoming_$Build"   # the server folder /home/dave/dynasty/<this> that holds everything until it is checked

Step "1. Checking the build files in $dir"
foreach ($f in $installer, $tar, $compose, (Join-Path $site "latest.json")) { if (-not (Test-Path -LiteralPath $f)) { Stop-Here "missing $f" } }
if (-not $GroundPack.StartsWith("C:\DynastyBuild\", [StringComparison]::OrdinalIgnoreCase)) { Stop-Here "the ground pack must live under C:\DynastyBuild" }
if ($packName -notmatch '^[A-Za-z0-9_.-]+$') { Stop-Here "the ground pack folder name may only use letters, digits, _ . -" }
if ($InstallerSha256 -notmatch '^[0-9a-fA-F]{64}$' -or $ServerSha256 -notmatch '^[0-9a-fA-F]{64}$') { Stop-Here "a hash is not 64 hex characters" }
$h = (Get-FileHash -Algorithm SHA256 -LiteralPath $installer).Hash.ToLower()
if ($h -ne $InstallerSha256.ToLower()) { Stop-Here "installer hash is $h, expected $InstallerSha256" }
Write-Host "installer hash ok"
$h = (Get-FileHash -Algorithm SHA256 -LiteralPath $tar).Hash.ToLower()
if ($h -ne $ServerSha256.ToLower()) { Stop-Here "server file hash is $h, expected $ServerSha256" }
Write-Host "server file hash ok"

# The camp's ground in this build (camp.json "area" circles [x, z, radius m]) and the world_items area files (AREA_M 128 m squares,
# src/stream/server_items.gd) that cover it. Kept world only: a fresh world has no player builds.
$campCircles = @()
$campFiles = @()
if ($World -eq "Keep" -and $DryRun) {   # the dry run checks; the box runs the real run only after it passes
	if (-not $Release) { $Release = "C:\DynastyBuild\release_$Build" }
	$campJson = Join-Path $Release "data\npcs\camp.json"
	if (-not (Test-Path -LiteralPath $campJson)) { Stop-Here "no $campJson (the camp check reads the camp's ground from the release clone; pass -Release <clone>)" }
	$camp = Get-Content -Raw -LiteralPath $campJson | ConvertFrom-Json
	if ($camp.area -and $camp.area.circles) { $campCircles = @($camp.area.circles | ForEach-Object { , @([double]$_[0], [double]$_[1], [double]$_[2]) }) }
	if ($campCircles.Count -eq 0) { Stop-Here "$campJson has no area circles: the camp check cannot run" }
	foreach ($c in $campCircles) {
		for ($ax = [math]::Floor(($c[0] - $c[2]) / 128.0); $ax -le [math]::Floor(($c[0] + $c[2]) / 128.0); $ax++) {
			for ($az = [math]::Floor(($c[1] - $c[2]) / 128.0); $az -le [math]::Floor(($c[1] + $c[2]) / 128.0); $az++) {
				$name = "{0}_{1}" -f [int]$ax, [int]$az
				if ($campFiles -notcontains $name) { $campFiles += $name }
			}
		}
	}
	Write-Host "camp ground: $($campCircles.Count) circle(s) from $campJson, world areas $($campFiles -join ' ')"
}

# The player pieces (structure rows: [9] is the kind, [11] the owner) of the area files the dry run read, that stand inside a camp circle.
# A carcass or a dead player's remains is not a build (they are taken away), so it never stops the deploy.
function Find-CampPieces($lines) {
	Add-Type -AssemblyName System.Web.Extensions
	$json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
	$json.MaxJsonLength = [int]::MaxValue
	$json.RecursionLimit = 1000
	$hits = @()
	for ($i = 0; $i -lt $lines.Count; $i++) {
		if (-not ([string]$lines[$i]).StartsWith("CAMP_AREA=") -or $i + 1 -ge $lines.Count) { continue }
		$text = ([string]$lines[$i + 1]).Trim()
		if (-not $text.StartsWith("{")) { continue }   # no file: nothing was ever saved in that area
		$area = $json.DeserializeObject($text)
		$rows = @($area["items"])
		for ($r = 0; $r -lt $rows.Count; $r++) {
			$row = @($rows[$r])
			if ($row.Count -lt 12 -or -not ($row[9] -is [string]) -or $row[9] -eq "" -or $row[9] -eq "carcass" -or $row[9] -eq "remains") { continue }
			$x = [double]$row[2]; $z = [double]$row[4]
			foreach ($c in $campCircles) {
				if ([math]::Sqrt(($x - $c[0]) * ($x - $c[0]) + ($z - $c[1]) * ($z - $c[1])) -le $c[2]) {
					$hits += ("{0} of {1} at x {2:N0} z {3:N0}" -f $row[9], $row[11], $x, $z)
					break
				}
			}
		}
	}
	return , $hits
}

if ($withGround -and $Ground -eq "Prebuild") {
	$clone = "C:\DynastyBuild\release_$Build"
	if (-not (Test-Path -LiteralPath (Join-Path $clone "project.godot"))) { Stop-Here "no release clone $clone (the pack must come from the same commit as the server)" }
	$busy = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $p = $null; try { $p = $_.Path } catch {}; $p -and ($p -like "C:\DynastyLane\*" -or $p -like "$clone\*") })
	if ($busy.Count -gt 0) { Stop-Here "a test-lane Godot is running ($($busy[0].Path)); wait until the lane is idle, or use -Ground Use" }
	if (-not $Godot) { $Godot = (Get-ChildItem -LiteralPath "C:\DynastyLane\godot" -Recurse -Filter "Godot*console*.exe" -ErrorAction SilentlyContinue | Select-Object -First 1).FullName }
	if (-not $Godot -or -not (Test-Path -LiteralPath $Godot)) { Stop-Here "no Godot console exe found; pass -Godot <path>" }
	$out = $GroundPack -replace '\\', '/'
	if ($DryRun) {
		Write-Host "would run: $Godot --headless --path $clone --script res://src/worldgen/tools/prebuild_ground.gd -- --tiles=3_4 --out=$out"
	} else {
		Step "1b. Prebuilding the ground for build $Build in $GroundPack (about 25 minutes if only the plants changed, about an hour from nothing)"
		& $Godot --headless --path $clone --script res://src/worldgen/tools/prebuild_ground.gd -- --tiles=3_4 "--out=$out"
		if ($LASTEXITCODE -ne 0) { Stop-Here "prebuild_ground failed (exit $LASTEXITCODE); run it again and it goes on where it stopped" }
	}
}
if ($withGround -and -not $DryRun -and -not (Test-Path -LiteralPath (Join-Path $GroundPack "generated_g1.sqlite"))) { Stop-Here "no prebuilt ground in $GroundPack (Lane A builds it first: docs/DEPLOY_CHECKLIST.md A4; or -Ground Skip)" }
if ($withGround -and $Ground -eq "Use" -and -not (Test-Path -LiteralPath (Join-Path $GroundPack "generated_g1.sqlite"))) { Stop-Here "no prebuilt ground in $GroundPack (Lane A builds it first: docs/DEPLOY_CHECKLIST.md A4; or -Ground Skip)" }

# Bytes the copy needs on the server, plus room for docker load (about the tar again).
$needGB = [math]::Ceiling(((Get-ChildItem -LiteralPath $site -Recurse -File | Measure-Object Length -Sum).Sum + 2 * (Get-Item -LiteralPath $tar).Length) / 1GB)
if ($withGround -and (Test-Path -LiteralPath $GroundPack)) { $needGB += [math]::Ceiling((Get-ChildItem -LiteralPath $GroundPack -Recurse -File | Measure-Object Length -Sum).Sum / 1GB) }
$needGB += 2

if ($DryRun) {
	Step "2. DRY RUN: checking the server (asks for your password once). Nothing is changed."
	$check = "echo FREE_GB=`$(df --output=avail -BG /home/dave/dynasty | tail -1 | tr -dc 0-9); docker ps -a --filter name=dynasty-server --format 'server: {{.Names}} {{.Image}} {{.Status}}'; docker volume ls -q --filter name=dynasty_dynasty-data | sed 's/^/world volume: /'; docker images dynasty-server --format 'image: {{.Repository}}:{{.Tag}}'; ls /home/dave/dynasty/compose.yaml /data/game-web/site/latest.json; command -v sha256sum >/dev/null && echo sha256sum ok"
	if ($World -eq "Keep") {   # the camp check: the world's area files round the camp, read from the running server (read only), after the checks above. No double quotes: Windows PowerShell 5.1 mangles them in a native argument
		$check += '; rc=$?; if docker exec dynasty-server test -d /data/store/world_items; then echo CAMP_STORE_OK; for f in ' + ($campFiles -join ' ') + '; do echo CAMP_AREA=$f; if docker exec dynasty-server test -f /data/store/world_items/$f.json; then docker exec dynasty-server cat /data/store/world_items/$f.json || { echo; echo CAMP_READ_FAIL; }; fi; echo; done; fi; exit $rc'
	}
	$answer = @(& ssh $Server $check)
	if ($LASTEXITCODE -ne 0) { $answer | Where-Object { -not ([string]$_).StartsWith("{") }; Stop-Here "the server check failed (unreachable, or a file above is missing)" }
	$cut = -1
	for ($i = 0; $i -lt $answer.Count; $i++) { if (([string]$answer[$i]).StartsWith("CAMP_")) { $cut = $i; break } }
	$answer | Select-Object -First $(if ($cut -ge 0) { $cut } else { $answer.Count }) | ForEach-Object { Write-Host "  $_" }
	if ($World -eq "Keep") {
		if ($answer -contains "CAMP_READ_FAIL") { Stop-Here "an area file of the kept world near the camp could not be read: the camp check cannot run" }
		if ($answer -notcontains "CAMP_STORE_OK") { Stop-Here "could not read the kept world (/data/store/world_items in the running dynasty-server) for the camp check" }
		$campHits = Find-CampPieces $answer
		if ($campHits.Count -gt 0) {
			$campHits | Select-Object -First 20 | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
			Stop-Here "$($campHits.Count) player piece(s) stand on the ground of Edda and Hob's camp in this build (camp.json area). The camp would stand on a player's build. Tell Claude; the camp must move first."
		}
		Write-Host "camp ground clear: no player piece inside the camp's $($campCircles.Count) circle(s)"
	}
	$free = [int](($answer | Where-Object { $_ -like "FREE_GB=*" }) -replace '\D', '')
	if ($free -lt $needGB) { Stop-Here "the server has $free GB free in /home/dave/dynasty; this needs about $needGB GB" }
	Write-Host "disk space ok ($free GB free, about $needGB GB needed)"
	Step "The real run would do, in this order:"
	Write-Host "  scp -r <a small folder with compose.yaml and the server script> $site $tar$(if ($withGround) { " $GroundPack" }) to $($Server):/home/dave/dynasty/$incoming/"
	Write-Host "  on the server: check every file and the server file's hash; check disk space"
	Write-Host "  load the new image dynasty-server:build-$Build and check it (the running server is not touched yet)"
	Write-Host "  copy the web page into /data/game-web/site; update the tester site (sudo)"
	Write-Host "  back up admin.json and server.json from the running server (stops, server untouched, if that fails)"
	if ($World -eq "Fresh") { Write-Host "  15 s warning (Ctrl+C is safe here), then stop the server and DELETE the world: docker volume dynasty_dynasty-data" -ForegroundColor Yellow } else { Write-Host "  stop the server; keep the world" }
	if ($withGround) { Write-Host "  install the ground pack $packName into the new world" }
	Write-Host "  put the new compose.yaml in place, start the server, put the settings back, wait until healthy on build $Build"
	Write-Host "  remove older dynasty-server images (only after the new one is healthy); the old build stays as dynasty-server:previous until then"
	Write-Host "  (the steps from the stop on run on the server by themselves: a dropped window does not leave them half done)"
	Write-Host ""
	Write-Host "DRY RUN OK. Run the same command without -DryRun to do it." -ForegroundColor Green
	exit 0
}

# The server side, run there by bash (written with Unix line ends). Arguments: build, world, ground yes/no, pack folder name, tar hash.
$remote = @'
#!/usr/bin/env bash
# Part 1 (checks, new image, web pages, settings backup) runs in the ssh window; part 2 (stop, world, start) runs detached from it
# (setsid nohup), so Ctrl+C or a dropped connection during part 2 cannot leave the server half done; the window follows its log.
set -u
SELF="$(readlink -f "$0")"
BUILD="$1"; WORLD="$2"; GROUND="$3"; PACK="$4"; TARSUM="$5"; PART="${6:-one}"
HOME_DIR=/home/dave/dynasty
IN="$HOME_DIR/dynasty_incoming_$BUILD"
TAR="$IN/dynasty-server-build-$BUILD.tar"
cd "$HOME_DIR" || { echo "STOPPED: no $HOME_DIR"; exit 1; }
fail() { echo; echo "STOPPED: $*"; echo "Nothing after this step was done. The game server was not stopped."; exit 1; }
down_fail() {
  echo; echo "STOPPED: $*"
  echo "The game server is stopped. To start the build that ran before (on whatever world the volume now holds):"
  echo "  cd $HOME_DIR && DYNASTY_TAG=previous docker compose -f compose.yaml up -d"
  echo "Or fix the cause and run the script again (a pack problem: run it with -Ground Skip)."
  echo fail > "$IN/part2.result"; exit 1
}
step() { echo; echo "== $*"; }

if [ "$PART" = "two" ]; then
  step "8. Stopping the game server"
  docker compose -f compose.yaml down || down_fail "could not stop the server"
  if [ "$WORLD" = "Fresh" ]; then
    step "9. FRESH WORLD: deleting the world (docker volume dynasty_dynasty-data)"
    if docker volume inspect dynasty_dynasty-data >/dev/null 2>&1; then
      docker volume rm dynasty_dynasty-data || down_fail "could not remove the old world"
    fi
  else
    step "9. KEEP WORLD: the world stays"
  fi
  cp "$IN/stage/compose.yaml" compose.yaml || down_fail "could not put the new compose.yaml in place"
  if [ "$GROUND" = "yes" ]; then
    step "10. Installing the prebuilt ground into the new world"
    docker compose -f compose.yaml run -T --rm --no-deps -v "$IN/$PACK":/pack:ro --entrypoint godot dynasty-server \
      --headless --path /game --script res://src/worldgen/tools/install_ground.gd -- --pack=/pack --store=/data/store > "$IN/install_ground.log" 2>&1
    tail -n 20 "$IN/install_ground.log"
    grep -q "install_ground: DONE" "$IN/install_ground.log" || down_fail "install_ground did not end with DONE"
  fi
  step "11. Starting the server and putting your settings back"
  docker compose -f compose.yaml up -d || down_fail "server start"
  for i in $(seq 1 24); do docker exec dynasty-server test -d /data/store 2>/dev/null && break; sleep 5; done
  # As root, then owned by dynasty: a kept world can hold a root-owned admin.json that user dynasty cannot write (15950 deploy).
  for f in admin.json server.json; do
    if [ -s "$IN/keep/$f" ]; then docker exec -i -u 0 dynasty-server sh -c "cat > /data/store/$f && chown dynasty:dynasty /data/store/$f" < "$IN/keep/$f" || { echo "could not put $f back"; echo fail > "$IN/part2.result"; exit 1; }; fi
  done
  docker restart dynasty-server >/dev/null || down_fail "server restart"
  step "12. Waiting for the server to be healthy (up to 12 minutes; a fresh world makes its first ground)"
  s=none
  for i in $(seq 1 144); do
    s=$(docker inspect -f '{{.State.Health.Status}}' dynasty-server 2>/dev/null || echo none)
    [ "$s" = "healthy" ] && break
    sleep 5
  done
  docker ps --filter name=dynasty-server --format '{{.Names}}: {{.Image}} {{.Status}}'
  if [ "$s" != "healthy" ]; then echo "The server did not report healthy in 12 minutes (it is running; check again with: docker ps)"; echo fail > "$IN/part2.result"; exit 1; fi
  step "13. Tidying up: older server images"
  docker images dynasty-server --format '{{.Repository}}:{{.Tag}}' | grep -v -e ":build-$BUILD\$" -e ':latest$' | xargs -r docker image rm || true
  echo ok > "$IN/part2.result"
  exit 0
fi

step "3. Checking that every file arrived (nothing is changed before this passes)"
[ -f "$TAR" ] || fail "the server file did not arrive"
[ -f "$IN/stage/compose.yaml" ] || fail "compose.yaml did not arrive"
[ -f "$IN/site/latest.json" ] || fail "the site files did not arrive"
grep -q "\"build\": *$BUILD[,}]" "$IN/site/latest.json" || fail "the site's latest.json is not build $BUILD"
if [ "$GROUND" = "yes" ]; then [ -f "$IN/$PACK/generated_g1.sqlite" ] || fail "the ground pack did not arrive"; fi
echo "$TARSUM  $TAR" | sha256sum -c --quiet - || fail "the server file arrived damaged (hash differs)"
FREE=$(df --output=avail -BG "$HOME_DIR" | tail -1 | tr -dc 0-9)
[ "${FREE:-0}" -ge 3 ] || fail "only ${FREE:-0} GB free on the server; docker load needs about 3 GB"
echo "all files here, server file hash ok"

step "4. Loading the new server build $BUILD (the running server is not touched)"
OLDID=$(docker inspect -f '{{.Image}}' dynasty-server 2>/dev/null || true)
if [ -n "$OLDID" ]; then docker tag "$OLDID" dynasty-server:previous || fail "could not keep the running build as dynasty-server:previous"; fi
docker load -i "$TAR" || fail "docker load"
docker image inspect "dynasty-server:build-$BUILD" >/dev/null 2>&1 || fail "image dynasty-server:build-$BUILD is not there after loading"
[ "$(docker image inspect -f '{{.Id}}' dynasty-server:latest)" = "$(docker image inspect -f '{{.Id}}' dynasty-server:build-$BUILD)" ] || fail "dynasty-server:latest is not build $BUILD after loading"
rm -f "$TAR"
echo "image ok (the running build is kept as dynasty-server:previous until the end)"

step "5. Web page (installer download)"
cp -r "$IN/site/." /data/game-web/site/ || fail "could not copy the site into /data/game-web/site"
echo "web page ok"

step "6. Tester site (forms and contest; keeps your token and reports). sudo may ask for your password."
( sudo mkdir -p /data/game-web/reports && cd /data/game-web/reports \
  && sudo curl -fsSLO https://raw.githubusercontent.com/DSul3791/DynastyALWL/main/deploy/testersite/service/install.sh \
  && sudo BRANCH=main bash install.sh ) || fail "tester site update"

step "7. Backing up your admin and server settings (the server is still running)"
rm -rf "$IN/keep" && mkdir -p "$IN/keep" || fail "could not make the backup folder"
if docker ps --format '{{.Names}}' | grep -qx dynasty-server; then
  for f in admin.json server.json; do
    if docker exec dynasty-server test -f "/data/store/$f"; then
      docker exec dynasty-server cat "/data/store/$f" > "$IN/keep/$f" && [ -s "$IN/keep/$f" ] || fail "could not back up $f"
    else
      echo "no $f in the live world (nothing to keep)"
    fi
  done
elif docker volume inspect dynasty_dynasty-data >/dev/null 2>&1; then
  docker run --rm -v dynasty_dynasty-data:/data -v "$IN/keep":/keep ubuntu sh -c 'set -e; for f in admin.json server.json; do if [ -f /data/store/$f ]; then cp /data/store/$f /keep/; chmod a+r /keep/$f; fi; done' || fail "could not back up the settings from the stopped world"
fi
ls -l "$IN/keep"
cp "$IN"/keep/*.json "$HOME_DIR"/ 2>/dev/null || true   # a second copy beside compose.yaml, as the manual steps keep it

if [ "$WORLD" = "Fresh" ]; then
  step "FRESH WORLD: the next part STOPS the server and DELETES the world (docker volume dynasty_dynasty-data). Ctrl+C in the next 15 s to stop; nothing has been stopped yet."
  sleep 15
fi

step "From here the server steps run on their own; closing this window does not stop them (log: $IN/part2.log)"
rm -f "$IN/part2.result"
: > "$IN/part2.log" || fail "could not make $IN/part2.log"   # made here, before the launch: the background child opens it a moment later, and a
# tail started first found no file and quit (4 Dec 2026, build 12155: the window showed nothing of part two while it ran)
setsid nohup bash "$SELF" "$BUILD" "$WORLD" "$GROUND" "$PACK" "$TARSUM" two >> "$IN/part2.log" 2>&1 < /dev/null &
tail -n +1 -F "$IN/part2.log" 2>/dev/null &   # follows until part two's result appears (setsid may fork, so its pid is not waited on)
TAILPID=$!
for i in $(seq 1 720); do [ -f "$IN/part2.result" ] && break; sleep 5; done
sleep 1; kill "$TAILPID" 2>/dev/null
[ -f "$IN/part2.result" ] || { echo; echo "Part two is still running after 60 minutes; closing this window does not stop it. Check it with:"; echo "  tail -n 30 $IN/part2.log; cat $IN/part2.result"; exit 1; }
if [ "$(cat "$IN/part2.result" 2>/dev/null)" = "ok" ]; then
  rm -rf "$IN"
  echo; echo "DONE: build $BUILD is live ($WORLD world)."
  exit 0
fi
echo; echo "STOPPED: see the lines above. The log stays in $IN/part2.log."
exit 1
'@
$stage = Join-Path $env:TEMP "dynasty_stage_$Build"
if (Test-Path -LiteralPath $stage) { Remove-Item -Recurse -Force -LiteralPath $stage }
New-Item -ItemType Directory -Path (Join-Path $stage "stage") | Out-Null
Copy-Item -LiteralPath $compose -Destination (Join-Path $stage "stage\compose.yaml")
[IO.File]::WriteAllText((Join-Path $stage "stage\deploy_remote.sh"), ($remote -replace "`r`n", "`n"))
$top = Join-Path $env:TEMP $incoming
if (Test-Path -LiteralPath $top) { Remove-Item -Recurse -Force -LiteralPath $top }
Rename-Item -LiteralPath $stage -NewName $incoming

Step "2. Copying everything to the server (asks for your password twice$(if ($withGround) { '; the ground is about 9 GB' }))"
# One scp: the small local folder becomes /home/dave/dynasty/<incoming>; the big files go into it after it (scp copies sources in order).
& scp -r $top "$($Server):/home/dave/dynasty/"
if ($LASTEXITCODE -ne 0) { Stop-Here "copying to the server failed (nothing on the server was changed)" }
$sources = @($site, $tar)
if ($withGround) { $sources += $GroundPack }
& scp -r @sources "$($Server):/home/dave/dynasty/$incoming/"
if ($LASTEXITCODE -ne 0) { Stop-Here "copying to the server failed (nothing on the server was changed)" }

Step "3. Running the server steps (asks for your password once; sudo may ask once more)"
& ssh -t $Server "bash /home/dave/dynasty/$incoming/stage/deploy_remote.sh $Build $World $(if ($withGround) { 'yes' } else { 'no' }) $packName $($ServerSha256.ToLower())"
if ($LASTEXITCODE -ne 0) { Stop-Here "a server step failed (see the message above)" }
Remove-Item -Recurse -Force -LiteralPath $top
Write-Host ""
Write-Host "All done. Install $installer yourself and join Hannibal's House. Testers must install build $Build." -ForegroundColor Green
