param(
    [Parameter(Mandatory = $true)][string]$PublicConfig,
    [string]$Output = 'build/m38/ChantiPoint-pilot-universal-debug.apk',
    [switch]$Offline
)
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$configPath = (Resolve-Path -LiteralPath $PublicConfig).Path
$config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$allowed = @('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY', 'ATTENDANCE_ENVIRONMENT_ID',
    'DEVELOPMENT_ATTENDANCE_OPERATOR_PUBLIC_KEY', 'HISTORY_NOTES_ENABLED', 'HISTORY_REVIEW_ENABLED')
foreach ($property in $config.PSObject.Properties) {
    if ($property.Name -notin $allowed) { throw 'The build JSON may contain only the documented public configuration.' }
}
if ($config.SUPABASE_URL -notmatch '^https://[^/]+/?$' -or
    $config.ATTENDANCE_ENVIRONMENT_ID -notmatch '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$') {
    throw 'Supply the independently reviewed HTTPS project URL and original deployment epoch.'
}
$publicKey = [string]$config.SUPABASE_PUBLISHABLE_KEY
if ($publicKey.StartsWith('sb_publishable_') -and $publicKey -notmatch '^sb_publishable_[A-Za-z0-9_-]{20,}$') {
    throw 'Invalid public publishable key.'
}
if (-not $publicKey.StartsWith('sb_publishable_')) {
    $parts = $publicKey.Split('.')
    if ($parts.Count -ne 3) { throw 'A public publishable/anon key is required.' }
    $encoded = $parts[1].Replace('-', '+').Replace('_', '/')
    $encoded = $encoded.PadRight($encoded.Length + ((4 - $encoded.Length % 4) % 4), '=')
    $claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encoded)) | ConvertFrom-Json
    if ($claims.role -ne 'anon') { throw 'Privileged keys are forbidden in the APK.' }
}
$operator = [string]$config.DEVELOPMENT_ATTENDANCE_OPERATOR_PUBLIC_KEY
if ($operator) {
    $spki = [Convert]::FromBase64String($operator)
    $prefix = '3059301306072a8648ce3d020106082a8648ce3d03010703420004'
    if ($spki.Length -ne 91 -or ([BitConverter]::ToString($spki).Replace('-', '').ToLowerInvariant()).Substring(0, $prefix.Length) -ne $prefix) {
        throw 'The compatibility anchor must be a public P-256 SPKI, never a private key.'
    }
}
if ($config.HISTORY_NOTES_ENABLED -isnot [bool] -or $config.HISTORY_REVIEW_ENABLED -isnot [bool]) {
    throw 'History capability flags must be explicit JSON booleans.'
}
$defines = @()
foreach ($property in $config.PSObject.Properties) {
    $value = [string]$property.Value
    if ($property.Value -is [bool]) { $value = $value.ToLowerInvariant() }
    $defines += [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($property.Name + '=' + $value))
}
$defines += [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('ATTENDANCE_PILOT_ENABLED=true'))
$destination = if ([IO.Path]::IsPathRooted($Output)) {
    [IO.Path]::GetFullPath($Output)
} else { [IO.Path]::GetFullPath((Join-Path $repoRoot $Output)) }
if (Test-Path -LiteralPath $destination) { throw 'The output already exists; choose a new Output path to retain prior candidates.' }
$arguments = @(':app:assembleDebug', '--no-daemon', '--max-workers=1', '-Pandroid.builder.sdkDownload=false',
    '-Ptarget=lib/main.dart', '-Ptarget-platform=android-arm,android-arm64,android-x64',
    '-PpilotAttendance=true', '-PpilotValidation=false', '-PactivationUtility=false',
    '-PdevelopmentGeofencing=false',
    '-PenrollmentValidation=false', '-PjournalValidation=false', '-PlocationValidation=false',
    ('-Pdart-defines=' + ($defines -join ',')))
if ($Offline) { $arguments += '--offline' }
$previousJava = $env:JAVA_HOME
try {
    if (-not $env:JAVA_HOME) { $env:JAVA_HOME = Join-Path $env:ProgramFiles 'Android/Android Studio/jbr' }
    Push-Location (Join-Path $repoRoot 'android')
    try {
        # Windows PowerShell can turn redirected native stderr warnings into
        # NativeCommandError. Gradle's exit code, not a warning, decides success.
        $previousErrorAction = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & (Join-Path $repoRoot 'android/gradlew.bat') @arguments
            $buildExit = $LASTEXITCODE
        } finally { $ErrorActionPreference = $previousErrorAction }
        if ($buildExit -ne 0) { throw 'Pilot APK build failed.' }
    } finally { Pop-Location }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Copy-Item -LiteralPath (Join-Path $repoRoot 'build/app/outputs/apk/debug/app-debug.apk') -Destination $destination
    Write-Output ('Pilot DEBUG candidate: ' + $destination)
    Get-FileHash -LiteralPath $destination -Algorithm SHA256
} finally { $env:JAVA_HOME = $previousJava }
