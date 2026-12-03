# Today's news ticker and reader design

## Goal

Show today's crypto headlines without taking space from the dashboard: one line
under the market-cap strip rolls through them, and tapping it opens a scrollable
page with every headline and its summary. This replaces the earlier `NEWS` chart
tab, which is removed; the chart area shows only the chart again.

## Data

Source: the CoinDesk RSS feed, fetched on every automatic tick and on manual
refresh. The feed holds only the newest 25 items, so "today" is the part of
those that falls on the device's local date; late in the day the earliest
headlines drop out of the feed. Fetching the article pages is not possible: CoinDesk
and The Block block automated requests (HTTP 429 / 403) and the others are
hundreds of KB. The feed already carries a summary, so the reader shows that.

Each item keeps `title`, `epoch`, `summary`, `author` and `section` (its first
category). Text is cleaned for the device font: tags removed, entities decoded,
typographic punctuation mapped to ASCII, whitespace collapsed.

Quality filter, applied while parsing (rules are constants in `news.lua`):

- Items in a blocked category are dropped: Live News / live_news (live blogs that
  repeat), sponsored, press release, advertorial, opinion, podcast, video.
- Titles shorter than 20 characters are dropped.
- Near-duplicate titles (same first 40 letters and digits) keep only the newest.

`News.today(items, now, offset)` returns the items dated today in local time,
newest first, and `News.count_today` its length (N). When there are none (just
after midnight) the newest three items are used instead. The result is recomputed
on every tick, so it rolls over at midnight without a fetch.

## Ticker line

One line (y=114 to 139) after a small loudspeaker mark, with no position counter. A headline longer than the line is split by words into pages of one line each
(at most four, balanced so the last is not a stray word).

Rolling is paced so that new headlines show up within about a minute and nothing
is cut short:

- A page stays for 0.8 s plus its characters at 17 per second, at least 2 s. 17
  characters per second is Netflix's reading-speed limit for children's subtitles
  (20 for adults; the same guide sets 5/6 s as the shortest and 7 s as the longest
  subtitle). The 0.8 s allowance for the e-ink refresh and for the eye to land on
  new text is an estimate, not a measurement. A 35-character page stays about 2.9 s,
  a 48-character one about 3.6 s.
- The cycle takes today's newest five headlines (fewer when today has fewer, or when
  their one-pass times, the sum of their pages' times, would add up to more than 60 s);
  that count is K (at least 1). Older ones are in the reader.
- Each headline's slot is 60 / K seconds. A headline of one page simply stays for
  its slot (no redraw). A longer one repeats its pages, whole passes only, at least
  one, and the last page stays on for what is left of the slot.
- After the last headline the cycle starts again at the newest one.
- When a refresh changes the cycle, it is rebuilt and, if the headline that was
  showing is still in it, playback continues from that headline's first page.
- No rolling in MANUAL mode (the line shows the newest headline) and while the
  reader or the asset picker is open; it resumes afterwards.
- A CoinGecko status flag takes the line's place while that source has a problem.

Cost: a page change is one screen frame, so a cycle of multi-page headlines is up
to 30 frames a minute. The host makes every 30th partial frame a full-screen
refresh and the device does not sleep between them.

## Reader

Tapping the ticker line, or OK while it has key focus (it is the first target in
the focus order), opens a full-screen page with every headline of today, newest
first, positioned at the headline that was showing.

Each entry shows `MM-DD HH:MM  author - section`, the full title, and the summary,
separated by hairlines. A scroll bar runs along the right edge. The page scrolls by:

- swiping (the content follows the finger by the swipe distance),
- tapping the bar above or below its thumb (one page),
- the UP / DOWN buttons at the bottom, which page up and down,
- the side keys Up / Down (a few lines).

BACK, or OK, closes it. The headline times use the device's local offset, taken
from its clock.

## Removed

The `NEWS` tab, its panel, `show_news` preference and the `news` hit id. A saved
`show_news` is ignored. The chart is fetched whenever its panel is visible, as it
was before the news work, and the chart asset selector is always available.

## Constraints

The feed is about 31 KB; whether the device accepts a response that large is
unverified. Only the 25 newest items exist, so "today" can be incomplete late in
the day.

## Verification

- `news.lua`: parsing the new fields, the quality filter, `today` across midnight
  and with a time zone offset, the fallback, and the cycle planner (K, passes,
  single-page headlines).
- App: rolling sequence with a fake timer, continuing a headline across a refresh,
  stopping in MANUAL mode and while a modal page is open, opening the reader by
  tap and by key, scrolling by swipe, bar, buttons and keys, and closing.
- Emulator run against the live feed, with screenshots of the ticker and the reader.
