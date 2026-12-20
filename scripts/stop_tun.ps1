# 停止后台 tun2socks 并清理路由
$PhyIface     = "以太网"
$RouterGW     = "192.168.1.1"
$TunName      = "wintun"
$LocalSubnets = @("192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12")

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$ScriptDir = $PSScriptRoot
$LogFile   = Join-Path $ScriptDir "tun.log"

function Write-Log {
    param([string]$Message)
    try {
        $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Add-Content -Path $LogFile -Value "[$Timestamp] [STOP] $Message" -Encoding UTF8
    } catch {}
    Write-Host $Message
}

Write-Log "正在停止 tun2socks 并清理路由..."

$TunAdapter = Get-NetAdapter -Name $TunName -ErrorAction SilentlyContinue
if ($TunAdapter) {
    Remove-NetRoute -DestinationPrefix "0.0.0.0/0" -InterfaceIndex $TunAdapter.ifIndex -Confirm:$false -ErrorAction SilentlyContinue
}

$PhyAdapter = Get-NetAdapter -Name $PhyIface -ErrorAction SilentlyContinue
if ($PhyAdapter) {
    foreach ($Subnet in $LocalSubnets) {
        Remove-NetRoute -DestinationPrefix $Subnet -InterfaceIndex $PhyAdapter.ifIndex -NextHop $RouterGW -Confirm:$false -ErrorAction SilentlyContinue
    }
}

$Procs = Get-Process -Name "tun2socks-windows-amd64", "tun2socks" -ErrorAction SilentlyContinue
if ($Procs) {
    $Procs | Stop-Process -Force -ErrorAction SilentlyContinue
    Write-Log "已终止 tun2socks 进程。"
} else {
    Write-Log "未发现运行中的 tun2socks 进程。"
}

Write-Log "已恢复原网络状态。"
Start-Sleep -Seconds 2
