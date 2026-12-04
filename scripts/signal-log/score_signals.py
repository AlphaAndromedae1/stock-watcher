"""Scores logged ratings. For each logged day D, the trade enters at the adjusted open of the next trading day and exits
at the adjusted close 20 trading days after D. The excess return is that return minus the average of all names logged
on the same day. Signals whose 20 days haven't elapsed yet are counted as pending.

Usage: python3 scripts/signal-log/score_signals.py --log signals.csv [--raw-dir DIR | --prices DIR]
  --raw-dir reads saved chart files (name.json, ^ written as IDX_) instead of fetching, for checking against the replay.
  --prices reads the phone's price files (prices-YYYY-MM.csv: date,symbol,open,close) and makes no network requests.
  Phone prices are adjusted for dividends and splits as of the phone's last run, so an ex-dividend date after that run
  is not yet in the older rows of its file."""
import argparse, csv, json, os, sys, time, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib

H = 20

def load_phone_prices(folder):
    """All prices-*.csv files in the folder, as {symbol: {date: (open, close)}}. Duplicate rows are read once."""
    out = collections.defaultdict(dict)
    for name in sorted(os.listdir(folder)):
        if not (name.startswith("prices-") and name.endswith(".csv")):
            continue
        with open(os.path.join(folder, name)) as f:
            for r in csv.DictReader(f):
                out[r["symbol"]][r["date"]] = (float(r["open"]), float(r["close"]))
    return out

def series_for(sym, raw_dir, phone_prices=None):
    if phone_prices is not None:
        days = phone_prices.get(sym, {})
        order = sorted(days)
        return days, order
    saved_at = None   # a live fetch is judged as of now
    if raw_dir:
        path = os.path.join(raw_dir, sym.replace("^", "IDX_") + ".json")
        doc = json.load(open(path))
        saved_at = os.path.getmtime(path)   # a saved file is judged as of when it was saved
    else:
        doc = lib.fetch_chart(sym, "5y")
    bars = lib.parse_bars(doc)
    # Today's bar is still trading until the session closes, so it can't be an exit.
    bars, _ = lib.drop_unfinished_bar(doc, bars, now_ts=saved_at)
    return {b["date"].isoformat(): (b["o"] * b["f"], b["c"] * b["f"]) for b in bars}, [b["date"].isoformat() for b in bars]

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--log", required=True)
    ap.add_argument("--raw-dir", default=None)
    ap.add_argument("--prices", default=None, help="folder with the phone's prices-*.csv files; no network requests")
    args = ap.parse_args()
    phone_prices = load_phone_prices(args.prices) if args.prices else None

    rows = list(csv.DictReader(open(args.log)))
    by_sym = collections.defaultdict(list)
    for r in rows:
        by_sym[r["symbol"]].append(r)

    outcome = {}   # (date, symbol) -> excess return
    pending = 0
    raw_by_sym = {}
    stopped = False
    for sym, srows in by_sym.items():
        try:
            prices, order = series_for(sym, args.raw_dir, phone_prices)
        except lib.RateLimited:
            stopped = True
            print(f"rate limited on {sym}, so scoring stops here. Run again later; scored results so far are below.", flush=True)
            break
        except Exception as e:
            print(f"skip {sym}: {e}", flush=True)
            continue
        if not args.raw_dir and phone_prices is None:
            time.sleep(3)   # spread the requests out, so Yahoo doesn't rate-limit the scoring run
        pos = {d: i for i, d in enumerate(order)}
        for r in srows:
            i = pos.get(r["date"])
            if i is None or i + H >= len(order):
                pending += 1
                continue
            entry = prices[order[i + 1]][0]
            exit_ = prices[order[i + H]][1]
            outcome[(r["date"], sym)] = exit_ / entry - 1

    by_day = collections.defaultdict(list)
    for (d, s), ret in outcome.items():
        by_day[d].append(ret)
    day_mean = {d: sum(v) / len(v) for d, v in by_day.items()}

    buckets = collections.defaultdict(list)
    for r in rows:
        key = (r["date"], r["symbol"])
        if key in outcome:
            buckets[r["rec"]].append(outcome[key] - day_mean[r["date"]])
    print(f"scored {sum(len(v) for v in buckets.values())} signals, {pending} still pending (20 trading days not yet elapsed)"
          + ("  [INCOMPLETE: stopped on rate limits]" if stopped else ""))
    order_names = ["Strong Buy", "Buy", "Neutral", "Sell", "Strong Sell"]
    print(f"{'rating':<12}{'n':>8}{'mean excess %':>16}{'hit rate %':>13}")
    for name in order_names:
        v = buckets.get(name, [])
        if not v:
            print(f"{name:<12}{0:>8}")
            continue
        print(f"{name:<12}{len(v):>8}{sum(v)/len(v)*100:>16.3f}{sum(1 for x in v if x > 0)/len(v)*100:>13.1f}")
    buy = buckets.get("Strong Buy", []) + buckets.get("Buy", [])
    sell = buckets.get("Sell", []) + buckets.get("Strong Sell", [])
    if buy and sell:
        print(f"Buy tier minus Sell tier: {(sum(buy)/len(buy) - sum(sell)/len(sell))*100:+.3f}% "
              f"(day-to-day sampling: days overlap, so no t-stat is quoted here)")

if __name__ == "__main__":
    main()
