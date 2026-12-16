<p align="center"><img src="pics/icon.png" width="128" height="128" alt="Kaskade icon: three download chevrons cascading down"></p>

<h1 align="center">Kaskade</h1>

<p align="center"><em>Kaskade</em> is German for “cascade”. A torrent is a rushing stream, and its pieces cascade from peer to peer.</p>

A compact, keyboard-driven macOS app for controlling [qBittorrent](https://www.qbittorrent.org) through its Web API. It is pure Swift/SwiftUI with no third-party dependencies. qBittorrent does the downloading, and Kaskade is a fast native window onto it, whether it runs on this Mac or on another machine.

## New: pick files by type

Want only the pictures from a torrent, or everything except the samples and text files? The Contents pane now sorts a torrent's files into videos, pictures, audio, subtitles, documents, archives, apps and other files.

- **Filter:** click a type to show only those files, or ⌘-click to combine types.
- **Select:** check or uncheck all files of a type at once, or choose **Check Only Pictures** (or any other type) to skip the rest.

## Features

### Window and layout
- **No title bar.** The content reaches the top edge, and the traffic lights sit in the sidebar next to the Refresh, Settings and Contents buttons.
- **Three panes:** the sidebar, the torrent list, and a collapsible Contents pane (⌥⌘I). Each pane keeps the width you drag it to.
- **Status line** at the bottom of the sidebar with the total download and upload speed, connection problems, and short confirmations.

### Torrent list
- **Columns you choose.** Name, Size, Progress, Status, Added On and Actions are shown at first. Right-click the header to show or hide any of about 40 more: Seeds, Peers, Down/Up Speed, ETA, Ratio, Category, Tags, Tracker, Completed On, Remaining, Time Active, Save Path, Info Hash, Queue # and the rest of qBittorrent's columns. Every column sorts. Column choices, widths and order are remembered.
- **Multiple selection** with ⌘-click, ⇧-click and ⌘A. Actions apply to every selected torrent.
- **Row buttons:** a folder icon that opens the download location, a comment icon (a link comment opens the link directly), and an Actions column to copy the magnet link, start or stop, and remove.
- **Right-click menu:** Start/Stop, Force Start, Restart, Show in Finder, Set Download Location…, Category, Tags, Force Recheck, Force Reannounce, sequential download, first and last pieces first, queue position, Copy (magnet link, name, info hash, path, comment), and Remove with or without the files.

### Sidebar
- **Status filters:** All, Downloading, Seeding, Completed, Running, Stopped, Active, Inactive, Stalled (uploading or downloading), Checking, Moving and Errored, with counts.
- **Categories and tags** with counts. Click one to filter, or combine a status, a category and a tag.
  - **Drag torrents** onto a category to move them there, or onto a tag to add it. Dropping on Uncategorized or Untagged clears it.
  - **+ buttons** create a category or tag. Right-click one to assign it to the selected torrents, create a new one, or delete it.
- **Search field** (⌘F, Esc clears) filters by name.
- **VPN shield** in the header: green when qBittorrent's external address is a [Private Internet Access](https://www.privateinternetaccess.com) VPN address, red when PIA is down or qBittorrent is using your real IP, grey when it can't tell. It reads PIA's `piactl`, so it works when qBittorrent runs on this Mac.

### Contents pane
- **The torrent's files as a tree.** The torrent's own root folder is left out, since the pane header names it.
- **Checkboxes** choose which files to download. Checking a folder applies to everything in it, and files set to high priority in qBittorrent keep it.
- **Filter by file type:** videos, pictures, audio, subtitles, documents, archives, apps and other files, each with a count. Click a type to show only those files, ⌘-click to combine types, and click it again to show everything.
- **Check files by type.** The checklist menu, or a right-click on a type, checks or unchecks every file of that type, or checks only those and skips the rest. While a filter is on, a folder's checkbox applies to the files shown.
- **Open or reveal** a file from its row's hover buttons, by double-clicking, or from the right-click menu.

### Finder integration
- **Show in Finder** opens the torrent's folder, or selects its file. It uses the file browser set as the system's file viewer, such as [Kinder](https://github.com/ziuxonem/kinder), and falls back to Finder.

## Keyboard shortcuts

| Action | Keys |
|---|---|
| Show in Finder | Return, or double-click |
| Open comment link | ⇧Return or ⌘O |
| Show comment | Space or ⌘I |
| Remove torrent / and delete files | ⌫ / ⇧⌫ |
| Start or stop / Force start | ⌘P / ⌥⌘P |
| Set download location | ⇧⌘L |
| Copy magnet link / comment | ⇧⌘M / ⇧⌘C |
| Status filters | ⌘1 … ⌘9 |
| Find / Refresh | ⌘F / ⌘R |
| Contents pane | ⌥⌘I |
| Settings | ⌘, |

## Setup

In qBittorrent, turn on **Tools → Options → Web UI** and note its port. In Kaskade, open Settings (⌘,) and enter the address (for example `http://localhost:8080`; the default is `http://localhost:7777`), your user name and password. The password is kept in your login Keychain. If qBittorrent bypasses authentication for localhost, leave them empty.

Kaskade works with qBittorrent 4.1 and later, including the start/stop API of qBittorrent 5. Some columns and the VPN shield need qBittorrent 5.

## Download

Get the latest `Kaskade-<version>.zip` from [Releases](https://github.com/ziuxonem/kaskade/releases), unzip it and move `Kaskade.app` to Applications. Kaskade isn't notarized by Apple, so macOS blocks the first launch. To allow it, open System Settings → Privacy & Security and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/Kaskade.app` once.

## Requirements

- macOS 14 or later
- Xcode command line tools (Swift 6 toolchain)
- qBittorrent with its Web UI turned on

## Build

```sh
./build.sh
```

This builds Kaskade, installs it to `/Applications` (quitting the running copy first) and launches it. No app bundle is left in the project folder.

The build uses a shared Swift module cache at `~/may/app/swift-module-cache`, which is created if missing. Edit `build.sh` to put it somewhere else.

If a code-signing certificate named "Local Code Signing" is in your login keychain, the app is signed with it, so the Keychain doesn't ask for the password again after every rebuild. Otherwise the app is signed ad hoc.

To make a release build, run `scripts/release.sh`. It builds one universal app for Apple silicon and Intel, signs it ad hoc and zips it to `.build/dist/Kaskade-<version>.zip`. The version comes from `Resources/Info.plist`.

The icon is drawn in code: `swift scripts/make_icon.swift` writes the app icon, and `--sheet` draws all the design ideas into `pics/icon-proposals.png`.

Kaskade used to be called QB. On its first launch it takes over QB's settings.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md). You may use, change and share Kaskade for any non-commercial purpose. Commercial use is not permitted.
