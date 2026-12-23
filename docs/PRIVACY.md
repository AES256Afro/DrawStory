# DrawStory privacy

Last changed: 2026-12-22. This page describes version 0.8.0 of the app.

## Short version

DrawStory has no account, no server of its own, no ads and no analytics. Nothing leaves the iPad unless you send it: by posting a video to a service you ticked, by picking a folder for a backup or for sync, or by sharing a file to another app.

## What the app keeps, and where

Everything you make is kept as plain files in the app's own folder on the iPad (Files app, On My iPad, DrawStory): drawings, photos you added, voice and sound recordings, project files, exported videos, the shared library of stamps and sounds, and deleted panels in the trash.

- **Microphone.** Used only while you record a voice or a sound. The recording is saved in the project.
- **Camera.** Used only while "Take photo" or the stop motion camera is open. The photos you take are saved in the project; nothing else the camera sees is kept.
- **Photos.** The app sees only the pictures you pick in the system's photo picker.
- **Voice to text.** "From the voice" turns a recording into text on the iPad. The app asks for recognition on the device only and does not send the recording anywhere. If the iPad cannot do it on the device, the app says so and does nothing.
- **Text to voice.** "Speak it" has the iPad's own speech voice say a panel's text and saves the sound in the project. The speech is made on the iPad.

## What leaves the iPad, and when

- **Posting.** When you tick YouTube, Discord or Bluesky and press "Export and post", the app sends the video, its title and the text you typed to that service, and nothing else. What the service does with it is covered by that service's own privacy policy: [Google](https://policies.google.com/privacy), [Discord](https://discord.com/privacy), [Bluesky](https://bsky.social/about/support/privacy-policy).
- **Sign-in details.** A Discord webhook address, a Bluesky handle and app password, and the Google sign-in tokens are kept in the iPad's keychain. They are sent only to the service they belong to. They are not in project files, backups or the sync folder.
- **Backups and sync.** "Back up" and "Choose a sync folder" copy project files to a folder you pick in the Files app. If that folder is in iCloud Drive, in another app's storage or on a server, that provider moves and stores the files under its own terms.
- **Sharing.** "Share to another app" hands an exported file to the app you choose in the system's share sheet.
- **Help links.** Links in the app open Apple's, Google's, Discord's and Bluesky's help pages in the browser.

## What the app does not do

- It does not collect, sell or share personal data.
- It does not track you across apps or websites.
- It contains no advertising and no third-party analytics or crash reporting code.
- The people who make the app receive nothing from it.

## Children

The app collects nothing from anyone, children included. Posting to YouTube, Discord or Bluesky needs an account with that service, and those services have their own age rules.

## Deleting your data

Deleting a project in the app removes it from the iPad (a copy in a sync folder is moved to that folder's "Removed" folder and stays there until you delete it in Files). Deleting the app removes everything it kept on the iPad. Files in backups, in a sync folder or already posted are yours to delete where they are.

## Questions

Open an issue at <https://github.com/AES256Afro/DrawStory/issues>.
