# Android pilot installation — M3.8

The pilot candidate uses **Install APK → sign in → attendance**. A fresh,
authorized employee installation needs no activation utility, JSON exchange or
operator signature. Existing Supabase Auth, active employee/company checks,
RLS, the independently configured deployment epoch and fresh gate-2 capability
remain required. No hosted schema or account changes are needed.

## Local ownership and recovery

The explicit pilot build enables `PilotAttendanceAuthority`. After current
employee authorization and a fresh matching capability check, Android creates a
nonexportable P-256 installation key and a locally signed ownership pin in
`noBackupFilesDir/pilot_attendance`. The pin contains the original five-part
deployment/account/company/profile binding. It is local integrity evidence, not
a server registration or operator approval. The existing AES-GCM attendance and
note stores, receipt verification, journals and replay contracts are unchanged.

Initialization durably pins ownership before writing the exact revision-1 empty
checkpoint. An interrupted initialization resumes only its exact owned empty
checkpoint. Unknown journals, orphan keys, sidecars, altered metadata and missing
required storage block attendance and remain untouched. No automatic reset,
deletion, migration or account adoption exists.

One employee binding owns a pilot installation. Logout invalidates access; signing
in as another employee cannot adopt its retained data, even after checkout.
History remains separately authorized. Account reassignment is not an MVP UI
feature and must not be implemented by deleting journals or keys.

Existing signed developer installations use a verification-only compatibility
path with the original configured operator public key. Their signed approval,
installation identity, AES keys and journals are retained exactly. No pilot pin
replaces that authority. The old activation utility remains for compatibility;
it is not part of ordinary fresh pilot installation.

The M3.7 automatic verification of clean checkpoints, single note field,
atomic checkout note and personal History remain in place. Uncertain commands
still require protected recovery. GPS is a foreground check-in/out observation;
there is no continuous background monitoring or geofencing.

## Reproducible universal pilot build

Use a reviewed **public-only** JSON outside Git with `SUPABASE_URL`,
`SUPABASE_PUBLISHABLE_KEY`, the original `ATTENDANCE_ENVIRONMENT_ID`, explicit
boolean `HISTORY_NOTES_ENABLED` / `HISTORY_REVIEW_ENABLED`, and the existing
`DEVELOPMENT_ATTENDANCE_OPERATOR_PUBLIC_KEY` for old-install compatibility.
Do not include a service-role key, password, JWT session or signing credential.

```powershell
.\tool\build_pilot_apk.ps1 -PublicConfig <reviewed-public-json> -Offline
```

The script sets both native `pilotAttendance` and Dart
`ATTENDANCE_PILOT_ENABLED`, excludes activation/test entrypoints, and builds one
APK containing ARM32, ARM64 and x86_64 engines. Current Android minimum: API 24
(Android 7.0). The output is
`C:\Projects\chantipoint\build\m38\ChantiPoint-pilot-universal-debug.apk`.
Use `-Output <new-path>` to preserve an existing candidate.

This is a **debug pilot candidate**, retaining the existing debug signing
identity for compatible developer updates. Native pilot admission currently
requires this debug build. It is not a production release. Gradle release tasks
now fail without deliberately supplied external signing configuration; there is
no debug-signing fallback. Future release signing uses
`CHANTIPOINT_RELEASE_SIGNING_PROPERTIES` (or Gradle
`-PreleaseSigningProperties=<external-file>`) pointing outside the repository to
a private properties file with `storeFile`, `storePassword`, `keyAlias` and
`keyPassword`; the keystore must also be outside Git. Do not publish these files
or switch the developer's certificate. Production pilot admission/release
qualification remains separate work.

## Existing Redmi update and acceptance

Check the installed normal package and signing certificate before updating.
Keep `com.example.chantipoint` and the original certificate; never uninstall,
clear storage, remove keys or use an activation APK as an update.

```powershell
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" devices
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -s <current-address> install -r "C:\Projects\chantipoint\build\m38\ChantiPoint-pilot-universal-debug.apk"
```

If Android refuses the update, keep the current installation intact. Open the
app and allow automatic verification to finish; an existing session should
remain active. Restart once, then use the next real work session to check in,
save/clear a note, check out and inspect personal History. Confirm the same
session in the administrator dashboard and monthly Excel export. Do not create
hosted fixtures or infer success after an uncertain request.

Do not send the candidate to Jamel until his actual current package, certificate,
Android version and any retained/pending work have been checked. An unrelated
demo package is not proof of normal-package compatibility. Do not uninstall or
re-enroll his installation to bypass a mismatch.

## Focused validation

Dart tests cover admission ordering, capability/auth invalidation, exact native
channel payloads, active sessions, retained uncertainty and the normal
check-in/note/checkout flow without signing. Native instrumentation is restricted
to the separately packaged `.pilotvalidation` app with fictional local data and
no hosted configuration. It exercises real Keystore/AES storage, retained notes,
ownership mismatches, interrupted initialization and signed-install compatibility.
Validation on 2026-11-28: **240 focused Dart tests passed**, **27 native cases
passed on the Redmi**, and Flutter analysis reported no issues. The universal
debug build succeeded. Its ZIP integrity, three Flutter engine ABIs, normal
package/version, original certificate and public configuration were checked.
No privileged JWT, private signing material or private configuration files were
found in the candidate. An unconfigured release dry-run was rejected by the
external-signing guard, as expected. Existing Gradle/Kotlin deprecation warnings
remain outside this milestone.

Candidate SHA-256:
`1a5079d039b3d31583b85c7a218a189a7cf3ca78dadc1c245c1c200e67f816cf`.

The existing Redmi was updated in place with this candidate. Its installed APK
hash matched; the original signed approval, both encrypted journals and all
preferences were byte-identical before first launch. After launch, the approval
and journals still matched. The existing authenticated employee screen displayed
« Votre pointage est à jour », no active session, History and an enabled check-in
button, without manual activation or verification. No attendance control was
pressed. The two newly created isolated validation packages were then removed;
the normal package was preserved.

These checks do not replace real fresh-account login on a second device or the
developer's final attendance acceptance with the new APK. No hosted test records
were created. Jamel's current package/certificate compatibility remains unchecked.
