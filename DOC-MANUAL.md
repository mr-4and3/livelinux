# How to use the USB stick

This document shows the typical workflow for a USB stick prepared with a bootable live system and a separate encrypted data partition.

## Use case overview

```mermaid
flowchart LR
    User[User]
    Internet[Internet]
    Computer["Computer (Uefi,Normal)"]

    subgraph USB_Workflow[USB stick]
        UBoot((Boot USB on any computer))
        UOpen((Open Encrypted partition))
        UTor((Use Tor Browser for web access))
        URW((Read write files))
        UClose((Close encrypted partition again))
        UApp((Use Live system applications))
        TorBrowser[Tor Browser]
        EPart[Encrypted Partion]
        NPart[None encrypted Partion]
        Apps[Live System applications]
    end

    User --> UBoot
    UBoot --> Computer
    User --> UOpen
    User --> UTor
    User --> URW
    User --> UClose
    User --> UApp
    TorBrowser <--> Internet
    UTor --> TorBrowser
    UOpen --> EPart
    URW --> EPart
    URW --> NPart
    UClose --> EPart
    UApp --> Apps
    Apps <--> Internet
```

# How to create the USB stick

## Tooling overview

The tooling used to create the USB stick is:

| script | description | configurations | commands |
| ------ | ----------- | -------------- | -------- |
| `st-iso.sh` | Builds the custom live ISO from the source antiX image and applies the live-system customizations. | `--iso`<br>`--workdir`<br>`--iso-output`<br>`--customize-script`<br>`--passwd-script` | `system-check`<br>`clean`<br> `prepare`<br>`extract`<br>`customize`<br>`shell`<br>`passwd`<br>`make-iso`<br>`all` |
| `st-usb.sh` | Writes the generated ISO to a USB drive and creates the Linux, encrypted data, and optional unencrypted data partitions. | `--iso`,<br>`--usb-drive`<br>`--linux-size`<br>`--encrypted-size`<br>`--none-encrypted-size`<br>`--sizes` | `system_check`<br>`list-sticks`<br>`parted`<br>`format`<br>`update-linux`<br>`encrypt`<br>`format-data`<br>`all` |
| `st-test-iso.sh` | Starts the generated ISO in QEMU to test booting in a virtual machine. | ISO path as the first argument (default: `./custom-linux.iso`) | none; executes immediately with the ISO file |
| `st-qemu-chroot.sh` | Boots the extracted chroot directly in QEMU using the matching kernel and an adapted copy of the live initramfs. | `--workdir`<br>`--prepare-only` | none; prepares the initramfs and starts QEMU |
| `st-test-usb.sh` | Tests a USB device by booting it in QEMU with UEFI firmware. | `--usb-device <device_path>`<br>`--qemu-mode <MODE>` (static or dynamic; default: `static`) | none; executes immediately with the target USB device |
| `st-crypt.sh` | Opens and closes the encrypted USB data partition for normal file access. | `-d/--device`<br> `-m/--mapping`<br> `-p/--mountpoint` | `open`<br> `close` |

## Encryption

The encryption use truecrypt. This is unsecure and will be changed in next versions.

## Preparing the USB stick

Build the custom ISO with `st-iso.sh` as described below in ISO section. Then write it to a USB drive with:

```bash
sudo ./st-usb.sh \
  --usb-drive /dev/sdX \
  --iso ./custom-linux.iso \
  --sizes 15,20,5 \
  all
```

Replace `/dev/sdX` with the correct USB device. The deployment script erases the selected drive, so verify the device path carefully before running it.

## Typical usage flow

1. Boot the prepared USB stick on a computer.
2. Start the live system (**systemd** variant) and log in.
3. Open the encrypted data partition with the password.
4. Copy or work on files that should stay protected.
5. Use the Tor Browser for anonymous or restricted browsing.
6. If needed, save data to the unencrypted partition for regular files.
7. After finishing the work, close the encrypted partition again.
8. Remove the USB stick safely.

## Important note

The encrypted partition is meant for sensitive files. It should only stay open while actively in use, and it should be closed again after the work is done.

## Example workflow

```text
User
  -> boots USB stick
  -> opens encrypted partition
  -> uses Tor Browser or other Applications
  -> stores non-sensitive files on the unencrypted partition
  -> closes encrypted partition
  -> removes USB stick safely
```

