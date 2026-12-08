<#
  Proves a new APK updates an existing installation in place, keeping its data, on a physical device
  connected to Dash by USB (USB debugging enabled). No emulator. Single line:
    powershell -NoProfile -ExecutionPolicy Bypass -File D:\BuildServer\scripts\verify-update.ps1 -Package com.hopplay -OldApk D:\BuildServer\artifacts\HopPlay\release\old.apk -NewApk D:\BuildServer\artifacts\HopPlay\release\new.apk
  -Fresh uninstalls the package first (deletes that app's data on the test device) so the old APK is installed cleanly.
  Exit 0 = update verified; 1 = failed; 2 = no single device attached.
#>
param([Parameter(Mandatory = $true)][string]$Package, [Parameter(Mandatory = $true)][string]$OldApk, [Parameter(Mandatory = $true)][string]$NewApk, [switch]$Fresh)
$Adb = 'D:\BuildServer\android-sdk\platform-tools\adb.exe'
$Devices = @(& $Adb devices | Select-Object -Skip 1 | Where-Object { $_ -match '\tdevice$' })
if ($Devices.Count -ne 1) { "DEVICE: need exactly one authorised device, found $($Devices.Count). Connect a phone by USB with USB debugging on."; exit 2 }
"device: $($Devices[0] -replace '\s+device$','')  model: $(& $Adb shell getprop ro.product.model)  android: $(& $Adb shell getprop ro.build.version.release)"
function State { $d = & $Adb shell dumpsys package $Package | Out-String; [pscustomobject]@{ Installed = ($d -match 'versionCode='); VersionCode = if ($d -match 'versionCode=(\d+)') { [int]$Matches[1] }; FirstInstall = if ($d -match 'firstInstallTime=([^\r\n]+)') { $Matches[1].Trim() }; Debuggable = ($d -match 'DEBUGGABLE') } }
if ($Fresh) { & $Adb uninstall $Package | Out-Null }
$s0 = State
if (-not $s0.Installed) { $r = & $Adb install $OldApk 2>&1 | Out-String; if ($r -notmatch 'Success') { "INSTALL OLD FAILED: $r"; exit 1 }; $s0 = State }
"before: versionCode=$($s0.VersionCode) firstInstall=$($s0.FirstInstall) debuggable=$($s0.Debuggable)"
$Marker = "dash-update-check-$(Get-Date -Format yyyyMMddHHmmss)"
$MarkerSet = $false
if ($s0.Debuggable) { & $Adb shell "run-as $Package sh -c 'echo $Marker > files/dash-update-marker'" 2>&1 | Out-Null; $MarkerSet = ((& $Adb shell "run-as $Package cat files/dash-update-marker" 2>&1 | Out-String).Trim() -eq $Marker) }
$r = & $Adb install -r $NewApk 2>&1 | Out-String
if ($r -notmatch 'Success') { "UPDATE FAILED (a different signing key gives INSTALL_FAILED_UPDATE_INCOMPATIBLE): $r"; exit 1 }
$s1 = State
"after:  versionCode=$($s1.VersionCode) firstInstall=$($s1.FirstInstall)"
$ok = $true
if ($s1.FirstInstall -ne $s0.FirstInstall) { "FAIL: firstInstallTime changed (app was reinstalled, data lost)"; $ok = $false }
if ($s1.VersionCode -le $s0.VersionCode) { "FAIL: versionCode did not increase"; $ok = $false }
if ($MarkerSet) { $got = (& $Adb shell "run-as $Package cat files/dash-update-marker" 2>&1 | Out-String).Trim(); if ($got -ne $Marker) { "FAIL: app data marker lost"; $ok = $false } else { "app data marker preserved" } } else { "app data marker: not checked (release build is not debuggable; firstInstallTime is the evidence)" }
if ($ok) { "RESULT update verified: $Package $($s0.VersionCode) -> $($s1.VersionCode) in place, same signer, data kept"; exit 0 } else { exit 1 }
