[English](README.md) | [日本語](README.ja.md)

# mirne mobile

A macOS, iOS, and iPadOS app for using a nasne (official firmware) on the local network: browse the program
guide, manage recording schedules, and watch recorded programs or live broadcasts on a Mac, an iPhone, or an iPad.
The iPhone and iPad version has the same features as the Mac version.

The app's interface is in Japanese; the Japanese labels are shown in parentheses below.

## An unofficial app

**mirne mobile is an independent, unofficial app.** It is not affiliated with, endorsed by, or
certified by Sony Interactive Entertainment, Buffalo, the Digital Transmission Licensing
Administrator (DTLA), or any other standards organization or manufacturer. "nasne" and "DTCP-IP"
are trademarks of their respective owners.

The license of this source code does not grant any patent or trademark license relating to
DTCP-IP or other technologies, and it gives no warranty of non-infringement.

## Disclaimer

mirne mobile is provided "as is", without warranty of any kind. To the extent permitted by law, the author is not liable for any damages arising from the use of, or inability to use, mirne mobile, including, for example, when:

- because of a bug or any other cause, a schedule was not created, was created differently from what you intended, or a program was not recorded in part or in full as scheduled
- because of a bug or any other cause, a recording was corrupted or lost

The author cannot compensate for the content of recordings, and cannot repair, restore, or copy recordings.

## Features

- **Program guide (番組表)**: shows the nasne's program guide for 8 days, with station logos. If the nasne receives BS or 110° CS satellite broadcasts, you can switch between terrestrial, BS, and CS (地上・BS・CS; BS and CS support is experimental). Scheduled programs are marked. Click a program for its details and schedule a recording from there (a program already on the air can be recorded too). The search field in the bar at the top finds upcoming programs by title and short description (you can narrow it down by genre). On the Mac, swipe on a trackpad or Magic Mouse, or drag with the mouse, to move it diagonally as well
- **Schedules (予約)**: list, create (from a program in the guide), change the quality and repeat of, and delete recording schedules. Repeat can be once, daily, Mon–Sat, Mon–Fri, or weekly (一回録画・毎日・月〜土・月〜金・毎週). Overlapping schedules are checked before creating one. With two or more nasne units registered, you can choose which one to record on (予約先) when creating a schedule. When an external HDD is connected, recordings go to it. Each row starts with the station logo, and selecting a schedule opens a sheet with its details and buttons to change or delete it
- **Recordings (録画)**: search, sort, and group recordings by title. Each row starts with the station logo, and the viewing state (unplayed, in progress, finished) is shown with a mark and a light row color. The selected recording is shown in a card with its information and buttons to play, protect, and delete it. The previous list appears at once and is brought up to date with the nasne in about a second
  - An unfinished recording resumes where you left off. The position is also saved on the nasne and shared with other Macs, iPhones, iPads, and torne (can be turned off in Settings)
  - Recordings can be protected / unprotected and deleted
  - A recording in progress can be stopped from the program guide, Schedules, or Recordings (what has been recorded so far is kept)
  - On the Mac, the row of the recording being played shows a now-playing mark
- **Playback**: plays DR, 3x (3倍), and mobile-quality recordings, including recordings still in progress
  - Captions, dual-mono audio (main, sub, main + sub), and audio track switching
  - Seeking, 10-second skip back / forward, jumping to the previous / next chapter (the chapters the nasne sets, marked on the position slider), switching quality while playing, and playback speed (1, 1.25, 1.5, 2x, with the pitch preserved)
  - The controls are one row with the playback buttons in the center on a wide screen, and two rows on a tall screen
  - Full screen, always on top, and back to the standard size