## Practical rule

- Sensitive data: encrypted partition
- Temporary or public data: unencrypted partition
- Always close the encrypted partition after use

This keeps the secure storage protected while still allowing a simple file transfer workflow on the unencrypted side.

## Open encrypted partion

After login use the `open_crypt` starter or open the terminal and type in

```bash
st-crypt.sh open
```

After the encrypted partition is mounted at `/mnt/usbdata`, its directory opens
in the default file manager when a graphical desktop session is available.
Without a graphical session, the script reports the mount path instead.

## Close encrypted partion
After login use the `close_crypt` starter or open the terminal and type in

```bash
st-crypt.sh close
```

# How to prepare a ISO

## ISO build workflow

```mermaid
flowchart TD

    subgraph Prepare[Prepare]
        Clean["clean<br>Clean work directory after confirmation"]

        EnsureWorkDir["ensure_workdirs<br>create build directories"]
        Clean --> EnsureWorkDir
    end


    Start([Start]) --> Systemcheck["Preflight check:<br/>sudo ./st-iso.sh system-check"]
    Start --> Clean
    Systemcheck --> QReqTool{Required tools available?}
    QReqTool -- No --> Install["sudo ./scripts/st-install.sh"]
    Install --> Systemcheck
    QReqTool -- Yes --> StartBuild["Start build:<br/>all or individual commands"]
    StartBuild --> Prepare
    Prepare --> Extract["extract<br/>Mount source ISO, copy boot files,<br/>and extract antiX/linuxfs"]
    Extract --> Customize["customize<br/>Prepare chroot and run<br/>customization script"]
    Customize --> QPassword{Optional password change<br/>in individual build?}
    QPassword -- Yes, individual commands only --> SetPassword["Run separately:<br/>sudo ./st-iso.sh passwd"]
    QPassword -- No --> MakeIso["sudo st-iso make-iso"]
    SetPassword --> MakeIso
    MakeIso --> Umount["Unmount chroot,<br/>create SquashFS and MD5"]
    Umount --> CheckXorriso["Check boot files and create<br/>hybrid ISO with xorriso"]
    CheckXorriso --> Done([Done: custom-linux.iso])
```

The command sequence implemented by `st-iso.sh` is:

```text
system-check
prepare
extract
customize
make-iso
```

`all` runs `prepare`, `extract`, `customize`, and `make-iso` in sequence. The optional `passwd` step is not included and can only be run separately before `make-iso` when building with individual commands.


`prepare` already performs the cleaning step and creates the required working directories. Therefore, the complete build can also be started with:

```bash
sudo ./st-iso.sh all
```

The command `all` executes the following actions in this order:

1. `prepare` creates the working tree and deletes an existing work directory after confirmation.
2. `extract` mounts the source ISO, copies its files into the build area, and extracts the embedded Linux filesystem.
3. `customize` prepares the chroot and applies the live-system customization scripts.
4. `make-iso` rebuilds the SquashFS filesystem and creates the final hybrid-bootable ISO.

Not include in the `all` set is `passwd`. This must be called seperatly.

## Step descriptions

### 1. Check the required system tools

Run the check separately before starting a build:

```bash
sudo ./st-iso.sh system-check
```

The script verifies that `sudo`, `rsync`, `xorriso`, and `unsquashfs` are available. It also requires that the command is executed as root. The required packages are normally installed by running:

```bash
sudo ./scripts/st-install.sh
```

To check the required packages without installing them, run:

```bash
./scripts/st-install.sh --check-packages
```

The check returns a non-zero status and lists any missing requirements.

### 2. Clean and prepare the build tree

```bash
sudo ./st-iso.sh prepare
```

`prepare` performs the following actions:

- Deletes the current work directory after asking for confirmation.
- Cleans up any mounted filesystems inside that directory.
- Creates the `chroot` and `image` directories.
- Creates the `mnt` directory when the source ISO is extracted.

> The command name `prepare` includes the cleanup operation. Calling `clean` separately is only needed when you want to remove the existing work directory without starting the build.

### 3. Extract the source ISO

```bash
sudo ./st-iso.sh extract
```

The script:

