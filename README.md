# DrawStory

iPad app for making short drawn stories: draw a panel, record a voice for it, go to the next panel, play it all, export an MP4.

Version 0.7.0 has five tabs: Quick, Storyboard, Draw, Mix and Export. Script, the title and end cards and Staging open from Storyboard. Staging also opens from Quick and Draw ("Text and bubbles"). The library opens from Quick, Draw, Mix and Storyboard.

## Screenshots

Taken in the iPad Pro 11-inch simulator with a four-panel sample project. The sample's voices and sounds are recordings of a silent room.

| | |
|---|---|
| ![Start screen with four templates, the project list and settings](docs/screenshots/start.png)<br>Start: templates, projects, settings, backups | ![Quick screen with a drawing, the row of brushes, the panel strip and the Record voice button](docs/screenshots/quick.png)<br>Quick: draw a panel with seven brushes, record its voice, next panel |
| ![Storyboard screen with four panel cards and their text](docs/screenshots/storyboard.png)<br>Storyboard: scenes, panel text, a voice per panel, drag to reorder | ![Draw screen with a strip of three frames](docs/screenshots/draw.png)<br>Draw: several frames in one panel |
| ![Mix screen with tracks for panels, voices, sounds and music](docs/screenshots/mix.png)<br>Mix: sounds, music, pan and zoom | ![Staging screen with two cut-outs, their end positions and a speech bubble](docs/screenshots/staging.png)<br>Staging: cut-outs that slide across a panel, text and speech bubbles |
| ![Library screen with two stamps, one sound, earlier versions of a frame and the trash](docs/screenshots/library.png)<br>Library: stamps, sounds, earlier versions of a frame, the trash | ![Export screen with the destinations, the tall cut and other formats](docs/screenshots/export.png)<br>Export: Files, YouTube, Discord, Bluesky, tall cut, GIF, picture, subtitles |

The seven brushes, one stroke each, from the top: pen, pencil, marker, crayon, watercolor, fountain pen, fine line.

![Quick screen with seven strokes, one drawn with each brush](docs/screenshots/brushes.png)

The sample project as the app's own GIF export wrote it (480 pixels wide, no sound):

![The sample project as an animated GIF: a kid flies a kite on a hill, the wind picks up, the kite carries the kid away, and a speech bubble closes it](docs/screenshots/kite-day.gif)

From the mock-ups, these are not built: a loop range, the reference picture, and mouth flap.

## What 0.7.0 does

Start:

