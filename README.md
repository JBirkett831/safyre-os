# Safyre OS

Safyre is a Linux-based OS built on Fedora. Fedora provides the kernel and the
base system. Safyre adds its own name, look, desktop session, login screen,
boot splash and default apps, in black, white and grey with a water-drop motif.

The desktop is Safyre's own compositor, [meniscus](https://github.com/JBirkett831/meniscus):
open apps are water drops, put-away apps are beads, and the app ring sits in
the bottom-left corner. The earlier desktop (stock
[niri](https://github.com/YaLTeR/niri) with Safyre's settings) stays as a
fallback session, "Safyre (Niri)".

## Requirements

- **Apple Silicon Mac:** Fedora Asahi Remix, KDE Plasma edition, installed with
  the official Asahi installer. Tested on a 13-inch M2 MacBook Pro. The
  installer ends by offering to remove Plasma (see below).
- **PC:** Fedora (Workstation or Everything) on x86_64.
- The Fedora release must be listed in [`scripts/supported-releases`](scripts/supported-releases)
  (currently 45).
- An internet connection, and your password (the script uses `sudo`).

## Try or install Safyre from an ISO

Download an ISO from the [Releases](https://github.com/JBirkett831/safyre-os/releases)
page: `aarch64` for ARM virtual machines (UTM, Parallels, QEMU/KVM on a Mac)
and ARM UEFI machines, `x86_64` for PCs and Intel/AMD virtual machines. Check
it against `SHA256SUMS`.

- Boot it in **UEFI** mode (legacy BIOS isn't supported). For a VM: UEFI on,
  4 GB of memory, a 32 GB disk.
- Safyre starts straight away from the disc; nothing is written to your disk.
- To install, use the **Install Safyre OS** drop: pick a disk and press
  Install. **The whole disk you pick is erased.** There is no dual-boot yet.
- After restarting, Safyre asks for your name and a password, and you're in.

The ISOs carry only Safyre's own apps. The x86_64 ISO has been tested in
QEMU only, not yet on real PCs. A bare Apple Silicon Mac needs the Mac
install below, not these ISOs.

## Install on an Apple Silicon Mac

**Preview: tested in a virtual machine only.**

This is for a Mac with an M1 or M2 chip that has never had Linux on it. Safyre OS
installs next to macOS. macOS stays as it is.

You need:

- macOS 13.5 or later.
- About 20 GB free in macOS.
- An internet connection.

Open Terminal and paste this line:

```sh
curl -L https://jbirkett831.github.io/safyre-os/install | sh
```

Choose **Safyre OS** from the list and follow the steps. Partway through, the
installer tells you to shut the Mac down and start it into Recovery. It shows
you how. Follow what it says on screen. When it is done, start the Mac again.
The first start opens Safyre's setup, which asks for your name and a password.

This Mac image is built on Fedora Asahi Remix. It is made by Safyre, not by the
Asahi Linux or Fedora projects. If something goes wrong, please open an issue on
[Safyre's GitHub issues](https://github.com/JBirkett831/safyre-os/issues). Don't
ask the Asahi or Fedora projects for help with it.

**To remove it later,** delete the Safyre OS partitions from macOS. Asahi's
[partitioning cheatsheet](https://github.com/AsahiLinux/docs/wiki/Partitioning-cheatsheet)
explains how.

This route is for new installs only. If you already run Fedora Asahi Remix, use
the install below.

## Install on an existing Fedora install

Open a terminal (Konsole) and run:

```sh
git clone https://github.com/JBirkett831/safyre-os.git
cd safyre-os
./scripts/install.sh
```

Run it as yourself, **not** with `sudo`: it asks for your password when it needs
it. When it finishes it prints what it changed. Then reboot.

Running it a second time is safe.

**Installed before 12 December 2026?** Older installs also added VS Code, Vivaldi,
kitty, Blender, Firefox and the Flatpak apps Element, Obsidian and MuseScore.
Installing now adds only Safyre's own apps, and never removes what is already
there. To remove the old extras if you want to:

```sh
sudo dnf remove code && sudo rm /etc/yum.repos.d/vscode.repo
sudo dnf remove vivaldi-stable && sudo rm /etc/yum.repos.d/vivaldi.repo
sudo dnf remove blender firefox
sudo flatpak uninstall im.riot.Riot md.obsidian.Obsidian org.musescore.MuseScore
```

(kitty stays: Safyre Terminal is built on it.)

## What install changes

1. **Adds one package source:** Safyre's own repo on COPR (`safyre/safyre`).
2. **Installs Safyre's packages** (`safyre-desktop` pulls in all of them). Only
   Safyre's own apps: no VS Code, Vivaldi, Blender, Firefox or Flatpaks.
3. **Switches the login screen** to Safyre's (greetd with a themed ReGreet, which
   Safyre builds itself because Fedora doesn't package it), with Safyre preselected.
   The old login screen (Plasma Login Manager on the Mac) is remembered in
   `/var/lib/safyre/previous-dm`, so uninstall can bring it back.
4. **Switches the boot splash** to Safyre's drop and rebuilds the boot image with
   Fedora's own tool. The old splash is remembered in `/var/lib/safyre/previous-plymouth`.
5. **Offers to remove Plasma (Mac only):** after showing the list and asking `[y/N]`.
   `uninstall.sh` puts it back.

It does **not** touch: the kernel, the Asahi boot chain (m1n1, U-Boot), firmware,
any `asahi-*` package, macOS, `/etc/os-release` (unless you agree to remove
Plasma on the Mac, which switches to the plain Fedora Asahi Remix identity), or
anything in your home folder.
Every step is written to `/var/log/safyre-install.log`. If a step fails, the
script stops there, and the log says which step it was.

## Using Safyre

On the login screen, **Safyre** is already selected. There is no taskbar or bar.
"Super" is the Command (⌘) key on a Mac, the Windows key on a PC.

| Keys | What it does |
|---|---|
| Super+Space | open or close the app ring |
| Super+Enter | open a terminal |
| Super+, | open Settings |
| Super+Q | close the drop |
| Super+F | spread the drop into a puddle, or back |
| Super+M | put the drop away as a bead |
| Super+Shift+T | open the last closed app again |
| Super+Shift+E | log out |

Settings → Keyboard lists every shortcut. If something goes wrong with the
drop desktop, pick **Safyre (Niri)** on the login screen instead.

## If the Safyre session won't start

On the Mac, the installer's last step shows the list of Plasma packages it would
remove and asks `[y/N]`. Nothing is removed unless you answer y, and your home
folder is never touched. After a y, Plasma is gone and `uninstall.sh` brings it
back. On a PC, Plasma is not removed. The first install normally runs inside
Plasma, so the removal is offered when you run `install.sh` again from the
Safyre session.

If the Safyre session won't start, open the **Session** list on the login screen
and pick **Safyre (Niri)**. If the login screen itself fails, use a text login
with **Ctrl+Alt+F3** (on a Mac keyboard: Control+Option+fn+F3).

## Uninstall

```sh
./scripts/uninstall.sh
```

If install.sh removed Plasma on the Mac, it first puts Plasma and the KDE
identity back. It turns the old login screen and boot splash back on, removes
Safyre's packages (including the ReGreet login screen) and the Safyre repo, then
lists what it kept (kitty, niri, greetd) with the command to remove each one.
Apps that older installs added (see above) are left alone. It never
touches your files. Reboot afterwards.

## Apps that can't run on Linux arm64

| App | On Safyre |
|---|---|
| Roblox, Roblox Studio | none |
| Voicemod | none |
| Muse Sounds (Muse Hub) | none (MuseScore itself is installed) |
| Safari, TestFlight | none |
| Zoom | use the website, app.zoom.us |
| ChatGPT, Claude | use the websites, chatgpt.com and claude.ai |

## If something goes wrong

- **The Safyre session won't start:** see [If the Safyre session won't start](#if-the-safyre-session-wont-start).
- **The login screen itself fails** (black screen or a blinking cursor): switch
  to a text console with **Ctrl+Alt+F3** (on a Mac keyboard: Control+Option+fn+F3),
  log in with your user name and password, then run:

  ```sh
  cd ~/safyre-os
  ./scripts/uninstall.sh
  sudo reboot
  ```

- **install.sh stopped with an error:** read the last lines of
  `/var/log/safyre-install.log`. Nothing after the failed step was changed, so
  fixing the cause (often the network) and running `./scripts/install.sh` again
  is safe.

## For developers

```sh
make lint            # ShellCheck and rpmlint
make test-scripts    # install/uninstall/session tests, no root needed
make test-packages   # builds every RPM in a Fedora container and tests it
make availability    # which apps exist for aarch64 and x86_64
```

Design and plan: [`docs/superpowers/`](docs/superpowers/).
Availability report and decisions: [`docs/availability.md`](docs/availability.md).

## License

Code and configuration: MIT ([LICENSE](LICENSE)).
Art (logo, wallpaper, splash images): CC BY-SA 4.0 ([LICENSE-art](LICENSE-art)).
