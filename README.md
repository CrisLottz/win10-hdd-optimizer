# win10-hdd-optimizer

A PowerShell script that speeds up a **Windows 10** PC running on a mechanical hard drive: it removes preinstalled apps, cuts telemetry and turns off services that keep the disk busy.

> **Tested scope:** Windows 10 Pro 22H2 on **one** machine (Dell Latitude 3480, 16 GB RAM, 5400 rpm HDD). It has not been tested on Windows Home, on other languages or on other hardware. The on-screen messages are in Spanish.
>
> It disables system services and edits the registry. **Run it with `-DryRun` first**, read what it would do, and use it at your own risk.

## What it does

| Area | Changes |
|---|---|
| Telemetry and ads | 23 registry policies (telemetry to the minimum, no Windows tips, ads, Cortana, web search in Start, activity history, Game DVR, news feed) and 16 telemetry domains blocked in `hosts` |
| Services | Disables 17 services (diagnostics, error reporting, Xbox, Maps, geolocation, Fax…). **HDD only:** also `SysMain` and `WSearch` |
| Scheduled tasks | Disables 16 telemetry and diagnostic tasks |
| Apps | Removes preinstalled Store apps (Xbox, News, Weather, Teams, Solitaire, third-party promos…). Keeps Store, Calculator, Sticky Notes, Snip & Sketch, Mail/Calendar and Photos |
| OneDrive | Uninstalls it and blocks its sync policy |
| Per user | Visual effects to "best performance" (keeps font smoothing), no suggestions in Start and the lock screen, no Edge/OneDrive autostart. Applied to **every existing profile and to new ones** |
| Disk | **HDD only:** stops NTFS from writing the last-access time. Any disk: Defender scans run at low CPU priority |
| Safety | Creates a restore point first, saves the original service and task state, and writes a log |

## What it does NOT do

- It does **not** touch Windows Update or Microsoft Defender (Defender stays on).
- It does **not** change the power plan (forcing "High performance" raises heat).
- It does **not** disable background apps globally, so Mail keeps notifying.
- It does **not** remove Edge.

## Usage

Run from an elevated PowerShell, or double-click `run.bat` (it asks for administrator rights itself):

```powershell
.\optimize-windows.ps1 -DryRun    # shows what it would do, changes nothing
.\optimize-windows.ps1            # applies the changes
.\optimize-windows.ps1 -Revert    # undoes services, tasks, hosts and policies
```

| Parameter | Meaning |
|---|---|
| `-DryRun` | Simulate only |
| `-Revert` | Restore services, tasks, `hosts` and policies from the saved backups |
| `-Storage Auto\|HDD\|SSD` | Disk type. `Auto` detects it; if it cannot, the PC is treated as an SSD (HDD-only tweaks skipped) |
| `-Yes` | Do not ask for confirmations |
| `-NoRestart` | Do not offer a restart at the end |

On Windows 11 it warns and asks for confirmation, because the app list and some Start/taskbar settings are for Windows 10.

Logs and backups: `C:\ProgramData\OptimizeWindows`.

## Limits of `-Revert`

It restores services, scheduled tasks, the `hosts` file and the policies it set. It does **not** reinstall removed apps (get them from the Microsoft Store) and does **not** undo the per-user visual and privacy settings. The restore point it creates covers the rest.

## Manual step

In Edge, open `edge://settings/system` and turn off startup boost and background running. Setting it by policy would show "managed by your organization".

## License

[MIT](LICENSE)
