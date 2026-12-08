Get-ChildItem D:\BuildServer\signing -Force | ForEach-Object { "{0}  {1} bytes  {2}" -f $_.Name, $_.Length, $_.LastWriteTime }
"ACL: " + (((Get-Acl D:\BuildServer\signing).Access | ForEach-Object { "$($_.IdentityReference)" }) -join ', ')
foreach ($a in @(@{App='FSMToolbox';Store='fsmtoolbox-release.jks';Cred='fsmtoolbox.credentials.xml'}, @{App='HopPlay';Store='hopplay-release.jks';Cred='hopplay.credentials.xml'})) {
  $s = "D:\BuildServer\signing\$($a.Store)"; $c = "D:\BuildServer\signing\$($a.Cred)"
  if (-not (Test-Path $s)) { "$($a.App): keystore missing"; continue }
  if (-not (Test-Path $c)) { "$($a.App): keystore present, credentials missing"; continue }
  $cred = Import-Clixml $c
  $env:FSM_SP = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($cred.StorePassword))
  $out = & (Join-Path $env:JAVA_HOME 'bin\keytool.exe') -list -v -keystore $s -alias $cred.KeyAlias -storepass:env FSM_SP 2>&1 | Out-String
  Remove-Item Env:\FSM_SP
  $fp = if ($out -match 'SHA256:\s*([0-9A-F:]{95})') { $Matches[1] } else { 'UNREADABLE' }
  $owner = if ($out -match 'Owner:\s*([^\r\n]+)') { $Matches[1] }
  $valid = if ($out -match 'Valid from:\s*([^\r\n]+)') { $Matches[1] }
  $alg = if ($out -match 'Subject Public Key Algorithm:\s*([^\r\n]+)') { $Matches[1] }
  "$($a.App): alias=$($cred.KeyAlias) SHA256=$fp"
  "   owner=$owner | $valid | $alg"
}
