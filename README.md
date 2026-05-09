# Ubuntu Performance Check

A comprehensive system health check script for Ubuntu Linux. It analyzes disk usage, memory pressure, CPU load, GPU state, GNOME Shell extensions, kernel errors, and running services — then provides actionable recommendations.

## What It Checks

| Category | Details |
|---|---|
| **Disk** | Usage %, LVM/partition layout, available space |
| **Memory** | RAM used/available, swap usage, swappiness |
| **CPU** | Load average vs CPU count, top CPU consumers |
| **GPU** | Detected GPU, driver status (AMD/NVIDIA) |
| **GNOME Shell** | Active extensions, memory usage, UI settings (theme, dock opacity) |
| **Systemd Journal** | Disk space used by journal |
| **Kernel** | OOM events, lockups, hung tasks, USB errors |
| **Services** | Docker, Kubernetes, SSH, Snap daemon status |
| **Processes** | Top memory consumers, warnings for >10% usage |

## Usage

```bash
chmod +x ubuntu-performance-check.sh
./ubuntu-performance-check.sh
```

Or pipe to a file for later review:

```bash
./ubuntu-performance-check.sh | tee performance-report.txt
```

## Sample Output

```
╔═══════════════════════════════════════════════╗
║       Ubuntu Performance Check v1.0.0         ║
╚═══════════════════════════════════════════════╝

  Run at: 2026-05-08 20:35:00
  Host:   lenovo-e595
  Kernel: 6.8.0-52-generic

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  DISK USAGE
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  Root partition: 79G used, 143G available (36%)
  ✓ Disk usage is healthy
...
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  SUMMARY & RECOMMENDATIONS
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  Disk:    36% used
  Memory:  52% used
  Extensions: 7 active
  Swappiness: 60
  ✓ System is healthy
```

## Requirements

- **OS**: Ubuntu 20.04+ (may work on other Debian-based distros)
- **Dependencies**: `gsettings`, `journalctl`, `lspci`, `ps`, `free`, `df`, `lsblk`, `dmesg` — all typically pre-installed on Ubuntu
- **Optional**: `gh` (for GitHub integration), `nvidia-smi` (for NVIDIA GPU details)

## Tips

- Run periodically to catch issues early (e.g., via cron)
- The script is read-only — it never modifies your system
- Red/yellow indicators flag areas that need attention
- Share the output when asking for help in forums or issues

## License

MIT
