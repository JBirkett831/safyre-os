# Packaging a custom distro for the Asahi installer: findings (2026-12-12)

## 1. Installer plumbing

Sources: https://github.com/AsahiLinux/asahi-installer (README, scripts/bootstrap-prod.sh, src/osinstall.py, src/urlcache.py), https://ubuntuasahi.org/install, https://pagure.io/fedora-asahi/project/issue/6, https://discussion.fedoraproject.org/t/how-to-install-custom-asahi-image/131015, https://github.com/AsahiLinux/asahi-installer-data

Bootstrap script (bootstrap-prod.sh) is a /bin/sh script wrapped in `if true; then ... fi` (truncated-download safe). It checks for /System (macOS), checks curl supports file:// (macOS >= 13.5), uses /tmp/asahi-install, fetches VERSION_FLAG, downloads installer-<ver>.tar.gz from INSTALLER_BASE, fetches installer_data.json from INSTALLER_DATA (fallback INSTALLER_DATA_ALT), then `exec caffeinate -dis sudo -E ./install.sh`.
Variables (upstream defaults):
- VERSION_FLAG=https://cdn.asahilinux.org/installer/latest
- INSTALLER_BASE=https://cdn.asahilinux.org/installer
- INSTALLER_DATA=https://github.com/AsahiLinux/asahi-installer-data/raw/prod/data/installer_data.json
- INSTALLER_DATA_ALT=https://alx.sh/installer_data.json
- REPO_BASE=https://cdn.asahilinux.org  (parent for RELATIVE `package` paths; osinstall.py prepends REPO_BASE + "/os/" when `package` is not http)
- REPORT / REPORT_TAG (stats; can be dropped)
The README says downstream distros are "encouraged to host their own modified copy" of the bootstrap script. Build options M1N1_STAGE1 and LOGO are for downstreams.

Ubuntu Asahi's script: INSTALLER_BASE and VERSION_FLAG stay on cdn.asahilinux.org (reuses the official installer tarball), INSTALLER_DATA=https://ubuntuasahi.org/installer_data.json. Fedora's proposal (pagure issue 6) overrides INSTALLER_DATA, INSTALLER_DATA_ALT, REPO_BASE. So the minimal change for us: copy bootstrap-prod.sh, change INSTALLER_DATA (and drop/point ALT), leave INSTALLER_BASE alone.

