# DrawStory

iPad app for making short drawn stories: draw a panel, record a voice for it, go to the next panel, play it all, export an MP4.

A story here is a run of shots, as in a comic. Each panel is its own picture: a wide scene, a close-up of a face, two people talking, a screen with nothing but words. Nothing has to move and nothing needs a speech bubble. A panel can be a drawing, a picture with a drawing on top, or a few frames that change. The video can be the picture alone, or a square or tall short with the picture in the middle, a headline above it and the spoken line under it one word at a time.

Version 0.17.0 has five tabs: Quick, Storyboard, Draw, "Play and mix" (called Mix up to 0.8.0) and Export. Script, the title and end cards and Staging open from Storyboard. Staging also opens from Quick and Draw ("Text and bubbles"). The library opens from Quick, Draw, Play and mix and Storyboard.

## Two samples

Start has two sample stories under "Or open a sample and take it apart". Each is drawn in code as strokes, so every line in it can be changed, and opening one makes a new project of your own. These are the app's GIF exports of them (480 pixels wide, no sound):

| | |
|---|---|
| ![A talk on the hill as an animated GIF: a wide picture of two stick figures by a house and trees with a narration box, a close shot of the girl with a speech bubble while her mouth moves, a close shot of the boy with a thought bubble, both of them with a shout bubble, and the picture pulling back to the whole place](docs/screenshots/talk.gif)<br>"A talk on the hill": two characters from the cast, a wide shot, a close shot on each, a shot of both, and a pull back. The lines were spoken by the iPad's own voice ("Speak the panels without a voice" in Script) and the mouths open with them. | ![A boat on the waves as an animated GIF: blue waves run under a small sailing boat that bobs from left to right while a gull flaps across the sky, then the boat shakes and the word SPLASH jumps out of a burst](docs/screenshots/boat.gif)<br>"A boat on the waves": the waves and the gull are actions (a few frames that play over and over), the boat bobs as it slides, then it shakes and SPLASH! jumps out. |

## Screenshots

Taken in the iPad Pro 11-inch simulator with a four-panel sample project, "Kite day". Every picture of a screen is from 0.13.0, except the two that show Start (the Start screen and sync): those are from 0.14.1, in which "New project" has its Empty project card and its six layouts. The three frames of a slide are from a video 0.15.0 wrote. The pictures of the slide's controls, the fade and the zoom are from 0.15.1, with the pan moves under their new names. The Start screen is from 0.16.0. Quick, Draw, the pictures of the brushes, the layers, Select and paint, and the two pictures under "New in 0.17.0" are from 0.17.0, with the tools in the column beside the page. Of the seven store pictures in `docs/store` (iPad Pro 13-inch simulator), Start, Quick and Draw are from 0.17.0 too; Storyboard, Play and mix, Staging and Export are from 0.13.0. The sample's voices and sounds are recordings of a silent room. The pictures of the fade and the close-up show the sample with a fifth panel added for them. The brushes and layers pictures show a scratch project. The top bar reads "saved" with the time once a project has been changed in a visit, so some pictures have it and some do not; that time is the Mac's clock, not the 9:41 of the status bar. Four pictures further down are files the app wrote, not screens, and are the ones 0.8.0 wrote: the two square video frames (the short and the text screen), the storyboard sheet and the sample's GIF.

