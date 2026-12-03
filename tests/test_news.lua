-- Run from the project root:  lua tests/test_news.lua
package.path = "src/?.lua;" .. package.path
local N = require("news")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- parse_date / format_time
eq(N.parse_date("Thu, 01 Jan 1970 00:00:10 +0000"), 10, "epoch start")
eq(N.parse_date("Thu, 01 Jan 1970 10:00:00 +1000"), 0, "positive zone offset")
eq(N.parse_date("Wed, 31 Dec 1969 19:00:00 -0500"), 0, "negative zone offset")
eq(N.parse_date("garbage"), nil, "unparsable date")
eq(N.format_time(N.parse_date("Thu, 03 Dec 2026 12:10:56 +0000"), 10 * 3600), "12-03 22:10", "local time")
eq(N.format_time(N.parse_date("Thu, 31 Dec 2026 23:30:00 +0000"), 3600), "01-01 00:30", "rolls over the year")
eq(N.format_time(N.parse_date("Thu, 29 Feb 2024 12:00:00 +0000"), 0), "02-29 12:00", "leap day")

-- clean
eq(N.clean("<![CDATA[As bitcoin wilts, there\226\128\153s a sector]]>"), "As bitcoin wilts, there's a sector", "CDATA and curly apostrophe")
eq(N.clean("A &amp; B &lt;C&gt; &quot;D&quot; &#8217;E&#39;"), "A & B <C> \"D\" 'E'", "entities")
eq(N.clean("\226\128\156Quoted\226\128\157 \226\128\148 dash\226\128\166"), "\"Quoted\" - dash...", "typographic punctuation")
eq(N.clean("caf\195\169  \n spaced"), "caf? spaced", "other non-ASCII and whitespace")
eq(N.clean("x <b>bold</b> &lt;i&gt;it&lt;/i&gt; y", true), "x bold it y", "markup removed from summaries")
eq(N.clean("price <$50k now"), "price <$50k now", "a lone < in a title stays")

-- parse_rss: fields, quality filter, count
local function item(title, extra)
  return "<item><title>" .. title .. "</title>" .. (extra or "") .. "</item>"
end
local rss = "<?xml version=\"1.0\"?><rss><channel><title>CoinDesk: Bitcoin, Ethereum, Crypto News</title>" ..
  item("<![CDATA[First &amp; best headline here]]>",
    "<description><![CDATA[<p>The <b>summary</b> text.</p>]]></description><dc:creator><![CDATA[Ada Writer]]></dc:creator>" ..
    "<category><![CDATA[Markets]]></category><category>News</category><pubDate>Thu, 03 Dec 2026 12:10:56 +0000</pubDate>") ..
  item("Second headline of the day", "<category>Policy</category>") ..
  item("Live updates: bitcoin nosedives again", "<category>Markets</category><category>Live News</category>") ..
  item("Sponsored story about a token", "<category>Sponsored Content</category>") ..
  item("Short one") ..
  item("<![CDATA[   ]]>") ..
  "<item><pubDate>Thu, 03 Dec 2026 11:00:00 +0000</pubDate></item>" ..
  item("Second headline of the day!", "<category>Tech</category>") ..
  item("Third headline, date is bad", "<pubDate>bad</pubDate>") ..
  item("Fourth headline of the feed") ..
  "</channel></rss>"
