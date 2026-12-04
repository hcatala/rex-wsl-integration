# Rex on Windows + WSL2 over SSH

A community-tested setup for running Rex Server inside Linux while using the native Windows graphical client. This is an unofficial guide, not a Superlogical-supported installer.

## What this solves

- Linux-native Rex sessions, windows and blocks, accessible from Windows.
- Authenticated local SSH using a dedicated Ed25519 key.
- WSL staying alive when the graphical client closes.
- Starting WSL and checking actual server readiness before launching Rex after a Windows reboot.

Tested December 2–3, 2026: Windows 11, WSL 3.0.5.0, Ubuntu 24.04.4 LTS (amd64), Rex Windows client 0.1.1-preview.48 and Linux server 0.1.0-preview.25 (API 24), mirrored networking. These are reference versions, not minimum requirements. The underlying setup and original launcher passed a Windows restart test; the generalized scripts in this package have been reviewed but not run on Windows. Other distributions and versions may differ.

```text
Windows Rex client -> SSH 127.0.0.1:2222 -> Ubuntu WSL2 -> Rex user Unix socket
Windows SSH Agent supplies the dedicated Ed25519 key.
```

Opening an ordinary WSL tab in the Windows client does not require the Linux server, but it uses the Windows server in our test. The SSH setup is for users who want the server itself inside Linux. No Tailscale, anonymous Rex TCP listener, scheduled keep-alive task or permanent sleep process is needed.

## 1. Prerequisites

In Windows PowerShell (normal user unless noted):

```powershell
wsl --version
wsl --list --verbose
Get-Command ssh.exe, ssh-keygen.exe, ssh-add.exe
wsl -d Ubuntu
```

Install WSL2/Ubuntu and Windows OpenSSH Client first if missing (follow Microsoft documentation; installation may require elevation). Substitute your distribution name throughout. Within Ubuntu:

```bash
whoami
cat /etc/os-release
ps -p 1 -o comm=
systemctl --user status --no-pager
```

PID 1 should be systemd. If needed, merge the following into `/etc/wsl.conf` using `sudoedit /etc/wsl.conf`:

```ini
[boot]
systemd=true
```

After saving all running work, execute `wsl --shutdown` in Windows and start Ubuntu again. This stops all WSL distributions and running Linux processes.

## 2. Install Rex Server in Ubuntu

Obtain the official installer. Inspect the downloaded script before running it:

```bash
curl -fsSL https://pkgs.superlogical.com/rex/install.sh -o /tmp/rex-install.sh
less /tmp/rex-install.sh
sh /tmp/rex-install.sh --channel preview
```

The preview channel was used in the original setup. Do not install an unrelated Ubuntu package named `rex`. Then run as your normal Linux user, not root:

```bash
rex --version
apt-cache policy rex
rex server install
rex ls
systemctl --user status rex.socket rex.service --no-pager
loginctl show-user "$USER" -p Linger
rex whoami
```

Our installation enabled the user socket and linger; `rex ls` activated the server. If linger is not enabled, consult your Rex version's instructions and, if appropriate, run `loginctl enable-linger "$USER"` (authorization may be required). Systemd linger alone does not prevent WSL idle shutdown.

## 3. Install the Windows client

Get the native graphical client through Superlogical's official distribution or alpha access channel. Install it wherever you prefer. Find the actual GUI executable path; this is a required launcher argument. Keep the client and server versions compatible. Avoid enabling client auto-start before the launcher is configured.

## 4. Set up a dedicated SSH key

Windows PowerShell:

```powershell
New-Item -ItemType Directory -Force "$env:USERPROFILE\.ssh" | Out-Null
ssh-keygen -t ed25519 -a 64 -C "rex-wsl-local" -f "$env:USERPROFILE\.ssh\rex_wsl_ed25519"
```

Choose a strong passphrase. Never overwrite an existing key unintentionally. Never share the private key. Copy only the public key into the intended Linux user's authorized keys. From Ubuntu (replace `YOUR_WINDOWS_USER`):

```bash
umask 077
mkdir -p ~/.ssh
chmod 700 ~/.ssh
touch ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
key=$(tr -d '\r' < /mnt/c/Users/YOUR_WINDOWS_USER/.ssh/rex_wsl_ed25519.pub)
if [ -n "$key" ] && ! grep -qxF -- "$key" ~/.ssh/authorized_keys; then
    printf '%s\n' "$key" >> ~/.ssh/authorized_keys
fi
```

Confirm the file belongs to the intended Linux user and has mode 600; directory mode 700. Never copy the private key into Linux.

## 5. Configure OpenSSH in Ubuntu

**Important:** This changes the distribution's SSH listening address and authentication policy. If you already use SSH for other users or services, review the impact before applying. Work in a local WSL console, not SSH. Back up any existing configuration and choose a free port on both Windows and Linux.

```bash
sudo apt update
sudo apt install openssh-server
sudo systemctl stop ssh.socket ssh.service
sudoedit /etc/ssh/sshd_config.d/00-rex-wsl.conf
```

