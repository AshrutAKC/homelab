# Bugs

Problems found while building the homelab, and what fixed them.
Newest entries go at the top of each section. Keep IP addresses, keys and passwords out of this file, so it can go on GitHub later.

**Machine:** ThinkPad E14 Gen 6 (AMD), Ubuntu 26.04.1, kernel 7.0.0-48

| # | Problem | Status |
|---|---|---|
| 1 | Laptop woke up right after going to sleep, touchscreen or touchpad issue.| Fixed |
| 2 | Laptop stayed awake on battery with the lid closed.| Fixed |
| 3 | Discord floods the system log | Open |
| 4 | Phone kept reconnecting over SSH | Watching |
| 5 | USB-C controller sometimes times out at boot | Watching |
| 6 | Phone's SSH key was added twice | Open, harmless |
| 7 | Firmware errors at every boot | Ignored, harmless |
| 8 | Uptime Kuma monitor stuck on "Pending", http:// not https://, defulat is set as https on Uptime Kuma. | Fixed |
| 9 | A restart needs the disk passphrase typed at the laptop | Fixed |
| 10 | Nothing sends an alert if the laptop itself goes down | Fixed |
| 11 | No backups | Half done, needs a copy off the laptop |
| 12 | A power cut with the lid closed takes the homelab offline until the lid is opened | Fixed |

## Fixed

### 12. A power cut with the lid closed takes the homelab offline until the lid is opened
- **Date:** 2026-12-23
- **Symptom:** The phone couldn't connect while the laptop was unplugged, or after it was plugged back in.
- **What the log showed:** It went to sleep at 13:19:55 and woke only when the lid was opened at 13:22:09.
- **Cause:** The lid setting from bug 2 puts it to sleep on battery, and plugging in the charger doesn't wake it.
- **Fix:** `wake-check/` wakes the laptop for a moment every 15 minutes. If power is back it stays awake, otherwise it should go back to sleep. The heartbeat doesn't ping while it is on battery with the lid closed. Install it with:
  ```bash
  sudo install -m 644 wake-check/homelab-wake-check.service wake-check/homelab-wake-check.timer /etc/systemd/system/
  sudo systemctl daemon-reload
  sudo systemctl enable --now homelab-wake-check.timer
  ```
- **Proof:** It slept at 13:26:57, was plugged back in with the lid closed, and the timer woke it at 13:30:12. The phone connected at 13:30:23, before the lid was opened at 13:30:26.
- **Not tested yet:** A cut longer than 15 minutes, where it should wake, see no power and go back to sleep. Also whether it stays awake for longer than a few seconds with the lid still closed.
- **Good to know:** It also wakes for a moment in a bag. Shut it down for long trips.

### 10. Nothing sends an alert if the laptop itself goes down
- **Date:** 2026-12-23
- **Risk:** Uptime Kuma runs on the laptop it is watching. If the laptop crashes, sleeps or loses its connection, Uptime Kuma can't send an alert.
- **Fix:** `heartbeat/heartbeat.sh` runs every 5 minutes. If Uptime Kuma answers, it pings healthchecks.io, which posts to Discord when the pings stop. The check there uses a period of 5 minutes and a grace time of 10 minutes.
- **Proof:** The pings were stopped on purpose after 12:16. Discord got "down" at 12:31 and "up" at 12:41, when they started again.
- **What went wrong on the way:**
  - The first test sent no alert because the period was set to 5 days instead of 5 minutes.
  - Correcting the period turned the check red, but still sent no alert. healthchecks.io skips the alert when a settings change is what makes a check go down.
- **Good to know:** Closing the lid on battery will also cause an alert, because the laptop really is offline then.
- **Ping URL:** Saved in `~/.config/homelab-heartbeat/url`. Keep it out of this repo.
- **Useful commands:**
  ```bash
  systemctl --user stop homelab-heartbeat.timer    # pause the pings (alerts after 15 minutes)
  systemctl --user start homelab-heartbeat.timer   # turn them back on
  ```
- **Lesson:** Test an alert by causing a real failure. A green check only proves that pings arrive, not that a missing one gets noticed.

