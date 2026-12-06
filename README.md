# 🛡️ Linux Admin & Cybersecurity Bash Scripts

> A growing collection of Bash scripts for **Linux system administration** and **Cybersecurity automation** — built as I master the Cyber world.

[![Bash](https://img.shields.io/badge/Shell-Bash-green?logo=gnu-bash)](https://www.gnu.org/software/bash/)
[![Linux](https://img.shields.io/badge/Platform-Linux-blue?logo=linux)](https://kernel.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Cybersecurity](https://img.shields.io/badge/Focus-Cybersecurity-red?logo=hackthebox)](https://github.com/ACESVAGE/linux-admin-scripts)
[![Scripts](https://img.shields.io/badge/Scripts-6%2F30-brightgreen)](ROADMAP.md)

---

## 📁 Repository Structure

```
linux-admin-scripts/
│
├── admin/                  # System administration scripts
│   ├── user-management/    # Create, delete, manage users & groups
│   ├── disk-management/    # Disk usage, cleanup, partitioning
│   ├── network/            # Network config, monitoring, diagnostics
│   ├── backup/             # Backup and restore automation
│   └── monitoring/         # System health, logs, resource monitoring
│
├── cybersecurity/          # Cybersecurity & ethical hacking scripts
│   ├── recon/              # Reconnaissance & information gathering
│   ├── network-scanning/   # Port scanning, host discovery
│   ├── hardening/          # System hardening & security config
│   ├── log-analysis/       # Log parsing & threat detection
│   └── ctf/                # CTF (Capture The Flag) helper scripts
│
├── utils/                  # Shared utility functions & helpers
│
└── docs/                   # Notes, references, and cheat sheets
```

---

## 🚀 Scripts

| # | Script | Category | Description | Status |
|---|--------|----------|-------------|--------|
| 01 | [user_management.sh](admin/user-management/user_management.sh) | System Admin | Interactive user & group management, passwords, sudo policies | ✅ Done |
| 02 | [disk_management.sh](admin/disk-management/disk_management.sh) | System Admin | Storage diagnostics, disk cleanup, mounts, partitions & quotas | ✅ Done |
| 03 | [network_management.sh](admin/network/network_management.sh) | System Admin | Network interfaces, diagnostics, DNS, open ports & firewall | ✅ Done |
| 04 | [backup_restore.sh](admin/backup/backup_restore.sh) | System Admin | Tar archives, incremental backups, rsync mirrors, checksums & cron | ✅ Done |
| 05 | [system_monitor.sh](admin/monitoring/system_monitor.sh) | System Admin | System overview, CPU/RAM/Swap bars, disk I/O, vmstat, process manager, live dashboard & watchdog alerts | ✅ Done |
| 06 | [log_manager.sh](admin/monitoring/log_manager.sh) | System Admin | /var/log audit, journalctl explorer, live tail, regex threat search, auth summary, logrotate & archiving | ✅ Done |

---

## ⚡ Quick Start

```bash
# Clone the repository
git clone https://github.com/ACESVAGE/linux-admin-scripts.git
cd linux-admin-scripts

# Make a script executable
chmod +x script-name.sh

# Run a script
./script-name.sh
```

---

## 🔐 Disclaimer

> All cybersecurity scripts in this repository are intended for **educational purposes** and **authorized testing only**.
> Always ensure you have **explicit permission** before running any security tools against a system or network.
> The author is not responsible for misuse of any scripts in this repository.

---

## 📚 Learning Journey

This repository tracks my hands-on journey into:
- 🖥️ **Linux System Administration** — automation, configuration, and management
- 🔐 **Cybersecurity** — ethical hacking, penetration testing, and defense
- 🛠️ **Bash Scripting** — writing efficient, reusable shell scripts

---

## 📫 Connect

- GitHub: [@ACESVAGE](https://github.com/ACESVAGE)

---

*Scripts are regularly updated as new skills are acquired. ⭐ Star the repo to follow along!*