"""Logs today's technical rating for every catalog name, using the same rules as the app.
Each run adds one row per name for the latest trading day. Rows that are already in the file are skipped.

Usage: python3 scripts/signal-log/log_signals.py --out signals.csv [--existing signals.csv]"""
import argparse, csv, json, os, sys, time, datetime as dt
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib, tech

FIELDS = ["date", "symbol", "votes", "osc_avg", "ma_avg", "avg", "rec", "flow", "setups", "close", "logged_at"]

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
    for sym in lib.catalog_symbols():
        try:
            doc = (json.load(open(os.path.join(args.raw_dir, sym.replace("^", "IDX_") + ".json")))
                   if args.raw_dir else lib.fetch_chart(sym, "1y"))
            bars = lib.parse_bars(doc)
        except Exception as e:
            print(f"skip {sym}: {e}", flush=True)
            time.sleep(1.5)
            continue
        if len(bars) < tech_minimum():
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
        if not args.raw_dir:
            time.sleep(1.5)  # spread the requests out, so Yahoo doesn't rate-limit the run
        print(f"{sym} {day} {tech.recommendation(avg)} ({avg:+.3f})", flush=True)

    rows.sort(key=lambda r: (r["date"], r["symbol"]))
    with open(args.out, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS)
        w.writeheader()
        w.writerows(rows)
    print(f"added {added} rows, {len(rows)} in total", flush=True)

def tech_minimum():
    return 200   # the app's minimumBars

if __name__ == "__main__":
    main()
