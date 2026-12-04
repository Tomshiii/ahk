$key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
$new = if ((Get-ItemProperty $key).ShowSuperHidden -eq 1) { 0 } else { 1 }
Set-ItemProperty $key -Name ShowSuperHidden -Value $new -Type DWord
"ShowSuperHidden is now: $new"

Add-Type -Namespace Win32 -Name Msg -MemberDefinition @'
[DllImport("user32.dll")]
public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
'@

# Refresh every open Explorer window
(New-Object -ComObject Shell.Application).Windows() | ForEach-Object {
    [Win32.Msg]::PostMessage([IntPtr]$_.HWND, 0x111, [IntPtr]41504, [IntPtr]::Zero) | Out-Null
}

Add-Type -Namespace Win32 -Name Find -MemberDefinition @'
[DllImport("user32.dll", CharSet=CharSet.Auto)]
public static extern IntPtr FindWindow(string cls, string title);
'@
$prog = [Win32.Find]::FindWindow("Progman", $null)
[Win32.Msg]::PostMessage($prog, 0x111, [IntPtr]41504, [IntPtr]::Zero) | Out-Null