1. Creates the mount directory for the source ISO.
2. Mounts the selected source ISO in loopback mode.
3. Copies all files from the source ISO into `work/image`, except the embedded `antiX/linuxfs` image.
4. Extracts `antiX/linuxfs` into `work/chroot` with `unsquashfs`.
5. Unmounts the source ISO.

The default source is `./MX-25_Xfce_x64.iso`. A different source can be selected with:

```bash
sudo ./st-iso.sh \
  --iso /path/to/source.iso \
  extract
```

### 4. Customize the live system

```bash
sudo ./st-iso.sh customize
```

The customization step prepares the chroot and applies the configured customization script. It mounts the required chroot filesystems, copies `/etc/resolv.conf`, and then runs the customization logic from `sh_ext_mx/customize_tor_browser.sh`.

The current customization changes include:

- Keyboard configuration.
- LightDM configuration.
- Decryption and USB live-mount support.
- Package installation settings.
- Removal of the MX welcome and installer desktop entries.
- Desktop configuration for the Tor Browser launcher.

The custom script can be replaced with another script using:

```bash
sudo ./st-iso.sh \
  --customize-script /path/to/customize.sh \
  customize
```

### 5. Optional: open an interactive chroot shell

```bash
sudo ./st-iso.sh shell
```

This step mounts the chroot filesystem interfaces when necessary and starts an interactive Bash shell inside `work/chroot`. Use it to inspect or manually change the live filesystem. Leave the shell with `exit` before creating the final ISO.

### 6. Optional: change the demo-user password

```bash
sudo ./st-iso.sh passwd
```

This command runs the password-setting script inside the extracted chroot and starts the `passwd demo` command. The password is requested interactively. Run this step before `make-iso` if the demo user should receive a new password.

The password script can be replaced with another script using:

```bash
sudo ./st-iso.sh \
  --passwd-script /path/to/passwd-script.sh \
  passwd
```

### 7. Create the SquashFS image and final ISO

```bash
sudo ./st-iso.sh make-iso
```

This step performs both packaging actions:

1. Unmounts the temporary chroot filesystems.
2. Removes the previous `work/image/antiX/linuxfs` file.
3. Creates a new compressed SquashFS image with `mksquashfs` using XZ compression.
4. Creates `work/image/antiX/linuxfs.md5` containing the resulting filesystem checksum.
5. Verifies that the required boot files exist.
6. Locates `isohdpfx.bin` from the installed Syslinux files.
7. Creates the hybrid-bootable ISO with `xorriso` and writes it to `custom-linux.iso` by default.

The output path can be changed with:

```bash
sudo ./st-iso.sh \
  --iso-output /path/to/output.iso \
  make-iso
```

The final ISO is a hybrid boot image with BIOS/UEFI boot support and uses the boot files from the extracted live system.

## Complete build example

The following command builds the ISO using the default paths:

```bash
sudo ./st-iso.sh \
  --iso ./MX-25_Xfce_x64.iso \
  --workdir ./work \
  --iso-output ./custom-linux.iso \
  all
```

The `all` command performs the same sequence as `prepare`, `extract`, `customize`, and `make-iso`. The optional `shell` and `passwd` commands are not included in `all`; run them separately when needed.

# Safe Stick GUI

Safe Stick is a Rust desktop application that provides a graphical interface for selected ISO-building and USB-management workflows. It runs the repository's shell scripts and shows their output in an integrated interactive terminal. The GUI complements the command-line scripts; use those scripts directly if you need options that are not exposed in the application.

### Install, build, and run

On Debian-based distributions using `apt-get` (including Debian, Ubuntu, Linux Mint, and MX Linux) or Arch-based distributions using `pacman` (including CachyOS), run the repository's configure script as your regular user. It installs Rust stable with rustup and the native packages needed to build the GUI; `sudo` is used only for system packages:

```bash
./configure.sh
. "$HOME/.cargo/env"
```

The configure script cannot change the `PATH` of its calling shell. The command above loads Rustup's Cargo path into the current terminal; new shells normally load it from the shell profile automatically. Then build and launch the application from the repository root:

```bash
cargo build --manifest-path safe-stick/Cargo.toml
cargo run --manifest-path safe-stick/Cargo.toml
```

