<div align="center">

<img src="Support/AppIcon.png" width="160" alt="Cadence app icon: a panicking calendar page with googly eyes shouting LATE!">

# Cadence

**Your calendar, gently panicking on your behalf.**

A tiny, native macOS menu-bar app that watches every calendar you have, counts down to your next meeting,<br>
finds the join link wherever it's hiding, and — 30 seconds before you're due — takes over the whole screen so you're never late again.

<p>
<img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-000000?style=flat-square&logo=apple&logoColor=white">
<img alt="Swift" src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white">
<img alt="SwiftUI" src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF?style=flat-square">
<img alt="Dependencies" src="https://img.shields.io/badge/dependencies-0-34C759?style=flat-square">
<a href="https://github.com/lilmuckers/calendar-cadence/releases"><img alt="Latest release" src="https://img.shields.io/github/v/release/lilmuckers/calendar-cadence?include_prereleases&sort=semver&display_name=tag&style=flat-square&label=release"></a>
<a href="https://github.com/lilmuckers/calendar-cadence/actions/workflows/ci.yml?query=branch%3Amain"><img alt="Tests on main" src="https://img.shields.io/github/actions/workflow/status/lilmuckers/calendar-cadence/ci.yml?branch=main&style=flat-square&label=tests"></a>
</p>

<img src="docs/screenshots/menubar.png" width="560" alt="Menu bar showing Cadence: 8m · Design Review">

<br><br>

<a href="https://github.com/lilmuckers/calendar-cadence/releases/latest/download/Cadence.dmg"><img height="48" alt="Download Cadence for macOS" src="https://img.shields.io/badge/Download_for_macOS-0A84FF?style=for-the-badge&logo=apple&logoColor=white"></a>

<a href="https://github.com/lilmuckers/calendar-cadence/releases/latest"><img alt="Latest version" src="https://img.shields.io/github/v/release/lilmuckers/calendar-cadence?style=flat-square&label=latest&color=34C759"></a>
<br>
<sub>Free and open source · macOS 14 Sonoma or later · Apple silicon and Intel · about 10 MB · signed and notarized by Apple</sub>
<br>
<sub><a href="#-install">How to install</a> · <a href="https://github.com/lilmuckers/calendar-cadence/releases/latest">Release notes, ZIP and checksums</a> · <a href="https://github.com/lilmuckers/calendar-cadence/releases">All versions</a></sub>

</div>

<br>

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/screenshots/menu.jpg" alt="Today's agenda dropdown with colour-coded meetings and Join buttons">
</td>
<td width="50%" valign="top">

### 📅 Today, at a glance
Click the menu bar for a colour-coded agenda: times, calendar, meeting service or location, attendee count, a live **NOW** badge with progress, and a one-click **Join** on everything joinable. Past meetings fade; clashes get a ⚠️.

Expand an in-person meeting for a **map**, **live travel time** and a "leave in 12m" hint.

### ⏱️ A countdown that floats
<img src="docs/screenshots/panel.jpg" width="100%" alt="Floating countdown panel: Up next, Design Review in 7:19">

A glass pill that sits above everything, on every Space. Drag it anywhere — it snaps to edges.

<p><img src="docs/screenshots/panel-compact.jpg" width="62%" alt="Compact panel: Design Review at 11:00, 7:19, Join"> <img src="docs/screenshots/panel-mini.jpg" width="31%" alt="Mini panel: 7:19 and a Join button"></p>

Pick **Standard**, **Compact** or an ultra-small **Mini**, and let it **grow** as the meeting gets close (one size up at 15 minutes, full size at 5). Show it only when something starts within *N* minutes, and right-click any event to keep it — or every occurrence of it — off the panel.

</td>
</tr>
</table>

## 🚨 The full-screen nudge

<img src="docs/screenshots/takeover.jpg" alt="Full-screen alert: Starting in 0:23, Design Review, Join Google Meet">

30 seconds before a meeting (configurable), Cadence covers every display with a countdown and a big **Join** button.
<kbd>Return</kbd> joins · <kbd>Esc</kbd> dismisses · **Snooze** nags you again a minute later.

### Running late? It tells them.

