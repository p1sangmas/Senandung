<h1 align="center">
  <img src="Pictures/icon.png" width="96" height="96" alt=""><br>
  Senandung
</h1>

<p align="center">
  <b>The words of the song you're playing, on your car's screen and your iPhone.</b><br>
  Synced lyrics for Apple Music. Free and open source, without an account.
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#set-up">Set up</a> ·
  <a href="#in-the-car">In the car</a> ·
  <a href="#help">Help</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#license">License</a>
</p>

<p align="center">
  <img src="Pictures/hero.png" width="838" alt="A CarPlay screen and an iPhone show the same line of the folk song Rasa Sayang in large letters, with the next line below it">
</p>

*Senandung* is Malay for humming a tune to yourself. This app gives you the words. They follow the music by themselves, also when the iPhone is locked and when the next song starts.

> [!NOTE]
> There is no download. You build the app in Xcode and install it on your own iPhone. A [free Apple ID](#what-you-need) is enough.

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="Pictures/lock-screen.png" width="100%" alt="The Lock Screen card with the current line, the next line and the buttons Earlier and Later"><br>
      <b>Lock Screen</b><br>
      A card in the color of the album cover. If the words come early or late, correct them right there.
    </td>
    <td width="50%" valign="top">
      <img src="Pictures/dynamic-island.png" width="100%" alt="The Dynamic Island, opened, with the current and the next line"><br>
      <b>Dynamic Island</b><br>
      Hold it to read along in any app. While the music is paused, you can stop the lyrics from there.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <img src="Pictures/widget.png" width="100%" alt="The widget on the Home Screen, in the color of the album cover"><br>
      <b>Widget</b><br>
      For CarPlay, the Home Screen, StandBy and the Lock Screen. You choose the text size and the background.
    </td>
    <td valign="top">
      <img src="Pictures/sideways.png" width="100%" alt="The iPhone on its side, with one line in very large letters"><br>
      <b>Very large words</b><br>
      Turn the iPhone on its side. Upright, you see the whole song: tap a line to play from there.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <img src="Pictures/everybody-sings.png" width="100%" alt="A line marked for singer 2, and the next one for everybody"><br>
      <b>Everybody Sings</b><br>
      Karaoke for the whole car. Every line shows whose turn it is: singer 1, singer 2, or everybody.
    </td>
    <td valign="top">
      <img src="Pictures/finish-the-line.gif" width="100%" alt="A line without its last word, which then appears"><br>
      <b>Finish the Line</b><br>
      Now and then the last word is missing. Shout it before it appears.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <img src="Pictures/last-trip.png" width="100%" alt="The recap of a drive: 12 songs, 38 minutes of music, and the song played most"><br>
      <b>Last Trip</b><br>
      What you played on the drive, for how long, and the song you played most. Share it as a picture, or look back at earlier trips.
    </td>
    <td valign="top">
      <img src="Pictures/pronunciation.png" width="100%" alt="A line of the Korean folk song Arirang, with its pronunciation in Latin letters below it"><br>
      <b>Pronunciation and translation</b><br>
      Korean, Japanese and Chinese in Latin letters, and a translation under each line.
    </td>
  </tr>
</table>

It also saves the lyrics of a playlist for roads without signal, lets you add your own lyrics to a song, and can start by itself when CarPlay connects.

## Set up

### What you need

- An iPhone with iOS 26 or later, and Apple Music.
- A Mac with Xcode 26 or later.
- An Apple ID. With a free one, you install the app again every 7 days. A paid developer account gives a year.

### Install it

1. Download the project (**Code** > **Download ZIP**) or clone it.
2. Open `Config/Project.xcconfig` and change `BUNDLE_PREFIX` from `com.example` to something of yours, such as `com.yourname`.
3. Open `Senandung.xcodeproj`. Under **Signing & Capabilities**, choose your team for **both** targets, Senandung and SenandungWidget. If an App Groups error shows, press the refresh arrow beside the group.
4. On the iPhone, turn on **Settings** > **Privacy & Security** > **Developer Mode**. Connect it to the Mac and press **Run** in Xcode.
5. Play a song in Apple Music, open Senandung and tap **Start Lyrics**. Allow Media & Apple Music and location.

Lock the iPhone to check it: the card should keep moving, also when the song changes.

## In the car

The **Live Activity** appears on the CarPlay Dashboard by itself while lyrics are on. Two more things make it better:

- **Add the widget.** On the iPhone, open **Settings** > **General** > **CarPlay** > your car > **Widgets** and add Live Lyrics. Widgets are left of the Dashboard, or right of it in right-hand-drive cars.
- **Let it start by itself.** In Shortcuts, make an automation **When CarPlay connects**, set it to **Run Immediately**, and choose the action **Start Live Lyrics**. Then set **Settings** > **Apps** > **Senandung** > **Location** to **Always**.

> [!IMPORTANT]
> Lyrics distract. In a moving car they are for passengers.

<details>
<summary><b>Try CarPlay without a car</b></summary>
<br>

Connect the iPhone by cable (over Wi-Fi the option is grayed out) and run the app from Xcode. Then open **Xcode** > **Open Developer Tool** > **Device Hub**, select the iPhone and choose **Device** > **CarPlay Simulator**.

</details>

## Help

<details>
<summary><b>Something is off</b></summary>
<br>

| What you see | What to do |
|---|---|
| Lyrics come early or late | Tap **Earlier** or **Later** on the Lock Screen card, for one song. Or **…** > **Adjust Timing**, for one song or for everything on that output. CarPlay, Bluetooth, AirPlay, wired and the speaker each keep their own value. The starting values are guesses. |
| The words are wrong | **…** > **Wrong Lyrics?** shows the other versions that LRCLIB has, or turns lyrics off for that song. |
| "No synced lyrics found" | LRCLIB doesn't have the song. Add your own with **…** > **Wrong Lyrics?**, or add it for everybody at [lrclib.net](https://lrclib.net). |
| "Can't reach the lyrics service" | The app tries again by itself while the song plays. |
| Lyrics stop when the iPhone locks | **Settings** in the app > **Status** says what is off and how to fix it. If everything is on, turn off **Notice Pauses When Locked**. If you started them without opening the app, set its location to **Always**. |
| Lyrics run on while the music is paused and the iPhone is locked | Turn **Notice Pauses When Locked** on. |
| The widget is behind, but the Live Activity is right | Open the app: that refreshes the widget. iOS limits reloads while the app is in the background. The app gets around that in a way that Apple doesn't document, so a new iOS version may bring this back. |
| The card doesn't appear in the car | Open the app once. |
| The buttons on the widget or card do nothing | iOS turns them off while the iPhone is locked. Unlock it, for example by looking at it. In the car, the widget's button needs a touchscreen. |
| The words don't turn with the iPhone | Turn off Portrait Orientation Lock in Control Center. |
| "Lyrics stopped" on the card | iOS closed the app, or 8 hours passed (the limit for a Live Activity). Open the app. |

</details>

<details>
<summary><b>Getting more out of it</b></summary>
<br>

- **Start without opening the app:** tap **Start Lyrics** on the widget, or add the **Start Live Lyrics** button to Control Center, the Lock Screen or the Action button.
- **Stop without opening it:** pause the music, hold the Dynamic Island and tap **Stop Lyrics**. The action **Stop Live Lyrics** in Shortcuts does the same.
- **No signal on the road:** **Settings** in the app > **Save Lyrics for a Playlist** gets all its lyrics beforehand. LRCLIB asks apps to go slowly, so a long playlist takes a few minutes.
- **A song without lyrics:** **…** > **Wrong Lyrics?** > **Add Your Own Lyrics**. Paste the words and tap once for each line while the song plays.
- **Translation and pronunciation:** **Settings** in the app > **Under Each Line**. The card and the widget have room for one of them, or for the next line.
- **Everybody Sings:** the app finds the chorus by itself, from lines that come back word for word. A song without one just alternates.
- **Finish the Line:** the moment is an estimate, because the lyrics have no timing for single words. Fast songs have few lines that are long enough.
- **Last Trip:** songs count after 30 seconds with CarPlay, and only while lyrics are on. **All Trips** has the earlier ones. Swipe to delete one, or tap **Select** to delete several. Nothing about where you were is kept.
- **Widget options:** hold the widget and choose **Edit Widget**. In CarPlay and StandBy iOS takes the background away, and on the Lock Screen it shows the widget in one color.

</details>

## How it works

Apple gives other apps no access to its lyrics. So Senandung asks Apple Music which song plays and where it is, gets the lyrics from [LRCLIB](https://lrclib.net), and works out by itself when the next line is due.

<details>
<summary><b>Where to look in the code</b></summary>
<br>

| File | What it does |
|---|---|
| `App/LyricsEngine.swift` | Asks Apple Music for the song and the position: when the next line is due, and once or twice a second in between. |
| `Shared/PlaybackClock.swift` | Works out the true position. On a locked iPhone, Apple Music's position can freeze and wrongly say "paused", so the clock runs on by itself until a new reading comes. |
| `App/LRCLIB.swift` | Finds the lyrics, one request at a time, and keeps them for offline use together with the ones you add yourself. |
| `App/LiveActivityManager.swift` | Updates the card for each line, with a limit, because iOS slows down cards that update too often. |
| `Shared/LyricsSnapshot.swift` | Turns the whole song into a widget timeline ahead of time, so the widget changes line without the app. |
| `Shared/Singers.swift`, `Shared/Blanks.swift` | Work out who sings each line, and which words are left out. |
| `App/Trip.swift` | Counts the songs of a drive, and keeps the trips. A stop of less than 30 minutes belongs to the same trip. |
| `App/BackgroundKeepAlive.swift` | Keeps the app running when the iPhone is locked. |
| `Tests/main.swift` | Checks the logic on a Mac, without an iPhone. The command is at the top of the file. |

</details>

### Limits

- **App Store:** the app keeps itself awake with a silent sound and coarse location updates. Apple's review rules allow those only for their real purpose, so expect App Review to refuse it.
- **Battery:** it uses more while lyrics are on. It stops by itself after 30 minutes without music, except while CarPlay is connected.
- **Tested** with Xcode 27.3 on an iPhone with iOS 27, in CarPlay Simulator and in a real car. Not tested on iOS 26.

## Privacy

- To find lyrics, the app sends the title, artist, album and length of a song to LRCLIB, which also sees your internet address, as every website does. The app sends nothing else, and there is no account and no tracking.
- Your location only keeps the app awake. It is never read or stored.
- Saved lyrics, your own lyrics and settings stay on your iPhone.
- Your trips stay on your iPhone too, until you delete them or the app: when each one began, which songs you played, and for how long. Not where you were.

## License

The code is under the [MIT license](LICENSE): use it, change it and share it, but keep the notice.

The license is for the code only. The lyrics that the app shows come from LRCLIB and usually belong to somebody else, so if you publish an app with them, getting permission is up to you.

Senandung is a hobby project. Apple and LRCLIB have nothing to do with it.

## Credits

- [LRCLIB](https://lrclib.net) for the lyrics.
- [Carplay_lyrics](https://github.com/shanhq96/Carplay_lyrics) for how Apple Music behaves on a locked iPhone, and for the pairing of silent sound with location (MIT, see [`THIRD_PARTY.txt`](THIRD_PARTY.txt)).
- The pictures show the folk songs "Rasa Sayang" and "Arirang".
