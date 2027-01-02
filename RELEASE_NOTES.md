# Release notes

A push to `main` with a new version in `pubspec.yaml` publishes the section of that version as a GitHub release. The app offers that release to everyone who has an older one.

## 2.54.0

- **The anime calendar has a new look.** The week is one picture from side to side, and the day you point at opens up with its titles. The month shows a picture on every day, and "All anime" opens with the best known title of each day. On a phone, tap a day to open it.
- The calendar uses wide scenes from your server or from the requests site. Anime without one shows its cover with its own colors around it.
- **Dragging the film's bar moves the film right away again.** The full-screen strip of scenes is gone, because it needed pictures that take space on the server.

## 2.53.2

- **Downloads no longer get stuck.** When the connection is lost, the app keeps trying until it is back, even when Windows wrongly says that there is no internet, as it can with a VPN.
- The row of a download says "Connection lost, trying again" instead of showing its last speed.
- On a computer, a download that lost its connection goes on where it stopped, and it is finished before the next one starts.

## 2.53.1

- **Less blur.** Only the episode list on the page of a series is blurred now. Continue Watching, Next Up, search and everything else show their pictures and descriptions again.
- The first episode of every season is always clear.
- **Turn off blur** is a button right beside the list of episodes. On a TV, hold OK on an episode. It is also in Settings, Appearance, "Hide Spoilers for Unwatched Episodes".

## 2.53.0

- **Anime calendar.** The day and hour each episode first airs in Japan, for the anime on your watchlist, by week or by month, with a switch to your own time. "All anime" shows everything that airs, and Follow puts one on your list. It is the Calendar tab on a computer, and a button on the Watchlist page on a phone.
- **Every title has its own look.** The page of a film, series or anime takes its colours, its lettering and its mood from the title: stars, rain, embers, fog. The switch is in Settings, Appearance, "Each title in its own colors".
- **Intros you always skip skip themselves.** Skip the intro of a series twice in a row and the app does it from then on, on all your devices. "Watch it" takes you back. A new opening still plays the first time, and in Watch Together nothing is skipped by itself. The switch is in Settings, Video Playback, "Skip Intros You Always Skip".
- **Dub or sub, remembered.** Pick Japanese with Portuguese subtitles in one anime, and the next anime starts that way, while your movies stay in English. The app tells you when it learns something, and "Only this one" keeps it to that title. See and change it in Settings, Dub or sub.
- **Fly through the film.** Drag along the bar and the whole screen becomes a strip of scenes. Drag fast to go far, slowly or further up for the exact scene, and let go to watch from there. It needs the small pictures over the bar, so it is not there for titles whose pictures the server has not made yet.
- **Living screensaver.** Leave the app alone for three minutes and it drifts through scenes from your library, with the time. Move the mouse and you are back where you were. It never comes over something that plays. In Settings, Appearance: how long it waits, off, or "Start it now".
- **Subtitles in step with the voices.** Subtitles too early or too late? In the subtitles menu, press "Line up with the voices". The app listens to the film and moves the lines under what is said, usually in about two seconds. When it is not sure, it moves nothing and says so.
- **Did you fall asleep?** When nobody touches anything for a few episodes at night, it pauses, and when you are back it shows you the last scenes, so that you can go on from the one you remember. The episodes that ran on by themselves go back to unwatched. The switch is in Settings, Video Playback, "Notice when I fall asleep".
- **One more or sleep?** Late at night, the next episode card tells you what time you would finish.
- **Subtitles in your style.** Twelve styles, such as Cinema, Anime, Neon and Typewriter, tried on the film while it plays. Open the subtitles menu and press "Subtitle style", or find them in Settings, Video Playback, Subtitle Styling.
- **Smart downloads**, on phones and tablets. The next episodes of what you are watching are ready without internet, and the ones you have seen make room for new ones. It is off until you turn it on, on top of Downloads. What you download yourself is never deleted.

## 2.52.0

Small fixes all over the app.

- Search knows "drama", "thriller" and "romance" now, and lengths in words, such as "under two hours".
- On a computer you can press Enter in a search box and simply go on typing.
- On a friend's page, Escape and the TV remote no longer stop working when somebody starts or stops watching.
- On a new device, the message about your public profile no longer covers the "Carry on" button.
- Series have their watchlist button on phones too, next to the others. Shuffle is in the ⋮ menu there.
- "1 hours watched" is "1 hour watched", and the same goes for one film and one episode.