### 9. A restart needs the disk passphrase typed at the laptop
- **Date:** 2026-12-23
- **Risk:** The disk is encrypted, and the passphrase has to be typed in at every start. After a remote reboot, or a power cut that drains the battery, everything stays down until someone is at the laptop.
- **Before a remote restart:** Run `disk-unlock/disk-unlock.sh status`. Only restart if it says OK.
- **Fix:** `disk-unlock/disk-unlock.sh` lets the laptop's TPM security chip unlock the disk, but only if startup is exactly what was approved. The passphrase keeps working.
- **Proof:** On 2026-12-23, after `prepare` and `approve`, three restarts in a row (13:11, 13:15 and 13:17) unlocked in about 2 seconds with no passphrase. Before that, a test with a fake disk and a simulated chip showed that it refuses to unlock if startup has changed.
- **Power-on proof:** After `disk-unlock/disk-unlock.sh power-on`, the laptop was shut down at 13:37, unplugged and plugged back in. It started by itself at 13:40, unlocked in 2 seconds, and the phone connected at 13:41:59, before anyone logged in.
- **After updates:** A new kernel means typing the passphrase once and running `approve` again. `disk-unlock/disk-unlock.sh status` says whether the next restart needs you.
- **Trade-off:** A stolen laptop would start up to the login screen by itself. That is weaker than needing the passphrase, and a skilled thief with enough time might get further.

### 8. Uptime Kuma monitor stuck on "Pending"
- **Date:** 2026-12-22
- **Symptom:** The new Homelab Helper monitor showed "Pending" instead of green, even though the app was healthy.
- **What the log showed:** `write EPROTO ... SSL routines:tls_validate_record_header:wrong version number`
- **Cause:** The monitor's URL started with `https://`, but the app only speaks plain `http`. "Pending" means a check failed and Uptime Kuma is still retrying.
- **Fix:** Change the URL to `http://homelab-helper:8000/health`. Plain `http` is fine here because the traffic never leaves the laptop.
- **Proof:** The monitor turned green with `200 - OK`. It also reported a real failure and recovery to Discord when the app was stopped and started on purpose.
- **Lesson:** "Wrong version number" in an SSL error usually means `https` is being used on a plain `http` port.

### 1. Laptop woke up right after going to sleep
- **Date:** 2026-12-22
- **Symptom:** With the lid closed on battery, the laptop should have been unreachable, but the phone still connected over SSH.
- **What the log showed:** It did go to sleep, but woke almost at once, three times in a row (14:51:11, 14:51:42 and 14:52:12). SSH got in during a gap when it was awake.
- **Cause:** A false wake signal from the touchpad or touchscreen. The kernel's last wake source was interrupt 7 (`pinctrl_amd`), the controller both are wired to. The touchpad is the main suspect because it was far more active, but both were turned off together, so it was never proven which one it was.
- **Fix:** Stop both from waking the laptop, using `/etc/udev/rules.d/99-no-touch-wake.rules`:
  ```
  ACTION!="remove", SUBSYSTEM=="i2c", KERNEL=="i2c-SYNA8020:00", ATTR{power/wakeup}="disabled"
  ACTION!="remove", SUBSYSTEM=="i2c", KERNEL=="i2c-GTCH7503:00", ATTR{power/wakeup}="disabled"
  ```
- **Proof:** It slept 36 minutes with a temporary version of the fix. With the permanent rule, after a reboot, it slept 6 hours 50 minutes (15:36 to 22:27) without waking.
- **Useful commands:**
  ```bash
  journalctl -b | grep -E 'Lid|PM: suspend'   # sleep and wake times
  cat /sys/power/pm_wakeup_irq                # which interrupt woke it
  ```
- **Lesson:** Test the real behaviour. The settings were correct and the laptop still didn't stay asleep.

