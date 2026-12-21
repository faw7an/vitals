<div align="center">

<img src="docs/images/icon.png" width="96" alt="Vitals icon">

# Vitals

**Your Mac's health, one click from the Dock.**

Battery temperature on the Dock tile. A liquid-glass panel with CPU, memory, storage and thermal state.
Tap anything for a smooth history graph.

<img src="docs/images/panel.jpg" width="440" alt="The Vitals panel: battery, CPU, memory, thermal and storage cards">

</div>

I used to open `btop` in a terminal just to see whether my MacBook was running hot and wearing out its
battery. Vitals puts that one click away, where the Dock already is.

## Install

```sh
brew install --cask faw7an/tap/vitals
```

Then open **Vitals**, right-click its Dock icon and choose **Options → Keep in Dock**. Click the icon any
time to open the panel.

```sh
brew upgrade --cask vitals     # update
brew uninstall --cask vitals   # remove (add --zap to also delete its history)
```

**Requires** macOS 26 (Tahoe) or later on Apple Silicon. Developed and tested on a MacBook with an Apple M2.
Intel Macs are not supported.

> **About the Gatekeeper step.** Vitals is not notarized, so the cask removes the macOS quarantine flag from
> the app after installing it. [Exactly what that does, and the safer alternatives, are explained below](#gatekeeper-and-the-cask-postflight).

## What you get

| | |
|---|---|
| **Menu-bar mode** | Don't want Vitals in the Cmd+Tab switcher? Open **Settings** (the button under the panel) and turn off **Dock icon**. The Dock icon and the Cmd+Tab entry go away together (macOS ties them to each other) and Vitals moves to a menu-bar icon showing the temperature. Right-click it for Quit. |
| **Dock tile** | Live battery temperature on the icon. It turns amber at 40 °C and red at 45 °C (1 °C hysteresis so it doesn't flicker). |
| **Heat alerts** | A notification when the Mac gets warm or hot: once per level, never more than every 30 minutes. Switch it off in Settings. |
| **Battery** | Temperature, real *Maximum Capacity* health (the same number as System Settings), cycle count, charge and power state, and a 30-day wear trend. |
| **CPU** | Load and hottest die. The **Cores** page shows all 8 cores split into Efficiency and Performance, plus every temperature sensor. The **Apps** page shows what is using the CPU. |
| **Memory** | Used, total, pressure and **swap**, with a graph of both. The **Apps** page shows which apps hold the memory. |
| **Storage** | Free space on your data volume, with a history graph. |
| **Thermal** | macOS's own thermal state (Nominal, Fair, Serious, Critical) over time. |
| **History** | 15 minutes, 1 hour or 24 hours, with min/avg/max bands, hover to inspect. Short outages are bridged with a dashed line; real gaps stay empty. |

<table>
<tr>
<td><img src="docs/images/battery.jpg" alt="Battery history"></td>
<td><img src="docs/images/cpu.jpg" alt="CPU history with die temperature"></td>
</tr>
<tr>
<td><img src="docs/images/cpu-cores.jpg" alt="All cores and temperature sensors"></td>
<td><img src="docs/images/cpu-apps.jpg" alt="Top apps by CPU"></td>
</tr>
<tr>
<td><img src="docs/images/memory.jpg" alt="Memory and swap history"></td>
<td><img src="docs/images/storage.jpg" alt="Storage history"></td>
</tr>
<tr>
<td><img src="docs/images/settings.jpg" alt="Settings: launch at login, heat alerts, Dock icon"></td>
<td></td>
</tr>
</table>

## Gatekeeper and the cask postflight

macOS **Gatekeeper** checks every app that arrives from the internet. Anything downloaded gets a hidden
`com.apple.quarantine` attribute, and on first launch Gatekeeper requires the app to be signed with a paid
Apple Developer ID **and notarized** by Apple. Vitals is a free, open-source project, so it is only
*ad-hoc signed* (a signature with no identity behind it). Without the workaround macOS shows
*"Vitals is damaged and can't be opened"* or *"Apple could not verify Vitals is free of malware"*.

The cask in [`faw7an/homebrew-tap`](https://github.com/faw7an/homebrew-tap) therefore has a **postflight**
step. Homebrew runs it right after it copies `Vitals.app` into `/Applications`, on every install and every
upgrade:

```ruby
postflight_steps do
  run "/usr/bin/xattr",
      args: ["-dr", "com.apple.quarantine", "{{appdir}}/Vitals.app"],
      sudo: false
end
```

In plain words:

- `xattr -dr com.apple.quarantine <path>` **deletes the quarantine attribute**, recursively, from that one
  app bundle. With no quarantine flag, Gatekeeper never runs its first-launch check, so the app opens
  normally.
- `{{appdir}}/Vitals.app` limits it to Vitals' own bundle. It does **not** change your Gatekeeper
  settings, touch any other app, or need `sudo`.
- It is the same effect as running that `xattr` command yourself, or as right-click → Open → Open.

**The trade-off, stated honestly:** the quarantine check exists to protect you from running unknown
software. By removing it you are trusting that this repository's release really is the code you can read
here. Things that help you check that:

- The cask pins the download to a **SHA-256 checksum**; Homebrew refuses a file that doesn't match.
- Every release is built by [GitHub Actions](.github/workflows/release.yml) from the commit it names, and
  the workflow is in this repo.
- The app makes **no network connections** and the code is small enough to read.

If you'd rather not remove quarantine, install without the cask and approve the app yourself:

```sh
# Option 1: download Vitals-macos-arm64.zip from Releases, unzip, then:
xattr -dr com.apple.quarantine Vitals.app      # or: right-click the app → Open → Open

# Option 2: build it yourself. Nothing downloaded, so nothing is quarantined.
git clone https://github.com/faw7an/vitals.git && cd vitals
./scripts/install.sh
```

The real fix is notarization (Apple's Developer Program, US$99 a year). If this project ever gets one, the
postflight step goes away.

## Privacy

Everything stays on your Mac. Vitals contains no networking code at all. It writes two small files to
`~/Library/Application Support/Vitals/`: `history.json` (the last 24 hours of readings) and `health.json`
(one battery-capacity entry per day). Delete the folder to reset it. The only other process it starts is
`/usr/bin/pmset`, to read the battery's Maximum Capacity (see below).

## How it works

| Reading | Source |
|---|---|
| Battery temperature | Apple's `gas gauge battery` HID temperature sensor (falls back to the IORegistry) |
| Battery health | `pmset -g batt -xml`, key *Maximum Capacity Percent*. macOS keeps this number in a service that only Apple-entitled programs can query directly. It is cached for 6 hours and re-read when the cycle count changes. If it can't be read, the card shows a clearly labelled *estimate* from the capacity ratio instead. |
| CPU load, per core | `host_processor_info` tick deltas; core types (E/P) from the device tree's `cluster-type` |
| Die temperatures | Every HID temperature sensor, grouped by name |
| Memory, swap | `host_statistics64`, `vm.swapusage` |
| Storage | The data volume's "available for important usage" (the number Finder shows) |
| Top apps | `libproc` (`proc_pid_rusage`), grouped by app bundle, sampled only while the Apps page is open |
| Thermal state | `ProcessInfo.thermalState` |

**Be aware:** reading the HID temperature sensors uses private Apple symbols (resolved at runtime with
`dlsym`). That's why Vitals can't be in the Mac App Store, and why a future macOS update could break a
sensor. When a reading isn't available the field shows `—` rather than a wrong number.
Apple does not document which die sensor belongs to which core, so Vitals lists sensors as sensors instead
of inventing per-core temperatures.

## Build from source

Needs Xcode 26 or later (Swift 6.2). There are no third-party dependencies.

```sh
swift build           # debug build
swift test            # unit tests (a few open real windows, so run inside a logged-in session)
./scripts/bundle.sh   # builds build/Vitals.app (release, ad-hoc signed)
./scripts/install.sh  # installs to ~/Applications/Vitals.app
./scripts/install.sh --restart   # same, and relaunch if it is running
```

## Releases

Day-to-day work happens on `dev` (pushes there build and test, but never release). To ship, fast-forward
`main` to `dev`:

```sh
git switch main && git merge --ff-only dev && git push origin main && git switch dev
```

Every push to `main` that changes code runs [the release workflow](.github/workflows/release.yml):

1. Runs the tests on a macOS 26 runner.
2. Builds and ad-hoc signs `Vitals.app`, versioned `MAJOR.MINOR.<run number>` (`MAJOR.MINOR` lives in
   [`VERSION`](VERSION)).
3. Publishes a GitHub release with the zip and its checksum.
4. Calls the tap's reusable workflow, which re-hosts the zip, pins its SHA-256 in
   [`Casks/vitals.rb`](https://github.com/faw7an/homebrew-tap/blob/main/Casks/vitals.rb) and commits it.
   That step needs a `HOMEBREW_TAP_GITHUB_TOKEN` repository secret and is skipped without one.

Pushes that only touch Markdown, `docs/` or the license don't release.

## Project notes

Design and planning notes are in [`docs/`](docs/); [`bridge.md`](bridge.md) is the working handoff file for
the coding agents used on this project.

## License

[MIT](LICENSE)
