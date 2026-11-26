## FormatTimer

Runs a full `format.com` on a volume, then logs the duration, the volume size, and the average write rate.

Run it from an elevated prompt. `format.com` requires an administrator.

```powershell
# PowerShell
Set-ExecutionPolicy RemoteSigned
Unblock-File -Path "C:\FormatTimer\FormatTimer.ps1"
& "C:\FormatTimer\FormatTimer.ps1" -V Z -FS NTFS
```

```
# cmd
powershell.exe -File "C:\FormatTimer\FormatTimer.ps1" -V Z -FS NTFS
```