## 2.51.0

- **No more spoilers.** Pictures and descriptions of episodes you have not watched are blurred. Point at one and it comes into focus. On a phone, tap the description or hold the episode; on a TV, hold OK. The switch is in Settings, Appearance.
- **Carry on from another device.** Stop a movie or an episode on one device, and the others offer to go on from that same second. Still playing on the TV or the PC? Open the app on your phone, press "Carry on", and it goes on in your hand. "Bring it back" does the reverse. Both devices need this version. The switch is in Settings, Playback.
- **New search.** Before you type it shows what is popular right now, what you searched for last, and ideas such as "Comedies from the 90s". Results are there from the first letter, and typos are forgiven.
- Search for what you feel like watching: "funny movies under 100 minutes", "movies like Inception", "comedies with Tom Hanks". It works in English and in Portuguese. Actors, directors and names in another language are found too, and what the server does not have can be requested right there.
- **Missing seasons**, on the Requests page. It shows which seasons the series on the server lack, and "Request everything" asks for all of them at once. You can undo it for 8 seconds, or stop it halfway.
- "Request everything" is for accounts whose requests go through without approval. Everyone else asks for one series at a time. Specials and seasons that are not out yet do not count, and a season with only some of its episodes cannot be requested.
- **Moving banner.** Put a looping scene from a film, series or anime at the top of your profile: open My profile, press "Add a moving banner", and pick the title and the moment.
- **Glow around the film.** The black bars softly take the colours of the scene, also on old square films and on a phone held upright. It is on, except on TVs. The switch is in the player menu, Picture, "Glow around the picture".
- Zoom in the player's menu goes past 110% again.
- For whoever runs the server: press "Update" on Friends once. It updates the small Jellyfin add-on, which cuts the scenes for the banners, and Jellyfin restarts. Until then nobody sees the button for a banner.

## 2.50.0

- The app has its own opening, with a sound made for it. A snake of light rattles across the dark and climbs into the logo, lightning strikes, and you go through the bolt into the app.
- It takes about three and a half seconds, and the app loads underneath meanwhile. In a hurry? A click, a tap or any of the main keys skips it.
- Settings, General, Startup: choose with sound, without sound or off, or watch it again.
- On a phone the opening stays quiet when the phone is on silent or vibrate, and when music is playing. The sound is for Windows and Android.

## 2.49.1

- The owner of the server has a gold tag beside their name: on their profile, on Friends, in "Watching now" and in the card behind their picture. Nobody else can give it to themselves.
- A yes in the "Yes or no?" pile now requests the whole series, every season, not only the first.
- For whoever runs the server: press "Update" on Friends once more. It updates the small Jellyfin add-on, and Jellyfin restarts.

## 2.49.0

- Profiles are new. What someone watched last stands in a ring of posters you can spin, in the light of the pictures, with figures that roll into place below.
- For each series there is a track with every episode: where they are, and where you are.
- See how alike your tastes are, what you both watched and what they saw that you did not. Then the hours of the day they watch at, their genres as balls you can throw about, and every day of the last year.
- "Make it yours" on your own page: a line about you, a colour, and up to four titles you pick. Any title can be taken off your page, and put back.
- Opened a title by mistake? It no longer counts. A title is on your page after 5 minutes of watching, or a tenth of something shorter. The same goes for hours and your year in review.
- "Choose a photo" has far more to choose from: 80 famous faces from films and series, characters from anime, 105 drawings, and scenes from the films and series on your server.
- For whoever runs the server: open Friends and press "Update" once. It updates the small Jellyfin add-on, and Jellyfin restarts.

## 2.48.0

- "How much time do you have?" on Home has a new look. In place of the grey boxes there is one evening, from now on, with pictures of titles from your server standing where each of them ends.
- Point at a picture and it lights up, with its name and the time it ends. A click opens the page you know, with that title already on it. On a phone, slide along the line and let go.
- The "Yes or no?" pile on the Requests page lets you choose: everything, or only movies, TV shows or anime, and one or more genres of those. The app remembers it.
- With genres chosen, a card marked "Something different" comes along now and then.
- New page Friends, in the card behind your profile picture: every account on the server, what each one is watching and how far in. "Watching now" is on Home too.
- Everyone has a profile page with badges, hours, series and the episode they are at, favourites and the last 12 months.
- Your profile is visible to everyone on the server. Turn it off on Friends or in Settings, General, and others only see your name and picture.
- For whoever runs the server: open Friends and press "Turn on" once. It installs a small Jellyfin add-on, and Jellyfin restarts.
- Badges: 18 pins for silly things, such as a season in a day or horror after midnight. What you already watched counts. The latest are on your profile card; pick one up and spin it.

