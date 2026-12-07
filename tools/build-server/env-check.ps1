# Dash build-server health check. Usage: powershell -NoProfile -ExecutionPolicy Bypass -File D:\BuildServer\scripts\env-check.ps1
"PowerShell $($PSVersionTable.PSVersion) | $((Get-CimInstance Win32_OperatingSystem).Caption) | $((Get-CimInstance Win32_Processor).Name)"
foreach ($v in 'JAVA_HOME','ANDROID_HOME','GRADLE_USER_HOME') { "{0} = '{1}' (machine) / '{2}' (session)" -f $v, [Environment]::GetEnvironmentVariable($v,'Machine'), [Environment]::GetEnvironmentVariable($v) }
"git: $(git --version)"
"java: $(cmd /c 'java -version 2>&1' | Select-Object -First 1)"
"sdkmanager: $(Test-Path D:\BuildServer\android-sdk\cmdline-tools\latest\bin\sdkmanager.bat)  adb: $(& D:\BuildServer\android-sdk\platform-tools\adb.exe version | Select-Object -First 1)"
"platforms: $((Get-ChildItem D:\BuildServer\android-sdk\platforms -Name -ErrorAction SilentlyContinue) -join ', ')  build-tools: $((Get-ChildItem D:\BuildServer\android-sdk\build-tools -Name -ErrorAction SilentlyContinue) -join ', ')"
$s = Get-Service sshd; "sshd: $($s.Status) / $($s.StartType)"
"D: free: $([math]::Round((Get-PSDrive D).Free/1GB)) GB"
foreach ($r in 'FSMToolbox','HopPlay') {
  $p = "D:\BuildServer\repositories\$r"
  $ls = (git -C $p ls-remote origin HEAD 2>&1) -join ' '
  "$r: fetch=$(git -C $p remote get-url origin) push=$(git -C $p remote get-url --push origin) head=$(git -C $p rev-parse --short HEAD) github=$(if ($LASTEXITCODE -eq 0) {'OK ' + $ls.Substring(0,7)} else {'FAIL ' + $ls})"
}