### 2. Laptop stayed awake on battery with the lid closed
- **Date:** 2026-12-21 to 2026-12-22
- **Symptom:** Closing the lid never put it to sleep, even on battery. In a bag it would have overheated and drained.
- **Cause:** Two settings meant for a server that never moves: the lid switch was set to `ignore` on any power source, and the setup guide then disabled sleep completely with `systemctl mask`.
- **Fix:** Unmask the sleep targets, then set `/etc/systemd/logind.conf.d/lid.conf` to sleep on battery and stay awake when plugged in:
  ```
  [Login]
  HandleLidSwitch=suspend
  HandleLidSwitchExternalPower=ignore
  ```
- **Proof:** Plugged in with the lid closed, SSH connects. On battery with the lid closed, it sleeps (once bug 1 was fixed).
- **Lesson:** Advice for a server doesn't always suit a laptop you carry.

## Open

### 11. No backups
- **Found:** 2026-12-23
- **Risk:** The Uptime Kuma and Homelab Helper databases, and both git repos, existed only on this laptop's disk.
- **Done so far:** `backup/backup.sh` makes an encrypted backup every day at noon, or at the next start if the laptop was off. It keeps 7 daily, 4 weekly and 6 monthly copies in `~/backups/homelab`.
- **Proof:** On 2026-12-23 a backup was restored to a temporary folder. Both databases passed their integrity check and the files matched the originals.
- **Still to do:**
  1. Save the backup password (`~/.config/homelab-backup/password`) in a password manager. Without it, the backups can't be opened.
  2. Send a copy to another place. The backups are on the same disk for now, so they help with a bad update or a deleted file, but not with a dead or stolen laptop.
- **Useful commands:**
  ```bash
  systemctl --user start homelab-backup.service        # back up now
  journalctl --user -u homelab-backup.service -n 30    # did the last one work?
  ```
  The restore commands are at the top of `backup/backup.sh`.

### 3. Discord floods the system log
- **Found:** 2026-12-22, while reading the logs
- **Symptom:** In about an hour, the system blocked Discord thousands of times: 2,699 messages were logged and about 54,700 more, probably mostly Discord too, were dropped.
- **Cause:** Discord keeps trying to look at other running programs, and its Snap sandbox blocks it. This is likely its "now playing" game detection.
- **Impact:** Nothing is broken, but it buries useful log messages.
- **Options (not tried yet):** Close Discord when not using it, or allow the access with `sudo snap connect discord:system-observe`. The second option lets Discord see what else is running.

### 6. Phone's SSH key was added twice
- **Found:** 2026-12-22
- **Cause:** The key was exported from Termius twice.
- **Impact:** None. If the phone is ever lost, remember to delete **both** lines from `~/.ssh/authorized_keys`.
- **Fix (not applied yet):** `sort -u ~/.ssh/authorized_keys -o ~/.ssh/authorized_keys`

## Watching

### 4. Phone kept reconnecting over SSH
- **Date:** 2026-12-21
- **Symptom:** Seven logins from the phone in seven minutes (17:27 to 17:34).
- **Cause:** Unknown. It could be the connection dropping when Termius goes to the background, or just repeated testing.
- **Workaround:** Run `tmux new -A -s main` after connecting, so work survives a dropped connection. Wi-Fi power saving was also turned off as a precaution.

### 5. USB-C controller sometimes times out at boot
- **Found:** 2026-12-22, while reading the logs
- **Symptom:** `ucsi_acpi USBCN:00: error -ETIMEDOUT: PPM init failed` at some boots.
- **Seen so far:** 4 of the last 6 boots, most recently 2026-12-23 at 00:09.
- **Check for it:** `journalctl -b -k | grep 'PPM init failed'`
- **Impact:** None noticed. If USB-C charging or a dock acts up, check this first.

## Ignored

### 7. Firmware errors at every boot
- **Symptom:** Three `ACPI BIOS Error (bug)` lines at every boot.
- **Cause:** Small mistakes in the laptop's own firmware, which Linux reports and works around.
- **Impact:** None noticed. No firmware update was available on 2026-12-22.

## Template

```
### N. Short description
- **Date:**
- **Symptom:** what you saw
- **Cause:** what was really wrong (write "unknown" if you're not sure)
- **Fix:** exact commands or settings
- **Proof:** how you know it's fixed
- **Lesson:**
```
