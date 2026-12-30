# Bugs

Problems found while building the homelab, and what fixed them.
Newest entries go at the top of each section. This file is public: keep IP addresses, keys, passwords, private URLs and exact times of day out of it.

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
| 13 | Two backups at the same time can save nothing and still report success | Fixed |
| 14 | A missing database is backed up as an empty one | Fixed |
| 15 | A power cut during a backup can block every later backup | Fixed |
| 16 | Locking down Homelab Helper broke the backup of its database | Fixed |
| 17 | A failed backup didn't tell anyone | Fixed |

## Fixed

### 17. A failed backup didn't tell anyone
- **Date:** 2026-12-28
- **Risk:** Backups can fail for weeks, and only the log says so. Bug 16 was found by luck, because a backup was started by hand.
- **Fix:** After every backup, `homelab-backup.service` runs `backup/alert.sh`, even if the backup was killed. It reports to healthchecks.io, which posts to Discord. The check there uses a period of 1 day and a grace time of 12 hours, so it also alerts when no backup has run for 36 hours.
- **Proof:** The service was made to fail on purpose, and Discord got "down". After the next good backup it got "up". With a stand-in for healthchecks.io, a backup that was killed, stopped halfway or missing was reported as failed too. A good backup stayed good when the report couldn't be sent.
- **Proof for a backup that never runs:** With both times set to 1 minute, one good report was sent and then nothing. Discord got "down" about 2 minutes later.
- **Good to know:** There is one message when backups start failing and one when they work again, not one for every failure.
- **Ping URL:** Saved in `~/.config/homelab-backup/ping-url`. Keep it out of this repo.
- **Useful command:** `~/homelab/backup/alert.sh` sends a test alert. The next good backup clears it.

### 16. Locking down Homelab Helper broke the backup of its database
- **Date:** 2026-12-28
- **Symptom:** A backup started by hand ended with `ERROR: could not copy homelab-helper.db`. The daily one had still worked at noon, before the app was rebuilt.
- **Risk:** Every backup from then on would have missed this database, and only the log would have said so. No old backups were dropped, because the script doesn't do that after a run that missed something.
- **Cause:** The app's container now keeps `/tmp` in memory (`tmpfs` in its `compose.yml`). `docker cp` can't read files from there, and `backup/backup.sh` used it to get the copy out.
- **Fix:** `backup/backup.sh` reads the copy with `docker exec ... cat` instead, which works for every container.
- **Proof:** The next real backup copied both databases and ended as a success.
- **Lesson:** After changing how a container is set up, run a backup. The replay test missed this at first, because its stand-in for Docker could copy from anywhere. Now it refuses, like the real one.
- **Useful commands:**
  ```bash
  systemctl --user start homelab-backup.service        # back up now
  journalctl --user -u homelab-backup.service -n 30    # did it work?
  ```

### 15. A power cut during a backup can block every later backup
- **Date:** 2026-12-28
- **Found by:** A check that tries every possible order of events, not by a failed backup. It isn't in this repo.
- **Risk:** Every backup after the power cut fails, until someone looks at the log.
- **Cause:** restic puts a lock in the backup folder while it works. If the laptop loses power during `restic forget` or `restic check`, that lock stays behind, and `restic backup` refuses to start.
- **Fix:** `backup/backup.sh` runs `restic unlock` first. That only removes locks of programs that are no longer running.
- **Proof:** restic was killed in the middle of `restic check`, on a test copy. The next run of the old script failed, and the next run of the fixed one made a full backup.
- **Good to know:** Until bug 17 was fixed, nothing would have sent an alert about this.

### 14. A missing database is backed up as an empty one
- **Date:** 2026-12-28
- **Found by:** The same check as bug 15.
- **Risk:** If an app's database file is gone, the backup saves an empty one and reports success. The good copies are then dropped one by one as they get too old.
- **Cause:** SQLite creates a new, empty database when the file it should copy doesn't exist. `PRAGMA integrity_check` says "ok" for an empty database.
- **Fix:** `backup/backup.sh` also checks that the copy has tables in it. If not, the run counts as failed and no old backups are dropped.
- **Proof:** With one database deleted, on a test copy, the old script reported success. The fixed one says `could not copy homelab-helper.db` and ends as failed.
- **Lesson:** "Not damaged" doesn't mean "has the data in it".

### 13. Two backups at the same time can save nothing and still report success
- **Date:** 2026-12-28
- **Found by:** The same check as bug 15.
- **Risk:** The backup looks fine, but the databases aren't in it. This can happen when `backup.sh` is started by hand while the daily one is running. `systemctl --user start` is safe, because systemd never runs the same service twice at once.
- **Cause:** Both runs use the folder `~/.cache/homelab-backup`, and each run empties it at the start. If the second run does that just before the first one saves, the first one saves an empty folder. restic counts that as a success.
- **Fix:** `backup/backup.sh` takes a lock with `flock`, so a second run waits until the first one is done.
- **Proof:** The real script and real restic were run in exactly this order, on a test copy. The old script reported success with the databases missing. With the fix, both backups are complete. The check also tried every possible order, for any number of runs, and found none that breaks it.
- **Lesson:** A test only tries the orders someone thought of. This one needed a tool that tries all of them.

