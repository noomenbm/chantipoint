param([switch]$Instrumentation)
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$defines = @('DEVELOPMENT_GEOFENCING_FIELD_TEST=true') | ForEach-Object {
    [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_))
}
$tasks = @(':app:assembleDebug')
if ($Instrumentation) { $tasks += ':app:assembleDebugAndroidTest' }
$previousJava = $env:JAVA_HOME
if (-not $env:JAVA_HOME) { $env:JAVA_HOME = Join-Path $env:ProgramFiles 'Android/Android Studio/jbr' }
Push-Location (Join-Path $repoRoot 'android')
try {
    $previousErrorAction = $ErrorActionPreference
    try {
        # Redirected native warnings are not build failures in Windows PowerShell.
        $ErrorActionPreference = 'Continue'
        & .\gradlew.bat @tasks --no-daemon --max-workers=1 `
        '-Dorg.gradle.jvmargs=-Xmx1024m -XX:MaxMetaspaceSize=768m' `
        '-Pkotlin.compiler.execution.strategy=in-process' `
        '-PdevelopmentGeofencing=true' '-PgeofencingFieldTest=true' '-PpilotAttendance=false' `
        '-Ptarget=lib/geofence_field_test_main.dart' `
        '-Ptarget-platform=android-arm,android-arm64,android-x64' `
        "-Pdart-defines=$($defines -join ',')"
        $buildExit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previousErrorAction }
    if ($buildExit -ne 0) { throw 'Field-test Android build failed.' }
    $destination = Join-Path $repoRoot 'build\m310b'
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    Copy-Item -LiteralPath (Join-Path $repoRoot 'build\app\outputs\apk\debug\app-debug.apk') `
        -Destination (Join-Path $destination 'ChantiPoint-geofence-field-test-debug.apk')
    if ($Instrumentation) {
        Copy-Item -LiteralPath (Join-Path $repoRoot 'build\app\outputs\apk\androidTest\debug\app-debug-androidTest.apk') `
            -Destination (Join-Path $destination 'ChantiPoint-geofence-field-test-instrumentation.apk')
    }
    Write-Output "Field-test APK: $destination\ChantiPoint-geofence-field-test-debug.apk"
} finally { Pop-Location; $env:JAVA_HOME = $previousJava }
