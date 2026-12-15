<#
.SYNOPSIS
    校园网自动认证 - 彻底卸载
.DESCRIPTION
    删除持续认证计划任务、启动脚本、开机自启残留、开机自动登录注册表项，
    以及本机配置 / 凭据 / 日志等全部相关数据。
    默认连同整个安装目录一并删除；加 -KeepFiles 可只清系统项与数据、保留程序文件。
.PARAMETER KeepFiles
    保留安装目录下的程序文件，仅清理自启、系统改动与数据。
.PARAMETER NoPause
    结束后不等待回车（供静默调用）。
#>
param(
    [switch]$KeepFiles,
    [switch]$NoPause
)

$ErrorActionPreference = "Continue"
$TaskName = "CampusNetAutoAuth"

# ===== 自动提权（删计划任务、改 HKLM 需要管理员） =====
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $PSCommandPath)
    if ($KeepFiles) { $argList += "-KeepFiles" }
    if ($NoPause)  { $argList += "-NoPause" }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    exit 0
}

$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = (Get-Location).Path }

function Step($msg) { Write-Host "`n$msg" -ForegroundColor Cyan }

Step "1/6 结束运行中的认证进程..."
Get-Process -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -eq "campus_auth" } |
    Stop-Process -Force -ErrorAction SilentlyContinue

Step "2/6 删除计划任务 $TaskName ..."
try {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop
    Write-Host "  已删除计划任务。" -ForegroundColor Green
} catch {
    schtasks /Delete /TN $TaskName /F 2>$null | Out-Null
    Write-Host "  计划任务已删除或本就不存在。" -ForegroundColor Green
}

Step "3/6 删除启动脚本与自启残留..."
$dirs = @(
    "C:\ProgramData\CampusAuth",
    (Join-Path $env:LOCALAPPDATA "CampusAuth")
)
foreach ($d in $dirs) {
    if (Test-Path -LiteralPath $d) {
        Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "  已删除 $d" -ForegroundColor Green
    }
}
$startupVbs = Join-Path ([Environment]::GetFolderPath("Startup")) "校园网自动认证.vbs"
if (Test-Path -LiteralPath $startupVbs) {
    Remove-Item -LiteralPath $startupVbs -Force
    Write-Host "  已删除 $startupVbs" -ForegroundColor Green
}

Step "4/6 关闭开机自动登录（回滚注册表）..."
$wl = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
foreach ($n in @("AutoAdminLogon", "DefaultUserName", "DefaultDomainName", "DefaultPassword")) {
    Remove-ItemProperty -Path $wl -Name $n -ErrorAction SilentlyContinue
}
$pwStaged = Join-Path $scriptDir "winlogon_pw.txt"
if (Test-Path -LiteralPath $pwStaged) { Remove-Item -LiteralPath $pwStaged -Force }
Write-Host "  已移除自动登录项与预置密码文件。" -ForegroundColor Green

Step "5/6 删除本机配置、凭据与日志..."
$dataFiles = @("config.json", "password.enc", "auth.log", "version.txt", "winlogon_pw.txt")
foreach ($f in $dataFiles) {
    $p = Join-Path $scriptDir $f
    if (Test-Path -LiteralPath $p) {
        Remove-Item -LiteralPath $p -Force
        Write-Host "  已删除 $f" -ForegroundColor Green
    }
}
$upd = Join-Path $scriptDir "_update"
if (Test-Path -LiteralPath $upd) { Remove-Item -LiteralPath $upd -Recurse -Force -ErrorAction SilentlyContinue }
Get-ChildItem -LiteralPath $scriptDir -Filter "*.bak*" -Force -ErrorAction SilentlyContinue |
    Remove-Item -Force -ErrorAction SilentlyContinue

Step "6/6 收尾..."
if ($KeepFiles) {
    Write-Host "  已保留程序文件目录：$scriptDir" -ForegroundColor Yellow
} else {
    # 结束从本目录启动的配置工具等进程，避免文件占用导致目录删不掉
    Get-Process -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and $_.Path.StartsWith($scriptDir, [StringComparison]::OrdinalIgnoreCase) } |
        Stop-Process -Force -ErrorAction SilentlyContinue

    # 由独立进程在本脚本退出后延迟删除整个安装目录（含本脚本）
    $cleanup = Join-Path $env:TEMP "campus_uninstall_cleanup.cmd"
    $cleanupLines = @(
        "@echo off",
        "timeout /t 2 /nobreak >nul",
        "rd /s /q `"$scriptDir`"",
        "del /q `"%~f0`""
    )
    [IO.File]::WriteAllText($cleanup, ($cleanupLines -join "`r`n"), [Text.Encoding]::Default)
    Start-Process cmd.exe -ArgumentList "/c", "`"$cleanup`"" -WindowStyle Hidden
    Write-Host "  安装目录将在窗口关闭后自动删除。" -ForegroundColor Green
}

Write-Host "`n卸载完成。" -ForegroundColor Green
if (-not $NoPause) { Read-Host "按回车退出" }
