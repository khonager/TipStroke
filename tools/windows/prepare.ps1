# Keep the previous Windows application identity and gallery location.
param([Parameter(Mandatory)][string]$Version)
if ($Version -notmatch '^\d+\.\d+\.\d+-dev\.\d+$') { throw 'Invalid Development version' }
$ErrorActionPreference = 'Stop'
$root = Resolve-Path "$PSScriptRoot/../.."
$source = $root
$stage = "$root/build/tipstroke"
if (Test-Path $stage) { throw "Use a clean build directory. Already exists at $stage" }
flutter create --platforms=windows --project-name=tipstroke --org=dev.tipstroke --no-pub $stage
if ($LASTEXITCODE) { throw 'Windows runner generation failed' }
Push-Location $stage
try {
    Remove-Item test/widget_test.dart
    foreach ($item in 'lib','assets','shaders','test','plugins','pubspec.lock','pubspec.yaml') {
        Copy-Item "$source/$item" . -Recurse -Force
    }
    Copy-Item "$PSScriptRoot/app_icon.ico" windows/runner/resources/app_icon.ico -Force
    foreach ($file in 'windows/runner/main.cpp','windows/runner/Runner.rc') {
        (Get-Content $file -Raw).Replace('"tipstroke"', '"TipStroke"') |
            Set-Content $file -Encoding utf8
    }
    # Windows parses numeric version fields as four 16-bit words. Keep the
    # full Development ID in the shell's FileVersion and ProductVersion strings.
    $rc = 'windows/runner/Runner.rc'
    $text = Get-Content $rc -Raw
    if (!$text.Contains('#define VERSION_AS_STRING FLUTTER_VERSION')) { throw 'Unexpected runner version resource' }
    $text.Replace('#define VERSION_AS_STRING FLUTTER_VERSION', ('#define VERSION_AS_STRING "' + $Version + '"')) |
        Set-Content $rc -Encoding utf8
    flutter pub get --enforce-lockfile
    if ($LASTEXITCODE) { throw 'Flutter dependency resolution failed' }
} finally {
    Pop-Location
}
