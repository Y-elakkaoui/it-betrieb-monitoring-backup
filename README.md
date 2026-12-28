# IT Operations for a Small Business: Monitoring and Backup

[![Abnahmetest](https://github.com/Y-elakkaoui/it-betrieb-monitoring-backup/actions/workflows/abnahmetest.yml/badge.svg)](https://github.com/Y-elakkaoui/it-betrieb-monitoring-backup/actions/workflows/abnahmetest.yml)

**Language:** English | [Deutsch](README.de.md)

A small company network with Linux servers that is monitored and backed up: **Checkmk** reports outages by email before employees call the help desk, and **restic** backs up the company data, encrypted, following the **3-2-1 rule**, with one copy that cannot be deleted. An automated acceptance test causes real failures and checks that monitoring and restore actually work.

> **Status:** Acceptance test passed on 2026-12-05: **27 of 27 checks**, see [Acceptance test](#8-acceptance-test). The test also runs on GitHub Actions after every change and passes there with 27 of 27 as well.

> **Note:** The lab was built and tested with AI assistance (Claude). The documentation follows the structure of a German IHK project report (the final exam project of an IT apprenticeship). Names inside the lab (services, test output, file names) are in German, as they would be in a German company.

![Checkmk: all hosts](screenshots/02-hosts.png)

## Contents

1. [Starting point](#1-starting-point)
2. [Goals](#2-goals)
3. [Network diagram](#3-network-diagram)
4. [Choice of tools](#4-choice-of-tools)
5. [Implementation](#5-implementation)
6. [Project plan and costs](#6-project-plan-and-costs)
7. [Usage](#7-usage)
8. [Acceptance test](#8-acceptance-test)
9. [Limitations](#9-limitations)
10. [Conclusion and next steps](#10-conclusion-and-next-steps)

## 1 Starting point

A fictional company with 15 employees runs a file server and an intranet. The analysis of the current state shows three weaknesses:

| Area | Current state | Risk |
|---|---|---|
| Monitoring | None. Outages are noticed only when employees call. | Long downtimes, IT reacts instead of preventing |
| Backup | Manually to a USB drive, whenever someone remembers | Data loss, no offsite copy, ransomware also hits the drive |
| Restore | Never tested | Nobody knows whether the backup works in an emergency |

## 2 Goals

| No. | Requirement | Solution | Evidence |
|---|---|---|---|
| G1 | Service outages are detected automatically | Checkmk checks servers, services, data disk and backup every minute | Tests 6.1, 6.4, 6.6 |
| G2 | IT is alerted by email | Notification to it-admin@firma.internal | Test 6.2 |
| G3 | Daily automatic backup | restic via cron job every night at 02:00 | Test 4.1, run started directly in the test |
| G4 | 3-2-1 rule | Original on srv-file, backup on srv-backup, copy on offsite | Tests 4.2, 4.3 |
| G5 | Protection against ransomware and theft | Backup encrypted, offsite copy append-only | Tests 4.4, 4.5 |
| G6 | Restore is proven | File deleted, restored, checksum compared, also with the backup server down | Tests 5.1–5.3 |
| G7 | A missing backup is noticed | Checkmk monitors the age of the last backup | Tests 4.6, 6.8, 6.9 |

## 3 Network diagram

```text
                LAN 10.20.0.0/24                                    WAN 10.99.0.0/24
 ┌──────────────────────────────────────────────────────────┐       ┌─────────────────────┐
 │  monitoring   .10  Checkmk Community 2.5 ─────────────────┼───────┼─ .5                 │
 │  srv-file     .21  Samba, restic, Checkmk agent ──────────┼───────┼─ .21                │
 │  srv-web      .22  nginx (intranet), Checkmk agent        │       │  offsite  .10       │
 │  srv-backup   .30  restic REST server                     │       │  restic REST server │
 │  mailpit      .25  mail server for alert emails           │       │  append-only        │
 │  pc01        .100  workstation for the tests              │       └─────────────────────┘
 └──────────────────────────────────────────────────────────┘
```

| Host | Role | Monitoring in Checkmk |
|---|---|---|
| srv-file | File server (share `daten`) and backup client | Agent: CPU, RAM, network, disk I/O, Samba, data disk, backup |
| srv-web | Intranet with nginx | Agent: CPU, RAM, network, disk I/O, intranet website |
| srv-backup | On-site backup target | Ping |
| offsite | Offsite backup target, append-only | Ping |

## 4 Choice of tools

**Monitoring:** Checkmk, Zabbix and PRTG compared.

| Criterion | Checkmk Community | Zabbix | PRTG |
|---|---|---|---|
| License cost | none | none | paid above a certain number of sensors |
| Setup | services are discovered automatically | templates per host needed | automatic, Windows only |
| Use in Germany | high, vendor based in Munich | high | high |
| Custom checks | local checks, simple shell scripts | items and scripts | script sensors |

Decision: **Checkmk Community**, because it is free, finds services on its own and allows custom checks with a few lines of shell.

**Backup:** restic, BorgBackup and Veeam compared.

| Criterion | restic | BorgBackup | Veeam Agent for Linux |
|---|---|---|---|
| License cost | none | none | free edition with limits |
| Encryption | always, AES-256 | optional | optional |
| Backup over the network | REST server, SFTP, S3 | SSH | repository server |
| Append-only target (ransomware protection) | REST server with `--append-only` | `borg serve --append-only` | hardened repository |

Decision: **restic with REST server**, because backups are always encrypted, a single program is enough, and the REST server has an append-only mode.

## 5 Implementation

### 5.1 File server (srv-file)

Samba with a share `daten` for the user `anna`: SMB2 or newer only, no guest access, no anonymous login, encryption preferred. See [smb.conf](srv-file/smb.conf).

### 5.2 Monitoring (Checkmk)

[setup.sh](scripts/setup.sh) configures Checkmk entirely through its **REST API**, without clicking:

1. Install the Checkmk agent on srv-file and srv-web
2. Create the hosts, srv-backup and offsite without an agent (ping only)
3. Run service discovery and activate the changes
4. Set the administrator's email address and contact group for alerts

On top of the standard checks there are four custom **local checks**, short shell scripts shipped with the agent:

| Service | Script | OK | WARN | CRIT |
|---|---|---|---|---|
| Samba Dateifreigabe | [samba](srv-file/local-checks/samba) | smbd running | – | smbd not running |
| Datenplatte /srv/daten | [datenplatte](srv-file/local-checks/datenplatte) | below 80 % | from 80 % | from 90 % |
| Datensicherung | [datensicherung](srv-file/local-checks/datensicherung) | younger than 26 h | from 26 h | from 50 h or none |
| Intranet-Webseite | [intranet](srv-web/local-checks/intranet) | HTTP 200 | – | any other response |

The backup threshold is 26 instead of 24 hours, so a run that takes a little longer does not cause a false alarm.

### 5.3 Backup (restic, 3-2-1 rule)

| Copy | Location | Medium | Protection |
|---|---|---|---|
| 1 Original | srv-file | server's data disk | – |
| 2 Backup | srv-backup | separate on-site server | encrypted, keeps 7 daily, 4 weekly, 6 monthly snapshots |
| 3 Offsite copy | offsite | different network | encrypted, **append-only**: an attacker who takes over srv-file cannot delete this copy |

What [backup.sh](srv-file/backup.sh) does, every night at 02:00 via [cron job](srv-file/crontab):

1. Back up `/srv/daten` to srv-backup
2. Remove old snapshots according to the retention policy
3. Check the repository for errors (`restic check`)
4. Copy new snapshots to offsite
5. Save the time of success, which Checkmk monitors

If any step fails, the timestamp is not updated, and Checkmk reports the backup after 26 hours at the latest.

### 5.4 Passwords

[setup.sh](scripts/setup.sh) generates all passwords randomly in `.env`. The file is not in the repository. Without the restic password the backups cannot be read, so it also belongs in a password manager or a sealed envelope in the safe.

## 6 Project plan and costs

**Time plan** based on the frame of the IHK final exam project (40 hours):

| Phase | Content | Hours |
|---|---|---|
| Analysis | Current state, requirements | 4 |
| Planning | Tool choice, network diagram, test plan | 6 |
| Implementation | Servers, Checkmk, backup, automation | 16 |
| Testing | Acceptance test, troubleshooting | 6 |
| Documentation | README, evidence | 8 |
| **Total** | | **40** |

**Costs:** All software used is open source, license costs are €0. In a real company, a server or VM for srv-backup and offsite storage would be added, for example a second site or cloud storage in Germany.

## 7 Usage

Requires: Docker (Docker Desktop on Windows), a Bash shell (Linux, WSL or Git Bash) and about 6 GB of free RAM.

```bash
./lab.sh up      # generate passwords, start containers, configure Checkmk, first backup (about 10 minutes the first time)
./lab.sh test    # acceptance test, result in nachweise/abnahmetest.txt
./lab.sh down    # remove everything
```

| Interface | Address | Login |
|---|---|---|
| Checkmk | http://localhost:8080/cmk/ | `cmkadmin`, password `CMK_PASSWORD` in `.env` |
| Mailpit (alert emails) | http://localhost:8025 | – |

Both interfaces are only reachable from your own computer.

## 8 Acceptance test

[abnahmetest.sh](tests/abnahmetest.sh) checks every requirement and causes real failures to do so. Log: [nachweise/abnahmetest.txt](nachweise/abnahmetest.txt).

| No. | Check | Result |
|---|---|---|
| **1** | **Basic operation** | |
| 1.1 | All 7 containers running | passed |
| 1.2 | Checkmk: all 4 hosts reachable | passed |
| 1.3 | Checkmk: all 25 services OK | passed |
| **2** | **File share** | |
| 2.1 | Anna reads the customer list from pc01 | passed |
| 2.2 | Anna saves a new file | passed |
| 2.3 | Wrong password is rejected | passed |
| 2.4 | Anonymous access is rejected | passed |
| **3** | **Intranet** | |
| 3.1 | pc01 opens the intranet | passed |
| 3.2 | Server header without version number | passed |
| **4** | **Backup** | |
| 4.1 | Backup run without errors ([log](nachweise/sicherungslauf.txt)) | passed |
| 4.2 | Backup present on srv-backup | passed |
| 4.3 | Copy present on offsite | passed |
| 4.4 | Backup is encrypted: customer name not in plain text on srv-backup | passed |
| 4.5 | offsite is append-only: deletion refused with `403 Forbidden` ([log](nachweise/offsite-loeschversuch.txt)) | passed |
| 4.6 | Checkmk: backup OK | passed |
| **5** | **Restore** | |
| 5.1 | Customer list deleted by accident | passed |
| 5.2 | Restored from srv-backup, SHA256 checksum identical | passed |
| 5.3 | srv-backup stopped, restored from offsite, checksum identical | passed |
| **6** | **Alerting** | |
| 6.1 | nginx stopped: Checkmk reports the intranet as CRIT | passed |
| 6.2 | Alert email delivered to it-admin@firma.internal | passed |
| 6.3 | nginx started: OK again | passed |
| 6.4 | Samba stopped: Checkmk reports CRIT | passed |
| 6.5 | Samba started: OK again | passed |
| 6.6 | Data disk filled with 59 MB: Checkmk reports CRIT | passed |
| 6.7 | Space freed: OK again | passed |
| 6.8 | Last backup 3 days old (simulated): Checkmk reports CRIT | passed |
| 6.9 | New backup: OK again | passed |

### Alert: intranet down

![Checkmk reports the intranet as CRIT](screenshots/04-alarm-intranet.png)

### Alert email

![Alert email in Mailpit](screenshots/05-alarm-mail.png)

### Alert: data disk full

![Checkmk reports the data disk as CRIT](screenshots/06-alarm-datenplatte.png)

### Alert: backup outdated

![Checkmk reports the backup as CRIT](screenshots/07-alarm-datensicherung.png)

### Services of srv-file in normal operation

![Services of srv-file](screenshots/03-dienste-srv-file.png)

## 9 Limitations

- **Containers instead of VMs:** The servers run as Docker containers. The configuration of Samba, nginx, restic and Checkmk is the same as on real servers, but there is no systemd, no separate kernel and no real disks.
- **Agent without TLS:** In a container without systemd, the Checkmk agent runs in simple pull mode via `socat`, unencrypted. On a real server, the agent package is installed and registered with the Checkmk server over TLS using `cmk-agent-ctl register`.
- **offsite on the same machine:** The offsite target sits in its own network, but on the same Docker host. In a company it would be at another site or in a data center.
- **Emails stay in the lab:** Mailpit accepts and displays all emails instead of sending them.
- **Data disk in RAM:** `/srv/daten` is a 64 MB tmpfs, so the fill test is quick. After a restart of srv-file its content is gone, the backup remains.
- **Cron job not waited for:** The acceptance test starts `backup.sh` directly instead of waiting for 02:00. The [crontab](srv-file/crontab) entry is in place, but its nightly run is not part of the test.
- **A single Checkmk server:** If it fails, there are no alerts. Checkmk is not monitored from outside.

## 10 Conclusion and next steps

All seven requirements are implemented and proven by the acceptance test. The most important result is not the backup itself, but the proof that it can be restored, even when the backup server is down.

Next steps:

1. Join srv-file to the Active Directory from [windows-server-ad-lab](https://github.com/Y-elakkaoui/windows-server-ad-lab), so employees log in with their domain account
2. Install the agent on real VMs as a package and register it with TLS
3. Monitor the Checkmk server and the backup from a second machine
4. Practise a full restore to an empty server once a quarter
