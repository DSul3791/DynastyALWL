# The download site for Dave's own web server (23 Nov 2026): Caddy in Docker on dell-gameserver-01, site root /data/game-web/site/ on that
# host, HTTPS and a login for the four test players already set up there (this script never touches its Caddyfile, compose file or login).
# Runs on Dave's PC in PowerShell after tools\make_release.ps1 (the build folder must hold DynastySetup-<N>.exe):
#   powershell -ExecutionPolicy Bypass -File tools\make_testplayers_site.ps1 -Out ..\dynasty_export\build-<N>
# Writes <Out>\site\, laid out exactly like /data/game-web/site/ on the server (Dave 23 Nov: players land on the page as soon as they log in):
#   index.html, bug.html, idea.html, css\, js\   the testers' own site (deploy/testersite/site/, #1609): the front page (Download latest,
#                                     Submit a bug, Suggest an idea, the high scores), the bug and idea forms, their look and script
#   download\index.html               the download page with the install, join and report steps, /download/ (look: css\dynasty.css)
#   images\hero.jpg, fonts\           the picture, and the menu fonts with their SIL OFL licence
#   downloads\Dynasty-build-<N>.zip   the installer, zipped, https://hannibalshouse.duckdns.org/downloads/Dynasty-build-<N>.zip
#   downloads\Dynasty_models-<N>.pck  the 3D models; the game downloads it beside itself (scenes/update/update.gd)
#   latest.json                       {"build", "zip", "size_mb", "sha256", "models", "models_sha256", "date"} for the game and the bug and idea pages
#   files.sha256                      every other file's SHA-256 with its path, for the check on the server (sha256sum -c)
# Copy it up with the scp line it prints (deploy/testplayers/SERVER.md, which also has the two Caddyfile lines for the login name). Nothing is uploaded from here and no password is written anywhere.
# -Repo is the checkout whose deploy\testplayers, deploy\testersite\site and assets\ui\fonts are used; by default the one this script sits in.
# -PagesFrom takes download.html and hero.jpg from another folder, such as a copy of deploy\testplayers; the testers' site is then taken from
# ..\testersite\site beside it (a copy of deploy\ holding both).
param(
	[Parameter(Mandatory = $true)][string]$Out,
	[string]$Repo = "",
	[string]$PagesFrom = ""
)
$ErrorActionPreference = "Stop"
if (-not $Repo) { $Repo = Join-Path $PSScriptRoot ".." }
$Repo = (Resolve-Path -LiteralPath $Repo).ProviderPath.TrimEnd('\')
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath.TrimEnd('\')
$build = (Split-Path $Out -Leaf) -replace '^build-', ''
if ($build -notmatch '^\d+$') { throw "make_testplayers_site: $Out is not a build-<N> folder" }
$setup = Join-Path $Out "DynastySetup-$build.exe"
if (-not (Test-Path -LiteralPath $setup)) { throw "make_testplayers_site: no $setup; run tools\make_release.ps1 first" }
$pages = (Resolve-Path -LiteralPath $(if ($PagesFrom) { $PagesFrom } else { Join-Path $Repo "deploy\testplayers" })).ProviderPath.TrimEnd('\')
foreach ($f in "download.html", "hero.jpg") {
	if (-not (Test-Path -LiteralPath (Join-Path $pages $f))) { throw "make_testplayers_site: no $f in $pages (use -Repo or -PagesFrom with a folder that has it)" }
}
$tester = Join-Path (Split-Path $pages -Parent) "testersite\site"
foreach ($f in "index.html", "css\dynasty.css") {
	if (-not (Test-Path -LiteralPath (Join-Path $tester $f))) { throw "make_testplayers_site: no $f in $tester (the testers' site, deploy\testersite\site)" }
}

$site = Join-Path $Out "site"
if (Test-Path -LiteralPath $site) { Remove-Item -LiteralPath $site -Recurse -Force }
$downloads = Join-Path $site "downloads"
foreach ($d in "images", "fonts", "downloads") { New-Item -ItemType Directory -Force -Path (Join-Path $site $d) | Out-Null }

# The zip: the one an older make_release made (testplayers\, before this script; tonight's builds from the frozen dev still do), or made here.
$zipName = "Dynasty-build-$build.zip"
$zip = Join-Path $downloads $zipName
$made = Join-Path $Out "testplayers\$zipName"
if (Test-Path -LiteralPath $made) {
	Write-Host "== zip: copying $made"
	Copy-Item -LiteralPath $made -Destination $zip
}
else {
	Write-Host "== zip: $zip"
	# .NET's ZipFile streams the file and writes Zip64 when needed, so any size works (Compress-Archive in Windows PowerShell 5.1 stops at 2 GB;
	# Dave 7 Dec 2026: "yes lift the limit"). Built into Windows, nothing installed. The installer is already compressed, so Fastest.
	Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
	if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip }
	$archive = [IO.Compression.ZipFile]::Open($zip, [IO.Compression.ZipArchiveMode]::Create)
	try { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $setup, (Split-Path -Leaf $setup), [IO.Compression.CompressionLevel]::Fastest) }
	finally { $archive.Dispose() }
}
$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
# The models pack (Dave 15 Dec 2026): the game downloads it beside itself (scenes/update/update.gd); players never unzip it.
$modelsName = "Dynasty_models-$build.pck"
$models = Join-Path $Out "Dynasty_models.pck"
if (-not (Test-Path -LiteralPath $models)) { throw "make_testplayers_site: no $models; run tools\make_release.ps1 first" }
Copy-Item -LiteralPath $models -Destination (Join-Path $downloads $modelsName)
$modelsHash = (Get-FileHash -LiteralPath $models -Algorithm SHA256).Hash.ToLowerInvariant()
$sizeMb = [int][Math]::Round((Get-Item -LiteralPath $zip).Length / 1MB)
$date = (Get-Date).ToString("d MMMM yyyy", [Globalization.CultureInfo]::InvariantCulture)

function Fill([string]$html) {
	$html = $html.Replace("{{BUILD}}", "$build").Replace("{{ZIP}}", $zipName).Replace("{{SHA256}}", $hash).Replace("{{SIZE_MB}}", "$sizeMb").Replace("{{DATE}}", $date)
	if ($html.Contains("{{")) { throw "make_testplayers_site: a page still has a {{...}} field the script does not fill" }
	return $html
}

# The testers' own site (deploy/testersite/site/: the front page with the high scores, the bug and idea pages, their css and js), copied as
# it is; it reads /latest.json itself.
Get-ChildItem -LiteralPath $tester | Copy-Item -Destination $site -Recurse -Force
# The download page (every link from the site root). The login name, top right: Caddy's templates fill it in as the page is sent (SERVER.md,
# step 3; the front page has the same placeholder).
$utf8 = New-Object System.Text.UTF8Encoding($false)   # UTF-8 without a byte order mark
$html = [IO.File]::ReadAllText((Join-Path $pages "download.html")).Replace('<div class="who">{{USER}}</div>', '<div class="who">@@USER@@</div>')
if (-not $html.Contains('@@USER@@')) { throw "make_testplayers_site: download.html has no login name field" }
$html = (Fill $html).Replace("@@USER@@", '{{.Req.Header.Get "X-Dynasty-User" | html}}')   # the sign-in's login name (deploy/testersite/INSTALL.md)
New-Item -ItemType Directory -Force -Path (Join-Path $site "download") | Out-Null
[IO.File]::WriteAllText((Join-Path $site "download\index.html"), $html, $utf8)
Copy-Item -LiteralPath (Join-Path $pages "hero.jpg") -Destination (Join-Path $site "images")
foreach ($f in "Cinzel-Bold.ttf", "EBGaramond-Regular.ttf", "EBGaramond-SemiBold.ttf", "FONTS_LICENSE.md") {
	Copy-Item -LiteralPath (Join-Path $Repo "assets\ui\fonts\$f") -Destination (Join-Path $site "fonts")
}

# The latest build for the testers' own bug and idea pages (they fill their Build box from it; missing = left empty).
$isoDate = (Get-Date).ToString("yyyy-MM-dd", [Globalization.CultureInfo]::InvariantCulture)
[IO.File]::WriteAllText((Join-Path $site "latest.json"), "{`"build`": $build, `"zip`": `"/downloads/$zipName`", `"size_mb`": $sizeMb, `"sha256`": `"$hash`", `"models`": `"/downloads/$modelsName`", `"models_sha256`": `"$modelsHash`", `"date`": `"$isoDate`"}`n", $utf8)

# Every file's SHA-256 with its path from the site root, in sha256sum's format (LF), so the server check is: sha256sum -c.
$lines = New-Object System.Collections.Generic.List[string]
foreach ($file in Get-ChildItem -LiteralPath $site -Recurse -File | Sort-Object FullName) {
	$rel = $file.FullName.Substring($site.Length + 1).Replace('\', '/')
	$lines.Add(((Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()) + "  " + $rel)
}
[IO.File]::WriteAllText((Join-Path $site "files.sha256"), (($lines -join "`n") + "`n"), $utf8)

Write-Host "make_testplayers_site: $site"
Write-Host "  index.html, bug.html, idea.html, download\, css\, js\, images\, fonts\, latest.json, files.sha256, downloads\$zipName ($sizeMb MB, SHA-256 $hash)"
Write-Host "  copy it up (deploy\testplayers\SERVER.md step 2; type the password when scp asks):"
# Every top-level file and folder the site has, in one scp.
$top = (Get-ChildItem -LiteralPath $site | Sort-Object Name | ForEach-Object { $_.Name }) -join " "
Write-Host "  Set-Location `"$site`"; scp -r $top `"dave@192.168.0.108:/data/game-web/site/`""