Use the following (replace `YOUR_LINUX_USER` with the output of `whoami`):

```sshconfig
Port 2222
AddressFamily inet
ListenAddress 127.0.0.1
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AuthenticationMethods publickey
AllowUsers YOUR_LINUX_USER
```

Check the effective configuration and start the Ubuntu 24.04 socket:

```bash
sudo install -d -o root -g root -m 0755 /run/sshd
sudo sshd -t
sudo sshd -T | grep -E '^(port|addressfamily|listenaddress|permitrootlogin|passwordauthentication|kbdinteractiveauthentication|pubkeyauthentication|authenticationmethods|allowusers) '
sudo systemctl daemon-reload
sudo systemctl enable --now ssh.socket
sudo systemctl restart ssh.socket
systemctl status ssh.socket --no-pager
sudo ss -lntp
```

Check that SSH listens only on `127.0.0.1:2222`, not on wildcard or LAN addresses. Other config fragments may change the effective policy; resolve conflicts before proceeding. `ssh.service` can be inactive until a connection triggers it. Distros without socket activation require their own service setup. Do not open router ports or expose an anonymous Rex listener.

## 6. Configure Windows SSH and verify trust

This guide assumes mirrored networking for Windows-to-Linux loopback. If it is not already enabled, apply the networking configuration in section 8 before testing SSH. Save running work before restarting WSL.

First, in the local Ubuntu console, get the host fingerprint:

```bash
sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

In PowerShell, replace the username:

```powershell
ssh -o HostKeyAlgorithms=ssh-ed25519 -i "$env:USERPROFILE\.ssh\rex_wsl_ed25519" -p 2222 YOUR_LINUX_USER@127.0.0.1
```

Accept the host key only after matching its fingerprint to the local output. Enter your key passphrase, run `rex ls`, and exit. Do not disable host key verification or blindly remove known host entries on mismatch.

Edit `%USERPROFILE%\.ssh\config` (preserve existing hosts; ensure the filename has no `.txt` extension):

```sshconfig
Host rex-wsl
    HostName 127.0.0.1
    Port 2222
    User YOUR_LINUX_USER
    IdentityFile ~/.ssh/rex_wsl_ed25519
    IdentitiesOnly yes
    ServerAliveInterval 30
    ServerAliveCountMax 3
```

From an elevated Windows PowerShell, enable the built-in SSH agent service:

```powershell
Set-Service ssh-agent -StartupType Automatic
Start-Service ssh-agent
```

Back in normal PowerShell as the key owner:

```powershell
ssh-add "$env:USERPROFILE\.ssh\rex_wsl_ed25519"
ssh-add -l
ssh -o BatchMode=yes -o ConnectTimeout=5 rex-wsl "rex ls"
```

The last command must succeed without prompting. Reload the key after reboot if necessary; do not remove its passphrase to work around this. On a managed work laptop, respect organizational policies and ask IT if service changes or scripts are restricted.

## 7. Add the Linux host in Rex

Open the Windows client, press Ctrl+Shift+P, select **Add Host**, and enter `ssh://rex-wsl`. Switch to that host and create a session. Within its terminal:

```bash
rex whoami
rex client ls
printf 'REX_BLOCK=%s\n' "$REX_BLOCK"
```

Expect a Linux Unix endpoint, session/window/block IDs and a `rex-win32` client. An SSH command executed outside a Rex block can show `-` for those IDs; that is normal.

## 8. Fix idle shutdown (Retry after closing Rex)

The original test found Ubuntu `Stopped` after closing the client, despite systemd and linger. The SSH port was unavailable. Disabling the distribution idle timeout fixed this in the tested WSL version.

Back up `%USERPROFILE%\.wslconfig` if it exists:

```powershell
$p = "$env:USERPROFILE\.wslconfig"
if (Test-Path $p) { Copy-Item $p "$p.bak-$(Get-Date -Format yyyyMMdd-HHmmss)" }
notepad $p
```

Merge these settings into their existing sections (see `wslconfig.example`):

```ini
[wsl2]
networkingMode=mirrored

[general]
instanceIdleTimeout=-1
```

Mirrored networking was used for Windows-to-Linux loopback connectivity. It requires compatible Windows/WSL versions; switching network modes can affect other services. Preserve existing resource limits and settings. `localhostForwarding` is ignored in mirrored mode. Do not duplicate sections. `instanceIdleTimeout` belongs under `[general]`, not `[wsl2]`. This global setting keeps distributions alive at the cost of retained resources; it does not start them after a reboot.

Save all work and close Rex, then from Windows:

```powershell
wsl --shutdown
wsl -d Ubuntu --exec /bin/true
```

After a few minutes without any Linux terminal open, verify `wsl --list --verbose` still reports Running and retry the SSH check. If unsupported or ineffective on your version, consult WSL documentation before changing other settings.

## 9. Fix cold-start timing with the launcher

