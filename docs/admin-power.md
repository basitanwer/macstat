# Optional: live CPU power with an admin rule

On macOS 27, Apple stopped updating the CPU, Neural Engine and memory energy counters for apps without admin rights. Apple's own `powermetrics` still reports live CPU, GPU and Neural Engine power, because it holds a private Apple entitlement. MacPulse can run it for you, but only if you install a sudo rule that allows that one exact command without a password.

Without the rule, MacPulse works normally and shows "—" for those rows. Memory (DRAM) power stays "—" either way: `powermetrics` doesn't report it.

## Install

Run in Terminal:

```sh
echo 'basit ALL=(root) NOPASSWD: /usr/bin/powermetrics -f plist -s cpu_power\,gpu_power -i 1000 -n -1 -b 1 --handle-invalid-values' > /tmp/macpulse.sudoers
visudo -c -f /tmp/macpulse.sudoers
sudo install -m 0440 -o root -g wheel /tmp/macpulse.sudoers /etc/sudoers.d/macpulse && sudo visudo -c
rm /tmp/macpulse.sudoers
```

Replace `basit` with your short user name (`whoami`). MacPulse picks the rule up the next time it shows power (popover, Dashboard or the chip power extra); no restart needed. Settings → General shows whether the rule is found.

## Remove

```sh
sudo rm /etc/sudoers.d/macpulse
```

## What the rule allows

- Only `/usr/bin/powermetrics` with exactly those arguments. With no wildcards, sudo rejects anything else, so options such as `-o` (which could write files as root) can't be added.
- Any program running as you could also run that one command and read read-only power telemetry. Nothing is written. This is acceptable on a Mac with one owner; think twice on a shared machine.

## How MacPulse uses it

- `powermetrics` runs only while something shows chip power: the popover's System page, the Dashboard window, or the menu bar's chip power extra. It samples once a second and is stopped as soon as none of them is showing. The once-a-minute 24-hour history read doesn't start it.
- MacPulse checks with `sudo -n -l` (never prompts). If the rule is missing or wrong, it falls back to IOReport.
- Samples older than 3 s, or covering an unusual interval (such as the first one after wake), are ignored.