## 2.47.1

- The "Yes or no?" pile on the Requests page no longer runs out. It goes on through tens of thousands of movies, series and anime, first the popular, well rated and new ones, then every genre.
- No repeats: the app remembers every yes and no, and goes on where you stopped. Some titles from before this version may show up one last time.
- When the connection is lost, the pile says so and offers to try again.

## 2.47.0

- New on Home, on phones and tablets: "Swipe and discover". Every swipe plays a piece of another title from the server, silent until you turn the sound on, with Play, watchlist and details below the picture.
- The pieces play on Wi-Fi. On mobile data you see pictures, until you allow more there or in Settings, Appearance. This is for Android; an iPhone shows the pictures.
- A series now says on its page when you finish it, how many episodes and roughly how many hours are left, and by when each season is over. The date follows the pace you watch at.
- Want to go faster or slower? "Set a pace": so many episodes a day, on the days that suit you, and the date moves along. Each profile has its own, on every device. You can turn this off in Settings, Appearance.
- Move the mouse along the film's bar and see the scene at that place, larger and without holding up the film. For servers that make these pictures (Trickplay in Jellyfin).
- When you jump to a part of the film that is not loaded yet, a loading sign shows until it is there. The picture used to just stand still.
- On Windows, updating no longer shows the installer: the app closes and comes back by itself.

## 2.46.1

- The pause screen is simpler. The outline around the picture and the small pictures of the last scenes are gone, and the film keeps its full size.
- What is left and when it ends now stands at the end of the title's line, right above the bar. It is in the same place for every shape of film.
- The app no longer takes pictures of what you are watching, and it deletes the ones it kept.

## 2.46.0

- A new pause screen. The film's picture stays where it is, with the last scenes below it: choose one to go back to it. The next pause then offers the way back to where you were.
- In the corner: how much is left and when it ends. Click "Hour to stop" and drag the moon to the hour you want to stop, and it tells how many more episodes fit in before that, or whether the film ends in time.
- The cast is now behind a small button.
- Playing on is smooth: everything leaves at once, and the film moves from the first moment.
- The scenes are small pictures the app takes of what you are watching. It downloads nothing for them, and "Clear image cache" in the settings removes them. You can turn the pause screen off in Settings, Playback.

## 2.45.0

- New on Home: "How much time do you have?" Pick a length and what you feel like, a laugh or a scare for instance, and the app shows something that ends on time. A film you are halfway through counts with what is left of it, and when time is short it offers episodes too.
- When a movie ends, a page shows what to watch next: the next part of the story, films like it, by the same director, or from your watchlist. It also opens when you leave during the credits.
- Pause a film and the picture steps aside for the cast. Choose someone to see what else of theirs is on the server, and save it to your watchlist without leaving the film. Pausing is as quick as before. You can turn this off in Settings, Playback.
- New menus inside the player: settings in three tabs, audio and subtitles side by side with subtitle size and timing, bigger pictures for chapters and queue.
- Clicking along the bar is much faster on a slow server: the spot under your mouse is already loading before you click, and movies and episodes start sooner too. For the app on computers.

## 2.44.0

- Going forward or back in a film is about twice as fast, and more on big jumps and 4K. The app now looks up where a film can start at once and lands there, so a skip can end up to 5 seconds away from the exact spot.
- Continuing a film shows its picture sooner. It can start a few seconds before the place where you left it.
- The arrow keys skip as soon as you press them.
- The pause, back and forward buttons react when you press the mouse button, not when you let go.
- Windows computers with 8 GB of memory or more keep more of the film ready, so more skips need no download.

## 2.43.0