On a Windows cold start, our Ubuntu distribution reported Running before `ssh.socket` began listening. Rex displayed Retry and recovered when SSH became available. The launcher starts WSL, checks authenticated `rex ls`, then starts the GUI. It does not install anything or alter your SSH settings.

Save all package files in a permanent folder, e.g. `$HOME\Scripts\Rex-WSL`. From that folder in PowerShell (replace the example Rex executable path):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Start-Rex.ps1 -RexPath 'C:\Path\To\Rex\rex.exe' -Distro Ubuntu -SshHost rex-wsl
```

Expected output: three steps ending in `Rex Server ready. Launching Rex!`. `-WslPath` optionally overrides the WSL executable; the launcher prefers the installed Program Files version and falls back to PATH. `-TimeoutSeconds` controls the retry window (default 90); it is not a hard timeout for WSL startup or a stalled remote command. The launcher logs SSH failures to `%LOCALAPPDATA%\RexWslLauncher\last-launch.log` (may contain local environment details; redact before sharing). Review scripts before running; Bypass is process-scoped, not a permanent policy change. Do not bypass organizational restrictions.

## 10. Desktop shortcut (optional)

After successful visible launch, close Rex and run from the same directory:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Create-RexShortcut.ps1 -RexPath 'C:\Path\To\Rex\rex.exe' -Distro Ubuntu -SshHost rex-wsl
```

Use the new **Rex - WSL** shortcut instead of the original shortcut. It uses the Rex icon and a hidden PowerShell window (a brief flash may occur). Keep scripts in their folder. The same optional WSL path and timeout arguments are supported. If launching fails silently, run the launcher visibly and inspect its log. The shortcut does not change Windows startup settings or force Rex to select a specific host; select the Linux host in Rex as needed.

## 11. Acceptance tests

- Confirm `ssh -o BatchMode=yes rex-wsl "rex ls"` succeeds.
- In Rex, run `rex whoami` and save PID, instance ID and start time. Create a disposable session and run `while true; do date; sleep 2; done` in a dedicated block.
- Close the GUI completely, leave it closed a few minutes, then reopen through the shortcut. Confirm the same instance, session and still-running test process. Stop the test with Ctrl+C.
- Save work and reboot Windows. Open the shortcut without manually starting WSL. Confirm no initial Retry and successful Linux host connection. A new server instance is expected after reboot; running Linux processes do not survive a real reboot.

Original lab evidence: same Rex PID, instance ID and start time after closing and reopening the GUI; successful start through the original custom shortcut after reboot. Long-duration, suspend/resume and other machines remain untested. The configurable release scripts are adaptations, not binaries or a verified cross-machine installer.

## 12. Troubleshooting

Run in Windows PowerShell:

```powershell
wsl --list --verbose
Get-Service ssh-agent
ssh-add -l
Test-NetConnection 127.0.0.1 -Port 2222 -InformationLevel Quiet
ssh -v -o BatchMode=yes -o ConnectTimeout=5 rex-wsl "rex whoami"
```

If Ubuntu is stopped, start it and check the persistence setting. If Ubuntu is running but the port is closed, check the socket and networking from a local Linux console. If the key is unavailable, reload it. If SSH works but `rex ls` fails, check the remote PATH and Rex user service. If both work but the GUI fails, collect client/server versions and report the issue. Do not reset the server before collecting evidence or while valuable processes are running.

```bash
systemctl status ssh.socket ssh.service --no-pager
sudo ss -lntp
sudo journalctl -b -u ssh.socket -u ssh.service --no-pager -n 50
systemctl --user status rex.socket rex.service --no-pager
journalctl --user -u rex.service --no-pager -n 50
```

In our lab, scheduled tasks running `sleep infinity` failed and were discarded; no need to reproduce them. A direct anonymous Rex TCP listener was suggested by another user but not tested; it removes authentication and is not part of this guide.

## 13. Resource management and rollback

Closing the GUI does not stop WSL with the idle timeout disabled. To free resources, save work and run `wsl --terminate Ubuntu` (kills processes in that distribution). To restore default idle behavior, remove the added timeout or restore the backup and apply during a planned WSL shutdown. Remove the shortcut and scripts if no longer needed. If reverting SSH, restore backed-up configuration and the previous service/socket state; remove only the dedicated authorized key and SSH alias if no longer used. Never delete unrelated keys or disable a shared SSH agent. The launcher does not require elevation, but initial system setup can.

## References

- [Rex / Superlogical](https://www.superlogical.com/rex)
- [Microsoft WSL configuration](https://learn.microsoft.com/en-us/windows/wsl/wsl-config)
- [Microsoft systemd in WSL](https://learn.microsoft.com/en-us/windows/wsl/systemd)
- [Microsoft OpenSSH key management](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_keymanagement)

Based on the original hands-on installation and troubleshooting notes. Community contribution; not affiliated with or endorsed by Superlogical. Feedback and reports from other configurations are welcome.
