<p align="center">
  <img src="docs/brand/win10-hdd-optimizer_logo_512.png" alt="The win10-hdd-optimizer logo: a striped hard drive whose spindle is an eye" width="140">
</p>

<h1 align="center">win10-hdd-optimizer</h1>

<p align="center">
  <b>Windows 10, faster on a mechanical hard drive.</b><br>
  One PowerShell script that removes preinstalled apps, cuts telemetry<br>
  and turns off the services that keep the disk busy.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/github/license/CrisLottz/win10-hdd-optimizer?label=license&style=flat-square&color=8C1D33"></a>
  <img alt="tested on: Windows 10 Pro 22H2" src="https://img.shields.io/badge/tested%20on-Windows%2010%20Pro%2022H2-8C1D33?style=flat-square">
  <a href="#usage"><img alt="preview first: -DryRun" src="https://img.shields.io/badge/preview%20first---DryRun-8C1D33?style=flat-square"></a>
  <a href="#limits-of--revert"><img alt="undo: -Revert" src="https://img.shields.io/badge/undo---Revert-8C1D33?style=flat-square"></a>
</p>

<p align="center">
  <a href="https://learn.microsoft.com/powershell/"><img alt="PowerShell" src="https://img.shields.io/badge/PowerShell-2A2E35?style=for-the-badge"></a>
  <img alt="Batch" src="https://img.shields.io/badge/Batch-2A2E35?style=for-the-badge">
  <img alt="Windows Registry" src="https://img.shields.io/badge/Windows%20Registry-2A2E35?style=for-the-badge">
</p>

<p align="center">
  <a href="#what-it-does">What it does</a> ·
  <a href="#what-it-does-not-do">What it doesn't do</a> ·
  <a href="#usage">Usage</a> ·
  <a href="#limits-of--revert">Limits of -Revert</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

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

## More projects

<table>
  <tr>
    <td width="33%" valign="top">
      <a href="https://github.com/CrisLottz/wifi-recon-audit"><img src="https://raw.githubusercontent.com/CrisLottz/wifi-recon-audit/main/docs/brand/wifi-recon-audit_social_preview.jpg" alt="wifi-recon-audit"></a><br>
      <a href="https://github.com/CrisLottz/wifi-recon-audit"><b>wifi-recon-audit</b></a><br>
      See every device on your own Wi-Fi, and what it leaves open.
    </td>
    <td width="33%" valign="top">
      <a href="https://github.com/CrisLottz/wayfinder"><img src="https://raw.githubusercontent.com/CrisLottz/wayfinder/main/docs/brand/wayfinder_social_preview.jpg" alt="Wayfinder"></a><br>
      <a href="https://github.com/CrisLottz/wayfinder"><b>Wayfinder</b></a><br>
      A local voice agent for Windows: ask it where something is and it shows you.
    </td>
    <td width="33%" valign="top">
      <a href="https://github.com/CrisLottz/herdr-dashboard"><img src="https://raw.githubusercontent.com/CrisLottz/herdr-dashboard/main/docs/brand/herdr-dashboard_social_preview.jpg" alt="herdr-dashboard"></a><br>
      <a href="https://github.com/CrisLottz/herdr-dashboard"><b>herdr-dashboard</b></a><br>
      A Herdr plugin: your agents, dev ports, worktrees and system stats, live.
    </td>
  </tr>
</table>

## License

[MIT](LICENSE)
