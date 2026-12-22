# DrawStory

iPad app for making short drawn stories: draw a panel, record a voice for it, go to the next panel, play it all, export an MP4.

Version 0.4.0 has five tabs: Quick, Storyboard, Draw, Mix and Export. Script, the title and end cards and Staging open from Storyboard. The library opens from Quick, Draw and Mix.

From the mock-ups, these are not built: text and speech bubbles on a drawing, the cut guide for tall video, a loop range, the reference picture, and mouth flap.

## What 0.4.0 does

Start:

- Four templates for a new project: Blank (one wide panel), Four-panel gag, 15-second short (1080 x 1920, five panels of 3 seconds), Stop motion (8 steps a second). A template sets the shape, the number of panels and the timing; all of it can be changed afterwards.
- Settings for every project on the iPad: drawing hand (left-handed puts the controls on the left of Quick, Draw, Mix and Staging), two-finger tap to undo and three-finger tap to redo, and "Only the Apple Pencil draws".

Quick:

- Drawing with PencilKit: pen, pencil, eraser, undo, redo, 5 colors, 3 line widths. Finger and Apple Pencil both draw unless the setting says Pencil only.
- Select: circle some strokes, then drag them. This is how a placed stamp is moved.
- Next panel, select from the strip, copy the previous panel's drawing, delete. The frame before shows faintly under the one being drawn.
- One voice take per panel, recorded with the microphone. Voice effects: normal, high, low.
- Play all: makes the video and plays it.
- Autosave after every stroke.

Draw:

- A panel can hold several frames, each its own drawing: add, duplicate, delete, and hold a frame for 1 to 48 steps. A project runs at 12 steps a second.
- The frames play in order and repeat for as long as the panel lasts. Play panel shows the result.
- A photo or screenshot can lie under a frame's drawing: taken with the camera or chosen from Photos. It is either part of the picture or a faint guide that stays out of the video.
- A picture goes on the open frame when that frame is empty, otherwise on a new frame after it, so photo after photo makes stop motion.

How long a panel lasts: as long as its voice when it has one; otherwise one pass through its frames when it has several; otherwise 2 seconds.

Storyboard:

- Scenes in a list: add, rename, delete. A project made with 0.1.0 opens as one scene.
- Each panel as a card: picture, one line of text, length, Record or Play voice. Tapping the picture opens the panel in Quick.
- More on a card: move earlier, move later, record again, delete the voice, delete the panel.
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

Staging (from Storyboard, for the selected panel):

- A stamp from the library laid over the panel as a cut-out. Drag it into place; change its size, flip it, move it in front of or behind the other cut-outs, or remove it.
- "Slides" adds a dashed copy. Drag that to where the cut-out should end up, and it moves in a straight line from one to the other over the length of the panel.
- Cut-outs sit on top of the panel's drawing and show in Mix and in the video. The small pictures in the panel strips show the drawing only.

Export:

- Always saves an H.264 MP4 at the project's size (1920 x 1080, or 1080 x 1920 for the tall template), 30 frames per second, with one AAC sound track, to `Exports`.
- Optional posting, each only when ticked: YouTube, Discord (any number of saved channels), Bluesky. The Options button of each service shows how to set it up, with links.
- "Share to another app" opens the share sheet for everything else (Facebook, X, Messages).
- A history of exports and posts for the project, with links to the posts.

## Posting setup

Secrets are kept in the device keychain, not in project files.

| Service | What it needs | Where to get it |
|---|---|---|
| Discord | A webhook address for each channel | In Discord: Server Settings, Integrations, Webhooks, New Webhook, pick the channel, Copy Webhook URL. [Intro to Webhooks](https://support.discord.com/hc/en-us/articles/228383668-Intro-to-Webhooks) |
| Bluesky | Your handle and an app password | [bsky.app/settings/app-passwords](https://bsky.app/settings/app-passwords): Add App Password. The account needs a confirmed email address to post video. |
| YouTube | A Google OAuth client ID of type iOS with this app's bundle ID, then a Google sign-in in the app | [Turn on YouTube Data API v3](https://console.cloud.google.com/apis/library/youtube.googleapis.com), [create the client](https://console.cloud.google.com/auth/clients), [add yourself as a test user](https://console.cloud.google.com/auth/audience). Google's guide: [Implement authorization](https://developers.google.com/youtube/data/guides/authentication) |

Limits taken from each service's documentation on 2026-12-22: Discord refuses a file over 20 MiB unless the server is boosted; Bluesky text is at most 300 characters; a YouTube title is at most 100 characters, and one Google Cloud project may upload 100 videos a day.

## Layout

| Path | What |
|---|---|
| `Core/` | Swift package `DrawStoryCore`: project files, scenes, timing, templates, voice effect, splitting a scene take, the shared library, frame history, video export with the sound mix, pan and zoom and cut-outs, and the Discord, Bluesky and YouTube clients. No UI. Has the 40 tests. |
| `DrawStory/` | The SwiftUI app. |
| `project.yml` | XcodeGen spec. `DrawStory.xcodeproj` is generated from it. |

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
Library/library.json                              names and sizes of the stamps and sounds
Library/stamps/<stamp id>.drawing and .png        a stamp's strokes and its picture
Library/sounds/<sound id>.m4a
Exports/<title> <date> <time>.mp4
```

A project file written by an older version opens in 0.4.0. Once saved by 0.4.0 it is format 4.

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

A panel's first frame has the panel's own id.

The first press of Record voice asks for the microphone, Take photo asks for the camera, and "From the voice" asks for speech recognition. If that was declined, the app shows a link to its page in Settings where Microphone can be turned on.

## License

MIT. See [LICENSE](LICENSE).