local items = N.parse_rss(rss, 3)
eq(#items, 3, "limited to count")
eq(items[1].title, "First & best headline here", "title")
eq(items[1].epoch, N.parse_date("Thu, 03 Dec 2026 12:10:56 +0000"), "epoch")
eq(items[1].summary, "The summary text.", "summary")
eq(items[1].author, "Ada Writer", "author")
eq(items[1].section, "Markets", "section is the first category")
eq(items[2].title, "Second headline of the day", "live, sponsored, short, blank and title-less items skipped")
eq(items[2].section, "Policy", "section")
eq(items[3].title, "Third headline, date is bad", "near-duplicate title skipped")
eq(items[3].epoch, nil, "bad date has no epoch")
eq(items[3].summary, "", "missing summary")
eq(#N.parse_rss(rss), 4, "everything left by default")
eq(N.parse_rss("<rss><channel><title>x</title></channel></rss>"), nil, "no items")
eq(N.parse_rss(nil), nil, "non-string body")

-- today / count_today: local dates, newest first, midnight, fallback
local function at(date, time) return N.parse_date(date .. " " .. time .. " +0000") end
local feed = {
  {title = "newest", epoch = at("Thu, 03 Dec 2026", "13:30:00")},   -- 23:30 local (+10)
  {title = "earlier today", epoch = at("Thu, 03 Dec 2026", "05:00:00")},   -- 15:00 local
  {title = "no date"},
  {title = "just before local midnight", epoch = at("Wed, 02 Dec 2026", "13:59:00")},   -- 23:59 on the 2nd
  {title = "yesterday", epoch = at("Wed, 02 Dec 2026", "01:00:00")},
}
local now = at("Thu, 03 Dec 2026", "13:45:00")
local today = N.today(feed, now, 10 * 3600)
eq(#today, 2, "local date, not UTC date")
eq(today[1].title, "newest", "newest first")
eq(today[2].title, "earlier today", "second")
eq(N.count_today(feed, now, 10 * 3600), 2, "count")
eq(N.count_today(feed, now, 0), 2, "UTC: the 3rd holds two items too")
eq(N.today(feed, at("Thu, 03 Dec 2026", "14:05:00"), 10 * 3600)[1].title, "newest", "after local midnight")
eq(#N.today(feed, at("Fri, 04 Dec 2026", "03:00:00"), 10 * 3600), 3, "no item today: the newest three")
eq(#N.today({}, now, 0), 0, "empty feed")

-- page_seconds: a floor of 2 s, otherwise 0.8 s plus the characters at 17 per second
eq(N.page_seconds("short"), 2, "short pages stay the minimum")
assert(math.abs(N.page_seconds(string.rep("x", 34)) - 2.8) < 1e-9, "34 characters: 0.8 + 2.0 s")
assert(math.abs(N.page_seconds(string.rep("x", 51)) - 3.8) < 1e-9, "51 characters: 0.8 + 3.0 s")

-- plan_cycle: page_secs[i] is the list of page durations of headline i
local function sum_sec(plan, item)
  local total = 0
  for _, step in ipairs(plan.steps) do if item == nil or step.item == item then total = total + step.sec end end
  return total
end
local plan = N.plan_cycle({{3}, {3}, {3}, {3}}, 60)
eq(plan.k, 4, "everything fits")
eq(#plan.steps, 4, "one-page headlines are one step each")
eq(plan.steps[1].sec, 15, "slot is 60 / K")
plan = N.plan_cycle({{2.5, 2.5}, {3, 3, 3}}, 60)
eq(plan.k, 2, "two headlines")
eq(sum_sec(plan, 1), 30, "slot of 30 s is filled for the first headline")
eq(sum_sec(plan, 2), 30, "and the second")
eq(plan.steps[1].page, 1, "starts at page 1")
eq(plan.steps[2].page, 2, "then the next page")
eq(plan.steps[3].page, 1, "and wraps to repeat")
eq(plan.steps[3].item, 1, "still the same headline")
eq(plan.steps[1].sec, 2.5, "pages keep their own durations")
-- A slot is never shorter than one pass, even if that overruns 60 s / K.
plan = N.plan_cycle({{4, 4, 4, 4}}, 10)
eq(sum_sec(plan, 1), 16, "one pass of 16 s inside a 10 s slot")
-- The last page of a pass stays on for the rest of the slot.
plan = N.plan_cycle({{3, 3}}, 20)
eq(sum_sec(plan), 20, "fills 20 s: three passes and a longer last page")
eq(plan.steps[#plan.steps].sec, 5, "last page of the last pass: 3 + 2 s")
-- Too many headlines for one minute: only the newest that fit, never cut short.
local many = {}
for i = 1, 20 do many[i] = {3, 3, 3} end
plan = N.plan_cycle(many, 60)
eq(plan.k, 6, "six nine-second headlines fill a minute")
eq(#plan.steps, 18, "one pass each")
eq(plan.steps[#plan.steps].item, 6, "ends on the last of them")
eq(N.plan_cycle({{3, 3, 3, 3, 3, 3, 3, 3, 3}}, 10).k, 1, "a long headline always gets a slot")
eq(N.plan_cycle({}, 60).k, 0, "no headlines")
plan = N.plan_cycle(many, 60, 5)
eq(plan.k, 5, "at most max_items headlines")
eq(sum_sec(plan, 1), 12, "each gets 60 s / 5")
eq(N.plan_cycle({{3}, {3}}, 60, 5).k, 2, "fewer than max_items")

print("test_news: ok")