- The language moved into the card behind your profile picture. English and Português stand side by side there, each under its own flag that waves when you point at it or choose it.
- The card stays open while the page ripples into the other language around it.
- The button in the top left corner is gone, which leaves more room for the names in the top bar.
- The sign-in page has the same two flags below its form.
- New on the Requests page: a pile of cards to go through. Drag one to the right to request it, to the left to skip it.
- Fixed: on Windows, the first title you opened that isn't on the server showed an empty black area instead of its trailer.
- The picture of a title stays until its trailer really shows something, and a trailer that stays black makes way for the next one.
- Fixed: on Windows a white bar could stay at the bottom of the app after leaving full screen, until you resized the window.

## 2.42.1

- Fixed: on Windows the app could close by itself while the page rippled into the other language.

## 2.42.0

- The button for the language shows the flags of the United Kingdom and Portugal. Point at it and the flag you would switch to flutters.
- Switching the language has a new animation: the page ripples once like a flag in the wind, and the words change in its folds.
- The top bar no longer turns into a black strip with a line under it when you scroll. The buttons now gather in a floating island of dark glass, the films and posters pass behind it, and they fade out softly before the top of the window. Back at the top of the page the island dissolves again.
- Watchlist, Requests, Search and Settings pass behind the bar too. They used to be cut off right below it.
- Coming back to Movies, Shows or Anime where you had left it halfway, the bar no longer lies see-through over the posters.
- The menu behind your profile picture is all new. Press the picture and it grows into a card with your name, the other profiles, your year in review and the settings.
- Pick someone else there and their picture flies up to the main place while the app changes over to them.
- Logging out asks on the card itself, and your own profile can be edited straight from it.
- The same card opens on computers, phones and televisions.

## 2.41.0

- The app is black now, with only a touch of blue: on the progress of a film, on stars and switches, and as a thin rim around what is selected. Main buttons are white, on every page, on computers and phones.
- The default theme is called Cobra Black. The other themes keep their colours, and any of them can still be chosen in Settings, Appearance.
- The top 10 on the Requests page has a new look: ten posters side by side, and the one you point at opens up.
- More titles show a clip on their page: when a film is too big for your connection, the server sends a smaller version, and a broken trailer file no longer keeps the film from playing.
- Trailers of titles that are not on the server yet are also looked for in English, so more of them have one.
- The thin line under the big picture is gone.

## 2.40.0

- A button in the top left corner switches the app between English and Portuguese, on the sign-in page, on "Who's watching?" and in the app. On phones it stands on Home.
- The new language spreads over the page from the button, and going back to English draws it in again. You stay where you are: same page, same place in it.
- Choosing a language in Settings, General does the same.
- In Portuguese, the names of common libraries and genres are in Portuguese too, such as Filmes, Séries and Comédia, whatever language the server uses.

## 2.39.0

- Discord can show what you are watching: the title with its poster, how far in you are and when it ends. Paused, it says where you stopped. For the app on computers.
- The app asks once whether you want that. The switch is in Settings, Services.
- In a Watch Together room your Discord status has a button that brings friends straight into the room, on a computer or an Android phone. Lock the room and the button goes away.
- New episode alerts: the app tells you when a series or anime on your watchlist gets a new episode on the server, and when one you were waiting for arrives there.
- The Watchlist button shows how many series have something new, and the page opens with a row of the new episodes, one press away from playing.
- When the app is not in front, Windows shows a notification. Phones also look while the app is closed, about once an hour. Pressing a notification opens the series.
- Settings, General has a switch to turn the alerts off.
- Open a film, series or anime from the library on a computer and a piece of the title itself plays in the picture, straight from the server. It starts much sooner than a YouTube trailer, works for titles that have none, and simply goes on when you come from a poster that was already playing it. After a minute the picture comes back. The trailer is still there, behind its button.
- Titles that are only in Requests still play their trailer. It starts sooner, and the pause button YouTube puts in the middle stays out of sight.
- The stop button is gone. While something plays, only its sound button stands next to the others.
- No more blue bar on top: the picture on Movies, Shows and Anime runs up behind the menu as it does on Home, and on the page of a title it fills the window to the top edge, also for films with black bars.
- The Requests page has come to life: popular titles you can ask for take turns on a large picture, followed by the top 10, genres to look through, what is popular, and what is coming soon with its date.
- Surprise me picks a title for you when you have nothing in mind.
- See at a glance how far each of your requests is, from asked for to on the server, and how much of it has been downloaded where the server can tell. What has arrived starts playing right from there.
- Films, series and anime can be ordered by popular, best rated and newest, films and series also by genre.
- In a narrower window the top bar keeps every page: what does not fit is in a "…" menu.
- Escape goes back on every page.
- Subtitles move up while the player's buttons show, so they are no longer covered.
- When the server can't be reached, the app says so and offers to reconnect, instead of showing an empty Downloads page.
- A space typed after the user name no longer makes the password fail.
- Year in review is only offered once something was watched.
- Settings no longer offer adding other servers, or crash reports that went nowhere.