- **Live viewing (ライブ)**: watch what is on the air. Change stations from the menu in the controls, ↑↓, or the number keys. While the nasne is recording, live viewing starts on the station being recorded. If the nasne receives BS or CS, you can also choose BS and CS stations (experimental; pay stations you do not subscribe to cannot be watched)
- **Info (情報)**: shows the nasne itself, free HDD space, programs being recorded, notices, and schedules that failed to record
- **Media (メディア)**: watch and listen to videos (MP4), music (MP3, AAC), and photos (JPEG, PNG) placed in the nasne's shared folder. First choose Video, Music, or Photo (ビデオ・ミュージック・フォト), then browse the folders. Videos and music play in the same playback window as recordings (they never play at the same time as a recording or live broadcast; on the Mac, opening one switches the window over), and photos open large and can be stepped through. No credentials are needed. Put files in the shared folder with Finder or the like
- **Switching screens**: switch between Program guide, Schedules, Recordings, Media, and Info with the switcher in the center of the bar at the top of each screen on the Mac, and with the tabs at the bottom of the screen on the iPhone and iPad. Live (ライブ) and Settings (設定) are at the right end of the bar at the top of each screen. Notices such as loading and errors float at the bottom center of the window on the Mac, and just above the tabs on the iPhone and iPad
- **Multiple nasne units**: register as many nasne units as you like and switch the one you are viewing from the list in the nasne section of Settings. The program guide, schedules, recordings, media, and info show the selected nasne. You can give each nasne a name to use in this app (its own name does not change). Units with the same name are told apart by their maker (SIE or Buffalo) and a number
- **Also**: looks for the nasne again by itself when its address changes or when you switch networks. When the nasne cannot be reached, the app shows only "nasne not found" (nasne が見つかりません), keeps the lists it read before, and disables the actions that talk to the nasne (Info gets a red mark, and Search Again (探し直す) looks for it again). Remembers window positions and sizes. Keeps the display awake while playing, and stops playback when the Mac goes to sleep. nasne HOME, the nasne's own settings screen, opens in your browser from the nasne section of Settings (ブラウザで開く). If something does not work, Diagnostics (診断) in Settings writes the app's log to a text file (it leaves out the nasne's address and name, station and program names, and credentials). The version, copyright, and licenses of the components used are in About This App (このアプリについて) at the end of Settings
- **iPhone and iPad**: the same program guide, schedules, recordings, media, info, playback, and live viewing. Tap a recording to select it and show its card, and double-tap it to play it. Tap a schedule to open a sheet with its details and buttons to change or delete it. Playback covers the whole screen; tap to show the controls, and double-tap the left or right half to go 10 seconds back or forward (recordings). Playback stops when the app goes to the background and resumes from the same position when you come back
  - On a narrow screen such as an iPhone in portrait, the card of the selected recording opens as a sheet from the bottom. Bar buttons become symbols and the program guide shows two stations at a time. No features are left out

## Installation

### Mac

Download `mirne-mobile-<version>.zip` from [Releases](https://github.com/EVAtiter/mirne-mobile/releases/latest),
unzip it, and move `mirne mobile.app` to the Applications folder. The app is notarized by Apple.

Or install it with [Homebrew](https://brew.sh/):

```bash
brew install --cask EVAtiter/tap/mirne-mobile
```

If Homebrew reports an "untrusted tap", trust the cask first and then install it again:

```bash
brew trust --cask evatiter/tap/mirne-mobile
```

### iPhone and iPad

The iPhone and iPad version is not on the App Store. Download `mirne-mobile-<version>.ipa` from
[Releases](https://github.com/EVAtiter/mirne-mobile/releases/latest). The IPA is not signed: sign and
install it yourself with a sideloading tool such as LiveContainer, AltStore, or SideStore.

The same Release also has the source code of FFmpeg that the iPhone and iPad version includes
(`ffmpeg-<version>.tar.xz`). See [NOTICE](NOTICE).

## Usage

1. **Register your nasne**: on first launch the app looks for a nasne on the same network. If none is
   found, scan the network or enter the nasne's IP address (or its device description URL). If this
   Mac is not allowed by the nasne, allow it in the media server settings of nasne HOME. Register a
   second or later unit from Add nasne… (nasne を追加…) in the nasne section of Settings
2. **Import credentials** (only for watching recordings and live broadcasts): in Settings (設定) →
   Credentials (資格情報（DTCP-IP）), choose the two files of a certificate and private key obtained from
   your own device (a `credentials.env` file also works). The program guide, schedules, and recording
   list work without credentials
3. **Watch**: switch between Program guide, Schedules, Recordings, Media, and Info with the switcher in the center of the bar at the top of each screen on the Mac, or the tabs at the bottom of the screen on the iPhone and iPad.
   Select a recording and press a play button in its card, or double-click its row or press Return. Start live viewing
   with Live (ライブ) at the right end of the bar at the top of the screen or the button next to a station name in the program guide

Main keys in the viewer window:

| Key | Action |
| --- | --- |
| Space | Pause / resume |
| ← / → | 10 seconds back / forward (recordings) |
| Shift + ← / → | Previous / next chapter (recordings) |
| ↑ / ↓, number keys | Change station (live) |
| ⌘↑ / ⌘↓ | Volume |
| M | Mute |
| A | Switch audio |
| C | Show / hide captions |
| Q | Switch quality |
| S | Playback speed (recordings) |
| F | Full screen |
| Esc | Exit full screen |
| T | Always on top |
| ⌘0 | Back to the standard size |

In the main window, ⌘1–⌘5 switch screens. Each screen keeps itself up to date by watching nasne for changes, so there is no refresh button.

On the iPhone and iPad:

- When you register a nasne, the app first asks for permission to use the local network, and then
  scans the network (the iPhone and iPad version does not use SSDP). Allow it; if you denied it, allow
  mirne mobile in Settings → Privacy & Security → Local Network
- Import the credential files from the Files app
- When the screen name is shown at the top, as on an iPhone in portrait, Live (ライブ) and Settings (設定) are at
  its right end
- In the playback screen, tap to show or hide the controls and close it with × at the top left. The
  volume follows the device's volume buttons. With a hardware keyboard, the keys above work, except F,
  Esc, T, and ⌘0
- Unplugging earphones (or losing the Bluetooth connection) while watching a recording or live TV
  pauses playback. Reconnecting does not resume it automatically
- With a hardware keyboard, ⌘1–⌘5, ⌘F (search recordings), ⌘L (live), and ⌘, (settings)
  work in the main screen

## About DTCP-IP credentials

Playing recordings and live broadcasts requires a DTCP-IP device credential pair (a DTLA certificate
and its device private key). **mirne mobile does not include any credentials.** Playback is enabled only
after you import your own pair, obtained from your own device, in the settings. The imported pair
is stored only in the Keychain of that Mac, iPhone, or iPad (not synced), and session keys are kept in memory
only. Decrypted content is never written to disk.

Whether obtaining and using such a pair is permitted under the applicable license and law is for
each user to judge. This repository does not tell you where to get one or how to extract it.

## Requirements

- A Mac with Apple silicon and macOS 15 or later, an iPhone with iOS 18 or later, or an iPad with iPadOS 18 or later
- A nasne with the official firmware on the same local network

The iPhone and iPad version was tested on an iPhone 17 Pro with iOS 27 and an iPad Air with iPadOS 27.

Tested with a Buffalo nasne (system software 4.50). Support for the Sony Interactive Entertainment
nasne is based on the measurements of torne mobile HomeBrew edition (system software 2.60), and recording
playback, live viewing, and switching between units were tested on an iPad with iPadOS 26.

## Building

You need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
./build.sh          # build the Debug configuration (./build.sh release for Release)
./build.sh test     # run the unit tests
```

The app is written to `build/symroot/<configuration>/mirne mobile.app`. It is ad-hoc signed by
default. To sign it with your own certificate, copy `Config/Local.xcconfig.example` to
`Config/Local.xcconfig` and edit it.

The iPhone and iPad version is the `mirne-mobile-iOS` scheme. On the first build, `scripts/build-ffmpeg-ios.sh`
downloads FFmpeg from ffmpeg.org, checks its SHA-256, and builds the MPEG-2 video decoder as dynamic
frameworks (it takes a few minutes). `scripts/build-ipa.sh` makes the unsigned IPA in `build/ipa`.

## Acknowledgments

- [torne mobile HomeBrew edition](https://github.com/mar1mo-41414/TorneMobileHomeBrew) (mar1mo-41414, MIT):
  the communication with the nasne and the DTCP-IP implementation were ported to Swift from its measurements and code
- pydtcpip (tsukumi, MIT): the reference implementation that the DTCP-IP code of torne mobile HomeBrew edition is based on
- [mirne](https://github.com/EVAtiter/mirne) (Apache-2.0): the playback, program guide, and caption parts come from it
- [coax](https://github.com/Till0196/coax) (Till0196, Apache-2.0): the ARIB text and caption decoding derives from it, through mirne
- [FFmpeg](https://ffmpeg.org/) (LGPL-2.1): the iPhone and iPad version decodes MPEG-2 video (DR recordings and live broadcasts) with it
- [yaaaaaby](https://x.com/yaaaaaby): tested the iOS beta with multiple nasne units from both Sony Interactive Entertainment and Buffalo, and checked the BS program guide, recording schedules, and live viewing

See [NOTICE](NOTICE) for details.

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
