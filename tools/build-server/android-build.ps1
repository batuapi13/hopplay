<#
  Dash Android build: compile and unit-test one repository at an explicit branch or commit,
  or (-Release) produce a distributable APK signed with the application's permanent key.

  Routine (single line):
    powershell -NoProfile -ExecutionPolicy Bypass -File D:\BuildServer\scripts\android-build.ps1 -Repo FSMToolbox -Ref integration/v2
  Distributable (single line):
    powershell -NoProfile -ExecutionPolicy Bypass -File D:\BuildServer\scripts\android-build.ps1 -Repo HopPlay -Ref main -Release -VersionCode 42
    (FSMToolbox also needs -ApiBaseUrl https://host/)

  Exit codes: Gradle's own; 3 fetch failed; 4 unknown ref; 5 dirty/checkout failed; 6 no wrapper;
  7 signature/fingerprint/package verification failed; 8 signing prerequisites missing;
  9 versionCode not greater than every previous distributed build; 10 credential text found in log; 75 busy.
#>
param(
  [Parameter(Mandatory = $true)][ValidateSet('FSMToolbox', 'HopPlay')][string]$Repo,
  [Parameter(Mandatory = $true)][string]$Ref,
  [string[]]$Tasks,
  [string[]]$ExtraArgs = @(),
  [switch]$Release,
  # Full release-signed build with every signature check, for proving the signing path only: output goes to
  # artifacts\<Repo>\signing-check (NOT for distribution), the version-code ledger is neither checked nor updated.
  [switch]$VerifyOnly,
  [int]$VersionCode = 0,
  [string]$ApiBaseUrl = ''
)
$ErrorActionPreference = 'Continue'
$Root = 'D:\BuildServer'
$Sdk = 'D:\BuildServer\android-sdk'
$BuildTools = Join-Path $Sdk 'build-tools\34.0.0'
$Config = @{
  FSMToolbox = @{
    ProjectDir = 'android'; Args = @(); ApplicationId = 'my.tiongmas.ttfsmtoolbox'
    ReleaseTasks = @('testDebugUnitTest', 'assembleRelease')
    Keystore = 'fsmtoolbox-release.jks'; Credentials = 'fsmtoolbox.credentials.xml'
    PinnedFingerprint = 'android\signing\release-certificate.sha256'
    Env = @{ StoreFile = 'RELEASE_STORE_FILE'; StorePassword = 'RELEASE_STORE_PASSWORD'; KeyAlias = 'RELEASE_KEY_ALIAS'; KeyPassword = 'RELEASE_KEY_PASSWORD'; VersionCode = 'FSMTOOLBOX_VERSION_CODE' }
  }
  HopPlay = @{
    ProjectDir = '.'; Args = @('-Pffmpeg=true'); ApplicationId = 'com.hopplay'
    # Matches HopPlay's GitHub Actions: the distributed APKs are the debug variant signed with the persistent key.
    ReleaseTasks = @('testDebugUnitTest', 'assembleDebug')
    Keystore = 'hopplay-release.jks'; Credentials = 'hopplay.credentials.xml'
    PinnedFingerprint = 'signing\release-certificate.sha256'
    Env = @{ StoreFile = 'HOPPLAY_SIGNING_STORE'; StorePassword = 'HOPPLAY_STORE_PASSWORD'; KeyAlias = 'HOPPLAY_KEY_ALIAS'; KeyPassword = 'HOPPLAY_KEY_PASSWORD'; VersionCode = 'HOPPLAY_BUILD_NUMBER' }
  }
}
$C = $Config[$Repo]
if ($VerifyOnly) { $Release = [switch]$true; if ($VersionCode -lt 1) { $VersionCode = 1 } }
if (-not $Tasks) { $Tasks = if ($Release) { $C.ReleaseTasks } else { @('testDebugUnitTest', 'assembleDebug') } }
$RepoDir = Join-Path $Root "repositories\$Repo"
$ProjectDir = Join-Path $RepoDir $C.ProjectDir
New-Item -ItemType Directory -Force (Join-Path $Root 'locks'), (Join-Path $Root "artifacts\$Repo"), (Join-Path $Root 'logs'), (Join-Path $Root 'release-ledger') | Out-Null

$LockPath = Join-Path $Root "locks\$Repo.lock"
try { $Lock = [System.IO.File]::Open($LockPath, 'OpenOrCreate', 'ReadWrite', 'None') }
catch { "BUSY: another $Repo build holds $LockPath"; exit 75 }

$Secrets = @()
function Get-Plain([Security.SecureString]$s) { [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }
function Get-Sha256Fingerprint([string]$text) { if ($text -match '([0-9A-Fa-f]{2}(:?[0-9A-Fa-f]{2}){31})') { ($Matches[1] -replace ':', '').ToLower() } }

try {
  git -C $RepoDir remote set-url --push origin 'DISABLED-no-push-from-dash'
  git -C $RepoDir fetch --prune --tags --quiet origin 2>&1 | ForEach-Object { "$_" }
  if ($LASTEXITCODE -ne 0) { "FETCH FAILED"; exit 3 }
  $Sha = git -C $RepoDir rev-parse --verify --quiet "origin/$Ref^{commit}" 2>$null
  if (-not $Sha) { $Sha = git -C $RepoDir rev-parse --verify --quiet "$Ref^{commit}" 2>$null }
  if (-not $Sha) { "UNKNOWN REF: $Ref"; exit 4 }
  if (git -C $RepoDir status --porcelain --untracked-files=no) { "DIRTY: tracked files modified in $RepoDir; refusing to build"; exit 5 }
  git -C $RepoDir checkout --quiet --detach $Sha
  if ($LASTEXITCODE -ne 0) { "CHECKOUT FAILED: $Sha"; exit 5 }
  $Gradlew = Join-Path $ProjectDir 'gradlew.bat'
  if (-not (Test-Path $Gradlew)) { "NO WRAPPER: $Repo at $Sha has no gradlew.bat in '$($C.ProjectDir)'; add a Gradle wrapper to the repository"; exit 6 }

  $Version = 'unknown'
  $m = Select-String -Path (Join-Path $ProjectDir 'app\build.gradle.kts') -Pattern 'versionName\s*=\s*"([^"]+)"' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($m) { $Version = $m.Matches[0].Groups[1].Value }
  $Short = $Sha.Substring(0, 7)
  $Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

  $GradleArgs = @('--no-daemon', '--console=plain') + $C.Args + $ExtraArgs
  $ChildEnv = @{}
  $Pinned = $null
  if ($Release) {
    # ---- Distributable build prerequisites. Keys are never generated here. ----
    if ($VersionCode -lt 1) { "SIGNING: -Release requires -VersionCode N (positive integer)"; exit 8 }
    $PinnedPath = Join-Path $RepoDir $C.PinnedFingerprint
    if (-not (Test-Path $PinnedPath)) { "SIGNING: no approved fingerprint file $($C.PinnedFingerprint) at $Short; refusing to sign"; exit 8 }
    $Pinned = Get-Sha256Fingerprint (Get-Content $PinnedPath -Raw)
    if (-not $Pinned) { "SIGNING: $($C.PinnedFingerprint) does not contain a SHA-256 fingerprint"; exit 8 }
    $Store = Join-Path $Root "signing\$($C.Keystore)"
    $CredPath = Join-Path $Root "signing\$($C.Credentials)"
    if (-not (Test-Path $Store)) { "SIGNING: keystore $Store not present (owner must place it)"; exit 8 }
    if (-not (Test-Path $CredPath)) { "SIGNING: credentials $CredPath not present (owner runs new-signing-credentials.ps1)"; exit 8 }
    $Cred = Import-Clixml $CredPath
    $StorePass = Get-Plain $Cred.StorePassword; $KeyPass = Get-Plain $Cred.KeyPassword; $Alias = $Cred.KeyAlias
    $Secrets = @($StorePass, $KeyPass) | Where-Object { $_ }

    # Monotonic versionCode: above every previous Dash distribution and every GitHub release build number.
    $Ledger = Join-Path $Root "release-ledger\$Repo.csv"
    $Highest = 0
    if (Test-Path $Ledger) { Import-Csv $Ledger | ForEach-Object { if ([int]$_.VersionCode -gt $Highest) { $Highest = [int]$_.VersionCode } } }
    git -C $RepoDir tag --list 'v*-build.*' | ForEach-Object { if ($_ -match '-build\.(\d+)$' -and [int]$Matches[1] -gt $Highest) { $Highest = [int]$Matches[1] } }
    if (-not $VerifyOnly -and $VersionCode -le $Highest) { "VERSIONCODE: $VersionCode is not greater than the highest distributed build ($Highest)"; exit 9 }

    # The keystore must hold the approved certificate before anything is built.
    $env:FSM_SIGN_STOREPASS = $StorePass
    $KeytoolOut = & (Join-Path $env:JAVA_HOME 'bin\keytool.exe') -list -v -keystore $Store -alias $Alias -storepass:env FSM_SIGN_STOREPASS 2>&1 | Out-String
    Remove-Item Env:\FSM_SIGN_STOREPASS
    $KeyFp = if ($KeytoolOut -match 'SHA256:\s*([0-9A-F:]{95})') { ($Matches[1] -replace ':', '').ToLower() }
    if (-not $KeyFp) { "SIGNING: keytool could not read alias '$Alias' from the keystore (wrong password or alias)"; exit 8 }
    if ($KeyFp -ne $Pinned) { "SIGNING: keystore certificate $KeyFp differs from the approved fingerprint $Pinned; refusing to build"; exit 7 }

    $ChildEnv[$C.Env.StoreFile] = $Store; $ChildEnv[$C.Env.StorePassword] = $StorePass
    $ChildEnv[$C.Env.KeyAlias] = $Alias; $ChildEnv[$C.Env.KeyPassword] = $KeyPass
    $ChildEnv[$C.Env.VersionCode] = "$VersionCode"
    if ($Repo -eq 'FSMToolbox') {
      if ($ApiBaseUrl -notmatch '^https://') { "SIGNING: FSMToolbox release builds need -ApiBaseUrl https://host/"; exit 8 }
      $GradleArgs += "-PapiBaseUrl=$ApiBaseUrl"
    }
    $Label = if ($VerifyOnly) { "SIGNCHECK-NOT-FOR-DISTRIBUTION-$Repo-$Version-vc$VersionCode-$Short-$Stamp" } else { "$Repo-$Version-vc$VersionCode-$Short-$Stamp" }
  } else {
    $Label = "$Repo-$Version-$Short-$Stamp"
  }
  $GradleArgs += $Tasks

  $Log = Join-Path $Root "logs\$Label.log"
  "== $Label ref=$Ref sha=$Sha release=$($Release.IsPresent) versionCode=$VersionCode tasks=$($Tasks -join ' ') args=$($GradleArgs -join ' ')" | Set-Content -Encoding UTF8 $Log
  "java: $(cmd /c 'java -version 2>&1' | Select-Object -First 1)  GRADLE_USER_HOME=$env:GRADLE_USER_HOME" | Add-Content -Encoding UTF8 $Log
  if ($Release) { "signing: keystore $($C.Keystore), approved certificate sha256 $Pinned (credentials loaded from DPAPI store, not logged)" | Add-Content -Encoding UTF8 $Log }

  foreach ($k in $ChildEnv.Keys) { Set-Item "Env:\$k" $ChildEnv[$k] }
  Push-Location $ProjectDir
  $Started = Get-Date
  cmd /c "gradlew.bat $($GradleArgs -join ' ') >> `"$Log`" 2>&1"
  $Rc = $LASTEXITCODE
  Pop-Location
  foreach ($k in $ChildEnv.Keys) { Remove-Item "Env:\$k" -ErrorAction SilentlyContinue }
  $Duration = [int]((Get-Date) - $Started).TotalSeconds
  "EXIT=$Rc duration=${Duration}s" | Add-Content -Encoding UTF8 $Log

  # Credential text must never reach a log.
  $LogText = Get-Content $Log -Raw
  foreach ($s in $Secrets) { if ($s.Length -ge 4 -and $LogText.Contains($s)) { Remove-Item $Log -Force; "SECURITY: credential text appeared in the build log; log deleted, build rejected"; exit 10 } }

  $Tests = 0; $Failed = 0; $FailedNames = @()
  if ($Tasks -match 'Test') {
    Get-ChildItem (Join-Path $ProjectDir 'app\build\test-results') -Recurse -Filter '*.xml' -ErrorAction SilentlyContinue | ForEach-Object {
      [xml]$x = Get-Content $_.FullName
      $Tests += [int]$x.testsuite.tests; $Failed += [int]$x.testsuite.failures + [int]$x.testsuite.errors
      foreach ($tc in $x.testsuite.testcase) { if ($tc.failure -or $tc.error) { $FailedNames += "$($tc.classname) > $($tc.name)" } }
    }
  }

  $OutDir = if ($VerifyOnly) { Join-Path $Root "artifacts\$Repo\signing-check" } elseif ($Release) { Join-Path $Root "artifacts\$Repo\release" } else { Join-Path $Root "artifacts\$Repo" }
  New-Item -ItemType Directory -Force $OutDir | Out-Null
  $SumFile = Join-Path $OutDir "$Label.sha256"
  $Apks = @()
  $Variant = if ($Release -and $Repo -eq 'FSMToolbox') { 'release' } else { 'debug' }
  if ($Rc -eq 0 -and ($Tasks -match '^assemble')) { $Apks = @(Get-ChildItem (Join-Path $ProjectDir "app\build\outputs\apk\$Variant") -Filter '*.apk' -ErrorAction SilentlyContinue) }
  if ($Release -and $Rc -eq 0 -and $Apks.Count -eq 0) { "RELEASE: no APK produced"; exit 7 }

  $Exported = @(); $Verify = @()
  foreach ($a in $Apks) {
    if ($Release) {
      # apksigner: valid signature, exactly one signer, and it is the approved certificate.
      $Report = cmd /c "`"$BuildTools\apksigner.bat`" verify --verbose --print-certs `"$($a.FullName)`" 2>&1" | Out-String
      $Signers = @([regex]::Matches($Report, 'Signer #\d+ certificate SHA-256 digest:\s*([0-9a-f]{64})') | ForEach-Object { $_.Groups[1].Value })
      $Badging = cmd /c "`"$BuildTools\aapt2.exe`" dump badging `"$($a.FullName)`" 2>&1" | Select-Object -First 1
      $Pkg = if ($Badging -match "name='([^']+)'") { $Matches[1] }; $Vc = if ($Badging -match "versionCode='(\d+)'") { [int]$Matches[1] }
      "apksigner $($a.Name):`n$Report`nbadging: $Badging" | Add-Content -Encoding UTF8 $Log
      if ($Report -notmatch 'Verifies' -or @($Signers).Count -ne 1 -or $Signers[0] -ne $Pinned) { "SIGNATURE: $($a.Name) signers=[$($Signers -join ',')] approved=$Pinned; not distributable"; exit 7 }
      if ($Pkg -ne $C.ApplicationId -or $Vc -ne $VersionCode) { "PACKAGE: $($a.Name) package=$Pkg versionCode=$Vc expected $($C.ApplicationId)/$VersionCode"; exit 7 }
      $Verify += "VERIFIED $($a.Name) signer=$($Signers[0]) package=$Pkg versionCode=$Vc"
    }
    $Dest = Join-Path $OutDir "$Label-$($a.Name)"
    Copy-Item $a.FullName $Dest -Force
    $Hash = (Get-FileHash $Dest -Algorithm SHA256).Hash.ToLower()
    "$Hash  $(Split-Path $Dest -Leaf)" | Add-Content -Encoding ASCII $SumFile
    $Exported += "$Dest ($($a.Length) bytes) sha256=$Hash"
  }
  $LogHash = (Get-FileHash $Log -Algorithm SHA256).Hash.ToLower()
  "$LogHash  $(Split-Path $Log -Leaf)" | Add-Content -Encoding ASCII $SumFile
  if ($Release -and -not $VerifyOnly -and $Rc -eq 0) {
    [pscustomobject]@{ Date = (Get-Date -Format s); VersionCode = $VersionCode; Version = $Version; Sha = $Sha; Certificate = $Pinned; Apks = ($Exported -join ' | ') } |
      Export-Csv -Append -NoTypeInformation -Path (Join-Path $Root "release-ledger\$Repo.csv")
  }

  "RESULT repo=$Repo ref=$Ref sha=$Sha version=$Version release=$($Release.IsPresent) verifyOnly=$($VerifyOnly.IsPresent) versionCode=$VersionCode exit=$Rc tests=$Tests failed=$Failed duration=${Duration}s"
  $FailedNames | ForEach-Object { "FAILED $_" }
  $Verify | ForEach-Object { $_ }
  $Exported | ForEach-Object { "APK $_" }
  "LOG $Log sha256=$LogHash"
  "SUMS $SumFile"
  if ($Rc -ne 0) { Get-Content $Log -Tail 25 }
  exit $Rc
}
finally {
  foreach ($k in @($ChildEnv.Keys)) { Remove-Item "Env:\$k" -ErrorAction SilentlyContinue }
  $StorePass = $null; $KeyPass = $null; $Secrets = $null
  $Lock.Close()
}