installer_data.json: `{"os_list":[ {...} ]}`. Real current entry (Fedora Asahi Remix 45 KDE, from asahi-installer-data prod):
```
{"name":"...","default_os_name":"Fedora Linux with KDE Plasma",
 "boot_object":"m1n1.bin","next_object":"m1n1/boot.bin",
 "package":"https://.../fedora-45-kde-202611011600.zip","icon":"fedora.icns",
 "supported_fw":["12.3","12.3.1","13.5","14.8.3"],
 "extras":[ rpm URLs ],
 "partitions":[
  {"name":"EFI","type":"EFI","size":"524288000B","format":"fat","volume_id":"0x7f7dfac2",
   "copy_firmware":true,"copy_installer_data":true,"source":"esp"},
  {"name":"Boot","type":"Linux","size":"1073741824B","image":"boot.img"},
  {"name":"Root","type":"Linux","size":"14826864640B","expand":true,"image":"root.img"}]}
```
Keys (osinstall.py): top: name, default_os_name, icon, boot_object (built into m1n1 stage1 from boot/), next_object (sets chainload= to the file on the ESP), package, supported_fw, extras (URLs downloaded into asahi/extras on ESP; optional, `[]`/`{}` ok), expert, external_boot. Partition: size (rounded up to 1 MiB; image size must be multiple of 4 KiB), type, name, format ("fat" only), volume_id, expand (gets leftover space), image (zip member dd'd raw), source (zip dir extracted to the mounted FAT), copy_firmware (-> vendorfw/ on ESP), copy_installer_data (-> asahi/ dir on ESP).
Also in the official list: "UEFI environment only" entry (esp-only zip, 0-size partitions) as an alternative route (install UEFI env, then boot a normal arm64 ISO from USB). The Asahi policy page calls this the PREFERRED method.

Zip layout, verified by reading the central directory of fedora-45-minimal-202611011600.zip over HTTP range requests (deflate-compressed):
```
boot.img   1073741824 B raw (117 MB compressed)   # ext4 /boot
root.img   4276092928 B raw (1.02 GB compressed)  # whole root fs image (btrfs/ext4)
fedora.icns
esp/EFI/BOOT/{BOOTAA64.EFI,bootx64.efi,fbaa64.efi,mmaa64.efi}
esp/EFI/fedora/{BOOTAA64.CSV,grub.cfg,grubaa64.efi,mmaa64.efi,shim.efi,shimaa64.efi}
esp/m1n1/boot.bin      # 8 MB: m1n1 stage 2 + U-Boot + DTBs (payload chain)
```
Fedora's make-asahi-installer-package.sh (kiwi-descriptions repo, mirror: https://git.resf.org/thefossguy/asahi-kiwi-descriptions) splits the kiwi raw disk (fdisk, dd) into esp (7z-extracted), boot.img, root.img; edits grub.cfg (`source`->`configfile`, bz 2235692), removes EFI/BOOT/grubaa64.efi and EFI/BOOT/grub.cfg; reads ESP volume id via `file`; zips with 7z; writes JSON with supported_fw ["13.5"] (older), name/default_os_name, partition sizes from stat. Needs 7z, fdisk, fatcat, zip, zstd. post_bootstrap.sh touches /boot/.builder so update-m1n1 doesn't autodetect ESP at build time.

Redirects / range requests (src/urlcache.py, read in full):
- Uses http.client, 1 MiB blocks, `Range: bytes=a-b` GETs, readahead, 10 retries with reconnect.
- get_size() does HEAD and FOLLOWS redirects (up to 10) via Location, and updates self.url to the final URL; later range GETs go straight to the final URL and do not themselves handle redirects. Needs Content-Length on the HEAD response (no fallback). Does not check for 206.
- Applies to `package` (zip streamed via zipfile on a seekable cache). `extras` use a different path (read whole).
- installer_data.json itself is fetched by curl in bootstrap (curl -L semantics: check script; we host our own, so use `-L` ourselves).
Empirical test today (github.com/BurntSushi/ripgrep release asset): HEAD on github.com URL -> 302 to release-assets.githubusercontent.com (Azure blob SAS); HEAD on final URL -> 200 with Content-Length + Accept-Ranges: bytes; range GET -> 206. So mechanically compatible.
RISK (unconfirmed in practice): the signed redirect URL carries a `jwt` with a 5-minute exp (nbf->exp = 300 s) and SAS `se` ~1 h. Because urlcache resolves the redirect ONCE at get_size and reuses that URL for the whole install (download takes many minutes), later range requests could 403 after expiry. Test result of a range GET against the saved URL ~400 s later: see bottom of this file. No upstream report found either way. Mitigation: host the zip somewhere without expiring signed redirects (own CDN/Cloudflare R2/bunny, which is what Fedora does: asahilinux-fedora.b-cdn.net), or use a tiny redirecting front that serves direct. Fedora/Asahi serve zips from a plain CDN with Accept-Ranges and a stable URL.

## 2. Sizes and GitHub limits
Measured via HEAD on https://asahilinux-fedora.b-cdn.net/os/fedora-45-*-202611011600.zip (current prod JSON):
- minimal 1,146,850,086 B (1.07 GiB); root.img 4.0 GiB raw; total partitions 5.47 GiB
- server 1,240,267,920 B (1.16 GiB); 5.75 GiB partitions
- GNOME 2,855,271,477 B (2.66 GiB); 11.9 GiB
- KDE 4,641,991,595 B (4.32 GiB); 15.3 GiB
F42-44 sizes not measured (old URLs not in prod JSON); Fedora 42 announcement lists KDE/GNOME/Server/Minimal (https://fedoramagazine.org/fedora-asahi-remix-42-is-now-available/). Sizes grow modestly per release.
Conclusion: the zip deflates a raw root.img, and minimal compresses to ~1.0 GB for a 4 GiB image. A slim ~1.8 GB-of-content image would deflate to well below 2 GiB (already-compressed content, e.g. a squashfs inside, would not shrink, so size the root.img by real content, not the ISO; and don't put a squashfs inside as dd image unless boot logic needs it). Fits under 2 GiB if the zip stays < 2 GiB (2,147,483,648 B; GitHub says "under 2 GiB"), keep margin. Also zip64 is fine for Python zipfile.
GitHub limits (https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases): each file < 2 GiB, up to 1000 assets/release, no total-size limit, bandwidth "not limited" (per docs; no explicit fair-use text found there).
GitHub Pages: serves static files over HTTPS (pages.github.com HTTP 200, server GitHub.com). A .sh file is served as text (typically application/x-sh or text/plain); `curl | sh` ignores content type. JSON served as application/json. Not verified live for a specific site; no known issue. Pages sets `Cache-Control: max-age=600` (from memory, unconfirmed here), so updates can lag ~10 min. raw.githubusercontent.com also works (the official installer uses github.com/.../raw/... for its data), but serves text/plain with nosniff; fine for curl.

## 3. First boot / ESP
Sources: Fedora kiwi-descriptions (files seen: builder.py, config.sh, config.xml, post_bootstrap.sh, pre_disk_sync.sh, components/, platforms/, repositories/, root/etc/); policy page https://asahilinux.org/docs/alt/policy/. Fedora docs pages were blocked by Anubis for my fetcher, so details below are PARTLY UNCONFIRMED.
- Installer provides: m1n1 stage 1 (boot_object m1n1.bin built into the macOS-side boot object, registered via kmutil) which chainloads next_object esp/m1n1/boot.bin. Installer also copies vendor firmware (copy_firmware -> ESP vendorfw/) and installer data (asahi/ dir).
- Image provides on ESP: m1n1/boot.bin (m1n1 stage 2 + U-Boot + DTBs, built by update-m1n1 in the image), shim/grub (EFI/fedora), BOOTAA64.EFI fallback. Boot.img = /boot (kernel/initramfs/grub). Root.img = rootfs.
- Policy (forked installer + disk image route) requires: ZIP-compressed web-streamable images, scrambled root UUID and root partition growth on first boot, all hardware working first boot, images current. Fedora: expand:true grows the partition at install time; filesystem growth + UUID scramble done by image first-boot services (specific units UNCONFIRMED; check kiwi config.sh/ root/etc in kiwi-descriptions). Firmware: asahi-fwextract/ vendorfw loaded from ESP via initramfs hook (asahi-scripts) is how Fedora does it (from memory; unconfirmed here). initial-setup / plasma-setup for Fedora Asahi: UNCONFIRMED (Fedora KDE uses plasma-setup in F43+; our meniscus setup screen replaces this).
- Our slim image must keep update-m1n1 + asahi-scripts + asahi-fwextract + uboot-asahi packages, and generate esp/m1n1/boot.bin at build (Fedora uses /boot/.builder flag so update-m1n1 does not autodetect ESP in the chroot).

## 4. QEMU/KVM smoke test
No reports found specifically for the Fedora Asahi kernel under QEMU virt. Facts: the Asahi kernel is kernel-ark + Asahi patches (a generic arm64 config superset, virtio drivers are normally built in or modules in Fedora config), so booting under `-M virt -cpu host -enable-kvm` with UEFI (edk2-aarch64) is plausible. Asahi's own Windows VM doc uses `-cpu host -M virt -enable-kvm`: https://asahilinux.org/docs/sw/windows-11-vm/. Caveats: Apple Silicon host with 16K pages (host kernel here is +16k): guest kernel is 16K-page too, KVM on M1/M2 supports 16K guests; edk2 on aarch64 is fine. The image's ESP boots via EFI/BOOT/BOOTAA64.EFI -> shim/grub, which a generic UEFI will use (m1n1/U-Boot are skipped). Asahi-specific hardware drivers just won't bind. Expect to need: convert esp/boot.img/root.img into a GPT disk (dd partitions into a raw disk), and the initramfs must have virtio_blk/virtio_scsi (dracut hostonly may omit them: build initramfs with --no-hostonly or add drivers; this is a common failure with kiwi/asahi images -- unconfirmed for Asahi). Verdict: likely works; unconfirmed; worth trying early.

## 5. Asahi stance
https://asahilinux.org/docs/alt/policy/ : guidelines are for distros wanting official/semi-official support and listing in docs; Fedora Asahi Remix is the flagship. No naming/branding rule stated. Preferred: use the official installer for a minimal UEFI environment ("UEFI environment only" entry) and boot standard distro media, rather than a forked installer + image (explicitly discouraged "for workstation hardware"). Forked installer/image route is allowed but the distro must build, host, maintain, and keep current its own installer/images and provide first-line support; Asahi provides no hosting/CI. Delisting possible for stale images/packages. Nothing found about third parties reusing cdn.asahilinux.org installer tarball (Ubuntu Asahi does so); Asahi's README encourages hosting your own bootstrap copy. Practical: do not claim Asahi project support or endorsement; say "built on Fedora Asahi Remix / Asahi Linux components"; users should not file bugs to Asahi. (Trademark-style naming rules: none found; unconfirmed.)

Alternative worth noting: ship a Safyre ISO and tell users to first run the official installer's "UEFI environment only" option; avoids hosting a fork but needs 2 steps.

## Redirect expiry test result
Range GET against the saved release-assets URL 400 s after the redirect (past the 5-min jwt exp) still returned 206. So the 5-minute jwt did not break reuse; the SAS `se` (~1 h) is the remaining limit, which would only bite if an install download exceeds ~1 h. Risk is LOW, still untested end-to-end with the real installer.