| | |
|---|---|
| ![Start screen with New project at the top: a large Empty project card, six layouts under the label Or lay out the first panels (Four shots, Four panels, Frames, Tall page, Dark pages, Camera frames), the two sample stories at the bottom edge, and the settings with the Apple Pencil section showing Undo for a double tap and Eraser for a squeeze](docs/screenshots/start.png)<br>Start: an empty project or a layout of first panels, samples, projects, settings, backups | ![Quick screen with a line of help under the tabs, the drawing filling the space to the left, the panel strip under it, and a narrow column on the right with the brush menu, three widths, Brush settings, the tools, Undo, the colors, Record voice and Next panel](docs/screenshots/quick.png)<br>Quick: draw a panel with seven line brushes and six paint brushes, record its voice, next panel |
| ![Storyboard screen with four panel cards showing a narration box, a thought bubble, a shout and a speech bubble](docs/screenshots/storyboard.png)<br>Storyboard: scenes, panel text, a voice per panel, drag to reorder, a background per scene | ![Draw screen on the second of three frames, with the frame strip under the drawing and a narrow column on the right with the tools on top and the frame's controls under them: Add frame, Duplicate, Show shorter, Show longer, Move earlier and Move later](docs/screenshots/draw.png)<br>Draw: several frames in one panel, the frames before and after shown faintly, line and paint layers on a frame, and which frames loop |
| ![Play and mix screen with a time ruler and tracks for panels, voices, sounds and music, and in the side column the voice's sound, bass, treble, distance and room](docs/screenshots/mix.png)<br>Play and mix: voices, sounds, music, pan, zoom and close-up | ![Staging screen with a tilted shout bubble picked, a dashed frame around the part the panel's zoom ends on, the buttons for six kinds of words, Line in a bubble and four words that jump out, the buttons to paste or pick a picture, and the controls for a bubble's kind, colors and tilt](docs/screenshots/staging.png)<br>Staging: pictures and stamps as movable pieces, and bubbles in six kinds with colors, tilt and a choice of typefaces |
| ![Library screen with two stamps, the Actions and Cast sections, earlier versions of a frame and the trash](docs/screenshots/library.png)<br>Library: stamps, actions, characters, sounds, earlier versions of a frame, the trash | ![Export screen with the destinations, the five shapes of the video with Square with bands chosen, a headline, and on the right the folder for exported files and the saved video's size](docs/screenshots/export.png)<br>Export: Files, YouTube, Discord, Bluesky, the video's shape, a headline, captions, GIF, picture, subtitles, storyboard sheet |

The playhead in "Play and mix": dragged to 0:05.8, the picture shows the video at that moment, here a square short with its headline and the caption's word.

![Play and mix screen with a time ruler, the playhead at 0:05.8 running down through the tracks, the voice track drawn as bars, and above it the video's picture at that moment: a headline on a black band, the panel's drawing, and the word PERFECT on a black band below](docs/screenshots/playhead.png)

The notice that comes up when an export is done, over the Export screen with the folder choice and the saved video's size, quality and file size on the right. "Show in Files" opens the export's folder in the Files app.

![A notice titled The video is saved, with the file's name, file size and folder, and the buttons Share to another app, Save a copy in another folder, Show in Files and Done](docs/screenshots/export-notice.png)

A frame of the sample exported as a square short ("Square, with bands"): the headline stays on top, the picture is in the middle, and the panel's line shows one word at a time underneath.

![A square video frame: a headline in white capitals on a black band, a drawing of a kid flying a kite in the middle, and the single word PERFECT in white capitals on a black band below](docs/screenshots/short.png)

A text screen in a square short with bands: a panel with a black page, white words from Staging and a line in white ink. Under it, the Play and mix screen of such a panel with "Fade out to black at the end" ticked.

![A black square video frame: the headline in white capitals on top, the words Three hours later in white in the middle and a white wavy line under them](docs/screenshots/textscreen.png)

![Play and mix screen: a black panel picture with white words and a thin wavy line, and in the side column, under Fade, dissolve and slide, four check boxes of which the fourth, Fade out to black at the end, is ticked](docs/screenshots/fade.png)

A wide panel and a copy of it set to "Close-up": panel 1.4 is the same drawing, shown from close. Below it, the Play and mix screen where the close part is placed: here a zoom that ends on the kid (the dashed frame).

![Storyboard with five panel cards; the fourth shows the kid of the third panel from close](docs/screenshots/shots.png)

![Play and mix screen: the panel's picture with a solid frame around the whole of it marked Start and a dashed frame around the kid marked End, the buttons Closer, Wider, Left, Right, Up and Down, and under them when the move starts and ends](docs/screenshots/zoom.png)

Select in Draw: the kite is picked and has been moved, with a square on each corner to resize it and a round handle to turn it. The frame before and the frame after show faintly where the kite was. Three colors picked for this project stand in a row under the six standard inks.

![Draw screen with the Select tool chosen: a red kite inside a dashed box with four square corner handles and a round handle below it, a faint kite beside it where the other frames have it, a bar reading 1 line picked with the buttons Flip, Copy, Delete and Let go, and in the column on the right the brush menu reading Pen, the three widths, the tools with Select chosen, Undo and Redo, the six inks with three more colors under them, and the frame's controls](docs/screenshots/select.png)

The seven line brushes, one stroke each at the thick size, from the top: pen, pencil, marker, crayon, watercolor, fountain pen, fine line. Strokes of three paint brushes are in the picture under "New in 0.13.0".

![Quick screen with seven strokes on the page, one drawn with each line brush, and in the column on the right the brush menu reading Fine line with the thick width chosen under it](docs/screenshots/brushes.png)

A frame with two layers: rough pencil lines on the lower one, clean lines from Box, Line and the pen on the one above. The column is scrolled down to the layer list, which is under the tools and the frame's controls.

![Draw screen with a house drawn twice, rough blue pencil lines under clean black lines, and in the column on the right the list of the frame's two line layers with the upper one open, and under it Up, Down, Merge down, Add layer, Copy layer, Add a paint layer and Delete layer](docs/screenshots/layers.png)

The storyboard sheet of the sample project, as the app wrote it (a PDF; this is its page as a picture):

![A page titled Kite day with four panel pictures in a grid, each with its number, length and line of text](docs/screenshots/sheet.png)

The sample project as the app's own GIF export wrote it (480 pixels wide, no sound):

![The sample project as an animated GIF: a kid flies a kite on a hill, the wind picks up, the kite carries the kid away, with a yellow narration box, a thought bubble, a tilted shout and a speech bubble](docs/screenshots/kite-day.gif)

## New in 0.17.0

More room for the page. Up to 0.16.0 four rows of tools lay above the page in Quick and Draw and took a fifth of the screen's height. A tall page on an 11-inch iPad came out 198 points wide.

![Quick with a tall page: the page uses the full height, the panel strip is a column beside it, and the tools are in a narrow column on the right](docs/screenshots/page-tall.png)

- The tools are in the column beside the page: one menu with every brush ("Line" and "Paint"), the three widths and "Brush settings" right under it, then Eraser, Select, Fill, Line, Box, Oval, Undo, Redo and the colors.
- The column is narrower, 240 points where it was 300, and the buttons under the tools are lower: "Record voice" 46 points where it was 96, "Next panel" 46 where it was 64.
- The column moves and resizes. Drag its top bar across the middle of the screen and it docks on the other side (the same choice as the drawing hand in Settings). Drag its inner edge and it snaps to three widths: a rail of 76 points, 240 and 300. "Fold" makes it the rail.
- The rail keeps one short word a button: Open, Brush, Size, Eraser, Undo, Redo, the color, Tools, Full, and at the bottom Record and Next in Quick, "Frame +" and Play in Draw.
- "Full screen" hides the tabs, the line of help and the strip and keeps the column at the width it has. It used to bring a column of its own, 280 points wide.
- A tall page gets the full height: its strip is a column beside the tools. On an upright iPad a tall page has the same layout, and a wide page has the tools under it beside the voice and panel controls.
- A row of buttons whose labels do not fit the column side by side goes one under the other. No label is cut.

![Quick with the column folded to a rail of ten short buttons on the right, and the drawing nearly as wide as the screen](docs/screenshots/panel-rail.png)

What it gives in the iPad Pro 11-inch simulator, held wide, in points. The sizes are measured from screenshots, except the tall page of 0.16.0, which is worked out from the height a wide page had there:

| Page | 0.16.0 | 0.17.0 | Folded to the rail |
|---|---|---|---|
| Wide 16:9 | 630 x 352 | 928 x 522 | 1,002 x 563 |
| Tall 9:16 | 198 x 352 | 376 x 669 | 376 x 669 |

Checked in that simulator: the column at its three widths, on the left and on the right, moved by its top bar and resized by its edge; full screen; the brush menu; a wide and a tall page with the iPad held wide and upright; Quick with a voice on the panel and Draw with three frames at the narrow width. 370 Core tests pass; they do not cover the layout. Not checked at the release: an iPad Pro 13-inch, a hand on a real iPad, and the scene background editor, which keeps the rows of tools above the page. The store pictures of Quick and Draw were taken afterwards in the iPad Pro 13-inch simulator and show the layout at that size.

## New in 0.16.0

The Apple Pencil's own gestures and its pressure, while drawing in Quick and Draw.

Gestures:

- A squeeze of an Apple Pencil Pro switches to the eraser. The same squeeze again goes back to the brush used before it.
- A double tap on the Pencil's side undoes the last step. It switched to the eraser up to 0.15.1.
- Settings has a section "Apple Pencil" with both gestures. Each can be set to Undo, Eraser or Nothing, so a Pencil of the 2nd generation, which has no squeeze, can keep the eraser on its double tap.
- The iPad's own settings can turn either gesture off for every app (Settings, Apple Pencil, then Double Tap or Squeeze). The app follows that. The other choices there, such as the color palette, are things this app does not have, so the app uses its own setting. The section links to [Apple's page on these settings](https://support.apple.com/guide/ipad/draw-with-apple-pencil-ipadc55b6c7a/ipados).

Pressure. The paint brushes have followed the Pencil's pressure since 0.13.0. New is that it can be turned off, turned up or down, and that the eraser follows it. Settings has a section "Pencil pressure":

- "Pressing harder changes the mark" is on as the app comes. Off, a paint brush and the eraser work as if pressed fully, and a line brush (pen, pencil, crayon, watercolor, fountain pen) leaves one even width, the width the brush is set to. The iPad draws those lines itself and gives an app no switch for their pressure, so the line is evened out the moment the Pencil lifts.
- "How much pressing changes it" goes from 25 % to 200 % in steps of 25, with 100 % as the brushes come. More makes a light touch thinner and fainter; less makes the marks differ less. A full press is the same at every setting.
- "How hard you press" is Light, Normal or Firm: a light hand presses fully at three tenths of the Pencil's range, a normal one at a little under half, a firm one at seven tenths.
- These two are for the paint brushes and for the eraser on a paint layer. The line brushes follow pressure the iPad's way and can only be on or off.
- The eraser gets wider the harder it is pressed, on a paint layer. Its own switch, "Pressing harder makes it wider", is under "Brush settings" with the eraser chosen, and is on as the app comes. On a line layer the eraser is the iPad's own and keeps one width.
- Each paint brush keeps its own two check boxes under "Brush settings" for what pressing changes: wider, more solid, both or neither.

Checked: the simulator, device and Mac Catalyst builds succeed. 370 Core tests pass, 2 of them new: the pressure rule for every hand and strength, and the eraser's width. In the iPad Pro 11-inch simulator both sections show, a choice is kept after the app is closed, and a pen line drawn with pressure off was read back from its file with one width at every point, next to one drawn with pressure on whose width went from 3.5 to 7.1. The Start picture above is retaken with the Apple Pencil section in it.

Not checked: a squeeze, a double tap and real pressure. The simulator has no Pencil, so all three need a hand check on an iPad with an Apple Pencil Pro.

## New in 0.15.1

- The two pan moves under "Pan, zoom or close-up" in "Play and mix" are called "Pan left" and "Pan right". They were "Slide left" and "Slide right", one section above the slide from one panel to the next that 0.15.0 added. They do what they did, and a saved project is not changed: its file names the moves as before.
- The pictures of the slide's controls, the fade and the zoom are retaken with the new names.

Checked: 368 Core tests pass, 1 of them new (a pan is written to the file under its old name and reads "Pan left" on screen). The buttons read "Pan left" and "Pan right" in the iPad Pro 11-inch simulator.

## New in 0.15.0

A slide from one panel to the next. Where there would be a cut, the panel before moves out one side of the screen while the next one moves in from the other, with a strip of page between them: the way the eye goes from one panel of a comic page to the next.

![Three frames of an exported video: the first panel moves out to the left, a strip of white page with a line along each panel's edge crosses the picture, and the second panel comes in from the right. The black bands with the headline and the caption stay where they are](docs/screenshots/slide-frames.png)

- In "Play and mix", under "Fade, dissolve and slide", tick "Slide in while the panel before slides out" on the second of the two panels. "This panel comes in from" has four sides: the right, below, the left, above. "Use this slide on the whole scene" gives the other panels of the scene the same slide.
- The slide takes the panel's first 0.6 seconds (half the panel when it is shorter) and starts and stops gently. The video's length, the sound, the captions and the headline do not change.
- The strip between the panels is white with a line along each panel's edge. Between two black pages it is black, so a screen of white words slides without a white bar crossing it.
- In a shape with bands only the picture moves. The bands, the headline and the caption stay.
- A panel arrives one way: by a cut, a dissolve, a slide or a fade in from black. Ticking one unticks the others. The first panel has no panel before it.
- The "Four panels" layout slides from each panel to the next, from the right. Untick it on a panel to get a cut there.
- Project files are format 12. Version 0.14.1 and earlier would drop the slide when they save, so they treat such a project as made by a newer version, as the README says under "Where the app keeps files".

![Play and mix with the playhead in the middle of a slide: the picture shows the end of the first panel on the left and the start of the second on the right, and the side column has the slide ticked with The right chosen out of The right, Below, The left and Above](docs/screenshots/slide.png)

Checked: 367 Core tests, 9 of them new. In the iPad Pro 11-inch simulator: the controls, the playhead in the middle of a slide from the right and from below, "Use this slide on the whole scene", an exported MP4 (the three frames above are from it), and a new "Four panels" project with the slide ticked on its later panels. Not checked: a slide on a real iPad, a slide in a GIF, and how it looks with a pan or zoom on either panel.

## New in 0.14.1

- "New project" on Start leads with "Empty project" (one page, anything goes). Under it are six layouts that set out the first panels: Four shots (wide, close, close, wide), Four panels, Frames (one panel that moves), Tall page (9:16 for a phone, five panels), Dark pages (white words on black) and Camera frames (a photo per frame). They are named for what they lay out and not for a kind of story, because a project can hold all of them: "Add scene" in Storyboard offers the same layouts, apart from the tall page, whose shape belongs to the whole project. Each panel a layout makes carries a line that says what the picture is, shown on the empty page and in Storyboard until the panel is drawn on.
- A scene added with the "Dark pages" layout shows black cards in Storyboard from the start. They were white until each panel had been opened.
- The Backups text on Start counts the library's actions and characters next to its stamps and sounds. A library backup has held all four since 0.13.0; the text named two.
- The pictures in this README and in `docs/store` are retaken: 23 of them, from 0.13.0 and 0.14.1.

Nothing else changed: project files are still format 11 and the sync folder is still format 2. Checked in the iPad Pro 11-inch simulator: the Start screen, a "Four shots" project, the "Add scene" menu and a "Dark pages" scene. The sync of actions and characters was run by hand a second time on this build, against a second device on the Mac, and "Lay over panel" and "Add its frames here" were used on an action that came in by sync. Not checked: the layouts on a real iPad, sync between two real iPads.

## New in 0.14.0

- Sync carries the library's actions and characters, as it already carried stamps and sounds: both ways, with every picture, and a removal on one iPad removes it from the folder and from the others. A character's name, voice and bubble changed on one iPad reach the others; when two iPads changed them, the set changed later is kept. The rules are under [Sync](#sync).
- The sync folder is format 2. Version 0.13.0 and earlier refuse a folder that 0.14.0 has synced with, and change nothing in it: they would write its lists back without the actions and characters. Update the app on every iPad that shares the folder.
- After a sync that changed the library, the lists on screen are read again. Before, a stamp or sound that another iPad had removed stayed listed until the app was started again.

Not checked in 0.14.0: sync between two real iPads, a folder in iCloud Drive or Google Drive, and a build of 0.13.0 or earlier against a format 2 folder (the sync code of 0.10.0 was run against one and refused it).

## New in 0.13.0

Paint. A second row of brushes paints pixels where the first row draws lines: Charcoal, Soft pastel, Oil, Paint, Airbrush and Smudge. They work on a paint layer, which is added when one is picked. "Full screen" hides the tabs and the panel strip and puts every brush, tool and setting in one column beside the page; "Back to normal" brings the rest back.

The picture is from 0.17.0, where the brushes are in one menu, full screen keeps the tools column at the width it has, and the button that brings the rest back reads "Back".

![Draw's page in full screen, without the tabs and the frame strip: a charcoal zigzag, a blue oil stroke and yellow pastel over a drawing, a line at the page's lower edge reading Soft pastel, on paint layer 2 of 2, and the column on the right with Fold and Back, the brush menu reading Soft pastel, the three widths, the tools, Undo and Redo, the colors and the frame's controls](docs/screenshots/paint.png)

- Every brush has "Brush settings": size in steps and opacity, and for a paint brush flow (how fast it builds up), spread (how far the marks scatter), grain (how much paper shows), the paper (fine, rough, canvas), whether pressing harder makes it wider or more solid, and "Steady hand", which evens out a shaky line. "Back to how the brush comes" resets one brush. Settings are kept per brush on the iPad.
- Oil picks up the color under it and drags it along. Smudge moves paint without adding any. Charcoal and pastel go wider and fainter when the Pencil is tilted. The eraser rubs paint out on a paint layer.
- Fill: tap an area and it is filled with the color up to the lines around it, on a paint layer placed under the lines.
- "Mirror: draw on both halves" repeats every stroke on the other side of the page.
- Line, Box and Oval paint their outline on a paint layer with the brush used last.
- Undo and Redo cover paint strokes, fills and shapes as they cover lines.
- A frame can have line layers and paint layers in any order, up to four. Select works on lines only, and a stamp takes a frame's lines without its paint.
- "Make it draw itself" in Draw puts frames before the open one that draw its lines a few strokes at a time, up to 14 frames, then holds on the finished picture.
- The page zooms to 1,000 percent.

Characters, lines and shots. A character is saved once in the library and used in every story.

![Staging with two stick figures by a house: the list shows Anna and Ben as characters and a thought bubble, a dashed frame marks the part around Ben, and the right column has the shots The whole place, Both, Close on Anna and Close on Ben, and Holds on it, Push in and Pull back](docs/screenshots/cast-shot.png)

- Cast (in the library): "Save the panel as a character" keeps frame 1 as the character, frame 2 as the same drawing with the mouth open and frame 3 with the eyes shut. On a panel the mouth opens while the voice is loud and the eyes shut for a moment every few seconds. A character carries a voice (Normal, High, Low and a sound such as Phone) and a bubble color and lettering.
- Script: each line has "Who?": who says it and how (says, thinks, shouts, whispers, narration). With a speaker set, only that character's mouth moves on the panel and the voice takes the character's settings. "Import a script" and "Paste a script" read `ANNA: Same time tomorrow?` as Anna's line when the cast has an Anna, `Ben (thinks): ...` as a thought, and `NARRATOR: ...` or a paragraph in square brackets as narration. Each row shows its panel's picture.
- "Line in a bubble" in Staging puts the panel's text in the kind of bubble its line asks for, beside the speaker's head with the tail on it, inside what a close shot shows.
- Shot (in Staging, with nothing picked): "The whole place", "Both" or "Everyone", and "Close on" each character on the panel. A close shot can hold, push in from the whole picture or pull back to it. The dashed frame shows the part the video shows.

![Script with five rows: each has the panel's small picture, a button reading Narration, Anna says, Ben thinks or Ben shouts, the line's text, and the buttons Text from the voice and Speak it](docs/screenshots/script.png)

Actions and movement.

![Play and mix for the boat sample: the picture shows a boat on waves with a gull, the rows are Panels, Voice, Actions with a block reading Waves, Gull, and Sounds with a short Whoosh; the side column lists the sounds that come with the app](docs/screenshots/actions.png)

- Actions (in the library): "Save the panel's frames as an action" keeps a panel's frames under a name. "Lay over panel" puts it on any panel as a cut-out that plays: over and over, once, twice or three times, each picture for a set number of steps. "Add its frames here" adds its frames to a panel as drawings. "Play and mix" shows a panel's actions in an Actions row.
- A cut-out can keep moving: Bob (up and down), Sway (turns about its foot) or Shake.
- "Add a word that jumps out" in Staging adds POW!, BANG!, ZAP! or WHAM! as a burst that pops when it comes into view. Any bubble can be set to do it with "Jumps out when it appears".
- A pan or zoom can start late and end early ("The move starts", "The move ends" in "Play and mix"); the picture holds before and after.
- Eight sounds come with the app, made by the app itself and not shipped as files: Pop, Whoosh, Thud, Ding, Buzz, Click, Boing, Knock. A tap adds one to the open panel.

Voices.

- Bass and treble in steps of about 2 dB up to 9 dB either way, and "How far away" in five steps from Close to Far off: quieter, duller, and with more of the room when the voice is in one.
- Slower, Faster and Backwards remake the take at the same pitch. "Take as recorded" puts the take back, as it does after a trim.
- "Use this room on the whole scene" gives every panel of the scene the open panel's room, room settings and distance.
- "Under a voice the music keeps" sets how far music drops while a voice plays, from silent to not at all (30 percent to start).

Start and everyday use.

- "What are you making?" on Start had seven kinds of project in 0.13.0. Version 0.14.1 replaced them with an empty project and six layouts; see [New in 0.14.1](#new-in-0141). Each panel of a new project carries a line that says what the picture is, shown on the empty page and in Storyboard until the panel is drawn on.
- One line under the tabs says what the open screen is for. Settings turns it off.
- A project on Start can be copied and renamed, and a search field shows once there are more than six.
- The top bar says when the project was last saved.
- A panel with one frame and no voice can be shown shorter or longer in half seconds, in Draw and under "More" on its Storyboard card.
- Title and end cards can be white words on a black page.
- Guides over the page (Settings): thirds, or the parts a phone app covers on a short. They are never in a picture or a video.
- "After a take in Quick, go to the next panel" (Settings) records a story in one run.
- "Show in Files" on the export notice opens the export's folder.
- With a keyboard: Command Z and Shift Command Z undo and redo the drawing, Command [ and Command ] go to the panel before and after. A double tap on the Pencil switches between the eraser and the brush used before it, unless the iPad's Pencil settings turn the double tap off. (Since 0.16.0 the double tap undoes and a squeeze switches to the eraser; see [New in 0.16.0](#new-in-0160).)

Not checked or not built in 0.13.0:

- The paint brushes, the Pencil's pressure and tilt, the Pencil double tap and every sound were checked in the simulator or by measuring samples in tests, not by hand and ear on an iPad.
- Paint cannot be used on a scene's background.
- Not built: captions timed to each spoken word, several panels picked at once in Storyboard, a dark look for the controls, "Export again as last time". The iPad has no motor for a tap you can feel, so a recording's start and stop have none.

## What 0.17.0 does

Start:

- "New project": Empty project (one wide panel), then six layouts. Four shots and Four panels make four panels (Four panels with a slide from each to the next), Frames one panel for frames, Tall page five panels of 3 seconds at 1080 x 1920, Dark pages three black pages of 3 seconds, Camera frames one panel at 8 steps a second. A layout sets the shape, the number of panels, the timing and a line on each panel that says what the picture is; all of it can be changed afterwards, and "Add scene" in Storyboard adds any layout but the tall page to a project as a new scene.
- Two sample stories, each made as a new project when it is opened.
- Settings for every project on the iPad: drawing hand (left-handed puts the controls on the left of Quick, Draw, "Play and mix" and Staging), two-finger tap to undo and three-finger tap to redo, "Only the Apple Pencil draws", what a double tap and a squeeze of the Pencil do (Undo, Eraser or Nothing each), the Pencil's pressure (on or off, how much it changes the mark, and a light, normal or firm hand), a count of 3, 2, 1 before a voice recording, and noise reduction for voices.
- The same settings open from the Settings button in a project's top bar, so the drawing hand or the noise setting can be changed without leaving the project.
- Type and buttons: notes are 14 points, labels and buttons 15 to 16, and every button is at least 44 points high. Type follows the iPad's text size setting up to 1.2 times its set size; past that the fixed columns would break. A button label a few points too wide gets a little smaller before it is cut off.
- Sync: pick one folder in the Files app and the app keeps the projects and the library on the iPad and in that folder the same. See [Sync](#sync).
- Backups: "Back up" on a project copies its whole folder to a place picked in the Files app (iCloud Drive, another app's storage such as Google Drive when that app offers folders there, a server added in Files). "Open a backup" brings such a folder back as a project and never replaces one that is already there. A backup is plain files, readable without the app, and it carries the project's trash. "Back up the library" does the same for the stamps, sounds, actions and characters shared by all projects; opening that folder adds the ones that are not on the iPad yet.

Quick:

- Drawing with PencilKit: seven brushes (pen, pencil, marker, crayon, watercolor, fountain pen, fine line), eraser, 6 standard colors (black, red, blue, green, yellow, white), and 3 line widths that are set for each brush. Finger and Apple Pencil both draw unless the setting says Pencil only.
- "More colors" opens the iPad's color picker (grid, spectrum, sliders, opacity, and an eyedropper that takes a color from the screen). The pen follows the picker while it is open. The color it closes on is kept with the project, newest first, up to 8; they stand after the standard six. A long press on one offers "Take this color out".
- Line, Box and Oval: drag from one point to the other. The shape is drawn in the ink, color and width of the brush used last, which the tool bar marks in yellow. It follows the finger while it is pulled out and becomes ordinary strokes when the finger lifts.
- Select: draw a loop round some strokes, or tap one. A stroke comes along when at least half of it is inside the loop. A dashed box shows what is picked. Drag inside the box to move it, a corner square to make it larger or smaller (between a tenth and ten times in one go, the shape kept), and the round handle to turn it. Flip mirrors it left to right, Copy adds a second one beside it, Delete removes it, "Let go" drops the selection. It works while the page is zoomed. This is also how a placed stamp is moved. Select only reaches strokes of the open layer: cut-outs and words are placed in Staging.
- Undo and Redo keep up to 60 steps for the open frame and layer, and cover pen strokes, the eraser (one rub is one step), shapes and everything Select does. The buttons are gray when there is nothing to take back or bring back. The steps start empty when another frame, layer or panel is opened.
- Next panel, select from the strip, copy the previous panel's drawing, delete. The frame before shows faintly under the one being drawn, unless Draw has it set to None.
- One voice take per panel, recorded with the microphone. A bar shows how loud the microphone is while it records. With the count on, the button counts 3, 2, 1 first; a tap during the count calls it off.
- Noise reduction (a setting, on at the start since 0.9.0) records voices through the system's voice processing, which takes out steady noise such as a fan, and echo. While a take is recorded this way, "Microphone modes" opens the iPad's own choice of microphone mode; Voice Isolation there is the strongest. Sound effects in "Play and mix" are always recorded as they are.
- "Take out background noise", per panel: takes a steady sound out of the voice when it plays and in the video, and cuts rumble under 80 Hz. The quietest tenth of the take is taken to be the noise alone; what it holds in each band of pitch is turned down by up to 20 dB wherever the voice is not louder. In the tests hiss between words drops by 12 dB or more and the voice keeps its level within 2 dB. A take without a pause only loses its rumble. A new take starts with this ticked when noise reduction is on. The take on disk stays as recorded.
- Room, per panel: No room, Hallway, Empty factory, Old mall, Tiled room. The room is worked out in the app (eight comb filters and four all-pass filters behind one repeating echo), not by the system's reverb, whose presets all measured the same when rendered to a file. A hallway rings for under a second, a factory and a mall for about three; the mall is the duller one. In the video a room's ring runs on into the next panel, and the video keeps its length.
- Room settings, shown once a room is picked, each with a bar and a step either way: "How much of the room" (0 to 150 percent in steps of 10; 100 is the room as built and 0 none of it), "How long it rings" (50 to 200 percent of the room's own ring; a longer ring makes the voice's file as much longer), and "Dull or bright" (four steps each way from the room as built). "Back to the room as built" resets the three.
- Sound, per panel: Plain, Phone (only 300 to 3400 Hz), Old radio (a narrow band pushed until it gives), Megaphone (thin, with a peak near 1500 Hz, pushed hard), Robot (the voice multiplied by a 50 Hz tone, with a copy 6 milliseconds behind it), Behind a wall (only what is under 500 Hz, a little quieter) and Echo (repeats every quarter of a second, each less than half as loud as the one before, running on for 1.4 seconds). A sound changes the voice itself and a room adds what comes back from the walls, so both can be on: a phone voice in a factory. Every sound keeps the voice as loud as it was, and none can clip.
- "Play it as recorded" plays the take with none of its settings, to hear what they do.
- "Trim silence" cuts the quiet stretch before the first sound and after the last one off a take. "Undo trim" puts the take back until the app closes or the panel gets a new take.
- "Start: cut 0.1 s" and "End: cut 0.1 s" take a tenth of a second off a take, for a click or a breath that "Trim silence" counts as sound.
- "Cut a part out" shows the take as bars, taller where it is louder. Two markers go around a cough or a false start, "Play the part" plays what they hold, and "Cut it out" removes it and joins the rest with a 4 millisecond fade on each side. "Put the take back as it was recorded" undoes every cut until the app closes or the panel gets a new take.
- Voice effects: normal, high, low.
- Play all: makes the video and plays it.
- Autosave after every stroke.
- Next panel, Play all and Export stay in view at the foot of the controls; the other controls scroll above them when there are more than fit.

Draw:

- A panel can hold several frames, each its own drawing: add, duplicate, move earlier or later, delete, and show a frame longer or shorter ("Show longer", "Show shorter": 1 to 48 steps). A project runs at 12 steps a second. A deleted frame goes to the trash.
- The column beside the page in Quick and Draw holds the tools and the controls. It is 240 points wide as the app comes. Drag its inner edge and it snaps to a rail of 76 points, 240 or 300; drag its top bar across the screen and it docks on the other side. "Fold" makes it the rail, "Open" in the rail brings it back.
- "Full screen" at the top of that column hides the tabs, the line of help and the strip; "Back" brings them back. The column stays at the width it has, so folded to the rail the page gets nearly the whole screen. The drawing and its Undo steps stay as they are.
- A pinch zooms the drawing in Quick and Draw, up to 10 times (1,000 percent), and two fingers move the zoomed page. Strokes stay sharp at any zoom; photos, cut-outs, words and the faint frames are pictures and get soft when zoomed far in. The video stays 1920 x 1080, so a detail drawn at 1,000 percent is smaller than one of its pixels. The pictures under and over the drawing (scene background, photo, frame before, other layers, cut-outs, bubbles) move with it. "Show the whole page" appears on the drawing while it is zoomed and goes back. One finger and the Pencil still draw.
- The panel's cut-outs show on the page while drawing, a little see-through, where they start. They are placed in Staging.
- Faint frames (onion skin): "Frames before, shown faintly" has None, 1, 2 and 3, and "Show the frame after too" adds the next one. Frames before are tinted orange-red, each one further back fainter, and the frame after blue, so they are told apart from each other and from the ink. They reach across panels: the frame before a panel's first frame is the last frame of the panel before. The choice is kept for this iPad. Quick shows at most the one frame before.
- The frames play in order and repeat for as long as the panel lasts. Play panel shows the result.
- Layers: a frame can hold up to four sheets, each with its own strokes, such as rough lines under clean ones or color under ink. The pen, the eraser and Select only touch the layer that is open. "Copy as a layer" puts the same drawing on a new sheet to change and hides the first, so a character can be kept as it was while a changed copy shows. A layer can be hidden (it then stays out of the video), moved up or down, merged into the one under it, or deleted; before a merge or a delete the frame as it was is kept under its earlier versions. Undo starts again when another layer is opened.
- A photo or screenshot can lie under a frame's drawing: taken with the camera, chosen from Photos, pasted from the clipboard, or read from a file (PNG, JPEG, HEIC, GIF and the other picture types the iPad reads). It is either part of the picture or a faint guide that stays out of the video.
- An animated GIF or a video file (MP4, MOV, and MPEG where the iPad can decode it) comes in as frames of the panel: a GIF frame by frame with its own timing, a video one frame for each animation step, up to 96 frames no larger than 1280 pixels. A video's sound does not come along.
- The stop motion camera ("Add a photo or picture", then "Stop motion camera") stays open between photos. Each photo becomes the next frame, and the frame before shows over the live picture (Off, Faint or Half) so the next photo can be lined up with it. The box on screen has the project's shape and shows what the frame will hold.
- A reference picture: one picture for the project that sits in a corner of the page on every panel, to look at while drawing. It is never in the video. A tap moves it to the next corner; Draw hides or removes it.
- Loop: "Loop from this frame" makes the frames before it play once and the rest repeat. On the last frame, the panel plays through once and holds there.
- A picture goes on the open frame when that frame is empty, otherwise on a new frame after it, so photo after photo makes stop motion.

How long a panel lasts: as long as its voice when it has one; otherwise one pass through its frames when it has several; otherwise 2 seconds.

Storyboard:

- Scenes in a list: add, rename, delete. A project made with 0.1.0 opens as one scene.
- A background for a scene: one drawing that shows under every panel of the scene, in the app and in the video, so the place is drawn once and each panel only needs what changes.
- Each panel as a card: picture, one line of text, then a line with its number, length, frame count and "voice" when it has a take, then Record or Play voice and More. Every card has the same layout. Tapping the picture opens the panel in Quick. "Play scene" plays the open scene.
- Hold a card's picture and drag it onto another card to move the panel there, or onto a scene in the list to move it to the end of that scene.
- "Make the page black" under More on a card gives the panel a black page: a screen of white words, or a night shot drawn in light inks. The canvas, the card and the video show it black; the pen changes to white when it held black, and words added in Staging are light. With the shapes that have bands, such a panel leaves no white box between the headline and the caption.
- More on a card: move earlier, move later, duplicate (the copy gets the drawings with their layers, the cut-outs, the words and the text, not the voice or the sounds), leave out the scene's background on this panel (for a close-up inside a scene), record again, have the iPad speak the text, delete the voice, delete the panel.
- A deleted panel goes to the trash with its drawings, voice, sounds, cut-outs and history. So do the panels of a deleted scene. "Trash" in the list opens it.
- Play: the video of one scene.
- Record whole scene: one take for the scene. Stop splits it at pauses of 0.6 seconds or longer and gives the parts to the scene's panels in order.

Script (from Storyboard):

- Every panel's text in story order, editable.
- "Text from the voice" turns a panel's take into its text with speech recognition on the device. Nothing is sent to a server; when the iPad cannot do it on the device, the app says so.
- "Speak it" has the iPad's own speech voice say a panel's text and keeps that as the panel's voice, for a quick version before anyone records. "Speak the panels without a voice" does it for every panel that has text and no take. It runs on the device, the High and Low voice effects work on it, and a recorded voice is only replaced after a question. The same is under More on a Storyboard card. "Choose a voice" lists every speech voice on the iPad, each with "Hear it"; changing it between panels gives each character a voice of its own. More voices are added in the iPad's settings: Settings, Accessibility, Read & Speak, Voices (Spoken Content on iPadOS 18). [Hear iPad speak the screen, selected text, and typing feedback](https://support.apple.com/guide/ipad/hear-whats-on-the-screen-or-typed-ipad9a247097/ipados)
- Import a script: a text file becomes a new scene with one panel for each paragraph.
- A switch shows each panel's text as a caption in the video.

Title and end cards (from Storyboard or Export): text, an optional second line, 1 to 10 seconds each.

Play and mix:

- A time ruler and four tracks over the whole video: panels, voices, sounds, music. Tapping a panel's block opens that panel for editing and brings the playhead to its start.
- The playhead: a finger anywhere on the ruler puts it there, and the picture above shows the video as it is at that moment, in the video's own shape, with its headline, its caption word, a zoom part way, a fade, a dissolve or a slide half done. It is painted by the same code that writes the video file (`StoryFrames`), smaller. "Edit panel ..." on the picture goes back to the panel's own picture.
- "Play" plays on from the playhead in place, with the sound, and "Pause" stops there. The sound is mixed once (voices with their clean-up, pitch, room and volume, effects, music) and again after the project changes. At the end, "Play" starts from the beginning. "Play full screen" makes the whole video first and plays that, as before.
- A voice shows in its track as bars, taller where the take is louder.
- Volume for a voice: "Quieter" and "Louder" in steps of a quarter, from 25 to 400 percent of how it was recorded. A take made louder is held just under full level, never clipped. "Make every voice about as loud" measures each take where it speaks (not over its pauses) and sets the volumes so all reach the middle one of their levels.
- Sounds for a panel: record one with the microphone or add a sound file (MP3, WAV, M4A). Each sound has a start time inside the panel (steps of 0.25 seconds) and a volume. A sound longer than its panel plays on over the next ones. "Trim silence" cuts the quiet ends off a sound, with "Undo trim".
- Music for the whole video: one file. It repeats to the end and drops to 30% of its volume while a voice plays.
- Pan, zoom or close-up on a panel: zoom in, zoom out, pan left, pan right, close-up. The picture stays flat; a move runs for the length of the panel. The start and end of the move are drawn over the picture.
- Dissolve: "Dissolve out of the panel before" mixes the last picture of the panel before into this one over the panel's first 0.6 seconds (half the panel when it is shorter), where there would be a cut. The video's length, the sound, the captions and the headline do not change. After a panel that fades out, the dissolve comes out of black. A panel dissolves in or fades in, not both, and the first panel has nothing to dissolve out of.
- Slide: "Slide in while the panel before slides out" moves the panel before out one side and this one in from the other over the same 0.6 seconds, with a strip of page between them (white with a line along each panel's edge, black between two black pages). The panel comes in from the right, below, the left or above. In a shape with bands only the picture moves. A panel has a dissolve, a slide or a fade in, not two of them. "Use this slide on the whole scene" sets it on the scene's other panels, and the "Four panels" layout starts with it.
- Fade: "Fade in from black at the start" and "Fade out to black at the end", each per panel. A fade takes 0.6 seconds, or half the panel when the panel is shorter. The picture fades; captions, the headline and the sound do not. A fade in on a scene's first panel is an intro, a fade out on its last an ending. The last video frame of a fade out is black. It shows in Play, in the video and in the GIF; a still picture is never faded.
- A close-up shows one part of the panel's picture for the panel's whole length, so a wide drawing can also be the close shot of a face: duplicate the panel in Storyboard and make the copy a close-up. A zoom in ends on that same part and a zoom out starts on it.
- The part is a frame on the picture. Drag it to place it, or use Left, Right, Up and Down. "Closer" and "Wider" set how much it shows, from 20 to 90 percent of the picture's width. A close-up panel shows its close part on its Storyboard card, on the storyboard sheet and as an exported picture; Quick and Draw keep showing the whole drawing. With "Tall, cut" or "Square, cut" the video shows the middle of the close part, as it shows the middle of every panel; Play and mix says so under the buttons.
- Voice effect and the captions switch are here too.

Library (shared by all projects):

- Stamps: the open frame's drawing (every layer that shows), cut to its edges and saved under a name. "Place on this frame" adds its strokes to the open layer of any frame of any project and turns on Select so it can be moved.
- On a frame with layers, "Save only layer N as a stamp" saves the layer that is open in Draw alone. Draw a character on a layer of its own, copy the layer for each pose, and save each as a stamp: they can then be placed on any frame or laid over any panel in any project.
- Sounds: "Keep in library" in Play and mix copies a sound here. From the library it can be added to the open panel or used as the music.
- A search by name appears once the library holds more than four items.
- Earlier versions of the open frame: a copy of the drawing is kept each time the frame is left, the newest 10 per frame. Restore puts one back; the drawing it replaces is kept as a version first.
- Trash (of the open project, not shared): deleted panels, frames and voices, the newest 20, for 30 days. "Put back" returns one to where it was. A panel or frame that held nothing is not kept. "Delete" on a voice asks first and then moves the take here; when the panel has got a new take since, putting the old one back sends the new one to the trash in its place.

Staging (from Storyboard, Quick or Draw, for the selected panel):

- A stamp from the library laid over the panel as a cut-out. Drag it into place; change its size, flip it, move it in front of or behind the other cut-outs, or remove it.
- A picture as a piece: "Paste" (Command V with a keyboard), "Photos" or "File" lays a picture over the panel as a cut-out that can be moved and sized like a stamp. A PNG keeps its see-through parts.
- Its background: "Clear the background" makes see-through what touches the picture's edge and has about the edge's color, such as white paper around a figure, and keeps holes inside the figure; pressing it again takes off a wider range of colors. "Cut out the subject" has the iPad find the person or thing in a photo (the system's subject lifting; it does not run in the simulator). "Put the picture back" undoes both until the app closes.
- "Keep in the library" saves a cut-out's picture as it looks now, so it is under "Add from the library" in every project. Such a picture has no strokes; the Library screen shows it without "Place on this frame". When its name is already in the library it gets a number ("Kite 2").
- "Copy it onto another panel" puts the cut-out on other panels as it is here, with its size, place, flip, slide and talking mouth, so a character set up once comes back in later shots.
- "Slides" adds a dashed copy. Drag that to where the cut-out should end up, and it moves in a straight line from one to the other over the length of the panel.
- Cut-outs sit on top of the panel's drawing and show in Quick and Draw (a little see-through), in Play and mix and in the video. The small pictures of a panel (the strips, the Storyboard cards, the project list) show them too, where they start.
- A cut-out that talks: "Make it talk" gives a cut-out a second picture from the library, such as the same mouth drawn open. In the video the second picture takes its place while the panel's voice is loud.
- Words on the picture, in six kinds: speech bubble, thought bubble (small circles lead to the thinker), shout (a spiky edge), whisper (a dashed edge), box (for the storyteller's words, no tail) and text on its own. Type what it says, drag it into place, make the letters smaller or larger (from small notes to a shout across the page) and the lines shorter or longer. A round handle aims the tail at any spot on the picture. A square handle on the bubble's corner makes the whole bubble larger or smaller, letters and lines together. "Tilt" leans a bubble up to 45 degrees to either side; the tail keeps pointing at its spot. "Flip left to right" turns a bubble round as in a mirror: tail, outline and tilt. The bubble around the words can be made wider or taller than the words need.
- Colors for a bubble: white, the yellow of a narration box, dark with white letters, or no fill so the drawing shows through. Words on their own can have dark or light letters.
- A typeface for each bubble: comic lettering (Chalkboard, Marker Felt, Noteworthy, Bradley Hand, Chalkduster), book faces (Baskerville, Palatino, Georgia, Times New Roman, Hoefler Text, Cochin, Didot, Iowan Old Style, Charter) and a few others. They are the typefaces that come with iPadOS; nothing is bundled for them. "All capitals" letters a bubble the way comics do.
- When a bubble shows: for the whole panel, or from a time into the panel, for a set time or to the panel's end.
- Text and bubbles sit on top of the cut-outs and do not move. They show over the drawing in Quick and Draw, in Play and mix, in the video, the GIF and the picture. A picture of a panel has all its bubbles, whatever their times.

Export:

- Always saves an H.264 MP4 at 30 frames per second with one AAC sound track. At the start it has the project's size (1920 x 1080, or 1080 x 1920 for the tall template) and goes to `Exports`.
- When an export is done a notice comes up with the file's name, picture size, file size and place, and with "Share to another app", "Save a copy in another folder" and "Done". The same lines stay on the Export screen under "This export".
- Where exports go: Options next to Files has "Choose another folder". Any folder in Files works (iCloud Drive, On My iPad, another app's storage such as Google Drive). The video, GIFs, pictures, subtitles and the storyboard sheet are then moved there when they are done, and nothing stays in `Exports`. A file already there is never replaced; a second one with the same name gets a number. If the folder cannot be reached the file stays in `Exports` and the notice says so. "Back to the app's own folder" undoes the choice.
- How the video is made, for each place it goes: picture size along the longer side (full, 1280, 960 or 640 pixels; the shape stays and a picture is never made larger), quality (High is 6 Mbit/s at any size; Medium is 3 and Low 1.5 Mbit/s at 1920 x 1080, less in proportion for a smaller picture) and the most megabytes the file may have (none, 8, 10, 20, 50 or 100). Files and YouTube start as drawn at high quality with no limit, Discord at 1280 pixels, medium quality and 8 MB, Bluesky at 1280 pixels, high quality and 50 MB. Each is changed under that place's Options and kept on the iPad. A place whose choices differ from the saved file's gets a file of its own ("Kite day for Discord ..."), saved next to it. For X, which has no direct posting here, Options next to Files makes the saved file like the one for X, Discord, Bluesky or YouTube.
- Shape of the video, kept in the project: as drawn; "Tall, cut" (9:16, 608 x 1080) and "Square, cut" (1:1, 1080 x 1080), which keep the middle of each picture and show dashed lines on the drawing for what stays in; "Tall, with bands" (1080 x 1920) and "Square, with bands" (1080 x 1080), which keep the whole picture in the middle between two black bands.
- With bands: a headline, typed under Export, stays in the band above the picture for the whole video, in white capitals. Captions go in the band below the picture.
- Captions: each panel's text as one line, or "One word at a time, in capitals, in step with the voice". The words share the stretch of the panel where the voice sounds, each for a time in proportion to its length; the app does not listen for where each word really falls.
- Optional posting, each only when ticked: YouTube, Discord (any number of saved channels), Bluesky. The Options button of each service shows how to set it up, with links.
- To keep a file under its size limit the picture first gets a lower quality and then, when that is not enough, fewer pixels. The sound is not changed. Discord takes 20 MB without Nitro according to its [File Attachments FAQ](https://support.discord.com/hc/en-us/articles/25444343291031-File-Attachments-FAQ), read on 2026-12-23; 8 MB is the start here because a small file plays at once in a channel.
- "Share to another app" opens the share sheet for everything else (Facebook, X, Messages).
- Other formats, saved to `Exports`: an animated GIF of the whole video or of one scene (no sound; up to 30 seconds it is 480 pixels wide at 10 pictures a second, up to 1:30 it is 360 pixels wide at 5 pictures a second, because the system's GIF writer keeps every picture in memory), a PNG picture of the selected panel's open frame at full size, a subtitles file (`.srt`) with each panel's text at the time the panel shows, and a storyboard sheet: a PDF with every panel's picture, number, length and text, scene by scene. After any of these, "Share to another app" hands the file on; picking Notes there keeps a copy of the storyboard in Notes.
- A history of exports and posts for the project, with links to the posts.

## Sync

![Start screen, scrolled to the project list, with the sync line next to it and the Sync section in the settings](docs/screenshots/sync.png)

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
- Stamps, sounds, actions and characters in the library travel both ways, each with all its files. Removing one removes it from the folder and from the other iPad; panels that already use it keep their own copy.
- A character's name, voice and bubble can be changed after it is made. When an iPad and the folder hold different ones, the set that was changed later wins and the other side takes it over as a whole. A character that was never changed counts as earliest, and with the same time on both sides the folder's set stays. Unlike projects, this goes by the iPads' clocks. A character's pictures are never replaced by a sync.
- Versions up to 0.13.0 sync stamps and sounds only, and would write the folder's `library.json` and `removed.json` back without the actions and characters. So the first sync by 0.14.0 or later marks the folder as format 2 in `DrawStory sync.json`. From then on 0.13.0 and earlier refuse the folder with "The sync folder was made by a newer version of the app. Update the app on this device, then sync again." and change nothing in it or on their iPad. Update the app on every iPad that shares the folder. Checked by running 0.10.0's sync code against a marked folder.
- A project saved by a newer version of the app is left alone on both sides until this iPad's app is updated.
- A run that stops half way (no connection, the app closed) leaves every project readable on both sides: a project's `project.json` is written last, and a new project gets its name only when all of it has arrived.

Checked with the iPad simulator and a second device on the Mac running the same code against one folder in On My iPad. Actions and characters were checked the same way in the iPad Air 11-inch simulator: characters sent, an action and a changed character arriving in the library, and an action and a character removed in the app leaving the folder and the second device. Not checked: a folder in iCloud Drive (files that are not downloaded yet, iCloud's own conflict copies), Google Drive, a server, and two devices running at the same moment.

The folder holds plain files, the same ones as on the iPad:

```
DrawStory/DrawStory sync.json          marks the folder as a sync folder, with the format number (2) and the folder's id
DrawStory/Projects/<project id>/...    as on the iPad, plus manifest.json (sizes and SHA-256 of the files)
DrawStory/Library/...                  as on the iPad: library.json, stamps, sounds, actions, cast
DrawStory/removed.json                 what was removed, and when: projects, stamps, sounds, actions, characters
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
| `Core/` | Swift package `DrawStoryCore`: project files, scenes, timing, templates, voice effect, splitting a scene take, the shared library, frame history, the trash, video export with the sound mix, pan and zoom, cut-outs, text and bubbles, the tall and square cuts, the size limit and the export presets, noise clean-up, rooms and volume for a voice, the picture at any moment for the playhead, the dissolve, the colors picked for a project, the geometry of Select and the shapes, a voice's sounds and room settings, moving an export into a picked folder, still pictures, GIFs, subtitles, backup folders, sync with a folder, and the Discord, Bluesky and YouTube clients. No UI. Has the 288 tests. |
| `DrawStory/` | The SwiftUI app. |
| `project.yml` | XcodeGen spec. `DrawStory.xcodeproj` is generated from it. |
| `tools/make-icon.swift` | Draws the app icon and the Start screen mark. |
| `docs/screenshots/` | The pictures in this README. |
| `docs/store/` | Seven screenshots for the App Store page: iPad Pro 13-inch simulator, 2752 x 2064, PNG without an alpha channel. |
| `docs/PRIVACY.md`, `docs/SUPPORT.md` | The privacy page and the support page. |
| `docs/APP_STORE.md` | A draft of the text for the App Store page. |

## Where the app keeps files

On iPad: Files app, On My iPad, DrawStory. On the Mac build: `~/Documents/DrawStory`.

```
Projects/<project id>/project.json
Projects/<project id>/posts.json                  history of exports and posts
Projects/<project id>/panels/<frame id>.drawing   PencilKit data, for editing; a frame with layers holds them all here as JSON
Projects/<project id>/panels/<frame id>.png       the drawing as a 1920 x 1080 picture
Projects/<project id>/panels/<frame id>.photo.jpg the photo under the drawing, when the frame has one
Projects/<project id>/panels/<panel id>.m4a       the panel's voice take
Projects/<project id>/sounds/<sound id>.m4a       a panel's sound, or the music
Projects/<project id>/cutouts/<cut-out id>.png    a cut-out's picture
Projects/<project id>/cutouts/<cut-out id>.open.png  its second picture, when it talks
Projects/<project id>/backgrounds/<scene id>.drawing and .png  a scene's background
Projects/<project id>/reference.jpg               the reference picture, when the project has one
Projects/<project id>/history/<frame id>/         earlier versions of a frame's drawing, newest 10
Projects/<project id>/trash/<entry id>/           a deleted panel, frame or voice: entry.json and its files
Library/library.json                              names and sizes of the stamps, sounds, actions and characters, and each character's voice and bubble
Library/stamps/<stamp id>.drawing and .png        a stamp's strokes and its picture
Library/sounds/<sound id>.m4a
Library/actions/<action id>/<n>.png and .drawing  an action's frames from 0: each as a picture and as it was drawn
Library/cast/<character id>.png                   a character's picture; .open.png with the mouth open and .shut.png with the eyes shut, when it has them
Exports/<title> <date> <time>.mp4                 also .gif, .png and .srt
```

A panel's first frame has the panel's own id.

A project file written by an older version opens in 0.17.0. Once saved by 0.15.0 or later, the file is format 12. Versions 0.13.0 to 0.14.1 wrote format 11 and do not know a panel's slide. Version 0.12.0 wrote format 10 and does not know paint layers, actions, characters, speakers, words that jump out, timed moves or a voice's bass, treble and distance. Version 0.11.0 wrote format 9 and does not know a voice's sound or its room settings. Version 0.10.0 wrote format 8 and does not know the colors picked for a project. Version 0.9.0 wrote format 7 and does not know a voice's volume or a dissolve. Version 0.8.0 wrote format 6 and does not know a voice's room or its clean-up. Versions 0.6.0 and 0.7.0 wrote format 5 and do not know the bubble kinds, typefaces, loops, talking cut-outs, scene backgrounds or the saved tall cut. An older version treats a project of a later format as made by a newer version: sync leaves it alone on both sides and says so, and "Open a backup" refuses it. Update the app on every iPad that shares a sync folder before using these in a shared project.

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

The first press of Record voice asks for the microphone, Take photo asks for the camera, and "Text from the voice" asks for speech recognition. If that was declined, the app shows a link to its page in Settings where Microphone can be turned on.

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
5. Create the app's record: [App Store Connect, Apps](https://appstoreconnect.apple.com/apps), the plus button, New App, platform iOS, the bundle ID from step 3. Apple's steps: [Add a new app](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/). The name must be free on the App Store. "DrawStory", "PenStory" and "Draw Story" were already used on 2026-12-24, so the record is named "Draw Story Studio".
6. In Xcode choose the destination "Any iOS Device (arm64)", then Product, Archive, then Distribute App, App Store Connect. Apple's walkthrough: [Distributing your app for beta testing and releases](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases). Try that build on your own iPad through [TestFlight](https://developer.apple.com/testflight/) before sending it to review.
7. Fill in the store page: at least one screenshot from a 13-inch iPad ([Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications); seven are in `docs/store/`), a description (a draft is in [docs/APP_STORE.md](docs/APP_STORE.md)), a support address, a privacy policy address, the age rating, and the privacy answers ([Manage app privacy](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)). The app sends nothing to its maker; what a person posts goes straight from their iPad to the service they picked.
8. Submit for review. The rules are the [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/).

Open before a public release:

- YouTube posting asks each person for their own Google client ID, and a Google app in testing only works for the test users listed in the Google Cloud console. A store release needs one client ID built into the app and whatever review Google requires for the upload permission.
- A privacy page and a support page are in the repo: [docs/PRIVACY.md](docs/PRIVACY.md) and [docs/SUPPORT.md](docs/SUPPORT.md). Their GitHub addresses can go into App Store Connect as the privacy policy URL and the support URL. Read them before you use them: they are written from what the app does, and the contact they name is this repository's issue page.
- The app has only been run in the iPad simulator, never on a real iPad. The simulator has no camera, so the stop motion camera has only been seen there saying so; its live view, the photo's orientation and the camera permission are untried.
- The app's own iCloud storage (sync without picking a folder) needs the paid membership too: the iCloud capability is turned on per bundle ID ([Configuring iCloud services](https://developer.apple.com/documentation/xcode/configuring-icloud-services)). Sync with a folder in iCloud Drive works without it.

## License

MIT. See [LICENSE](LICENSE).