- Four templates for a new project: Blank (one wide panel), Four-panel gag, 15-second short (1080 x 1920, five panels of 3 seconds), Stop motion (8 steps a second). A template sets the shape, the number of panels and the timing; all of it can be changed afterwards.
- Settings for every project on the iPad: drawing hand (left-handed puts the controls on the left of Quick, Draw, Mix and Staging), two-finger tap to undo and three-finger tap to redo, "Only the Apple Pencil draws", a count of 3, 2, 1 before a voice recording, and noise reduction for voices.
- Sync: pick one folder in the Files app and the app keeps the projects and the library on the iPad and in that folder the same. See [Sync](#sync).
- Backups: "Back up" on a project copies its whole folder to a place picked in the Files app (iCloud Drive, another app's storage such as Google Drive when that app offers folders there, a server added in Files). "Open a backup" brings such a folder back as a project and never replaces one that is already there. A backup is plain files, readable without the app, and it carries the project's trash. "Back up the library" does the same for the stamps and sounds shared by all projects; opening that folder adds the stamps and sounds that are not on the iPad yet.

Quick:

- Drawing with PencilKit: seven brushes (pen, pencil, marker, crayon, watercolor, fountain pen, fine line), eraser, undo, redo, 5 colors, and 3 line widths that are set for each brush. Finger and Apple Pencil both draw unless the setting says Pencil only.
- Select: circle some strokes, then drag them. This is how a placed stamp is moved.
- Next panel, select from the strip, copy the previous panel's drawing, delete. The frame before shows faintly under the one being drawn.
- One voice take per panel, recorded with the microphone. A bar shows how loud the microphone is while it records. With the count on, the button counts 3, 2, 1 first; a tap during the count calls it off.
- Noise reduction (a setting, off at the start) records voices through the system's voice processing, which takes out steady noise such as a fan, and echo. Sound effects in Mix are always recorded as they are.
- "Trim silence" cuts the quiet stretch before the first sound and after the last one off a take. "Undo trim" puts the take back until the app closes or the panel gets a new take.
- Voice effects: normal, high, low.
- Play all: makes the video and plays it.
- Autosave after every stroke.

Draw:

- A panel can hold several frames, each its own drawing: add, duplicate, delete, and hold a frame for 1 to 48 steps. A project runs at 12 steps a second. A deleted frame goes to the trash.
- The frames play in order and repeat for as long as the panel lasts. Play panel shows the result.
- A photo or screenshot can lie under a frame's drawing: taken with the camera or chosen from Photos. It is either part of the picture or a faint guide that stays out of the video.
- A picture goes on the open frame when that frame is empty, otherwise on a new frame after it, so photo after photo makes stop motion.

How long a panel lasts: as long as its voice when it has one; otherwise one pass through its frames when it has several; otherwise 2 seconds.

Storyboard:

- Scenes in a list: add, rename, delete. A project made with 0.1.0 opens as one scene.
- Each panel as a card: picture, one line of text, length, Record or Play voice. Tapping the picture opens the panel in Quick.
- Hold a card's picture and drag it onto another card to move the panel there, or onto a scene in the list to move it to the end of that scene.
- More on a card: move earlier, move later, record again, delete the voice, delete the panel.
- A deleted panel goes to the trash with its drawings, voice, sounds, cut-outs and history. So do the panels of a deleted scene. "Trash" in the list opens it.
- Play: the video of one scene.
- Record whole scene: one take for the scene. Stop splits it at pauses of 0.6 seconds or longer and gives the parts to the scene's panels in order.

Script (from Storyboard):

- Every panel's text in story order, editable.
- "From the voice" turns a panel's take into its text with speech recognition on the device. Nothing is sent to a server; when the iPad cannot do it on the device, the app says so.
- Import a script: a text file becomes a new scene with one panel for each paragraph.
- A switch shows each panel's text as a caption in the video.

Title and end cards (from Storyboard or Export): text, an optional second line, 1 to 10 seconds each.

Mix:

- Four tracks over the whole video: panels, voices, sounds, music. Tapping a panel's block opens that panel.
- Sounds for a panel: record one with the microphone or add a sound file (MP3, WAV, M4A). Each sound has a start time inside the panel (steps of 0.25 seconds) and a volume. A sound longer than its panel plays on over the next ones.
- Music for the whole video: one file. It repeats to the end and drops to 30% of its volume while a voice plays.
- Pan or zoom on a panel: zoom in, zoom out, slide left, slide right. The picture stays flat; the move runs for the length of the panel. The start and end of the move are drawn over the picture.
- Voice effect and the captions switch are here too.

Library (shared by all projects):

- Stamps: the open frame's drawing, cut to its edges and saved under a name. "Place on this frame" adds its strokes to any frame of any project and turns on Select so it can be moved.
- Sounds: "Keep in library" in Mix copies a sound here. From the library it can be added to the open panel or used as the music.
- Earlier versions of the open frame: a copy of the drawing is kept each time the frame is left, the newest 10 per frame. Restore puts one back; the drawing it replaces is kept as a version first.
- Trash (of the open project, not shared): deleted panels and frames, the newest 20, for 30 days. "Put back" returns one to where it was. A panel or frame that held nothing is not kept.

Staging (from Storyboard, Quick or Draw, for the selected panel):

- A stamp from the library laid over the panel as a cut-out. Drag it into place; change its size, flip it, move it in front of or behind the other cut-outs, or remove it.
- "Slides" adds a dashed copy. Drag that to where the cut-out should end up, and it moves in a straight line from one to the other over the length of the panel.
- Cut-outs sit on top of the panel's drawing and show in Mix and in the video. The small pictures in the panel strips show the drawing only.
- Words on the picture: a speech bubble or text on its own. Type what it says, drag it into place, make the letters smaller or larger and the lines shorter or longer. A speech bubble has a round handle: drag it to the mouth of whoever is talking and the tail points there.
- Text and bubbles sit on top of the cut-outs and stay put for the whole panel. They show over the drawing in Quick and Draw, in Mix, in the video, the GIF and the picture.

Export:

- Always saves an H.264 MP4 at the project's size (1920 x 1080, or 1080 x 1920 for the tall template), 30 frames per second, with one AAC sound track, to `Exports`.
- "Tall cut for phones" makes the MP4 of a wide project 9:16 (608 x 1080) from the middle of each picture. Dashed lines on the drawing show what stays in. Captions and the title and end cards are laid out again for the narrow picture, not cut.
- Optional posting, each only when ticked: YouTube, Discord (any number of saved channels), Bluesky. The Options button of each service shows how to set it up, with links.
- When the video is over Discord's 20 MiB and "Shrink the video" is ticked (it is at the start), a second copy is made for Discord: first at a lower picture quality, then at a smaller picture size when that is not enough. The sound is not changed, and the full-size file stays in `Exports`.
- "Share to another app" opens the share sheet for everything else (Facebook, X, Messages).
- Other formats, saved to `Exports`: an animated GIF of the whole video or of one scene (480 pixels wide, 10 pictures a second, no sound, at most 30 seconds because the system's GIF writer keeps every picture in memory), a PNG picture of the selected panel's open frame at full size, and a subtitles file (`.srt`) with each panel's text at the time the panel shows.
- A history of exports and posts for the project, with links to the posts.

## Sync

![Start screen with the sync line next to the project list and the Sync section in the settings](docs/screenshots/sync.png)

"Choose a sync folder" on the Start screen takes one folder picked in the Files app. From then on the app keeps this iPad's projects and library and that folder the same. A second iPad that picks the same folder ends up with the same projects. Nothing is sent anywhere else, and no account is asked for in the app: the folder's own service (iCloud Drive, another app's storage, a server) moves the files.

| Where the folder is | What has to be set up first |
|---|---|
| iCloud Drive | iCloud Drive on: Settings, your name, iCloud, Drive, Sync this iPad. [Set up iCloud Drive on iPad](https://support.apple.com/guide/ipad/set-up-iclouddrive-ipad847732d1/ipados) |
| Another app's storage, such as Google Drive | The app installed and turned on in Files: Files, Browse, the More button, Edit, then the app's switch. [Use third-party cloud apps in the Files app](https://support.apple.com/en-us/102238). Whether a folder can be picked there is up to that app. |
| A server | The server added in Files: Files, the More button, Connect to Server. [Transfer files from iPad to a storage device, a server, or the cloud](https://support.apple.com/guide/ipad/transfer-files-ipad-a-storage-device-server-ipad8139864c/ipados) |

When it runs: when the app opens or comes back to the front (at most once a minute), after a project is closed, after a project is deleted, and on "Sync now". It does not run while a project is open, and a project cannot be opened while a run is going.

What it does:

- A project that is only on one side is copied to the other. A project that changed on one side since the last run is copied over the other side's older version. Only the files that differ are copied.
- A project that changed on both sides since the last run is kept twice: the later version stays the project, the other becomes a separate project whose title says where it came from. Nothing is merged and nothing is thrown away.
- Which side changed is decided by what both sides held after the last run, not by comparing the two devices' clocks.
- A project deleted on one iPad is moved to `Removed/` in the sync folder and kept there. The other iPad keeps its copy and says so on the Start screen; changing that copy brings the project back.
- Stamps and sounds in the library travel both ways. Removing one removes it from the folder and from the other iPad; panels that already use it keep their own copy.
- A project saved by a newer version of the app is left alone on both sides until this iPad's app is updated.
- A run that stops half way (no connection, the app closed) leaves every project readable on both sides: a project's `project.json` is written last, and a new project gets its name only when all of it has arrived.

Checked with the iPad simulator and a second device on the Mac running the same code against one folder in On My iPad. Not checked: a folder in iCloud Drive (files that are not downloaded yet, iCloud's own conflict copies), Google Drive, a server, and two devices running at the same moment.

The folder holds plain files, the same ones as on the iPad:

```
DrawStory/DrawStory sync.json          marks the folder as a sync folder
DrawStory/Projects/<project id>/...    as on the iPad, plus manifest.json (sizes and SHA-256 of the files)
DrawStory/Library/...
DrawStory/removed.json                 what was removed, and when
DrawStory/Removed/<title> <date>/      a removed project, kept
```

Not built: the app's own iCloud storage, which needs no folder to be picked. It needs the iCloud capability, which Apple only gives to an app signed with a paid developer team (see [Release through the App Store](#release-through-the-app-store)). The sync above is made so that this storage can become one more place for the same code.

## Posting setup

Secrets are kept in the device keychain, not in project files.

| Service | What it needs | Where to get it |
|---|---|---|
| Discord | A webhook address for each channel | In Discord: Server Settings, Integrations, Webhooks, New Webhook, pick the channel, Copy Webhook URL. [Intro to Webhooks](https://support.discord.com/hc/en-us/articles/228383668-Intro-to-Webhooks) |
| Bluesky | Your handle and an app password | [bsky.app/settings/app-passwords](https://bsky.app/settings/app-passwords): Add App Password. The account needs a confirmed email address to post video. |
| YouTube | A Google OAuth client ID of type iOS with this app's bundle ID, then a Google sign-in in the app | [Turn on YouTube Data API v3](https://console.cloud.google.com/apis/library/youtube.googleapis.com), [create the client](https://console.cloud.google.com/auth/clients), [add yourself as a test user](https://console.cloud.google.com/auth/audience). Google's guide: [Implement authorization](https://developers.google.com/youtube/data/guides/authentication) |

Limits taken from each service's documentation on 2026-12-22: Discord refuses a file over 20 MiB unless the server is boosted; Bluesky text is at most 300 characters; a YouTube title is at most 100 characters, and one Google Cloud project may upload 100 videos a day.

## Look

- Colors: yellow `#F2B705` for fills only (on white it is too faint for text or thin lines), near-black `#16181D` for text and selection, a dark amber `#7A5600` for warnings and for overlays on the white page, a warm gray `#F5F5F1` ground. They are in `DrawStory/Theme.swift`.
- Typeface: Space Grotesk, bundled as `DrawStory/Fonts/SpaceGrotesk.ttf` under the SIL Open Font License 1.1. The license text is next to it in `SpaceGrotesk-OFL.txt`. The file came from [google/fonts, ofl/spacegrotesk](https://github.com/google/fonts/tree/main/ofl/spacegrotesk).
- Exported videos, GIFs and pictures carry none of this: no logo, no watermark.

## Layout

| Path | What |
|---|---|
| `Core/` | Swift package `DrawStoryCore`: project files, scenes, timing, templates, voice effect, splitting a scene take, the shared library, frame history, the trash, video export with the sound mix, pan and zoom, cut-outs, text and bubbles, the tall cut and the size limit, still pictures, GIFs, subtitles, backup folders, sync with a folder, and the Discord, Bluesky and YouTube clients. No UI. Has the 112 tests. |
| `DrawStory/` | The SwiftUI app. |
| `project.yml` | XcodeGen spec. `DrawStory.xcodeproj` is generated from it. |
| `tools/make-icon.swift` | Draws the app icon and the Start screen mark. |
| `docs/screenshots/` | The pictures in this README. |

## Where the app keeps files

On iPad: Files app, On My iPad, DrawStory. On the Mac build: `~/Documents/DrawStory`.

```
Projects/<project id>/project.json
Projects/<project id>/posts.json                  history of exports and posts
Projects/<project id>/panels/<frame id>.drawing   PencilKit data, for editing
Projects/<project id>/panels/<frame id>.png       the drawing as a 1920 x 1080 picture
Projects/<project id>/panels/<frame id>.photo.jpg the photo under the drawing, when the frame has one
Projects/<project id>/panels/<panel id>.m4a       the panel's voice take
Projects/<project id>/sounds/<sound id>.m4a       a panel's sound, or the music
Projects/<project id>/cutouts/<cut-out id>.png    a cut-out's picture
Projects/<project id>/history/<frame id>/         earlier versions of a frame's drawing, newest 10
Projects/<project id>/trash/<entry id>/           a deleted panel or frame: entry.json and its files
Library/library.json                              names and sizes of the stamps and sounds
Library/stamps/<stamp id>.drawing and .png        a stamp's strokes and its picture
Library/sounds/<sound id>.m4a
Exports/<title> <date> <time>.mp4                 also .gif, .png and .srt
```

A project file written by an older version opens in 0.6.0. Once saved by 0.6.0 it is format 5. Version 0.5.0 still opens such a file, but it does not know text and bubbles and drops them when it saves; it refuses to restore a backup made by 0.6.0.

## Build and test

Needs Xcode (built with 27.3) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
xcodegen generate
```

```bash
cd Core && swift test
```

Then open `DrawStory.xcodeproj` in Xcode.

## Run it on the Mac

In Xcode pick the destination "My Mac (Mac Catalyst)" and press Run. This is the iPad app in a window; the mouse draws. macOS asks once for access to the Documents folder, because that is where the Mac build saves.

## Run it on an iPad

1. Open Xcode once and let it install its components. If the simulator list is empty, see [Downloading and installing additional Xcode components](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components).
2. Sign in to Xcode with an Apple Account: Xcode menu, Settings, Accounts, the plus button. A free account works; what each kind of account allows is on [Developer account overview](https://developer.apple.com/help/account/basics/about-your-developer-account).
3. In the project, select the DrawStory target, open Signing & Capabilities, and choose your team. If Xcode says the bundle identifier is taken, change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` to something of your own (for example `com.yourname.drawstory`) and run `xcodegen generate` again.
4. Connect the iPad with a cable, unlock it, and tap Trust on the iPad.
5. Turn on Developer Mode on the iPad: Settings, Privacy & Security, Developer Mode. Apple's steps: [Enabling Developer Mode on a device](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
6. Pick the iPad as the destination in Xcode and press Run. Apple's walkthrough: [Running your app on simulated or physical devices](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices).
7. The first time, the iPad may refuse to open the app until you trust the developer: Settings, General, VPN & Device Management, your Apple Account, Trust.

## Release through the App Store

Already in the project:

- The app icon in `DrawStory/Assets.xcassets`: a yellow comic panel with a speech tail, holding a pen line that turns into sound bars. `tools/make-icon.swift` draws it (1024 x 1024, no transparency) and the small mark on the Start screen.
- A privacy manifest, `DrawStory/PrivacyInfo.xcprivacy`: no tracking, no data collected, and the two reasons Apple asks for (`CA92.1` for the app's own settings, `C617.1` for reading the size of files in its own folder).
- `ITSAppUsesNonExemptEncryption` set to NO, because the app only uses the system's HTTPS and hashing.

What only the account holder can do:

1. Join the Apple Developer Program (paid, yearly): [Become a member](https://developer.apple.com/programs/enroll/). A free Apple Account can run the app on your own iPad but cannot upload to the App Store.
2. Find your Team ID: [developer.apple.com/account](https://developer.apple.com/account), Membership details, Team ID.
3. Choose a bundle ID you own, written like `com.yourname.drawstory`, and register it: [Identifiers](https://developer.apple.com/account/resources/identifiers/list), the plus button, App IDs, App. Apple's steps: [Register an App ID](https://developer.apple.com/help/account/identifiers/register-an-app-id/).
4. Put both in `project.yml`: change `PRODUCT_BUNDLE_IDENTIFIER` and add a line `DEVELOPMENT_TEAM: <your Team ID>` next to it, then run `xcodegen generate`. A Google client ID for YouTube belongs to one bundle ID, so make it after this step.
5. Create the app's record: [App Store Connect, Apps](https://appstoreconnect.apple.com/apps), the plus button, New App, platform iOS, the bundle ID from step 3. Apple's steps: [Add a new app](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/). The name must be free on the App Store; nobody has checked "DrawStory".
6. In Xcode choose the destination "Any iOS Device (arm64)", then Product, Archive, then Distribute App, App Store Connect. Apple's walkthrough: [Distributing your app for beta testing and releases](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases). Try that build on your own iPad through [TestFlight](https://developer.apple.com/testflight/) before sending it to review.
7. Fill in the store page: at least one screenshot from a 13-inch iPad ([Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)), a description, a support address, a privacy policy address, the age rating, and the privacy answers ([Manage app privacy](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)). The app sends nothing to its maker; what a person posts goes straight from their iPad to the service they picked.
8. Submit for review. The rules are the [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/).

Open before a public release:

- YouTube posting asks each person for their own Google client ID, and a Google app in testing only works for the test users listed in the Google Cloud console. A store release needs one client ID built into the app and whatever review Google requires for the upload permission.
- No privacy policy page or support page exists yet.
- The app has only been run in the iPad simulator, never on a real iPad.
- The app's own iCloud storage (sync without picking a folder) needs the paid membership too: the iCloud capability is turned on per bundle ID ([Configuring iCloud services](https://developer.apple.com/documentation/xcode/configuring-icloud-services)). Sync with a folder in iCloud Drive works without it.

A panel's first frame has the panel's own id.

The first press of Record voice asks for the microphone, Take photo asks for the camera, and "From the voice" asks for speech recognition. If that was declined, the app shows a link to its page in Settings where Microphone can be turned on.

## License

MIT. See [LICENSE](LICENSE).
