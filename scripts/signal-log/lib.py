"""Shared helpers for the signal log: Yahoo chart fetches, bar parsing, and the TSX catalog."""
import json, os, re, time, datetime as dt, urllib.request, urllib.parse, urllib.error

UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
HERE = os.path.dirname(os.path.abspath(__file__))
CATALOG = os.path.join(HERE, "..", "..", "StockWatcher", "Shared", "TSX", "TSXSymbols.swift")

def catalog_symbols():
    text = open(CATALOG).read()
    return re.findall(r'\.init\(symbol: "([^"]+)"', text)

HOSTS = ["query1.finance.yahoo.com", "query2.finance.yahoo.com"]

class RateLimited(Exception):
    """Yahoo answered 429 on every host we tried."""

def fetch_chart(symbol, rng):
    """One daily chart request, the same endpoint the app uses. Tries query1, then query2, with a short pause after each
    rate-limit answer. Raises RateLimited when every host says 429, so the caller can stop early."""
    last_error = None
    for host in HOSTS:
        url = (f"https://{host}/v8/finance/chart/" + urllib.parse.quote(symbol)
               + f"?range={rng}&interval=1d&includePrePost=false&events=div%2Csplit")
        for attempt in range(2):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
                with urllib.request.urlopen(req, timeout=30) as r:
                    return json.load(r)
            except urllib.error.HTTPError as e:
                last_error = e
                if e.code != 429:
                    raise
                time.sleep(4 * (attempt + 1))
            except (urllib.error.URLError, TimeoutError) as e:
                last_error = e
                time.sleep(3)
    if isinstance(last_error, urllib.error.HTTPError) and last_error.code == 429:
        raise RateLimited(symbol)
    raise last_error

def parse_bars(doc):
    """Bars in date order, like the app: a bar with a null open, high, low or close is dropped, and null volume is 0.
    Each bar also carries the dividend/split factor (adjusted close / close) for return maths."""
    res = doc["chart"]["result"][0]
    ts = res["timestamp"]
    q = res["indicators"]["quote"][0]
    adj = res["indicators"].get("adjclose", [{}])[0].get("adjclose", [None] * len(ts))
    bars = []
    last_f = 1.0
    for i, t in enumerate(ts):
        o, h, l, c = q["open"][i], q["high"][i], q["low"][i], q["close"][i]
        if None in (o, h, l, c):
            continue
        a = adj[i]
        if a is None:
            f = last_f
        else:
            f = a / c
            last_f = f
        bars.append({"date": dt.datetime.fromtimestamp(t, dt.timezone.utc).date(),
                     "o": o, "h": h, "l": l, "c": c, "v": q["volume"][i] or 0.0, "f": f})
    return bars


def drop_unfinished_bar(doc, bars, now_ts=None):
    """The chart's last bar is today's session while that session is still trading, so its close isn't final yet.
    Drop that bar until the session has closed. Uses the chart's own session times, so holidays and daylight saving
    are handled. Returns (bars, known), where known is False when the chart doesn't give session times."""
    meta = doc["chart"]["result"][0].get("meta", {})
    regular = (meta.get("currentTradingPeriod") or {}).get("regular") or {}
    start, end = regular.get("start"), regular.get("end")
    if not bars or start is None or end is None:
        return bars, False
    now_ts = time.time() if now_ts is None else now_ts
    if now_ts >= end:
        return bars, True
    session_date = dt.datetime.fromtimestamp(start, dt.timezone.utc).date()
    if bars[-1]["date"] >= session_date:
        return bars[:-1], True
    return bars, True
