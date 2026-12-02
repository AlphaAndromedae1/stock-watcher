"""Logs today's technical rating for every catalog name, using the same rules as the app.
Each run adds one row per name for the latest trading day. Rows that are already in the file are skipped.
If Yahoo rate-limits the run, it stops after four names in a row and keeps what it has; the next run carries on.

Usage: python3 scripts/signal-log/log_signals.py --out signals.csv [--existing signals.csv]"""
import argparse, csv, json, os, sys, time, datetime as dt
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib, tech

FIELDS = ["date", "symbol", "votes", "osc_avg", "ma_avg", "avg", "rec", "flow", "setups", "close", "logged_at"]
MIN_BARS = 200          # the app's minimumBars
STOP_AFTER_LIMITED = 4  # consecutive rate-limited names before the run stops
EXIT_RATE_LIMITED = 3  # exit status for a run that stopped on rate limits

def write_rows(path, rows):
    rows.sort(key=lambda r: (r["date"], r["symbol"]))
    with open(path, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS)
        w.writeheader()
        w.writerows(rows)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--existing", default=None)
    ap.add_argument("--raw-dir", default=None, help="test only: read saved chart files instead of fetching")
    args = ap.parse_args()

    rows = []
    if args.existing and os.path.exists(args.existing):
        rows = list(csv.DictReader(open(args.existing)))
    seen = {(r["date"], r["symbol"]) for r in rows}

    now = dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")
    added = 0
    limited_in_a_row = 0
    stopped_by_limit = False
    fetch_failures = 0
    for sym in lib.catalog_symbols():
        try:
            doc = (json.load(open(os.path.join(args.raw_dir, sym.replace("^", "IDX_") + ".json")))
                   if args.raw_dir else lib.fetch_chart(sym, "1y"))
            bars = lib.parse_bars(doc)
            bars, known = lib.drop_unfinished_bar(doc, bars)
            if not known:
                print(f"warning {sym}: the chart gives no session times, so its last bar is kept as it is", flush=True)
            limited_in_a_row = 0
        except lib.RateLimited:
            limited_in_a_row += 1
            print(f"rate limited on {sym} ({limited_in_a_row} in a row)", flush=True)
            if limited_in_a_row >= STOP_AFTER_LIMITED:
                stopped_by_limit = True
                print("Yahoo is rate-limiting this run, so stopping here. Rows gathered so far are saved. The later "
                      "runs the same evening retry the names that are missing.", flush=True)
                break
            continue
        except Exception as e:
            fetch_failures += 1
            print(f"skip {sym}: {e}", flush=True)
            continue
        if len(bars) < MIN_BARS:
            print(f"skip {sym}: {len(bars)} days of history", flush=True)
            continue
        day = bars[-1]["date"].isoformat()
        if (day, sym) in seen:
            continue
        closes = [b["c"] for b in bars]
        osc, mas, flow = tech.analyze(bars, fixed=True)
        avg = tech.summary(osc, mas)
        rows.append({"date": day, "symbol": sym, "votes": len(osc) + len(mas),
                     "osc_avg": round(sum(s for _, _, s in osc) / len(osc), 6) if osc else "",
                     "ma_avg": round(sum(s for _, _, s in mas) / len(mas), 6) if mas else "",
                     "avg": round(avg, 6), "rec": tech.recommendation(avg),
                     "flow": {1: "accumulating", 0: "neutral", -1: "distributing"}[flow],
                     "setups": "|".join(tech.setups(bars)), "close": closes[-1], "logged_at": now})
        seen.add((day, sym))
        added += 1
        write_rows(args.out, rows)   # saved after every name, so a stopped run keeps what it has
        print(f"{sym} {day} {tech.recommendation(avg)} ({avg:+.3f})", flush=True)
        if not args.raw_dir:
            time.sleep(3)            # spread the requests out, so Yahoo doesn't rate-limit the run

    write_rows(args.out, rows)
    print(f"added {added} rows, {len(rows)} in total", flush=True)
    if stopped_by_limit or (added == 0 and fetch_failures > 0):
        # A visible failure, so a day with nothing logged never looks like a success.
        print(f"failed: {fetch_failures} fetch failures, stopped on rate limits: {stopped_by_limit}", flush=True)
        sys.exit(EXIT_RATE_LIMITED)

if __name__ == "__main__":
    main()
