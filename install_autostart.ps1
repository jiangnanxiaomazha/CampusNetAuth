<#
.SYNOPSIS
    校园网自动认证 - 安装持续认证（计划任务）
.DESCRIPTION
    注册 CampusNetAutoAuth 计划任务：登录时、WiFi 关联时（WLAN 8000 事件）、每 1 分钟各触发一次。
    需要管理员权限，双击 install_autostart.cmd 会自动申请提权。
#>

param([switch]$NoPause)

$ErrorActionPreference = "Stop"
$TaskName = "CampusNetAutoAuth"

# ===== 自动提权 =====
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "需要管理员权限，正在申请提权..." -ForegroundColor Yellow
    Start-Process powershell.exe -Verb RunAs -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $PSCommandPath)
    exit 0
}

$installDir = $PSScriptRoot
$exePath = Join-Path $installDir "campus_auth.exe"
if (-not (Test-Path -LiteralPath $exePath)) {
    Write-Host "未找到 campus_auth.exe，请确认本脚本与它放在同一目录。" -ForegroundColor Red
    Read-Host "按回车退出"
    exit 1
}

# ===== 1. 生成启动脚本到纯英文路径 =====
# 放在 ProgramData 而不是用户目录，避免中文用户名/中文安装路径被任务 XML 按 GBK 错误解码
$vbsDir = "C:\ProgramData\CampusAuth"
New-Item -ItemType Directory -Path $vbsDir -Force | Out-Null
$vbsPath = Join-Path $vbsDir "campus_autostart.vbs"
$vbsContent = 'Set sh = CreateObject("WScript.Shell")' + "`r`n" + 'sh.Run Chr(34) & "' + $exePath + '" & Chr(34), 0, False' + "`r`n"
[IO.File]::WriteAllText($vbsPath, $vbsContent, [Text.Encoding]::Unicode)
Write-Host "已生成启动脚本：$vbsPath" -ForegroundColor Green

# ===== 2. 移除启动文件夹里的旧自启项，避免两套并行 =====
$startupDir = [Environment]::GetFolderPath("Startup")
$oldVbs = Join-Path $startupDir "校园网自动认证.vbs"
if (Test-Path -LiteralPath $oldVbs) {
    Remove-Item -LiteralPath $oldVbs -Force
    Write-Host "已移除旧的启动文件夹自启项（避免重复运行）" -ForegroundColor Green
}

# ===== 3. 注册计划任务 =====
$userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$startTime = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss")
$taskXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Author>$env:USERDOMAIN\$env:USERNAME</Author>
    <Description>校园网自动认证：登录时、WiFi 关联时、每分钟兜底</Description>
  </RegistrationInfo>
  <Principals>
    <Principal id="Author">
      <UserId>$userSid</UserId>
      <LogonType>InteractiveToken</LogonType>
    </Principal>
  </Principals>
  <Settings>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
    <Hidden>true</Hidden>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <UseUnifiedSchedulingEngine>true</UseUnifiedSchedulingEngine>
  </Settings>
  <Triggers>
    <LogonTrigger>
      <UserId>$userSid</UserId>
    </LogonTrigger>
    <EventTrigger>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="Microsoft-Windows-WLAN-AutoConfig/Operational"&gt;&lt;Select Path="Microsoft-Windows-WLAN-AutoConfig/Operational"&gt;*[System[EventID=8000]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
    </EventTrigger>
    <TimeTrigger>
      <StartBoundary>$startTime</StartBoundary>
      <Repetition>
        <Interval>PT1M</Interval>
      </Repetition>
    </TimeTrigger>
  </Triggers>
  <Actions Context="Author">
    <Exec>
      <Command>wscript.exe</Command>
      <Arguments>$vbsPath</Arguments>
    </Exec>
  </Actions>
</Task>
"@

Register-ScheduledTask -TaskName $TaskName -Xml $taskXml -Force | Out-Null
Write-Host "已注册计划任务：$TaskName" -ForegroundColor Green

# ===== 4. 立即触发一次，验证链路 =====
Start-ScheduledTask -TaskName $TaskName
Start-Sleep -Seconds 6
$info = Get-ScheduledTask -TaskName $TaskName
Write-Host ("任务状态：" + $info.State + "，触发器数：" + @($info.Triggers).Count) -ForegroundColor Green
Write-Host ""
Write-Host "安装完成：开机登录时、WiFi 关联时自动认证，之后每分钟兜底一次。"
Write-Host "如需停止，运行 uninstall.cmd。"
if (-not $NoPause) { Read-Host "按回车退出" }
