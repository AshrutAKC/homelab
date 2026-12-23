# Bugs

Problems found while building the homelab, and what fixed them.
Newest entries go at the top of each section. Keep IP addresses, keys and passwords out of this file, so it can go on GitHub later.

**Machine:** ThinkPad E14 Gen 6 (AMD), Ubuntu 26.04.1, kernel 7.0.0-48

| # | Problem | Status |
|---|---|---|
| 1 | Laptop woke up right after going to sleep | Fixed |
| 2 | Laptop stayed awake on battery with the lid closed | Fixed |
| 3 | `sudo reboot` was refused | Cleared on retry, cause unknown |
| 4 | Discord floods the system log | Open |
| 5 | Phone kept reconnecting over SSH | Watching |
| 6 | USB-C controller sometimes times out at boot | Watching |
| 7 | Phone's SSH key was added twice | Open, harmless |
| 8 | Firmware errors at every boot | Ignored, harmless |
| 9 | Uptime Kuma monitor stuck on "Pending" | Fixed |

## Fixed

### 9. Uptime Kuma monitor stuck on "Pending"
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

### 3. `sudo reboot` was refused
- **Date:** 2026-12-22
- **Symptom:** `Operation inhibited by "akc" (PID 5816 "gnome-session-s") ... "user session inhibited"`
- **Cause:** Something in the desktop session had asked not to be interrupted. It was gone by the time it was checked, so the app was never identified. No updates were running.
- **Fix:** Running `sudo reboot` again 55 seconds later worked.
- **If it happens again:** Run `systemd-inhibit --list` straight away to see what is blocking. Save your work, then use `sudo systemctl reboot -i` to override it.

## Open

### 4. Discord floods the system log
- **Found:** 2026-12-22, while reading the logs
- **Symptom:** In about an hour, the system blocked Discord thousands of times: 2,699 messages were logged and about 54,700 more, probably mostly Discord too, were dropped.
- **Cause:** Discord keeps trying to look at other running programs, and its Snap sandbox blocks it. This is likely its "now playing" game detection.
- **Impact:** Nothing is broken, but it buries useful log messages.
- **Options (not tried yet):** Close Discord when not using it, or allow the access with `sudo snap connect discord:system-observe`. The second option lets Discord see what else is running.

### 7. Phone's SSH key was added twice
- **Found:** 2026-12-22
- **Cause:** The key was exported from Termius twice.
- **Impact:** None. If the phone is ever lost, remember to delete **both** lines from `~/.ssh/authorized_keys`.
- **Fix (not applied yet):** `sort -u ~/.ssh/authorized_keys -o ~/.ssh/authorized_keys`

## Watching

### 5. Phone kept reconnecting over SSH
- **Date:** 2026-12-21
- **Symptom:** Seven logins from the phone in seven minutes (17:27 to 17:34).
- **Cause:** Unknown. It could be the connection dropping when Termius goes to the background, or just repeated testing.
- **Workaround:** Run `tmux new -A -s main` after connecting, so work survives a dropped connection. Wi-Fi power saving was also turned off as a precaution.

### 6. USB-C controller sometimes times out at boot
- **Found:** 2026-12-22, while reading the logs
- **Symptom:** `ucsi_acpi USBCN:00: error -ETIMEDOUT: PPM init failed` at some boots.
- **Seen so far:** 4 of the last 6 boots, most recently 2026-12-23 at 00:09.
- **Check for it:** `journalctl -b -k | grep 'PPM init failed'`
- **Impact:** None noticed. If USB-C charging or a dock acts up, check this first.

## Ignored

### 8. Firmware errors at every boot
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
