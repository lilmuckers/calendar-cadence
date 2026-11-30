# App Store listing: Cadence for iPhone

Draft text for App Store Connect, ready to paste. Limits are App Store Connect's; the counts beside
each field are for the text as written. Anything in `<angle brackets>` is yours to fill in.

## App information

| Field | Value |
|---|---|
| Name (30) | **Cadence: Meeting Countdown** (26). Backups: *Cadence Desk Clock* (18), *Cadence – Next Meeting* (22) |
| Subtitle (30) | **Your next meeting, in view** (26). Alternative: *Never be late to a meeting* (26) |
| Primary category | Productivity |
| Secondary category | Business |
| Content rights | Doesn't contain, show or access third-party content |
| Age rating | Answer **None / No** to every question (no user-generated content, no unrestricted web access, no gambling, no contests). Result: 4+ |
| Copyright | 2026 Patrick McKinley |
| Support URL | https://cadence.patrick-mckinley.com/help.html |
| Marketing URL | https://cadence.patrick-mckinley.com/ |
| Privacy policy URL | https://cadence.patrick-mckinley.com/privacy.html |

## Pricing and availability

- Price: **Free**, all countries and regions.
- Business → **EU Digital Services Act: not a trader** (free app, no monetisation).
- No in-app purchases, no Paid Apps agreement, banking or tax forms.

## App Privacy

**Data Not Collected.** Everything stays on the phone or goes straight between the phone and the
service the user connected (Google, Microsoft, ICS hosts, Spotify, their own Mac). There are no
servers, analytics, ads or tracking, which matches `PrivacyInfo.xcprivacy` (`NSPrivacyTracking` false,
no collected data types).

## Promotional text (170)

> Turn your iPhone into a desk display for your calendar: a big countdown to your next meeting,
> Join one tap away, and an alert just before it starts that's hard to miss.

(168)

## Description (4000)

> Cadence makes sure you're never the one everyone's waiting for.
>
> Put your iPhone on a MagSafe stand or any charger and it becomes a desk display for your day:
> the time, a big countdown to your next meeting, a Join button and what's coming up after it.
> Portrait or landscape, it lays itself out to fit, stays on, and dims when nothing's close.
>
> JUST BEFORE EVERY MEETING
> • A full-screen alert with Join right there, so you can't miss the start.
> • Running late? It gets more insistent the later you are.
> • Heads-up notifications while Cadence isn't open.
> • A Live Activity counts down in the Dynamic Island, on the Lock Screen and in StandBy.
>
> ONE TAP TO JOIN
> Cadence finds the meeting link wherever it hides: in the location, the notes or the invite.
> Zoom, Google Meet, Microsoft Teams, Webex, FaceTime and many more.
>
> ALL YOUR CALENDARS, ONCE
> Connect the calendars on your iPhone (iCloud, Exchange and others), Google, Microsoft 365, or any
> calendar link. Cadence merges them and removes duplicates, so a meeting on two calendars shows once.
> Hide what you don't need, or keep long room bookings in the agenda without alerts.
>
> YOUR WORKING DAY
> Set working hours and breaks, and the desk display follows your day: coffee before work, headphones
> on for focus time, lunch on a break, and a wave goodbye at the end of the day.
>
> WIDGETS
> Next Meeting on the Home Screen and Lock Screen, and Today's Agenda for the rest of the day.
>
> MUSIC ON THE DESK
> In landscape, see what's playing in Apple Music or Spotify, with play, pause and skip. When a
> meeting starts, Cadence fades your music out and tells you which meeting it is.
>
> EVEN BETTER WITH A MAC (OPTIONAL)
> Pair with Cadence for Mac, a free download, and the phone shows the Mac's meetings and alerts.
> While your phone is on its stand the Mac stays quiet, and tapping Join on the phone opens the
> meeting on your Mac. Cadence works fully on its own without one.
>
> PRIVATE BY DESIGN
> No accounts, no servers, no analytics, no tracking. Your calendars go straight from Google,
> Microsoft or your own devices to the app, and stay there.
>
> Not set up yet? Try it with sample meetings first: no account needed.

## Keywords (100 bytes, comma-separated, no spaces)

```
calendar,countdown,meeting,agenda,desk,clock,standby,reminder,alert,join,video,call,schedule,work
```

(97). No other companies' names: App Review rejects keywords that use trademarks (guideline 2.3.7).

## What's New (first release)

> Welcome to Cadence for iPhone.

## Screenshots

