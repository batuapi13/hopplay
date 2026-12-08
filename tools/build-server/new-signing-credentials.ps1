<#
  OWNER-ONLY. Stores an application's signing passwords on Dash, encrypted with Windows DPAPI for the
  build account, after checking them against the keystore. Run it yourself in a PowerShell window on
  Dash (or `ssh dash` from your own terminal). Never type these passwords into an AI conversation.
  Single line:
    powershell -NoProfile -ExecutionPolicy Bypass -File D:\BuildServer\scripts\new-signing-credentials.ps1 -App FSMToolbox
#>
param([Parameter(Mandatory = $true)][ValidateSet('FSMToolbox', 'HopPlay')][string]$App, [switch]$Replace)
$Dir = 'D:\BuildServer\signing'
$Map = @{ FSMToolbox = @{ Store = 'fsmtoolbox-release.jks'; Cred = 'fsmtoolbox.credentials.xml'; Alias = 'fsmtoolbox-release' }
          HopPlay    = @{ Store = 'hopplay-release.jks';    Cred = 'hopplay.credentials.xml';    Alias = '' } }
$M = $Map[$App]; $Store = Join-Path $Dir $M.Store; $CredPath = Join-Path $Dir $M.Cred
if (-not (Test-Path $Store)) { "Keystore $Store not found. Copy the existing permanent keystore there first. Do not generate a new one."; exit 1 }
if ((Test-Path $CredPath) -and -not $Replace) { "$CredPath already exists; rerun with -Replace to overwrite."; exit 1 }
$Alias = Read-Host "Key alias [$($M.Alias)]"; if (-not $Alias) { $Alias = $M.Alias }
$StorePass = Read-Host 'Keystore password' -AsSecureString
$KeyPass = Read-Host 'Key password (Enter = same as keystore password)' -AsSecureString
if ($KeyPass.Length -eq 0) { $KeyPass = $StorePass }
function Plain($s) { [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }
$env:FSM_SP = Plain $StorePass; $env:FSM_KP = Plain $KeyPass
$Keytool = Join-Path $env:JAVA_HOME 'bin\keytool.exe'
$List = & $Keytool -list -v -keystore $Store -alias $Alias -storepass:env FSM_SP 2>&1 | Out-String
# Signing a throwaway CSR proves the key password unlocks the private key; nothing is written.
& $Keytool -certreq -keystore $Store -alias $Alias -storepass:env FSM_SP -keypass:env FSM_KP -file NUL 2>&1 | Out-Null
$KeyOk = ($LASTEXITCODE -eq 0)
Remove-Item Env:\FSM_SP, Env:\FSM_KP
if ($List -notmatch 'SHA256:\s*([0-9A-F:]{95})') { 'Could not read that alias with that keystore password. Nothing saved.'; exit 1 }
$Fp = $Matches[1]
if (-not $KeyOk) { 'The key password does not unlock the private key. Nothing saved.'; exit 1 }
[pscustomobject]@{ KeyAlias = $Alias; StorePassword = $StorePass; KeyPassword = $KeyPass } | Export-Clixml -Path $CredPath
"Saved $CredPath (DPAPI-encrypted for $([Security.Principal.WindowsIdentity]::GetCurrent().Name))."
"Certificate SHA-256 (public, record this as the approved fingerprint):"
"  $Fp"
