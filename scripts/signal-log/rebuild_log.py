"""Rebuilds the signal log from Yahoo's past prices, so nobody has to press Log now.

Downloads 5 years of daily bars per catalogue name, then rates every trading day from --since onwards with the same
trailing-year window the app uses. Names that fail to download are listed and the exit status is 1. Four rate-limited names in a row stop the run.

Usage:
  python3 scripts/signal-log/rebuild_log.py --raw DIR --since 2026-12-02 --out log.csv
  python3 scripts/signal-log/score_signals.py --log log.csv --raw-dir DIR
  Files already in DIR are reused, so a second run only retries the names that are missing. Use a new DIR each month.
"""
import argparse, bisect, csv, datetime as dt, json, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib, tech

MIN_BARS = 200          # the app's minimumBars
STOP_AFTER_LIMITED = 4  # rate-limited names in a row before the run stops


def download(raw, sym):
    path = os.path.join(raw, sym.replace("^", "IDX_") + ".json")
    if not os.path.exists(path):
        doc = lib.fetch_chart(sym, "5y")
        lib.parse_bars(doc)   # an unreadable reply is not saved
        with open(path, "w") as f:
            json.dump(doc, f)
    return path


def rate(path, sym, since):
    doc = json.load(open(path))
    bars, _ = lib.drop_unfinished_bar(doc, lib.parse_bars(doc), now_ts=os.path.getmtime(path))
    dates = [b["date"] for b in bars]
    for i in range(bisect.bisect_left(dates, since), len(bars)):
        window = bars[bisect.bisect_right(dates, dates[i] - dt.timedelta(days=365), 0, i + 1):i + 1]
        if len(window) < MIN_BARS:
            continue
        osc, mas, _ = tech.analyze(window, fixed=True)
        avg = tech.summary(osc, mas)
        yield {"date": dates[i].isoformat(), "symbol": sym, "rec": tech.recommendation(avg), "avg": f"{avg:.6f}"}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", required=True)
    ap.add_argument("--since", required=True, type=dt.date.fromisoformat)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    os.makedirs(args.raw, exist_ok=True)

    rows, missing = [], []
    limited_in_a_row = 0
    for sym in lib.catalog_symbols():
        if limited_in_a_row >= STOP_AFTER_LIMITED:
            missing.append(sym)   # Yahoo is refusing this run, so stop asking
            continue
        try:
            path = download(args.raw, sym)
            limited_in_a_row = 0
        except Exception as e:
            limited_in_a_row = limited_in_a_row + 1 if isinstance(e, lib.RateLimited) else 0
            missing.append(sym)
            print(f"failed {sym}: {e!r}", flush=True)
            continue
        rows += rate(path, sym, args.since)
    rows.sort(key=lambda r: (r["date"], r["symbol"]))
    with open(args.out, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=["date", "symbol", "rec", "avg"])
        w.writeheader()
        w.writerows(rows)
    days = sorted({r["date"] for r in rows})
    print(f"{len(rows)} ratings, {len({r['symbol'] for r in rows})} names, {len(days)} days "
          f"({days[0]} to {days[-1]}), names missing: {', '.join(missing) or 'none'}" if rows else "no ratings")
    sys.exit(1 if missing or not rows else 0)


if __name__ == "__main__":
    main()
