# Stage a standalone Flutter app without changing the embedded mobile module.
$ErrorActionPreference = 'Stop'
$root = Resolve-Path "$PSScriptRoot/../.."
$source = "$root/flutter_lab"
$stage = "$root/build/tipstroke"
if (Test-Path $stage) { throw "Use a clean build directory. Already exists at $stage" }
flutter create --platforms=windows --project-name=tipstroke --org=dev.tipstroke --no-pub $stage
if ($LASTEXITCODE) { throw 'Windows runner generation failed' }
Push-Location $stage
try {
    Remove-Item test/widget_test.dart
    foreach ($item in 'lib','assets','test','plugins','pubspec.lock') {
        Copy-Item "$source/$item" . -Recurse -Force
    }
    # Exclude only the Android/iOS module settings.
    (Get-Content "$source/pubspec.yaml" -Raw) -replace '(?m)^  module:\r?\n(?:    .*\r?\n?)+', '' |
        Set-Content pubspec.yaml -Encoding utf8
    Copy-Item "$PSScriptRoot/app_icon.ico" windows/runner/resources/app_icon.ico -Force
    foreach ($file in 'windows/runner/main.cpp','windows/runner/Runner.rc') {
        (Get-Content $file -Raw).Replace('"tipstroke"', '"TipStroke"') |
            Set-Content $file -Encoding utf8
    }
    flutter pub get
    if ($LASTEXITCODE) { throw 'Flutter dependency resolution failed' }
} finally {
    Pop-Location
}
