# Set-ExecutionPolicy RemoteSigned
# Unblock-File -Path "C:\FormatTimer\FormatTimer.ps1"
# & "C:\FormatTimer\FormatTimer.ps1" -V Z -FS NTFS
# "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -File "C:\FormatTimer\FormatTimer.ps1" -V Z -FS NTFS
Param ([string]$V,[string]$FS)

$LogDir = "C:\FormatTimer"

$Stop = $false
if ($V) {
    if ($V.Length -ne 1) {
        Write-Host "-V must be 1 letter"
        $Stop = $true
    } elseif ($V -notmatch '^[A-Za-z]$') {
        Write-Host "-V must be a volume letter A-Z"
        $Stop = $true
    }
} else {
    Write-Host "-V is required"
    $Stop = $true
}

if ($FS) {
    if (@("FAT16", "FAT32", "NTFS") -notcontains $FS) {
        Write-Host "-FS must be FAT16, FAT32, or NTFS"
        $Stop = $true
    }
} else {
    Write-Host "-FS is required"
    $Stop = $true
}

if ($Stop) {
    Write-Host "PowerShell> & ""C:\FormatTimer\FormatTimer.ps1"" -V Z -FS NTFS"
    Write-Host "CMD> ""powershell.exe"" -File ""C:\FormatTimer\FormatTimer.ps1"" -V Z -FS NTFS"
    Exit    
}

$FORMAT_ISO_8601 = "yyyy-MM-ddTHHmmss"
#$REGEX_ISO_8601 = "\d{4}-\d{2}-\d{2}T\d{2}\d{2}\d{2}"
$DateTimeStart = Get-Date -format $FORMAT_ISO_8601
$LogFile = "FormatTimer$($V).log"

if (!(Test-Path -Path "$($LogDir)\$($LogFile)" -PathType Leaf)) {
    if (!(Test-Path -Path "$($LogDir)" -PathType Container)) {
        try {
            New-Item -Path "$($LogDir)" -ItemType "directory" -ErrorAction Stop
        }
        catch {
            Write-Host($Error[0].Exception.GetType().FullName)
            Write-Host($PSItem.ToString())
            Exit
        }
    }
}
Function LogWrite {
    Param ([string]$LogString)
    Add-content "$($LogDir)\$($LogFile)" -value $LogString
    Write-Host $LogString
}

LogWrite("")
LogWrite("Volume $($V): format start $($DateTimeStart)")
# Redirect format's stdout so its "NN percent completed." progress can be parsed.
# stdin is NOT redirected, so the user still answers format's prompts in this console.
# Output is echoed one character at a time so prompts (which have no newline) appear immediately.
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = "C:\Windows\System32\format.com"
$psi.Arguments = "$($V): /v: /fs:$($FS)"
$psi.WorkingDirectory = $LogDir
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.StandardOutputEncoding = [System.Text.Encoding]::GetEncoding([Console]::OutputEncoding.CodePage)
$FormatProcess = [System.Diagnostics.Process]::Start($psi)

$NextMilestone = 10
# Milestone percentage (0, 10, 20 ... 100) -> DateTime it was reached.
# 0 is set by the first progress line, so time spent at format's prompts is excluded from all timings.
$MilestoneTimes = @{}
$Line = New-Object System.Text.StringBuilder
while (($Code = $FormatProcess.StandardOutput.Read()) -ne -1) {
    $Char = [char]$Code
    [Console]::Write($Char)
    if ($Char -eq "`r" -or $Char -eq "`n") {
        if ($Line.ToString() -match '(\d+)\s+percent completed') {
            $Percent = [int]$Matches[1]
            # One timestamp per progress line, so milestones crossed together get identical times.
            $Now = Get-Date
            if (-not $MilestoneTimes.ContainsKey(0)) {
                $MilestoneTimes[0] = $Now
                Add-Content "$($LogDir)\$($LogFile)" -Value "Volume $($V): 0 percent at $($MilestoneTimes[0].ToString($FORMAT_ISO_8601))"
            }
            # Format can skip values, so log every milestone at or below the current percentage.
            while ($NextMilestone -le 100 -and $Percent -ge $NextMilestone) {
                $MilestoneTimes[$NextMilestone] = $Now
                $ElapsedMinutes = [math]::Round(($Now - $MilestoneTimes[0]).TotalMinutes, 0)
                Add-Content "$($LogDir)\$($LogFile)" -Value "Volume $($V): $($NextMilestone) percent at $($Now.ToString($FORMAT_ISO_8601)) ($($ElapsedMinutes) minutes)"
                $NextMilestone += 10
            }
        }
        [void]$Line.Clear()
    } else {
        [void]$Line.Append($Char)
    }
}
$FormatProcess.WaitForExit()

$StopTime = Get-Date
$DateTimeStop = $StopTime.ToString($FORMAT_ISO_8601)
# Time from 0 percent; fall back to the script's start time if no progress line was seen (e.g. non-English Windows).
if ($MilestoneTimes.ContainsKey(0)) {
    $TimerStart = $MilestoneTimes[0]
} else {
    $TimerStart = [DateTime]::ParseExact($DateTimeStart, $FORMAT_ISO_8601, $null)
}
$Duration = New-TimeSpan -Start $TimerStart -End $StopTime
$DurationSeconds = $Duration.TotalSeconds
LogWrite("Volume $($V): format duration $([math]::Round($DurationSeconds / 60, 0)) minutes at $($DateTimeStop)")

$Volume = Get-WmiObject Win32_LogicalDisk -Filter "DeviceID=""$($V):""" | Select-Object Size
$VolumeMiB = [math]::Round($Volume.Size / 1MB, 0)
$VolumeGiB = [math]::Round($Volume.Size / 1GB, 1)
LogWrite("Volume $($V): size $($VolumeMiB) MiB or $($VolumeGiB) GiB.")
LogWrite("Volume $($V): average format rate $([math]::Round($VolumeMiB / $DurationSeconds, 0)) MiB/s or $([math]::Round((($VolumeMiB * 1048576 * 8) / 1000000000) / $DurationSeconds, 1)) Gbps.")

# Each 10% segment covers one tenth of the volume.
$SegmentMiB = $VolumeMiB / 10
for ($Milestone = 10; $Milestone -le 100; $Milestone += 10) {
    $SegmentStart = $MilestoneTimes[$Milestone - 10]
    $SegmentEnd = $MilestoneTimes[$Milestone]
    if ($null -eq $SegmentStart -or $null -eq $SegmentEnd) {
        LogWrite("Volume $($V): segment $($Milestone - 10)-$($Milestone)% rate unavailable (milestone not reported).")
        continue
    }
    $SegmentSeconds = ($SegmentEnd - $SegmentStart).TotalSeconds
    if ($SegmentSeconds -le 0) {
        LogWrite("Volume $($V): segment $($Milestone - 10)-$($Milestone)% rate unavailable (no measurable time; format skipped past this milestone).")
        continue
    }
    LogWrite("Volume $($V): segment $($Milestone - 10)-$($Milestone)% average format rate $([math]::Round($SegmentMiB / $SegmentSeconds, 0)) MiB/s or $([math]::Round((($SegmentMiB * 1048576 * 8) / 1000000000) / $SegmentSeconds, 1)) Gbps.")
}
