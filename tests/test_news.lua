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

-- parse_rss
local rss = [==[<?xml version="1.0"?><rss><channel>
<title>CoinDesk: Bitcoin, Ethereum, Crypto News</title>
<item><title><![CDATA[First &amp; best]]></title><pubDate>Thu, 03 Dec 2026 12:10:56 +0000</pubDate></item>
<item><title>Second</title></item>
<item><title><![CDATA[   ]]></title></item>
<item><pubDate>Thu, 03 Dec 2026 11:00:00 +0000</pubDate></item>
<item><title>Third</title><pubDate>bad</pubDate></item>
<item><title>Fourth</title></item>
</channel></rss>]==]
local items = N.parse_rss(rss, 3)
eq(#items, 3, "limited to count, blank and title-less items skipped")
eq(items[1].title, "First & best", "first title")
eq(items[1].epoch, N.parse_date("Thu, 03 Dec 2026 12:10:56 +0000"), "first epoch")
eq(items[2].title, "Second", "item without a date")
eq(items[2].epoch, nil, "no epoch")
eq(items[3].title, "Third", "bad date")
eq(items[3].epoch, nil, "bad date has no epoch")
eq(N.parse_rss("<rss><channel><title>x</title></channel></rss>"), nil, "no items")
eq(N.parse_rss(nil), nil, "non-string body")

print("test_news: ok")
