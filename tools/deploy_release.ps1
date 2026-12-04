# Puts a Dynasty build out in one go: web page + tester site + new game server (Dave 4 Dec 2026: "one script that will do everything to deploy the website and the new server"; deploy/server/SERVER.md steps).
# Run on Dave's PC in PowerShell. No passwords or keys in this file; ssh/scp ask for your password 2 times (one copy, one run), and sudo on the server may ask once more.
#   powershell -ExecutionPolicy Bypass -File deploy_release.ps1 -Build 12104 -World Fresh -InstallerSha256 <hash> -ServerSha256 <hash>
# -World Fresh  : new world (old world deleted; prebuilt ground installed). -World Keep : world kept. No default: you must pick.
# -Ground (Fresh only; Dave 4 Dec 2026: "allow for pre-building the ground"):
#    Use      (default) copy and install the pack already in -GroundPack (the server refuses a pack not built for this build's tiles)
#    Prebuild build the pack first in C:\DynastyBuild from the release clone of this build (C:\DynastyBuild\release_<build>), then copy and
#             install it: about 25 minutes when only the plants changed (the ground part is kept), about an hour from nothing
#    Skip     no pack: the server makes the ground as players walk
# Stops with a plain message at the first failed step. Nothing is deleted on the server before every file has arrived and checked.
param(
	[Parameter(Mandatory = $true)][int]$Build,
	[Parameter(Mandatory = $true)][ValidateSet("Fresh", "Keep")][string]$World,
	[Parameter(Mandatory = $true)][string]$InstallerSha256,
	[Parameter(Mandatory = $true)][string]$ServerSha256,
	[string]$Server = "dave@192.168.0.108",
	[string]$Export = "C:\DynastyBuild\dynasty_export",
	[string]$GroundPack = "C:\DynastyBuild\ground_pack_3_4_p24",
	[ValidateSet("Use", "Prebuild", "Skip")][string]$Ground = "Use",
	[string]$Godot = ""   # for -Ground Prebuild: a Godot console exe; default: the first Godot*console*.exe under C:\DynastyLane\godot
)
$ErrorActionPreference = "Stop"
$World = if ($World -ieq "Fresh") { "Fresh" } else { "Keep" }   # the server side compares the exact word
function Step($text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan }
function Stop-Here($text) { Write-Host ""; Write-Host "STOPPED: $text" -ForegroundColor Red; Write-Host "Nothing after this step was done."; exit 1 }

$dir = Join-Path $Export "build-$Build"
$installer = Join-Path $dir "DynastySetup-$Build.exe"
$tar = Join-Path $dir "dynasty-server-build-$Build.tar"
$compose = Join-Path $dir "compose.yaml"
$site = Join-Path $dir "site"

