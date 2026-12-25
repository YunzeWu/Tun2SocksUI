# 停止后台 tun2socks 守护脚本并清理路由
$PhyIface     = "以太网"
$RouterGW     = "192.168.1.1"
$TunName      = "wintun"
$TunIP        = "198.18.0.1"
$LocalSubnets = @("192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12")

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$ScriptDir = $PSScriptRoot
$LogFile   = Join-Path $ScriptDir "tun.log"
$StopFile  = Join-Path $ScriptDir "tun.stop"

function Write-Log {
    param([string]$Message)
    try {
        $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Add-Content -Path $LogFile -Value "[$Timestamp] [STOP] $Message" -Encoding UTF8
    } catch {}
    Write-Host $Message
}

Write-Log "正在发送停止信号并清理 tun2socks 与路由..."

# 1. 通知守护脚本优雅退出（防止被自动重连拉起）
try {
    Set-Content -Path $StopFile -Value (Get-Date -Format "o") -Encoding UTF8 -ErrorAction SilentlyContinue
} catch {}

Start-Sleep -Seconds 2

# 2. 强制清理残留的 tun2socks 进程
$Procs = Get-Process -Name "tun2socks-windows-amd64", "tun2socks" -ErrorAction SilentlyContinue
if ($Procs) {
    $Procs | Stop-Process -Force -ErrorAction SilentlyContinue
    Write-Log "已终止 tun2socks 进程。"
}

# 3. 清理可能残留的默认与局域网路由
$TunAdapter = Get-NetAdapter -Name $TunName -ErrorAction SilentlyContinue
Get-NetRoute -DestinationPrefix "0.0.0.0/0" -PolicyStore ActiveStore -ErrorAction SilentlyContinue |
    Where-Object { $_.NextHop -eq $TunIP -or ($TunAdapter -and $_.InterfaceIndex -eq $TunAdapter.ifIndex) } |
    Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue

$PhyAdapter = Get-NetAdapter -Name $PhyIface -ErrorAction SilentlyContinue
foreach ($Subnet in $LocalSubnets) {
    if ($PhyAdapter) {
        Remove-NetRoute -DestinationPrefix $Subnet -InterfaceIndex $PhyAdapter.ifIndex -NextHop $RouterGW -Confirm:$false -ErrorAction SilentlyContinue
    }
    Remove-NetRoute -DestinationPrefix $Subnet -NextHop $RouterGW -Confirm:$false -ErrorAction SilentlyContinue
}

# 4. 清理停止信号文件
if (Test-Path $StopFile) {
    Remove-Item -Path $StopFile -Force -ErrorAction SilentlyContinue
}

Write-Log "已停止并恢复原网络状态。"
Start-Sleep -Seconds 1