Once the meeting has started, the alert offers to send a message **as you**:
- **Send via:** its best guess at where to send, with every other option listed and checked in the background (✓ ready, ⚠ won't work and why, 🔒 needs permission).
  - Teams meetings go to the meeting chat.
  - Google Meet goes to Google Chat: a group chat for small same-org meetings, otherwise the organiser.
  - Slack huddles go to their channel.
  - Anything else follows your **domain rules** (e.g. *@client.com → Slack*), then email.

  It sends from the account the meeting is for: the one matching its browser profile, then the one its calendar belongs to.
- **Message:** a suggestion based on the meeting before. It might be *"Just wrapping up my previous meeting — there in 2 mins!"*, *"Grabbing a quick breather between back-to-backs"*, or *"Running a few minutes late, sorry!"*. You can also pick one of your saved messages or write your own.
- **2 / 5 / 10 mins:** after sending, the alert backs off until then, and only gets cross again if you miss that too.

Set it up in *Settings → Accounts → Allow running-late messages* and *Settings → Messages*.
Right-click a meeting → **Send Running Late** sends one straight away.

### …but not while you're presenting

Cadence checks what you're doing before it shouts:

| You are… | What happens (default) |
|---|---|
| Just working | Full-screen alert on all displays |
| Presenting a Keynote/PowerPoint slideshow, or sharing your screen in Zoom/Teams | Displays being shown are **never** covered — a small banner appears on another display instead |
| On a call (an app is using your microphone) | Small banner, no focus stealing |
| Presenting on every display | Falls back to a macOS notification (which macOS hides from your audience) |

<img src="docs/screenshots/banner.jpg" width="460" alt="Compact banner: Design Review, starts in 0:23, Join">

Each situation is configurable (full-screen / banner / notification / nothing), and **Settings → Alerts** shows a live "Right now: …" readout so you can check detection mid-presentation.

## ⚔️ Double-booked? It asks.

<img align="right" src="docs/screenshots/clash.jpg" width="340" alt="Double-booked! Which one should I alert you for?">

The moment Cadence spots two meetings that overlap — real clashes, not the same invite copied onto two calendars — a card slides in at the top right asking which one you want alerts for. Your choice sticks; the other is quietly muted (🔕 in the agenda).

If the other meeting is a Google or Microsoft invitation, the card then offers to decline it too, with a note to the organizer: pick a suggestion (*"Sorry, I need to attend another meeting."*) or write your own. Only that occurrence is declined, not the whole series. With three or more meetings you tick which ones to decline; any that fail say why and can be retried on their own. **Just ignore** leaves them in your calendar, muted. The iPhone's desk-mode clash card offers the same, sent through the Mac.

<br clear="right">

## ☕ Working hours and breaks

Set your hours per weekday and the breaks you want kept clear (lunch, a walk, the school run) in **Settings → Work**. Cadence then stands up for them, each defence switchable on its own:

- **Invites** that land on a break, outside your hours or on a day off say so on the invite card, the notification and the iPhone pop-up.
- **Assistants** get free time only inside your hours, with breaks kept out of `find_free_time`.
- **A nudge** when a break starts, and a warning five minutes before if the meeting you're in is going to run into it.
- **A meeting booked over a break** asks like a double-booking: keep the break (the meeting won't alert) or give it up for the day.

The googly calendar follows your day, at the top of the Mac's menu and on the iPhone desk display: coffee and a yawn before work, headphones on for focus time (*"Focus time — 1h 40m clear"*, and *"You got focus time!"* when a stretch ends), lunch or tea on a break, and a wave goodbye with a recap at the end of the day. As work ends the Mac also sends a notification summing up the day: how many meetings and how much focus time you got (both switchable under *Your day* in **Settings → Work**). The iPhone's Live Activity counts down focus time and breaks when no meeting is close, and the widgets show the moment too. The phone uses the Mac's schedule while paired, or its own (*Settings → Working hours & breaks*) on its own.

## 💌 RSVP without opening your calendar

<img align="right" src="docs/screenshots/invites.jpg" width="340" alt="Good morning! RSVP time — three invites with Accept, Maybe and Decline buttons and a colour picker">

Each morning Cadence gathers every invite still waiting for a reply and asks you, in one card: **Accept**, **Maybe** or **Decline**. The organiser gets your reply as usual. A new invite gets the same card (or a notification with reply buttons) as soon as it arrives.

- **How far ahead to look:** today, the next 2 days, a week, or all time.
- **Repeating meetings:** a reply answers just that occurrence, or the whole series if you choose that in *Settings → Alerts → Invitations*.
- **Colour while you're at it.** Turn on the 🎨 palette next to a calendar and its invites show Google's eleven event colours too, under the names you gave them in Google Calendar's colour labels (plus any custom label colours). Right-click any event for **Colour ▸** at any time.
- **Instant feedback.** The button or swatch you press lights up straight away, a line sweeps along the row while Google or Microsoft saves it, and the row flashes when it's done.
- Replies go straight to **Google** and **Microsoft 365** accounts signed in under *Accounts*. Invites that only come through macOS Calendar open in Calendar, because Apple doesn't let other apps reply.

<br clear="right">

## 📱 iPhone desk companion

Put your iPhone on a MagSafe stand and it becomes a desk display for your calendar: the time, a big countdown to your next meeting, a **Join** button and the rest of your day. Portrait or landscape, it lays itself out to fit.

- **Desk mode turns on by itself while charging** (or tap *Desk mode*). The screen stays on and dims when nothing's close.
- **Your Mac goes quiet.** While the phone is paired, connected *and* showing desk mode, the Mac hides the countdown panel, banners and reminders and sends them to the phone. The full-screen alert stays on the Mac too, unless you pick *Only on the iPhone* in **Settings → iPhone**. Pick the phone up, switch apps or walk away and the Mac is back to normal straight away.
- **Join goes where you work.** Tap Join on the phone and the meeting opens **on the Mac** while they're connected, or on the phone when they're not. Snooze and Dismiss on either device close the alert on both.
- **Works on its own, too.** The iPhone app reads its own calendars (iPhone Calendar accounts, Google, Microsoft 365, ICS), runs its own full-screen alert, schedules time-sensitive notifications for when it's in the background, and shows a **Live Activity** with a Join button in the **Dynamic Island**, on the Lock Screen and in StandBy: it counts down once the next meeting is under 30 minutes away (adjustable) and shows the start time before that.
- **Home Screen and Lock Screen widgets.** The *Next Meeting* widget shows how long until your next meeting today (small and medium on the Home Screen, in the Today view and StandBy; circular, rectangular and inline on the Lock Screen), with the googly icon getting nervous as it gets close and a Join button on the medium size. Once the day's done it says *No more meetings today!*, and in the evening (from 8 pm by default; change it or turn it off in Settings → Widgets) it shows when your first meeting tomorrow is instead. It follows the Mac's meetings while connected and the phone's own calendars otherwise.
- **Today's Agenda and Meeting Prep widgets.** Two bigger Home Screen widgets for what's attached to your meetings. *Today's Agenda* (large) lists the rest of the day, each meeting with icons for its agenda, pre-read, notes and anything else an assistant attached; tap one to open it in Cadence with everything attached. *Meeting Prep* (medium and large) shows the next meeting (or the one in progress) with its countdown and what's attached to it, or the mascot during focus time and breaks with the meeting coming up after. Edit either widget to show it all the time, only on working days, or only during working hours; outside those it shows the mascot off duty.
- **Music on the desk.** In landscape the desk shows what's playing (Apple Music and Spotify with track and artwork; other apps such as YouTube Music with pause, and play to resume what Cadence paused, for players that pick up again after an interruption), or a button for your preferred player. Spotify needs your own free Spotify developer app: Settings → Media → Spotify app walks through making one and takes its Client ID. A meeting alert fades the music out, says which meeting it is and lets go of your headphones so the Mac can take them for the call.
- **Mac media keys drive the phone (optional).** Turn on **Settings → iPhone → Media remote control** on the Mac (it asks for Accessibility access) and, while the phone shows its desk display, the Mac's volume, mute, play/pause and skip keys control the phone instead, with a small mini-player in the corner (never, on key presses, or always). The keys stay with the Mac during calls, whenever the phone isn't on screen or hasn't been heard from for a few seconds, and (adjustable, or off) once the phone has been paused for 30 seconds. Settings lists other apps that also catch media keys and could get in the way. *Adding support for another media app means reading and controlling it on both sides (see the note on `MediaApp`).*
- **Same alert, same nagging.** The phone's full-screen alert escalates like the Mac's once you're late (redder, faster, shakier, with a haptic at each step), falls apart three minutes in like the Mac's meltdown (Settings → Alerts → Preview → Meltdown), and closes itself after the same *If ignored* time.

**Pairing.** On the Mac open **Settings → iPhone → Show Pairing Code** and scan it with the iPhone app (or with the Camera app, or copy the link across). Each code carries a fresh random 256-bit key for that one iPhone, which both devices then use for an encrypted (TLS pre-shared-key) connection, found over Bonjour on your Wi-Fi or directly between the devices when they're not on the same network. If the network between them is blocked (some work VPNs do this), they fall back to Bluetooth as a last resort and move back to Wi-Fi as soon as it works; turn that off with **Use Bluetooth when Wi-Fi can't connect** on either device. A code works once, for 15 minutes; showing a new one cancels the last. A pairing link opened from outside the iPhone app (Safari, Messages, the Camera app) asks before pairing. **Forget…** next to an iPhone unpairs just that one; **Forget All iPhones** unpairs them all. iPhones paired with an older version are moved onto keys of their own the next time they connect. The full message protocol between the two apps is in [PROTOCOL.md](PROTOCOL.md).

**Several Macs and iPhones.** Pair as many iPhones with a Mac as you like: alerts and prompts go to all of them, and the Mac's media keys follow the one that went on display last. An iPhone can pair with several Macs too (*Settings → Mac → Pair another Mac*). It merges their agendas, so a meeting on both shows once, and Join opens it on the highest Mac in the list that has it (tap **Edit** to drag them into order). A meeting only one Mac has opens on that Mac, unless you turn on **Open web links on the first Mac**: then any meeting with a plain web link opens on your top Mac instead.

**Building the iPhone app.** Open `iOS/CadenceCompanion.xcodeproj` in Xcode (it shares `Sources/CadenceCore` and `Sources/CadenceShared` with the Mac app). Copy `iOS/Config/Local.xcconfig.example` to `iOS/Config/Local.xcconfig` and set your `DEVELOPMENT_TEAM` and bundle ID. `scripts/ios-build.sh` builds for the Simulator.

To sign in to Google on the phone, create a second OAuth client of type **iOS** (bundle ID as above) and put the part before `.apps.googleusercontent.com` in `GOOGLE_IOS_CLIENT_PREFIX`. For Microsoft, add the redirect URI `msauth.<your bundle ID>://auth` under *Authentication → iOS / macOS* in the same app registration and set `MICROSOFT_CLIENT_ID`.

## 🤖 Ask your assistant about your day

Cadence includes a local [MCP](https://modelcontextprotocol.io) server, so Claude (Desktop or Code), Cursor or any other MCP client on your Mac can read your merged calendar, act on it, and hear about things as they happen. It sees exactly what Cadence sees: every source merged, filtered and de-duplicated.

**Connect.** Open *Settings → Assistants*. Cadence finds Claude Desktop, Claude Code, Cursor, Windsurf, Gemini CLI and Antigravity on your Mac and shows whether each one is running, set up and connected right now. **Install** adds a `cadence` server to that client's MCP config, leaving the rest of the file alone and keeping a `.cadence-backup` of the old version. Claude Code is set up through its own `claude mcp add` command; Gemini CLI through `~/.gemini/settings.json`, and Antigravity through its shared `~/.gemini/config/mcp_config.json` (or the older `~/.gemini/antigravity/mcp_config.json` if that's the one it uses). Cadence then offers to restart an app so it loads the server; command-line tools pick it up in their next session. If Cadence isn't in Applications, the tab offers to move it there first, so the configured path keeps working.

Prefer to do it by hand? Each client has a disclosure with the command or JSON to copy. For Claude Code:

```bash
claude mcp add --scope user cadence -- "/Applications/Cadence.app/Contents/MacOS/cadence-mcp"
```

`cadence-mcp` is a small stdio relay bundled in the app. It talks to Cadence over a Unix socket only your user can open (`~/Library/Application Support/Cadence/mcp.sock`, mode 0600), starts Cadence if it isn't running, and reconnects if Cadence restarts.

| | |
|---|---|
| **Read** | `get_agenda` · `get_next_meeting` · `get_current_meeting` · `list_invites` · `list_clashes` · `find_free_time` · `list_calendars` · `get_status` (presenting / on a call) |
| **Act** | `respond_to_invite` · `set_event_color` · `join_meeting` · `hide_from_panel` · `snooze_alert` |
| **Attach** | `add_enrichment` · `update_enrichment` · `remove_enrichment` · `clear_enrichments` · `get_enrichments` |
| **Your notes** | `get_meeting_notes` · `list_meeting_notes` · `append_meeting_note` |
| **Resources** | `cadence://agenda/today` · `agenda/tomorrow` · `next` · `invites` · `clashes` · `status` (subscribable) |
| **Prompts** | `daily_briefing` · `prepare_for_meeting` · `triage_invites` · `enrich_meeting` |

**You stay in charge.** Every action pops a card in Cadence naming the assistant and what it wants to do: **Allow**, **Deny** or **Always allow**. Unanswered requests are denied after a minute. Per-action auto-approval lives in *Settings → Assistants*.

**See what they did.** *Settings → Assistants → Activity* shows calls today and over the last week, actions done and denied, a chart per tool and per day, and a list of recent calls with their outcome. It can be filtered by assistant. The history stays on this Mac for 30 days and can be cleared.

**Attach things to meetings.** Assistants can put what you'll need *during* a meeting right on it:

| Kind | What you see |
|---|---|
| `markdown` | Notes with headings, lists, quotes, code and links |
| `links` | The docs, decks and tickets, one tap to open |
| `checklist` | Things to cover or bring, ticked off as you go |
| `bingo` | A 3×3 to 5×5 buzzword bingo card (free centre, sampled per meeting) that celebrates a line |
| `agenda` | A timed agenda that follows the clock from the start and goes red when an item runs over |
| `people` | Short briefs on who's in the room, with a profile picture when the assistant has one. The People tab always lists the invite's attendees and their replies (accepted, maybe, declined, no reply); briefs land on the matching attendee, and the assistant can add someone who isn't on the invite |
| `log` | Decisions, action items and notes you capture in the meeting |
| `stats` | Key numbers as tiles with trend arrows |
| `pre_read` | Material to read beforehand: a summary, what to focus on, the links and a rough reading time |

On the Mac a small **Notes** button sits at the bottom of the screen during the meeting (and five minutes before) and slides up into a drawer; on the iPhone, desk mode shows a **Notes** pill that opens them beside the countdown. Both are optional (*Settings → General* on the Mac, *Settings → Desk mode* on the phone), and either can open by itself when the meeting starts. Ticks, bingo squares and log entries go back to the assistant through `get_enrichments` and as `enrichment.changed` / `enrichment.bingo` events, so an automation can, say, file your action items when `meeting.ended` arrives. Attachments only change what Cadence shows, so they don't ask first; switch them off in *Settings → Assistants*. Anything for a recurring meeting can apply to every occurrence (`all_occurrences`), with ticks kept per occurrence. Meetings with a pre-read or prep (an attachment the assistant marks `prep`) show it on their alert and in the menu, and when your working day starts a **Prep for today** card lists them (*Settings → Alerts*). To look back (or ahead), right-click a meeting and choose **View Attachments…**: a window lists every meeting with something attached or notes you wrote, by day, including past ones (attachments are kept for a year, notes for 90 days), and shows your notes rendered, with **Edit** to change them. In rendered notes, people and file links get a small icon and their own colour. A Cowork task like *"Before each meeting, attach a summary of the linked docs, the links themselves and a bingo card"* is all it takes.

**Take your own notes.** Right-click a meeting and choose **Take Notes** (or turn notes on for a whole calendar with the note button in *Settings → Calendars*), and the drawer gets a markdown notes area pinned under the attachments: a toolbar for bold, italic, headings, lists and quotes (<kbd>⌘</kbd><kbd>B</kbd> / <kbd>⌘</kbd><kbd>I</kbd> work too), and `@` to mention an attendee. Notes save as you type. After the meeting, **View Notes…** (or the note icon on its row in the menu) shows them rendered, with **Copy**, **Export…** to a `.md` file and **Edit**. They're kept for 90 days, mirrored live to the iPhone (a note icon on the agenda row, and a preview in desk mode), and assistants can read them with `get_meeting_notes` / `list_meeting_notes` or add to them with `append_meeting_note`, which shows up in the open editor straight away.

**Events.** Cadence pushes `meeting.starting_soon`, `meeting.started`, `meeting.joined`, `meeting.ending_soon`, `meeting.ended`, `invite.new`, `meeting.changed`, `meeting.canceled`, `clash.new`, `status.presenting`, `status.on_call`, `enrichment.changed`, `enrichment.bingo` and `notes.saved`. They arrive as MCP log notifications and as `resources/updated` for subscribed resources. Clients differ in what they do with unsolicited notifications, so there's also `wait_for_event`: a long-poll tool (up to 5 minutes) that returns everything since the last call. An agent can loop on it to react to your calendar.

## ✨ Everything else

- **🔗 Join links from anywhere.** URL field, location, or buried in an HTML invite body. Zoom, Google Meet, Microsoft Teams, Webex, GoTo, Whereby, Jitsi, Chime, Slack huddles, BlueJeans, Skype, Discord, FaceTime, Around, Tuple and RingCentral. Outlook SafeLinks, Google and Proofpoint redirect wrappers are unwrapped, and Zoom/Teams open straight in their apps.
- **🧭 The right browser profile.** Several clients, several signed-in profiles? Cadence opens each meeting in the right one of your default browser (Chrome, Edge, Brave, Vivaldi or Firefox, including Firefox containers). Pick a profile per account or calendar in *Settings → Calendars*, add organizer rules like *@client.com → Client profile* in *Settings → Browser*, or right-click Join → **Join in** for one meeting or a whole series. You choose per service whether an assigned profile beats the Zoom or Teams app. With Safari as the default, links open as usual.
- **⌨️ Global join shortcut.** <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>J</kbd> (re-bindable) joins whatever's starting in the next 10 minutes — or the meeting you're already late for.
- **🚗 "Leave now" reminders.** For in-person meetings, Cadence watches live traffic and pings you at configurable offsets before you need to leave (default: 10 minutes before, and "time to leave").
- **🔔 Heads-up notifications.** Optional nudge N minutes before each meeting (default 5).
- **🗣️ Wrap-up nudge.** Five minutes before a meeting ends (configurable). If another one starts straight after, it says so: *"Wrap up: Design Review in 5 min."* Its Join button opens the next meeting. For online meetings it only goes out while your mic is still in use, so it stays quiet if you've already left the call.
- **📞 Ended early?** When your call stops partway through a meeting (the microphone goes quiet for more than a few seconds), the countdown panel asks *Meeting over?* with **End meeting** and **Still in it**. A quick reconnect closes the question by itself. Unanswered, the meeting ends after a minute (configurable, or *Keep asking*). An ended meeting stops counting down here and on your iPhone, and music Cadence faded out for it carries on, on whichever device it was playing, unless you've already played something else. Right-click the panel during a meeting for **Meeting's Over** any time. Turn it off under *Settings → General → Countdown panel*.
- **☀️ Morning summary & tomorrow.** A good-morning notification with how many meetings you have, when the first starts, when you're done and how many invites need a reply. It arrives together with the RSVP and prep cards, once a day: when your working day starts (working days only) if you've set working hours, otherwise at a time you pick. In the evening (or once today is over) the agenda shows tomorrow too.
- **🎨 Event colours.** Colour an event in Google Calendar (or give it a `COLOR` in an ICS feed) and Cadence uses that colour instead of the calendar's. Toggle in *Settings → Calendars*.
- **🧹 Filters.** Toggle calendars; hide all-day, declined, tentative, free or link-less events; include/exclude by title keyword; minimum duration.
- **🔕 Agenda-only calendars.** Click the bell next to a calendar (or right-click an event → *“…” Calendar → Agenda Only*) to keep it in the agenda but out of alerts, reminders, clash detection, current/next, free-time and assistant events — for long room bookings and the like.
- **🔒 Calendars hidden from assistants.** Click the sparkles next to a calendar (or right-click an event → *Hide “…” from Assistants*) to keep it away from AI assistants connected over MCP: its events, invites, clashes and attachments are left out of every tool, resource and event, and the calendar isn't listed. Its events still block time in `find_free_time`, without any detail.
- **💾 Export and import settings.** *Settings → General → Settings file* saves everything in Settings to a `.cadconf` file — plain YAML you can read, diff or trim by hand — to back up or copy to another Mac. Double-click one to import it: Cadence says how many settings change (and warns if it lets assistants act without asking) before it applies anything, and the import can be undone. Accounts, sign-ins, OAuth tokens and paired iPhones are never in the file; subscribed calendar links only if you tick the box, since they can be private addresses. Settings a file leaves out keep their current value.
- **😰 A menu bar icon with feelings.** Calm, nervous at 15 minutes, sweating at 5.

<p align="center"><img src="docs/screenshots/moods.png" width="360" alt="Menu bar icon moods: calm, nervous, panicking"></p>

## 🗂️ Calendar sources

| Source | How |
|---|---|
| **macOS Calendar** | Everything you've added in *System Settings → Internet Accounts*: iCloud, Google, Exchange/Outlook, CalDAV, subscriptions. Just grant access. |
| **ICS / webcal feeds** | *Settings → Accounts → Subscribed calendars.* Paste any iCalendar link — Google's "secret address in iCal format", Outlook's published ICS, team rotas, sports, holidays. Recurrence, exceptions and Windows time zones are handled. |
| **Microsoft 365 / Outlook (direct)** | *Settings → Accounts → Sign in with Microsoft.* Work, school or personal accounts, as many as you like. Teams links, RSVP status, replies, and Outlook category colours. Needs an app registration (see below). |
| **Google Calendar (direct)** | *Settings → Accounts → Google → Sign in with Google.* Optional, and you can add **multiple accounts** (work, personal…); gives Meet links and RSVPs straight from Google. Builds with a built-in OAuth client need nothing else; otherwise bring your own (see below). |

The same meeting arriving from several sources is merged automatically.

<details>
<summary><b>Setting up the Google OAuth client</b></summary>

If the build you're using has a Google client built in, skip this: just click **Sign in with Google**. These steps are for building Cadence yourself, or for using your own client (*Settings → Accounts → Use my own OAuth client…*).

About five minutes in [Google Cloud Console](https://console.cloud.google.com/):

1. **Create a project** (project picker → *New project*, e.g. `Cadence`) and select it.
2. **Enable the API:** *APIs & Services → Library →* **Google Calendar API** *→ Enable*.
3. **Consent screen:** *Google Auth Platform → Get started* (older consoles: *APIs & Services → OAuth consent screen*). App name `Cadence`, your email as support contact, then pick an **Audience**:
   - **Internal**: Google Workspace accounts only, signing in within your own domain. Simplest option: no test users, and sign-ins don't expire.
   - **External**: personal `@gmail.com` accounts, or more than one domain. See the note below.
4. *(Optional)* **Data Access → Add or remove scopes →** `.../auth/calendar.calendarlist.readonly`, `.../auth/calendar.calendars.readonly` and `.../auth/calendar.events`. Cadence requests all three anyway (the first lists your calendars; the second reads each calendar's colour label names; the third reads events, replies to invites and sets event colours); adding them here makes the consent screen accurate.
5. **Create the client:** *Clients → Create client →* Application type **Desktop app**. Copy the **Client ID** and **Client secret**. You don't need a redirect URI: Desktop clients accept Cadence's `http://127.0.0.1:<port>` loopback automatically.
6. Either **build it in** for everyone who uses your build (next section), or paste both values into **Cadence → Settings → Accounts → Use my own OAuth client…**. Then click **Sign in with Google**, choose your account and **Allow**. The browser tab says *"Cadence is connected"* when it's done.

> [!IMPORTANT]
> **External apps start in "Testing" mode, and Google expires their refresh tokens after 7 days.** Cadence then shows *Not signed in* and you have to sign in again. You also have to add every account you'll use under *Audience → Test users*, or sign-in fails with *"Access blocked"*.
>
> To stop the weekly re-sign-in, click **Publish app** under *Audience* so its status becomes *In production*. You don't need Google's verification for personal use. Sign-in then shows *"Google hasn't verified this app"*: choose **Advanced → Go to Cadence (unsafe)**. That's expected, because the OAuth client is your own.

Cadence uses the loopback redirect + PKCE flow and asks for `calendar.calendarlist.readonly` (to list your calendars), `calendar.calendars.readonly` (for your colour label names) plus `calendar.events` (to read events, reply to invites and colour events). Accounts connected before replies existed are read-only until you click **Reconnect**; accounts connected without `calendar.calendars.readonly` show the plain colour names until you do. It keeps the client secret and refresh token in your Keychain; after an ad-hoc-signed rebuild, macOS may ask to allow Keychain access, so choose **Always Allow**. Add as many Google accounts as you like with **Add Another Account**; Google shows its account chooser each time. If one stops working (for example, after the 7-day Testing-mode expiry), it's marked **Reconnect** rather than removed. Meetings that appear in several accounts, or in macOS Calendar too, are merged automatically.
</details>

<details>
<summary><b>Setting up the Microsoft app registration</b></summary>

If your build has a Microsoft app built in, skip this and click **Sign in with Microsoft**. Otherwise, about three minutes in the [Microsoft Entra admin center](https://entra.microsoft.com/) (or Azure portal → *App registrations*):

1. **New registration.** Name `Cadence`. Supported account types: **Accounts in any organizational directory and personal Microsoft accounts** (or just your organisation, if that's all you need).
2. **Redirect URI:** platform **Public client/native (mobile & desktop)**, URI `http://localhost`. Microsoft accepts any port on localhost, which Cadence picks at sign-in.
3. **Register**, then copy the **Application (client) ID**. There's no secret: Cadence is a public client and signs in with PKCE.
4. *(Optional)* **API permissions → Add → Microsoft Graph → Delegated:** `Calendars.ReadWrite`, `MailboxSettings.Read`, `User.Read`, `offline_access`. Cadence requests these at sign-in anyway; some organisations need an admin to approve them first.
5. Paste the ID into **Settings → Accounts → Use my own app registration…**, or build it in with `MICROSOFT_CLIENT_ID` (next section).

`Calendars.ReadWrite` is only used to reply to invites; Cadence never edits or deletes events. `MailboxSettings.Read` reads your Outlook category colours.
</details>

## 📦 Install

1. [Download `Cadence.dmg`](https://github.com/lilmuckers/calendar-cadence/releases/latest/download/Cadence.dmg). It's always the newest release.
2. Open it and drag **Cadence** into **Applications**.
3. Open Cadence from Applications. It lives in the menu bar, not the Dock.
4. A short setup walks you through connecting calendars (macOS Calendar, Google, Microsoft 365 or ICS), picking how loud alerts are, how much of Cadence you want (just the essentials, everything, or your own mix of working hours, running-late messages, the iPhone, browser profiles and AI assistants; each optional feature's Settings tab only shows while it's on, and *Settings → General → Features* changes it later), launching at login and updates. Anything you skip waits in the menu as a checklist, and *Settings → General → Run Setup Again* brings it back.

Needs macOS 14 Sonoma or later, on an Apple silicon or Intel Mac (one universal app). Builds are signed and notarized, so Gatekeeper opens them without warnings. Want to check the download? Each release lists SHA-256 checksums in `SHA256SUMS.txt`. Prefer to build it yourself? See below.

## 🛠️ Build & run

No Xcode project, no SwiftPM, no dependencies — just the Xcode Command Line Tools on macOS 14+.

```bash
scripts/test.sh            # 131 unit tests (Swift Testing)
scripts/build.sh --run     # build build/Cadence.app and launch it
scripts/ios-build.sh       # build the iPhone app for the Simulator
scripts/ios-test.sh        # iPhone unit tests in the Simulator (needs Xcode)
scripts/sync-deploy.sh     # pull main into the main checkout, build both apps, install on your iPhone, relaunch the Mac app
```

### Building in a Google OAuth client

Save the client as `Support/Secrets.env` (git-ignored; `Support/Secrets.env.example` shows the format), or export the same two variables:

```bash
GOOGLE_CLIENT_ID=1234-abc.apps.googleusercontent.com
GOOGLE_CLIENT_SECRET=GOCSPX-…
MICROSOFT_CLIENT_ID=00000000-0000-0000-0000-000000000000   # optional
SLACK_CLIENT_ID=1234567890.1234567890                      # optional, for running-late messages
```

**Running-late messages** need a one-time setup:
- **Slack:** create a Slack app with **PKCE turned on**, the *user* scopes `chat:write`, `users:read`, `users:read.email` and `im:write`, and the redirect URL `https://cadence.patrick-mckinley.com/slack`. That page forwards the sign-in to Cadence on `localhost:53682`; Slack needs HTTPS redirects to distribute an app.
  There's no client secret.
- **Google Chat:** enable the Google Chat API in the Cloud project and configure a Chat app (name, icon, description).
  This only works for Workspace accounts.
  Without it, Meet meetings fall back to email.
- **Gmail:** only with a client you bring yourself (*Use my own OAuth client…*, or one you build in). Enable the Gmail API in its project.
  Cadence then also asks for `gmail.send` when you allow running-late messages. The built-in client never asks for it: `gmail.send` is a *restricted* scope, which would need a yearly paid security assessment to publish.
  Without it, email goes from a Microsoft account if you have one.
- **Microsoft:** the Teams chat and mail scopes (`ChatMessage.Send`, `OnlineMeetings.Read`, `Mail.Send`) are requested at sign-in, so the app registration doesn't change.

`scripts/build.sh` writes them into the app's `Info.plist`, so users only see **Sign in with Google** / **Sign in with Microsoft**. A client someone enters in Settings still takes priority.

> [!NOTE]
> Google treats Desktop-app client secrets as non-confidential: PKCE protects the sign-in itself, and anyone with the `.app` can read the secret. Keep it out of git anyway, so nobody else's builds use your project's quota.
> To let people outside your test-user list sign in, **publish** the consent screen. Unverified apps are capped at 100 users and show a warning. Above that, Google requires verification for the Calendar scopes: a privacy policy, a homepage, and a demo video.

### More build options

```bash
CONFIG=debug scripts/build.sh                                     # debug build
ARCHS="arm64 x86_64" scripts/build.sh                             # universal (Apple silicon + Intel), as released
CODESIGN_IDENTITY="Apple Development: you@example.com" scripts/build.sh   # stable signature
scripts/icon.sh                                                   # regenerate the app icon
build/Cadence.app/Contents/MacOS/Cadence --screenshots docs/screenshots   # regenerate these images
```

### CI and releases

- **CI** ([`ci.yml`](.github/workflows/ci.yml)) runs on every pull request and push to `main`, in two jobs:
  - **Unit tests** runs `scripts/test.sh` on macOS. It doesn't build the Mac app.
  - **iPhone build and tests** builds the iPhone app for the Simulator with `scripts/ios-build.sh`, then runs `scripts/ios-test.sh`. That runs the shared `CadenceCore` suite again, this time on iOS, plus the iPhone-only tests in `iOS/Tests`.
  - Each job posts its results as a check (*Unit test results*, *iPhone unit test results*).
  - CI and release builds use the Xcode set by `XCODE_VERSION` at the top of each workflow (`scripts/ci-select-xcode.sh`), not the runner's default. It's 27.2, on GitHub's `xcode-27` runner (macOS 27), matching local development.
- **Release labels.** Every PR needs exactly one of `major`, `minor` or `patch` ([`pr-labels.yml`](.github/workflows/pr-labels.yml) fails the check otherwise). Add `skip-changelog` to leave a PR out of the release notes. Run *Actions → Sync labels* once to create the labels.
- **Build labels.** Every PR also needs at least one of `mac`, `ios`, `website`, `ci` or `docs`, for the builds it changes; some are suggested from the files when the PR opens ([`.github/labeler.yml`](.github/labeler.yml)). The release notes list each PR under its builds, the Mac app's *What's new* and the website's downloads page show only `mac` changes, and the iPhone build's TestFlight notes only `ios` ones.
- **Release** ([`release.yml`](.github/workflows/release.yml)): start it from *Actions → Release → Run workflow* on `main`. It:
  1. Works out the next version from the highest label on PRs merged since the last `vX.Y.Z` tag (`scripts/next-version.sh`; the first release uses the version in `Info.plist`). You can force a bump instead.
  2. Runs the tests, builds `Cadence.app`, and packages `Cadence-<version>.dmg`, `Cadence-<version>.zip` and `SHA256SUMS.txt`.
  3. Tags the commit `v<version>` and publishes a GitHub release with those files attached, plus a copy of the DMG named `Cadence.dmg`. That copy gives a permanent link to the newest build: <https://github.com/lilmuckers/calendar-cadence/releases/latest/download/Cadence.dmg>. GitHub's "latest" skips pre-releases, so the link only moves on notarized releases. The notes come from [`RELEASE_NOTES_TEMPLATE.md`](.github/RELEASE_NOTES_TEMPLATE.md), with a changelog of the merged PRs grouped by build, then by release label ([`scripts/changelog.py`](scripts/changelog.py)). To redo an old release's changelog after relabelling, run `scripts/changelog.py --rewrite v1.2.3`.
  4. Updates the website's download links ([`site-downloads.yml`](.github/workflows/site-downloads.yml), `scripts/site-downloads.py`): writes `releases.json` to `gh-pages` for the downloads page, and puts the newest stable version, its DMG link, size and date into the home page's download button. It also runs when a release is published, edited or deleted by hand, or from *Actions → Update website downloads*.
  - `dry_run` builds everything without tagging or releasing; `draft` creates the release as a draft.
- **Signing.** Signing and notarization turn on when the Developer ID and notary secrets listed at the top of `release.yml` are added. Until then builds are ad-hoc signed and published as **pre-releases**, and Gatekeeper blocks them on other Macs.

Preview the next version or the release notes locally:

```bash
scripts/next-version.sh
scripts/release-notes.sh v0.1.0 "" patch false /dev/null   # tag, previous tag, bump, notarized, checksums file
```

> [!TIP]
> Builds are ad-hoc signed by default, so macOS may re-ask for calendar (and Keychain) access after each rebuild. Set `CODESIGN_IDENTITY` to a real signing identity to avoid that, and copy the app to `/Applications` to use **Launch at login**.

## 🔒 Privacy

Everything runs locally. Cadence talks only to the services you connect (Google's and Microsoft's APIs, your ICS feed hosts) and Apple Maps for travel times, plus GitHub's releases API if update checks are on. Presentation and call detection read window positions and microphone *usage* — never screen contents or audio — and need no Screen Recording or Microphone permission. The assistant server listens only on a private Unix socket (no network port). What an assistant reads goes wherever that assistant sends it, so connect only ones you trust.

## 🧬 How it's built

```
Sources/
├── CadenceCore/          Pure, tested logic — no UI frameworks
│   ├── MeetingLinkDetector   find & unwrap join links
│   ├── ICS                   iCalendar parser + RRULE expansion
│   ├── GoogleCalendarModels  Google API → Meeting
│   ├── Deduplication         merge copies across sources
│   ├── FilterSettings        user filters
│   ├── AlertPlanner          when the takeover fires (snooze, late wake)
│   ├── AlertPolicy           presenting/call detection → how to alert
│   ├── MicrosoftGraphModels  Microsoft Graph → Meeting
│   ├── Invites               RSVP horizon, invite merging, event colour palette
│   ├── Reminders             heads-up, leave-now, wrap-up, morning summary, clashes
│   ├── PanelPlanner          what the countdown panel shows, and how big
│   ├── MCP*                  MCP protocol, tools catalogue, events, free-time finder
│   └── Companion*, Pairing   iPhone link messages, framing, routing and pairing links
└── Cadence/              The app
    ├── Engine/               system context, alert routing, travel, hotkey, notifications, iPhone link
    ├── MCP/                  Unix-socket bridge and tool implementations for assistants
    └── UI/                   menu, panel, takeover, banner, clash, invite and approval cards, settings
Sources/CadenceShared/    Shared by the Mac and iPhone apps: EventKit, ICS, Google and Microsoft providers, OAuth, Keychain, the encrypted link
Sources/CadenceArt/       The googly mascot drawings (plain SwiftUI), shared by the Mac app, the iPhone app and its widgets
Sources/CadenceMCP/       cadence-mcp, the stdio relay bundled in the app
iOS/                      The iPhone app (Xcode project), its Live Activity, Home/Lock Screen widgets and config
```

New sources plug in by conforming to `CalendarProvider`. Ideas that are parked live in [BACKLOG.md](BACKLOG.md).

<div align="center">
<br>
<sub>Made for people who are definitely, absolutely, five minutes away.</sub>
</div>