### 12. A power cut with the lid closed takes the homelab offline until the lid is opened
- **Date:** 2026-12-23
- **Symptom:** The phone couldn't connect while the laptop was unplugged, or after it was plugged back in.
- **What the log showed:** It went to sleep on battery and woke only when the lid was opened.
- **Cause:** The lid setting from bug 2 puts it to sleep on battery, and plugging in the charger doesn't wake it.
- **Fix:** `wake-check/` wakes the laptop for a moment every 15 minutes. If power is back it stays awake, otherwise it should go back to sleep. The heartbeat doesn't ping while it is on battery with the lid closed. Install it with:
  ```bash
  sudo install -m 644 wake-check/homelab-wake-check.service wake-check/homelab-wake-check.timer /etc/systemd/system/
  sudo systemctl daemon-reload
  sudo systemctl enable --now homelab-wake-check.timer
  ```
- **Proof:** It went to sleep, was plugged back in with the lid closed, and the timer woke it at the next quarter hour. The phone connected 11 seconds later, before the lid was opened.
- **Not tested yet:** A cut longer than 15 minutes, where it should wake, see no power and go back to sleep. Also whether it stays awake for longer than a few seconds with the lid still closed.
- **Good to know:** It also wakes for a moment in a bag. Shut it down for long trips.

### 10. Nothing sends an alert if the laptop itself goes down
- **Date:** 2026-12-23
- **Risk:** Uptime Kuma runs on the laptop it is watching. If the laptop crashes, sleeps or loses its connection, Uptime Kuma can't send an alert.
- **Fix:** `heartbeat/heartbeat.sh` runs every 5 minutes. If Uptime Kuma answers, it pings healthchecks.io, which posts to Discord when the pings stop. The check there uses a period of 5 minutes and a grace time of 10 minutes.
- **Proof:** The pings were stopped on purpose. Discord got "down" 15 minutes after the last one, and "up" when they started again.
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
- **Proof:** On 2026-12-23, after `prepare` and `approve`, three restarts in a row unlocked in about 2 seconds with no passphrase. Before that, a test with a fake disk and a simulated chip showed that it refuses to unlock if startup has changed.
- **Power-on proof:** After `disk-unlock/disk-unlock.sh power-on`, the laptop was shut down, unplugged and plugged back in. It started by itself, unlocked in 2 seconds, and the phone connected before anyone logged in.
- **After updates:** A new kernel means typing the passphrase once and running `approve` again. `disk-unlock/disk-unlock.sh status` says whether the next restart needs you.
- **Trade-off:** Automatic unlocking protects the disk less than a passphrase typed at every start. Think about who could get to the machine before using it.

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
- **What the log showed:** It did go to sleep, but woke almost at once, three times in a row, about 30 seconds apart. SSH got in during a gap when it was awake.
- **Cause:** A false wake signal from the touchpad or touchscreen. The kernel's last wake source was interrupt 7 (`pinctrl_amd`), the controller both are wired to. The touchpad is the main suspect because it was far more active, but both were turned off together, so it was never proven which one it was.
- **Fix:** Stop both from waking the laptop, using `/etc/udev/rules.d/99-no-touch-wake.rules`:
  ```
  ACTION!="remove", SUBSYSTEM=="i2c", KERNEL=="i2c-SYNA8020:00", ATTR{power/wakeup}="disabled"
  ACTION!="remove", SUBSYSTEM=="i2c", KERNEL=="i2c-GTCH7503:00", ATTR{power/wakeup}="disabled"
  ```
- **Proof:** It slept 36 minutes with a temporary version of the fix. With the permanent rule, after a reboot, it slept 6 hours 50 minutes without waking.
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
- **Done so far:** `backup/backup.sh` makes an encrypted backup every day at noon, or at the next start if the laptop was off. It keeps 7 daily, 4 weekly and 6 monthly copies in `~/backups/homelab`. Since 2026-12-30 it can also save things listed in `~/.config/homelab-backup-extra`, outside this repo. If one of those is gone, the backup ends as failed.
- **Proof:** On 2026-12-23 a backup was restored to a temporary folder. Both databases passed their integrity check and the files matched the originals.
- **Still to do:**
  1. Save the backup password (`~/.config/homelab-backup/password`) in a password manager. Without it, the backups can't be opened.
  2. Send a copy to another place. The backups are on the same disk for now, so they help with a bad update or a deleted file, but not if the laptop itself is lost or breaks.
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
- **Symptom:** Seven logins from the phone in seven minutes.
- **Cause:** Unknown. It could be the connection dropping when Termius goes to the background, or just repeated testing.
- **Workaround:** Run `tmux new -A -s main` after connecting, so work survives a dropped connection. Wi-Fi power saving was also turned off as a precaution.

### 5. USB-C controller sometimes times out at boot
- **Found:** 2026-12-22, while reading the logs
- **Symptom:** `ucsi_acpi USBCN:00: error -ETIMEDOUT: PPM init failed` at some boots.
- **Seen so far:** 4 of the last 6 boots, most recently 2026-12-23.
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
