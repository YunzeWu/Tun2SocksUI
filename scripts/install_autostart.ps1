# 注册 Tun2SocksUIAutoStart 登录自启计划任务（以最高权限静默启动到托盘并自动拉起 TUN）
# 同时自动清理旧的 Tun2SocksAutoStart 计划任务
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限以注册计划任务..." -ForegroundColor Yellow
    Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$TaskName    = "Tun2SocksUIAutoStart"
$LegacyTask  = "Tun2SocksAutoStart"
$UiExePath   = (Join-Path ([Environment]::GetFolderPath("MyDocuments")) "Tun2SocksUI\publish\Tun2SocksUI.exe")

if (-not (Test-Path $UiExePath)) {
    # 回退：在同级目录寻找 Tun2SocksUI.exe
    $alt = Join-Path $PSScriptRoot "Tun2SocksUI.exe"
    if (Test-Path $alt) {
        $UiExePath = $alt
    } else {
        Write-Host "错误：找不到 Tun2SocksUI.exe ($UiExePath)" -ForegroundColor Red
        Pause
        exit 1
    }
}

$UiWorkDir = Split-Path -Parent $UiExePath

try {
    # 移除旧的纯脚本自启任务
    $old = Get-ScheduledTask -TaskName $LegacyTask -ErrorAction SilentlyContinue
    if ($old) {
        Unregister-ScheduledTask -TaskName $LegacyTask -Confirm:$false
        Write-Host "已移除旧的计划任务：$LegacyTask" -ForegroundColor Yellow
    }

    $CurrentUser = "$env:USERDOMAIN\$env:USERNAME"
    $Action      = New-ScheduledTaskAction -Execute $UiExePath -Argument "--tray --autostart-tun" -WorkingDirectory $UiWorkDir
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
        -Description "登录时将 Tun2SocksUI 静默启动到系统托盘（不弹窗）并自动拉起后台 TUN 模式" `
        -Force | Out-Null

    Write-Host "`n=======================================================" -ForegroundColor Green
    Write-Host "  注册成功！计划任务名称：$TaskName" -ForegroundColor Green
    Write-Host "  启动程序：$UiExePath --tray --autostart-tun" -ForegroundColor Green
    Write-Host "  触发时机：用户 ($CurrentUser) 登录时" -ForegroundColor Green
    Write-Host "  运行方式：最高权限 + 直接隐藏到系统托盘 + 自动启动 TUN" -ForegroundColor Green
    Write-Host "  提示：本次安装不会关闭或重启当前正在运行的 TUN 模式，" -ForegroundColor Yellow
    Write-Host "        下次开机登录后将自动生效。" -ForegroundColor Yellow
    Write-Host "=======================================================`n" -ForegroundColor Green
}
catch {
    Write-Host "注册失败：$($_.Exception.Message)" -ForegroundColor Red
}

Pause