## 2.37.0

- Open a film, series or anime and its trailer plays in the big picture, on its page in the library and in Requests alike. Titles without a trailer keep their picture.
- It starts without sound. The sound and stop buttons stand next to the others, and the app remembers whether you want sound.
- Settings, Appearance has a switch for people who would rather start trailers themselves.

## 2.36.0

- Rest the mouse on a film, series or anime and it widens right where it stands: the titles beside it slide away and a piece of it plays, instead of a card popping up over the page.
- Move on to the next title and it takes over in one movement. A title the window cuts off slides into view as it opens.
- The sound, info and play buttons stand under the picture, never on it.

## 2.35.0

- Importing a Notepad file finds far more names, and long lists no longer stop after the first few. About 200 names take under half a minute.
- It understands typos ("atack on titan"), short names ("aot", "dbz"), names without spaces ("chainsawman"), and seasons, scores or remarks behind a name.
- Names of which only a part fits are shown with what they were taken for, so you can check them before adding.

## 2.34.1

- The page of a title from Requests shows its picture much larger, whole where the window has room, with faces in view.

## 2.34.0

- A Requests tab: find any film, series or anime, see what is popular right now, and ask for it with one press.
- My requests shows how each one is going, from waiting for approval to being on the server. One that is still waiting can be cancelled.
- Anime found through the search now counts as anime on the watchlist.

## 2.33.0

- Watch Together fits every size: the screen and the room's options side by side in any window, a layout of its own for phones, and the whole width used on a full screen.
- The picture stays free: buttons and the remote stand under it, with pause in the middle.
- The room takes on the colours of the film, the vote is one board that shows how many have voted, and the room code is always at the top on phones.

## 2.31.1

- Minimize, maximize and close hold still under the mouse while a film plays, and the first click counts.

## 2.31.0

- Import a watchlist from a Notepad file: write one name on each line, choose the file under Import, and the app finds each anime, series or film. Names it does not know are listed, so nothing goes missing quietly.

## 2.30.0

- A watchlist for every profile: films, series and anime you want to watch, on the server or not. It follows you to all your devices.
- Titles that are not on the server have a Request button, on the watchlist, under Add titles and in the search.
- Bring your list from MyAnimeList or AniList with just your name there, or from a file exported by MyAnimeList, IMDb, Letterboxd or Trakt.

## 2.29.0

- Your year in review: hours watched, your biggest month, top films and series, and favourite genres, for every profile. Open it from Home, or later from the profile menu.
- It counts what you watched before you had the app. A menu shows earlier years, or everything so far.
- Watch Together can now vote on what to watch. The host opens the vote, everyone suggests up to three titles and votes for as many as they like, and the winner is ready to start. Friends need this version to see the vote.

## 2.28.2

- The page scrolls with the mouse on a title. An open preview makes way at once, and none opens until the mouse moves again.
- Movies, Shows and Anime are one page each, without the row of buttons on top.
- Android phones get new versions together with Windows.

## 2.28.1

- The bar on the small pictures under the featured title now glides instead of moving in steps, on Home, Movies and Shows.

## 2.28.0

- Pause reacts to the first click, also when the mouse moves a little while clicking.
- A cleaner player: title at the top, one row of buttons at the bottom, and the picture left free in between.
- Resting the mouse on a title starts its preview about twice as fast, and it moves in more smoothly.
- Watch Together is now a small cinema: pick the film before anyone arrives, let the app surprise you, see who is in which seat, and type a six-symbol code to join.
- Everyone who may control the room can pause, skip and change the speed from the room page, without opening the player.
- Play on a series starts the episode you are at.

## 2.27.0

- The app now checks for a new version when it opens, asks before it updates, and links to these notes.
- Movies and Shows open with a title that people around the world are looking up right now, followed by rows for comedy, drama, action and more.
- Pictures keep faces in the frame, and long titles no longer push buttons under the pictures.
- A new full-page PIN screen. Setting a PIN now needs an email attached to the account.