The build embeds Git-tracked files from `scripts/`; keep the scripts tracked by Git for them to be included. When the application starts, it unpacks the embedded scripts into a temporary directory so they can use their relative files.

To create a portable x86_64 AppImage and the unpackable release archive:

```bash
make release-bundle
./dist/safe-stick-0.2.0-x86_64.AppImage
```

The release command builds in a Rocky Linux 8 container (glibc 2.28), bundles application libraries into the AppImage, and also creates `dist/safe-stick-<version>.tar.gz`. This baseline supports x86_64 Linux systems with glibc 2.28 or newer, including MX Linux 23, Arch Linux, and RHEL 8 or newer; it cannot guarantee compatibility with every Linux distribution or systems with older glibc. The host still needs a compatible desktop and graphics stack. Docker access (directly or through `sudo -A`) and network access are required. Creating the release requires the `main` branch and a clean Git working tree.

### ISO tab

The ISO tab contains fields for the source ISO, output ISO, work directory, customization script, and password script. Use **Browse...** to choose files or a directory. For **Custom ISO**, Browse opens a save dialog: select an existing ISO or enter a new filename; the `.iso` extension is applied automatically if needed. The embedded customization and password scripts are selected by default; alternative script paths can be entered when needed. Settings are saved in `~/.config/safe-stick/config.json` when the application exits.

The available actions are:

- **Extract** — extracts the source ISO into the work directory.
- **Customize** — applies the selected customization script to the extracted system.
- **Shell** — opens an interactive shell in the prepared chroot.
- **Set Password** — runs the selected password script.
- **Make ISO** — creates the output ISO from the prepared work tree.
- **Clean** — cleans the work tree.
- **Test iso** — starts the selected output ISO in QEMU.

For a complete ISO workflow, provide a valid source ISO and work directory, then run **Extract**, **Customize**, and **Make ISO** in order. **Set Password** is optional and should be run before **Make ISO**. The GUI disables actions when their required paths or workflow state are not valid.

### USB tab

Select **Refresh** to list detected USB block devices, then choose the target device. If exactly one device is detected and no current selection is available, Refresh selects it automatically; with multiple devices, choose one explicitly. Refresh is read-only and does not request sudo; its script output appears in the USB tab terminal. A device currently assigned to a VM or claimed by another process is not available as a host block device until it is released. The GUI displays the Linux, encrypted, and unencrypted partition size fields in gigabytes. The available actions are:

- **Make USB** — runs the USB creation workflow for the selected device.
- **Update Linux** — updates the Linux partition on a Safe Stick.
- **Open Encrypted** / **Close Encrypted** — opens or closes the selected Safe Stick's encrypted data partition.
- **Test Usb Stick** — tests the selected USB device in QEMU.

Currently, **Make USB** passes the selected device to the script but does not pass the ISO path or partition sizes from the GUI; the script's defaults are used. To specify a custom ISO or sizes, use `scripts/st-usb.sh` directly and see the command-line examples earlier in this manual.

> **Warning:** **Make USB** erases the selected device and recreates its partitions. Verify the selected device carefully before starting. The GUI checks the device and required inputs, but cannot protect data on a wrongly selected drive.

### Terminal and application settings

The terminal at the bottom displays command output and supports interactive commands and prompts. Use the mouse wheel over the terminal to navigate its scrollback. Use **Interrupt** to stop a running action, **Clear** to clear the terminal, and the terminal session selector to switch between sessions. Copy and paste controls are provided for terminal text. The **Log** tab replaces the terminal with a full-height, scrollable list of commands started by action buttons, including USB device refresh, during the current application run. Long commands wrap to the available width. Only one workflow action runs at a time.

The **About** tab displays the application version. **Install** checks and installs the host packages required by the shell workflows; it may request administrator authorization and add the user to the `kvm` group. If the group membership changes, log out and back in for it to take effect. **Default** resets the GUI settings to their initial values.

## Working directories

The build uses the following folders under the selected work directory (default):

- `work/mnt` — temporary mount point for the source ISO.
- `work/chroot` — extracted live root filesystem that receives customization changes.
- `work/image` — rebuilt content containing the boot files and the new SquashFS image.

The script removes the work directory when the process finishes, except for the generated ISO and the files that are intentionally retained in the selected output location.