Step "1. Checking the build files in $dir"
foreach ($f in $installer, $tar, $compose, $site) { if (-not (Test-Path -LiteralPath $f)) { Stop-Here "missing $f" } }
if (-not $GroundPack.StartsWith("C:\DynastyBuild\", [StringComparison]::OrdinalIgnoreCase)) { Stop-Here "the ground pack must live under C:\DynastyBuild" }
$withGround = ($World -eq "Fresh" -and $Ground -ne "Skip")
$h = (Get-FileHash -Algorithm SHA256 -LiteralPath $installer).Hash.ToLower()
if ($h -ne $InstallerSha256.ToLower()) { Stop-Here "installer hash is $h, expected $InstallerSha256" }
Write-Host "installer ok"
$h = (Get-FileHash -Algorithm SHA256 -LiteralPath $tar).Hash.ToLower()
if ($h -ne $ServerSha256.ToLower()) { Stop-Here "server file hash is $h, expected $ServerSha256" }
Write-Host "server file ok"

if ($withGround -and $Ground -eq "Prebuild") {
	Step "1b. Prebuilding the ground for build $Build in $GroundPack (about 25 minutes if only the plants changed, about an hour from nothing)"
	$clone = "C:\DynastyBuild\release_$Build"
	if (-not (Test-Path -LiteralPath (Join-Path $clone "project.godot"))) { Stop-Here "no release clone $clone (the pack must come from the same commit as the server)" }
	if (-not $Godot) { $Godot = (Get-ChildItem -LiteralPath "C:\DynastyLane\godot" -Recurse -Filter "Godot*console*.exe" -ErrorAction SilentlyContinue | Select-Object -First 1).FullName }
	if (-not $Godot -or -not (Test-Path -LiteralPath $Godot)) { Stop-Here "no Godot console exe found; pass -Godot <path>" }
	$out = $GroundPack -replace '\\', '/'
	& $Godot --headless --path $clone --script res://src/worldgen/tools/prebuild_ground.gd -- --tiles=3_4 "--out=$out"
	if ($LASTEXITCODE -ne 0) { Stop-Here "prebuild_ground failed (exit $LASTEXITCODE); run it again and it goes on where it stopped" }
}
if ($withGround -and -not (Test-Path -LiteralPath (Join-Path $GroundPack "generated_g1.sqlite"))) { Stop-Here "no prebuilt ground in $GroundPack (use -Ground Prebuild, or -Ground Skip)" }

# The server side, run there by bash (written with Unix line ends).
$remote = @'
#!/usr/bin/env bash
set -u
BUILD="$1"; WORLD="$2"; GROUND="$3"; PACK="${4:-ground_pack_3_4_p24}"; TARSUM="${5:-}"
IN=/home/dave/dynasty   # scp put the files here: site/, the tar, compose.yaml, ground_pack_3_4_p24/, this script
cd /home/dave/dynasty || { echo "STOPPED: no /home/dave/dynasty"; exit 1; }
fail() { echo; echo "STOPPED: $*"; echo "Nothing after this step was done."; exit 1; }
step() { echo; echo "== $*"; }

step "3. Checking that every file arrived (before anything is changed)"
[ -f "$IN/dynasty-server-build-$BUILD.tar" ] || fail "the server file did not arrive"
[ -f "$IN/compose.yaml" ] || fail "compose.yaml did not arrive"
if [ "$GROUND" = "yes" ]; then [ -f "$IN/$PACK/generated_g1.sqlite" ] || fail "the ground pack did not arrive"; fi
if [ -n "$TARSUM" ]; then echo "$TARSUM  $IN/dynasty-server-build-$BUILD.tar" | sha256sum -c --quiet - || fail "the server file arrived damaged (hash differs)"; fi
if [ "$GROUND" = "yes" ] && [ "$PACK" != "ground_pack" ]; then
  rm -rf /home/dave/dynasty/ground_pack && mv "$IN/$PACK" /home/dave/dynasty/ground_pack || fail "could not put the ground pack in place"
fi
echo "all files here"

step "3b. Web page (installer download)"
[ -f "$IN/site/latest.json" ] || fail "the site files did not arrive"
cp -r "$IN/site/." /data/game-web/site/ || fail "could not copy the site into /data/game-web/site"
grep -q "\"build\": *$BUILD" /data/game-web/site/latest.json || fail "latest.json does not say build $BUILD"
echo "web page ok"

step "4. Tester site (forms and contest; keeps your token and reports). sudo may ask for your password."
sudo mkdir -p /data/game-web/reports && cd /data/game-web/reports \
  && sudo curl -fsSLO https://raw.githubusercontent.com/DSul3791/DynastyALWL/main/deploy/testersite/service/install.sh \
  && sudo BRANCH=main bash install.sh || fail "tester site update"
cd /home/dave/dynasty

step "5. Stopping the game server and keeping your admin and server settings"
[ -f compose.yaml ] || fail "compose.yaml did not arrive"
docker compose -f compose.yaml down || fail "could not stop the server"
docker run --rm -v dynasty_dynasty-data:/data -v /home/dave/dynasty:/keep ubuntu sh -c 'cp /data/store/admin.json /data/store/server.json /keep/ 2>/dev/null; chmod a+r /keep/admin.json /keep/server.json 2>/dev/null; true' || fail "could not back up your admin and server settings"
ls -l admin.json server.json 2>/dev/null

if [ "$WORLD" = "Fresh" ]; then
  step "6. FRESH WORLD: about to DELETE the world (docker volume dynasty_dynasty-data). Ctrl+C in the next 15 s to stop."
  sleep 15
  if docker volume inspect dynasty_dynasty-data >/dev/null 2>&1; then
    docker volume rm dynasty_dynasty-data || fail "could not remove the old world"
  fi
else
  step "6. KEEP WORLD: the world stays"
fi

step "7. Loading the new server build $BUILD"
docker images dynasty-server --format '{{.Repository}}:{{.Tag}}' | xargs -r docker image rm
docker load -i "$IN/dynasty-server-build-$BUILD.tar" || fail "docker load"
rm -f "$IN/dynasty-server-build-$BUILD.tar"
docker images dynasty-server --format '{{.Tag}}' | grep -q "build-$BUILD" || fail "image dynasty-server:build-$BUILD not loaded"

if [ "$WORLD" = "Fresh" ] && [ "$GROUND" = "yes" ]; then
  step "8. Installing the prebuilt ground into the new world"
  docker compose -f compose.yaml run --rm --no-deps -v /home/dave/dynasty/ground_pack:/pack:ro --entrypoint godot dynasty-server \
    --headless --path /game --script res://src/worldgen/tools/install_ground.gd -- --pack=/pack --store=/data/store | tee /tmp/install_ground.log
  grep -q "install_ground: DONE" /tmp/install_ground.log || fail "install_ground did not end with DONE"
fi

step "9. Starting the server and putting your settings back"
docker compose -f compose.yaml up -d || fail "server start"
for i in $(seq 1 24); do docker exec dynasty-server test -d /data/store 2>/dev/null && break; sleep 5; done
if [ -f admin.json ]; then docker exec -i -u dynasty dynasty-server sh -c 'cat > /data/store/admin.json' < admin.json || fail "could not put admin.json back"; fi
if [ -f server.json ]; then docker exec -i -u dynasty dynasty-server sh -c 'cat > /data/store/server.json' < server.json || fail "could not put server.json back"; fi
docker restart dynasty-server >/dev/null || fail "server restart"

step "10. Waiting for the server to be healthy (up to 12 minutes; a fresh world makes its first ground)"
for i in $(seq 1 144); do
  s=$(docker inspect -f '{{.State.Health.Status}}' dynasty-server 2>/dev/null || echo none)
  [ "$s" = "healthy" ] && break
  sleep 5
done
docker ps --filter name=dynasty-server --format '{{.Names}}: {{.Image}} {{.Status}}'
[ "$(docker inspect -f '{{.Image}}' dynasty-server)" = "$(docker image inspect -f '{{.Id}}' dynasty-server:build-$BUILD)" ] || fail "the running server is not build $BUILD"
[ "$s" = "healthy" ] || fail "the server did not report healthy in 12 minutes (check again with: docker ps)"
rm -rf "$IN/site" "$IN/dynasty_deploy_remote.sh"
echo; echo "DONE: build $BUILD is live ($WORLD world)."
'@
$remoteFile = Join-Path $env:TEMP "dynasty_deploy_remote.sh"
[IO.File]::WriteAllText($remoteFile, ($remote -replace "`r`n", "`n"))

Step "2. Copying everything to the server in one go (asks for your password once$(if ($withGround) { '; the ground is about 9 GB' }))"
$sources = @($site, $tar, $compose, $remoteFile)
if ($withGround) { $sources += $GroundPack }
& scp -r @sources "$($Server):/home/dave/dynasty/"
if ($LASTEXITCODE -ne 0) { Stop-Here "copying to the server failed" }

Step "Running the server steps (asks for your password once; sudo may ask once more)"
& ssh -t $Server "bash /home/dave/dynasty/dynasty_deploy_remote.sh $Build $World $(if ($withGround) { 'yes' } else { 'no' }) $(Split-Path $GroundPack -Leaf) $($ServerSha256.ToLower())"
if ($LASTEXITCODE -ne 0) { Stop-Here "a server step failed (see the message above)" }
Write-Host ""
Write-Host "All done. Install $installer yourself and join Hannibal's House. Testers must install build $Build." -ForegroundColor Green
