# Homelab

My homelab runs on a ThinkPad E14 Gen 6 with Ubuntu 26.04. This repo has its Docker setup, scripts and systemd timers.

Nothing here is open to the internet. I reach the laptop from my phone through [Tailscale](https://tailscale.com).

## What's in here

| Folder | What it does |
|---|---|
| [uptime-kuma](uptime-kuma/) | Checks that my apps are running and sends a Discord message when one stops. |
| [backup](backup/) | Makes an encrypted backup with restic every day at noon. Sends an alert if it fails. |
| [heartbeat](heartbeat/) | Pings healthchecks.io every 5 minutes. If the laptop goes offline, the pings stop and I get an alert. |
| [wake-check](wake-check/) | Wakes the laptop every 15 minutes. It stays awake if it's plugged in. |
| [disk-unlock](disk-unlock/) | Unlocks the encrypted disk at startup with the laptop's TPM chip. |

[bugs.md](bugs.md) lists what broke, why, and how I fixed it.

## Set it up

These steps are for Ubuntu. Clone the repo into your home folder, because the scripts expect it at `~/homelab`.

### 1. Install the tools

```bash
sudo apt install git curl docker.io docker-compose-v2 restic
sudo usermod -aG docker "$USER"
git clone https://github.com/AshrutAKC/homelab.git ~/homelab
```

Restart the computer so the Docker group applies. Anyone in that group has full control of the machine, so only add yourself.

### 2. Start Uptime Kuma

Change `TZ` in `uptime-kuma/compose.yml` to your time zone, then run:

```bash
cd ~/homelab/uptime-kuma
docker compose up -d
```

Open http://localhost:3001 and create an admin account.

To open it from your phone, [install Tailscale](https://tailscale.com/download) on both devices, then run this on the computer:

```bash
sudo tailscale up
sudo tailscale serve --bg --https=443 3001
```

The second command prints the address to open.

### 3. Turn on backups

`backup/backup.sh` also saves another app of mine, Homelab Helper. If you don't have it, delete the `copy_db homelab-helper` command and the `homelab-helper` folder near the end of the script. Otherwise every backup ends as failed.

Create a password and an empty backup folder:

```bash
mkdir -p ~/.config/homelab-backup ~/backups
(umask 077; openssl rand -base64 32 > ~/.config/homelab-backup/password)
restic init --repo ~/backups/homelab --password-file ~/.config/homelab-backup/password
```

Save that password in a password manager too. Without it, you can't open the backups.

Turn on the daily timer and make the first backup:

```bash
systemctl --user link ~/homelab/backup/homelab-backup.service ~/homelab/backup/homelab-backup.timer
systemctl --user enable --now homelab-backup.timer
sudo loginctl enable-linger "$USER"
systemctl --user start homelab-backup.service
```

`enable-linger` lets the timer run when you're not logged in.

To get an alert when a backup fails, create a check on [healthchecks.io](https://healthchecks.io) with a period of 1 day and a grace time of 12 hours. Paste its ping URL into this file:

```bash
nano ~/.config/homelab-backup/ping-url
```

The backups stay on the same disk. They help if you delete a file, but not if you lose the laptop.

### 4. Turn on the heartbeat

Create a second check on healthchecks.io with a period of 5 minutes and a grace time of 10 minutes. Paste its ping URL into this file:

```bash
mkdir -p ~/.config/homelab-heartbeat
nano ~/.config/homelab-heartbeat/url
```

Then turn on the timer:

```bash
systemctl --user link ~/homelab/heartbeat/homelab-heartbeat.service ~/homelab/heartbeat/homelab-heartbeat.timer
systemctl --user enable --now homelab-heartbeat.timer
```

### 5. Laptop only: wake check and disk unlock

The wake check needs the lid settings from bug 2 in [bugs.md](bugs.md). The install commands are under bug 12.

`disk-unlock.sh` changes how the computer starts. I wrote it for this ThinkPad only. Read the notes at the top of the script and make a backup before you try it.

## Everyday commands

```bash
systemctl --user start homelab-backup.service        # back up now
journalctl --user -u homelab-backup.service -n 30    # see how the last backup went
systemctl --user list-timers                         # see when each timer runs next
~/homelab/disk-unlock/disk-unlock.sh status          # will the next restart unlock by itself?
```

To update Uptime Kuma, make a backup, then run:

```bash
cd ~/homelab/uptime-kuma
docker compose pull
docker compose up -d
```

The commands to restore a backup are at the top of [backup/backup.sh](backup/backup.sh).

## Keep secrets out

Passwords and ping URLs are in `~/.config`, not in this repo. App data is in `data/` folders, which git ignores.
