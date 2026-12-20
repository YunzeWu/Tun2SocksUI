# 注册 Tun2SocksAutoStart 登录自启计划任务（最高权限、无窗口后台运行）
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限以注册计划任务..." -ForegroundColor Yellow
    Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$ScriptDir = $PSScriptRoot
$TaskName  = "Tun2SocksAutoStart"
$VbsPath   = Join-Path $ScriptDir "launch_hidden.vbs"

if (-not (Test-Path $VbsPath)) {
    Write-Host "错误：找不到 $VbsPath" -ForegroundColor Red
    Pause
    exit 1
}

try {
    $CurrentUser = "$env:USERDOMAIN\$env:USERNAME"
    $Action      = New-ScheduledTaskAction -Execute "wscript.exe" -Argument "`"$VbsPath`"" -WorkingDirectory $ScriptDir
    $Trigger     = New-ScheduledTaskTrigger -AtLogOn -User $CurrentUser
    $Principal   = New-ScheduledTaskPrincipal -UserId $CurrentUser -LogonType Interactive -RunLevel Highest
    $Settings    = New-ScheduledTaskSettingsSet `
        -AllowStartIfOnBatteries `
        -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -MultipleInstances IgnoreNew `
        -StartWhenAvailable

    Register-ScheduledTask `
        -TaskName $TaskName `
        -Action $Action `
        -Trigger $Trigger `
        -Principal $Principal `
        -Settings $Settings `
        -Description "登录时在后台静默启动 tun2socks TUN 模式（等待 Clash 端口 7897 就绪后启动）" `
        -Force | Out-Null

    Write-Host "`n=======================================================" -ForegroundColor Green
    Write-Host "  注册成功！计划任务名称：$TaskName" -ForegroundColor Green
    Write-Host "  触发时机：用户 ($CurrentUser) 登录时" -ForegroundColor Green
    Write-Host "  运行方式：最高权限 + 无窗口后台运行" -ForegroundColor Green
    Write-Host "  提示：本次安装不会关闭或重启当前正在运行的 TUN 模式，" -ForegroundColor Yellow
    Write-Host "        下次开机登录后将自动生效。" -ForegroundColor Yellow
    Write-Host "=======================================================`n" -ForegroundColor Green
}
catch {
    Write-Host "注册失败：$($_.Exception.Message)" -ForegroundColor Red
}

Pause