Uploaded 2026-11-30, in this order, to **iPhone with Dynamic Island (medium display)**: App Store
Connect's one required iPhone slot now, used for every iPhone size. It takes 6.1"/6.3" sizes
(1206 × 2622 or 1179 × 2556), so the uploads are [`screenshots-6.3/`](screenshots-6.3/): the
originals in [`screenshots/`](screenshots/) (1320 × 2868, iPhone 18 Pro Max Simulator) scaled down,
which keeps the proportions to within 0.1%. They were taken with the Debug `-preview…` flags so
nothing personal shows, and "Dim when nothing's close" off:

1. `1-desk.png`: desk mode, focus time before the next meeting (`-previewDesk focus`).
2. `2-alert.png`: the full-screen alert (Settings → Alerts & Notifications → Preview Alert).
3. `3-landscape.png`: landscape desk mode with music (`-previewDesk focus -previewMedia spotify`).
4. `4-day-done.png`: the end of the working day (`-previewDesk wrap`).
5. `5-welcome.png`: the welcome (`-previewWelcome 0`).
6. `6-calendars.png`: where meetings come from (`-previewWelcome 1`).
7. `7-agenda.png`: the home screen's agenda with sample meetings, scrolled to the day. Sample
   meetings turned on at 7:00 (`-previewClock 07:00 -previewSample`), then relaunched with
   `-previewClock 08:52`.
8. `8-attached.png`: desk mode with the attachments drawer open on the Northwind call (people
   briefs), at `-previewClock 12:52`: tap the desk tile, then Notes.

1–6 were taken in the evening, so the times shown are evening times. To retake them in daytime,
add `-previewClock HH:MM` (Debug builds only; it pretends it's that time, and pair it with
`xcrun simctl status_bar booted override --time HH:MM`). The countdown is sharpest when the
screenshot lands 0.3–0.6 s after a tick.

Not included, because the Simulator can't show them well: the Lock Screen Live Activity and the
widgets. Take those on an iPhone if wanted, and scale them to 1206 × 2622 to add to the same slot.

## App Review information

**Sign-in required:** No. Leave the demo account fields empty, and use the notes below.

**Contact:** `<name, phone, email>`

**Notes** (4000):

> Cadence counts down to the user's next meeting and alerts them just before it starts. It needs no
> account of its own and works fully on its own iPhone.
>
> QUICKEST WAY TO TRY IT
> On first launch, swipe to "Where are your meetings?" and tap "Try with sample meetings" (also on the
> home screen, and in Settings → Calendars). This adds a made-up day generated on the phone: a meeting
> every hour, plus "Welcome to Cadence" two minutes after turning it on, so the full-screen alert
> appears within two minutes (the app must be open for the full-screen alert; otherwise a
> notification arrives). Join opens a real, empty Jitsi room in Safari. To see desk mode, tap the
> desk tile at the top of the home screen, or put the phone on a charger.
>
> A SUBSCRIBED CALENDAR
> Alternatively: Settings → Calendars → Subscribed calendars, paste
> https://raw.githubusercontent.com/lilmuckers/calendar-cadence/main/docs/demo/review-calendar.ics
> and tap Add. It has a meeting every hour in your time zone, so the countdown, alert, Live Activity
> and widgets can all be tried within the hour.
>
> GOOGLE SIGN-IN (OPTIONAL)
> Google sign-in only connects the user's Google Calendar (the iPhone asks for calendar access
> only). It is not an account with us. Test account with meetings: `<test Google account>` /
> `<password>`. Google has verified the app's OAuth consent screen.
>
> THE MAC APP (OPTIONAL)
> Cadence for Mac is a separate free download from https://cadence.patrick-mckinley.com (notarized,
> outside the Mac App Store). Pairing is optional; the attached video shows it: the Mac shows a QR
> code, the iPhone scans it, the iPhone then shows the Mac's meetings, and Join on the iPhone opens
> the meeting on the Mac.
>
> PERMISSIONS
> • Calendars: only when the user taps iPhone Calendar.
> • Notifications: on the welcome's last page, or when the first calendar is connected.
> • Camera: only to scan the Mac's pairing code.
> • Local Network: only when pairing with or connecting to the Mac.
> • Apple Music: only when the user opens Music from the desk display or picks Apple Music in Settings.
>
> VOLUME
> When paired, the Mac's volume keys can set the iPhone's volume while the desk display is showing.
> This uses MPVolumeView, which is visible on screen as a volume pill whenever it changes, and can
> also be dragged directly.
>
> SPOTIFY
> Track names and skip for Spotify are optional and use the user's own free Spotify developer app
> (Settings → Music & Media → Spotify). Without it, Cadence can still open Spotify and pause it for
> meetings.

**Attachment:** the 30–60 second screen recording (pairing, desk mode, Join opening on the Mac).
