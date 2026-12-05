# IT-Betrieb für ein KMU: Monitoring und Datensicherung

[![Abnahmetest](https://github.com/Y-elakkaoui/it-betrieb-monitoring-backup/actions/workflows/abnahmetest.yml/badge.svg)](https://github.com/Y-elakkaoui/it-betrieb-monitoring-backup/actions/workflows/abnahmetest.yml)

**Sprache:** Deutsch | [English](README.en.md)

Ein kleines Firmennetz mit Linux-Servern, das überwacht und gesichert wird: **Checkmk** meldet Ausfälle per E-Mail, bevor Mitarbeiter anrufen, und **restic** sichert die Firmendaten verschlüsselt nach der **3-2-1-Regel**, mit einer Kopie, die sich nicht löschen lässt. Ein automatisierter Abnahmetest löst echte Störungen aus und prüft, ob Überwachung und Wiederherstellung funktionieren.

> **Status:** Abnahmetest am 05.12.2026 bestanden: **27 von 27 Prüfungen**, siehe [Abnahmetest](#8-abnahmetest). Der Test läuft bei jeder Änderung auch auf GitHub Actions und besteht dort ebenfalls 27 von 27.

> **Summary (EN):** Full English version: [README.en.md](README.en.md). A small-business network with Linux servers, monitored with Checkmk (email alerts) and backed up with restic following the 3-2-1 rule, including an append-only offsite copy. An automated acceptance test breaks services on purpose, restores deleted data and checks every alert: 27 of 27 checks passed.

> **Hinweis:** Das Lab wurde mit KI-Unterstützung (Claude) aufgebaut und getestet. Die Dokumentation folgt dem Aufbau einer IHK-Projektdokumentation.

![Checkmk: alle Hosts](screenshots/02-hosts.png)

## Inhalt

1. [Ausgangslage](#1-ausgangslage)
2. [Ziele](#2-ziele)
3. [Netzplan](#3-netzplan)
4. [Auswahl der Werkzeuge](#4-auswahl-der-werkzeuge)
5. [Umsetzung](#5-umsetzung)
6. [Projektplanung und Kosten](#6-projektplanung-und-kosten)
7. [Bedienung](#7-bedienung)
8. [Abnahmetest](#8-abnahmetest)
9. [Grenzen](#9-grenzen)
10. [Fazit und Ausblick](#10-fazit-und-ausblick)

## 1 Ausgangslage

Eine fiktive Firma mit 15 Mitarbeitern betreibt einen Dateiserver und ein Intranet. Die Ist-Analyse zeigt drei Schwachstellen:

| Bereich | Ist-Zustand | Risiko |
|---|---|---|
| Überwachung | Keine. Ausfälle fallen erst auf, wenn Mitarbeiter anrufen. | Lange Ausfallzeiten, die IT reagiert statt vorzubeugen |
| Datensicherung | Manuell auf eine USB-Platte, wenn jemand daran denkt | Datenverlust, keine Sicherung außer Haus, Ransomware trifft auch die Platte |
| Wiederherstellung | Nie getestet | Niemand weiß, ob die Sicherung im Ernstfall funktioniert |

## 2 Ziele

| Nr. | Anforderung | Umsetzung | Nachweis |
|---|---|---|---|
| Z1 | Ausfälle von Diensten werden automatisch erkannt | Checkmk prüft jede Minute Server, Dienste, Datenplatte und Sicherung | Tests 6.1, 6.4, 6.6 |
| Z2 | Die IT wird per E-Mail alarmiert | Benachrichtigung an it-admin@firma.internal | Test 6.2 |
| Z3 | Tägliche, automatische Sicherung | restic per Cronjob jede Nacht um 02:00 | Test 4.1, Lauf im Test direkt gestartet |
| Z4 | 3-2-1-Regel | Original auf srv-file, Sicherung auf srv-backup, Kopie auf offsite | Tests 4.2, 4.3 |
| Z5 | Schutz vor Ransomware und Diebstahl | Sicherung verschlüsselt, Kopie auf offsite nur anfügbar (append-only) | Tests 4.4, 4.5 |
| Z6 | Wiederherstellung ist nachgewiesen | Datei gelöscht, wiederhergestellt, Prüfsumme verglichen, auch bei Ausfall des Backup-Servers | Tests 5.1–5.3 |
| Z7 | Eine ausbleibende Sicherung fällt auf | Checkmk überwacht das Alter der letzten Sicherung | Tests 4.6, 6.8, 6.9 |

## 3 Netzplan

```text
                LAN 10.20.0.0/24                                    WAN 10.99.0.0/24
 ┌──────────────────────────────────────────────────────────┐       ┌─────────────────────┐
 │  monitoring   .10  Checkmk Community 2.5 ─────────────────┼───────┼─ .5                 │
 │  srv-file     .21  Samba, restic, Checkmk-Agent ──────────┼───────┼─ .21                │
 │  srv-web      .22  nginx (Intranet), Checkmk-Agent        │       │  offsite  .10       │
 │  srv-backup   .30  restic REST-Server                     │       │  restic REST-Server │
 │  mailpit      .25  Mailserver für Alarm-E-Mails           │       │  append-only        │
 │  pc01        .100  Arbeitsplatz für die Tests             │       └─────────────────────┘
 └──────────────────────────────────────────────────────────┘
```

| Host | Rolle | Überwachung in Checkmk |
|---|---|---|
| srv-file | Dateiserver (Freigabe `daten`) und Sicherungs-Client | Agent: CPU, RAM, Netzwerk, Datenträger, Samba, Datenplatte, Datensicherung |
| srv-web | Intranet mit nginx | Agent: CPU, RAM, Netzwerk, Datenträger, Intranet-Webseite |
| srv-backup | Sicherungsziel im Haus | Ping |
| offsite | Sicherungsziel außer Haus, nur anfügbar | Ping |

## 4 Auswahl der Werkzeuge

**Monitoring:** Checkmk, Zabbix und PRTG im Vergleich.

| Kriterium | Checkmk Community | Zabbix | PRTG |
|---|---|---|---|
| Lizenzkosten | keine | keine | kostenpflichtig ab einer bestimmten Sensorzahl |
| Einrichtung | Dienste werden automatisch erkannt | Vorlagen pro Host nötig | automatisch, nur unter Windows |
| Verbreitung in Deutschland | hoch, Hersteller in München | hoch | hoch |
| Erweiterbar mit eigenen Prüfungen | Local Checks, einfache Shell-Skripte | Items und Skripte | Skript-Sensoren |

Entscheidung: **Checkmk Community**, weil es kostenlos ist, Dienste selbst findet und eigene Prüfungen mit wenigen Zeilen Shell erlaubt.

**Datensicherung:** restic, BorgBackup und Veeam im Vergleich.

| Kriterium | restic | BorgBackup | Veeam Agent für Linux |
|---|---|---|---|
| Lizenzkosten | keine | keine | kostenlose Version mit Einschränkungen |
| Verschlüsselung | immer, AES-256 | optional | optional |
| Sicherung über das Netz | REST-Server, SFTP, S3 | SSH | Repository-Server |
| Nur anfügbares Ziel (Ransomware-Schutz) | REST-Server mit `--append-only` | `borg serve --append-only` | gehärtetes Repository |

Entscheidung: **restic mit REST-Server**, weil die Sicherung immer verschlüsselt ist, ein einziges Programm reicht und der REST-Server einen nur anfügbaren Modus hat.

## 5 Umsetzung

### 5.1 Dateiserver (srv-file)

Samba mit einer Freigabe `daten` für die Benutzerin `anna`: nur SMB2 und neuer, kein Gastzugang, keine anonyme Anmeldung, Verschlüsselung erwünscht. Siehe [smb.conf](srv-file/smb.conf).

### 5.2 Monitoring (Checkmk)

[setup.sh](scripts/setup.sh) richtet Checkmk vollständig über die **REST-API** ein, ohne Klicks:

1. Checkmk-Agent auf srv-file und srv-web installieren
2. Hosts anlegen, srv-backup und offsite ohne Agent (nur Ping)
3. Dienste erkennen lassen (Service Discovery) und Änderungen aktivieren
4. E-Mail-Adresse für Alarme beim Administrator eintragen

Zusätzlich zu den Standardprüfungen gibt es vier eigene **Local Checks**, kurze Shell-Skripte, die der Agent mitliefert:

| Dienst | Skript | OK | WARN | CRIT |
|---|---|---|---|---|
| Samba Dateifreigabe | [samba](srv-file/local-checks/samba) | smbd läuft | – | smbd läuft nicht |
| Datenplatte /srv/daten | [datenplatte](srv-file/local-checks/datenplatte) | unter 80 % | ab 80 % | ab 90 % |
| Datensicherung | [datensicherung](srv-file/local-checks/datensicherung) | jünger als 26 h | ab 26 h | ab 50 h oder keine |
| Intranet-Webseite | [intranet](srv-web/local-checks/intranet) | HTTP 200 | – | andere Antwort |

Die Schwelle für die Datensicherung liegt bei 26 statt 24 Stunden, damit ein Lauf, der etwas länger dauert, keinen Fehlalarm auslöst.

### 5.3 Datensicherung (restic, 3-2-1-Regel)

| Kopie | Ort | Medium | Schutz |
|---|---|---|---|
| 1 Original | srv-file | Datenplatte des Servers | – |
| 2 Sicherung | srv-backup | eigener Server im Haus | verschlüsselt, 7 tägliche, 4 wöchentliche, 6 monatliche Stände |
| 3 Kopie außer Haus | offsite | anderes Netz | verschlüsselt, **append-only**: Wer srv-file übernimmt, kann diese Kopie nicht löschen |

Ablauf von [backup.sh](srv-file/backup.sh), jede Nacht um 02:00 per [Cronjob](srv-file/crontab):

1. Sicherung von `/srv/daten` nach srv-backup
2. Alte Stände nach der Aufbewahrungsregel entfernen
3. Repository auf Fehler prüfen (`restic check`)
4. Neue Stände nach offsite kopieren
5. Zeitpunkt des Erfolgs speichern, den Checkmk überwacht

Bricht ein Schritt ab, wird der Zeitpunkt nicht aktualisiert und Checkmk meldet die Sicherung spätestens nach 26 Stunden.

### 5.4 Kennwörter

[setup.sh](scripts/setup.sh) erzeugt alle Kennwörter zufällig in `.env`. Die Datei ist nicht im Repository. Ohne das restic-Kennwort lassen sich die Sicherungen nicht lesen, es gehört deshalb zusätzlich in einen Passwortmanager oder einen versiegelten Umschlag im Tresor.

## 6 Projektplanung und Kosten

**Zeitplanung** nach dem Rahmen einer IHK-Abschlussprüfung (40 Stunden):

| Phase | Inhalt | Stunden |
|---|---|---|
| Analyse | Ist-Analyse, Anforderungen | 4 |
| Planung | Werkzeugauswahl, Netzplan, Testplan | 6 |
| Umsetzung | Server, Checkmk, Sicherung, Automatisierung | 16 |
| Test | Abnahmetest, Fehlerbehebung | 6 |
| Dokumentation | README, Nachweise | 8 |
| **Summe** | | **40** |

**Kosten:** Alle eingesetzten Programme sind Open Source, die Lizenzkosten betragen 0 €. In einer Firma kämen ein Server oder eine VM für srv-backup und Speicher außer Haus hinzu, zum Beispiel ein zweiter Standort oder ein Cloud-Speicher in Deutschland.

## 7 Bedienung

Benötigt: Docker (unter Windows Docker Desktop), eine Bash (Linux, WSL oder Git Bash) und etwa 6 GB freier Arbeitsspeicher.

```bash
./lab.sh up      # Kennwörter erzeugen, Container starten, Checkmk einrichten, erste Sicherung (beim ersten Mal etwa 10 Minuten)
./lab.sh test    # Abnahmetest, Ergebnis in nachweise/abnahmetest.txt
./lab.sh down    # alles entfernen
```

| Oberfläche | Adresse | Anmeldung |
|---|---|---|
| Checkmk | http://localhost:8080/cmk/ | `cmkadmin`, Kennwort `CMK_PASSWORD` in `.env` |
| Mailpit (Alarm-E-Mails) | http://localhost:8025 | – |

Beide Oberflächen sind nur vom eigenen Rechner aus erreichbar.

## 8 Abnahmetest

[abnahmetest.sh](tests/abnahmetest.sh) prüft jede Anforderung und löst dafür echte Störungen aus. Protokoll: [nachweise/abnahmetest.txt](nachweise/abnahmetest.txt).

| Nr. | Prüfung | Ergebnis |
|---|---|---|
| **1** | **Grundbetrieb** | |
| 1.1 | Alle 7 Container laufen | bestanden |
| 1.2 | Checkmk: alle 4 Hosts erreichbar | bestanden |
| 1.3 | Checkmk: alle 25 Dienste OK | bestanden |
| **2** | **Dateifreigabe** | |
| 2.1 | Anna liest die Kundenliste von pc01 | bestanden |
| 2.2 | Anna speichert eine neue Datei | bestanden |
| 2.3 | Falsches Kennwort wird abgewiesen | bestanden |
| 2.4 | Anonymer Zugriff wird abgewiesen | bestanden |
| **3** | **Intranet** | |
| 3.1 | pc01 öffnet das Intranet | bestanden |
| 3.2 | Server-Header ohne Versionsnummer | bestanden |
| **4** | **Datensicherung** | |
| 4.1 | Sicherungslauf ohne Fehler ([Protokoll](nachweise/sicherungslauf.txt)) | bestanden |
| 4.2 | Sicherung auf srv-backup vorhanden | bestanden |
| 4.3 | Kopie auf offsite vorhanden | bestanden |
| 4.4 | Sicherung ist verschlüsselt: Kundenname nicht im Klartext auf srv-backup | bestanden |
| 4.5 | offsite ist append-only: Löschen wird mit `403 Forbidden` verweigert ([Protokoll](nachweise/offsite-loeschversuch.txt)) | bestanden |
| 4.6 | Checkmk: Datensicherung OK | bestanden |
| **5** | **Wiederherstellung** | |
| 5.1 | Kundenliste versehentlich gelöscht | bestanden |
| 5.2 | Aus srv-backup wiederhergestellt, SHA256-Prüfsumme identisch | bestanden |
| 5.3 | srv-backup gestoppt, aus offsite wiederhergestellt, Prüfsumme identisch | bestanden |
| **6** | **Alarmierung** | |
| 6.1 | nginx gestoppt: Checkmk meldet Intranet CRIT | bestanden |
| 6.2 | Alarm-E-Mail an it-admin@firma.internal zugestellt | bestanden |
| 6.3 | nginx gestartet: wieder OK | bestanden |
| 6.4 | Samba gestoppt: Checkmk meldet CRIT | bestanden |
| 6.5 | Samba gestartet: wieder OK | bestanden |
| 6.6 | Datenplatte mit 59 MB gefüllt: Checkmk meldet CRIT | bestanden |
| 6.7 | Platz freigegeben: wieder OK | bestanden |
| 6.8 | Letzte Sicherung 3 Tage alt (simuliert): Checkmk meldet CRIT | bestanden |
| 6.9 | Neue Sicherung: wieder OK | bestanden |

### Alarm: Intranet ausgefallen

![Checkmk meldet das Intranet als CRIT](screenshots/04-alarm-intranet.png)

### Alarm-E-Mail

![Alarm-E-Mail in Mailpit](screenshots/05-alarm-mail.png)

### Alarm: Datenplatte voll

![Checkmk meldet die Datenplatte als CRIT](screenshots/06-alarm-datenplatte.png)

### Alarm: Sicherung veraltet

![Checkmk meldet die Datensicherung als CRIT](screenshots/07-alarm-datensicherung.png)

### Dienste von srv-file im Normalbetrieb

![Dienste von srv-file](screenshots/03-dienste-srv-file.png)

## 9 Grenzen

- **Container statt VMs:** Die Server laufen als Docker-Container. Die Konfiguration von Samba, nginx, restic und Checkmk ist dieselbe wie auf echten Servern, aber es gibt kein systemd, keinen eigenen Kernel und keine echten Festplatten.
- **Agent ohne TLS:** Im Container ohne systemd läuft der Checkmk-Agent im einfachen Pull-Modus über `socat`, unverschlüsselt. Auf einem echten Server wird das Agent-Paket installiert und mit `cmk-agent-ctl register` per TLS beim Checkmk-Server registriert.
- **offsite auf demselben Rechner:** Das Ziel außer Haus liegt in einem eigenen Netz, aber auf demselben Docker-Host. In einer Firma steht es an einem anderen Standort oder in einem Rechenzentrum.
- **Mails bleiben im Lab:** Mailpit nimmt alle Mails an und zeigt sie an, statt sie zu versenden.
- **Datenplatte im Arbeitsspeicher:** `/srv/daten` ist ein 64-MB-tmpfs, damit der Fülltest schnell geht. Nach einem Neustart von srv-file ist der Inhalt weg, die Sicherung bleibt.
- **Cronjob nicht abgewartet:** Der Abnahmetest startet `backup.sh` direkt, statt auf 02:00 zu warten. Der Eintrag in [crontab](srv-file/crontab) ist eingerichtet, sein nächtlicher Lauf ist nicht Teil des Tests.
- **Ein einziger Checkmk-Server:** Fällt er aus, gibt es keine Alarme. Checkmk überwacht sich nicht selbst von außen.

## 10 Fazit und Ausblick

Alle sieben Anforderungen sind umgesetzt und durch den Abnahmetest belegt. Das wichtigste Ergebnis ist nicht die Sicherung selbst, sondern der Nachweis, dass sie sich wiederherstellen lässt, auch wenn der Backup-Server ausfällt.

Nächste Schritte:

1. srv-file in das Active Directory aus [windows-server-ad-lab](https://github.com/Y-elakkaoui/windows-server-ad-lab) aufnehmen, damit sich Mitarbeiter mit ihrem Domänenkonto anmelden
2. Agent auf echten VMs per Paket installieren und mit TLS registrieren
3. Checkmk-Server und Sicherung auf einer zweiten Maschine von außen überwachen
4. Einmal im Quartal eine vollständige Wiederherstellung auf einen leeren Server üben
