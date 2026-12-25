# 移除 Tun2SocksUIAutoStart 与旧版 Tun2SocksAutoStart 登录自启计划任务
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限以移除计划任务..." -ForegroundColor Yellow
    Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$TaskNames = @("Tun2SocksUIAutoStart", "Tun2SocksAutoStart")
$RemovedAny = $false
foreach ($name in $TaskNames) {
    $Task = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
    if ($Task) {
        Unregister-ScheduledTask -TaskName $name -Confirm:$false
        Write-Host "已成功移除计划任务：$name" -ForegroundColor Green
        $RemovedAny = $true
    }
}

if (-not $RemovedAny) {
    Write-Host "未找到 Tun2SocksUIAutoStart 或 Tun2SocksAutoStart 计划任务。" -ForegroundColor Yellow
}

Pause
