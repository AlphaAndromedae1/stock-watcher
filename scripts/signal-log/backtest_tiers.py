"""Backtests the app's technical rating tiers (Strong Buy … Strong Sell) on daily history.

For every name and every day D with a full year of history behind it, the rating is rebuilt from the trailing year of
bars ending on D, the same window as the app's range=1y request, using the Python port in tech.py. The outcome is the
trade the logger describes: enter at the adjusted open of D+1, exit at the adjusted close of D+20, and take the excess
over the same-day average of all names. Only days with at least MIN_NAMES names with a complete outcome are used.

Usage:
  python3 scripts/signal-log/backtest_tiers.py --raw DIR [--shuffles 1000]
  DIR holds one Yahoo chart JSON per symbol (name.json, ^ written as IDX_), fetched with range=5y or a period request.

Statistics: overlapping outcomes are reported for the full sample, and the non-overlapping sample (every 20th day) is
reported as a cross-check. The permutation test shuffles ratings across names within each day. The information
coefficient is the per-day rank correlation between the average vote and the excess return.
"""
import argparse, bisect, collections, datetime as dt, glob, json, math, multiprocessing, os, random, statistics as st, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib, tech

H = 20            # horizon in trading days, fixed before the run
MIN_NAMES = 20    # a day counts only with this many names that have an outcome
TIERS = ["Strong Buy", "Buy", "Neutral", "Sell", "Strong Sell"]
BUY, SELL = ("Strong Buy", "Buy"), ("Sell", "Strong Sell")


def load_all(raw):
    data = {}
    for fn in sorted(glob.glob(os.path.join(raw, "*.json"))):
        sym = os.path.basename(fn)[:-5].replace("IDX_", "^")
        doc = json.load(open(fn))
        bars = lib.parse_bars(doc)
        bars, _ = lib.drop_unfinished_bar(doc, bars, now_ts=os.path.getmtime(fn))   # judged as of when it was saved
        data[sym] = bars
    return data


def replay_symbol(item):
    sym, bars = item
    dates = [b["date"] for b in bars]
    rows = []
    for i in range(len(bars)):
        if i + H >= len(bars):
            break
        cutoff = dates[i] - dt.timedelta(days=365)
        j = bisect.bisect_right(dates, cutoff, 0, i + 1)
        window = bars[j:i + 1]
        if len(window) < 200:
            continue
        osc, mas, _ = tech.analyze(window, fixed=True)
        avg = tech.summary(osc, mas)
        entry = bars[i + 1]["o"] * bars[i + 1]["f"]
        exit_ = bars[i + H]["c"] * bars[i + H]["f"]
        rows.append(dict(date=dates[i], sym=sym, avg=avg, rec=tech.recommendation(avg),
                         setups=tech.setups(window), ret=exit_ / entry - 1))
    return rows


def spread(rs):
    b = [r["ex"] for r in rs if r["rec"] in BUY]
    s = [r["ex"] for r in rs if r["rec"] in SELL]
    return st.mean(b) - st.mean(s), len(b), len(s)


def tier_table(rs, title):
    print(f"\n{title}")
    print(f"{'tier':<12}{'n':>8}{'mean excess %':>16}{'median %':>11}{'hit %':>8}")
    for t in TIERS:
        v = [r["ex"] for r in rs if r["rec"] == t]
        if v:
            print(f"{t:<12}{len(v):>8}{st.mean(v)*100:>16.3f}{st.median(v)*100:>11.3f}"
                  f"{sum(x > 0 for x in v)/len(v)*100:>8.1f}")


def rank(xs):
    order = sorted(range(len(xs)), key=lambda i: xs[i])
    out = [0.0] * len(xs)
    for pos, i in enumerate(order):
        out[i] = pos
    return out


def spearman(a, b):
    ra, rb = rank(a), rank(b)
    n = len(a)
    ma, mb = sum(ra) / n, sum(rb) / n
    cov = sum((x - ma) * (y - mb) for x, y in zip(ra, rb))
    va = math.sqrt(sum((x - ma) ** 2 for x in ra))
    vb = math.sqrt(sum((y - mb) ** 2 for y in rb))
    return cov / (va * vb) if va and vb else 0.0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", required=True)
    ap.add_argument("--shuffles", type=int, default=1000)
    args = ap.parse_args()

    data = load_all(args.raw)
    with multiprocessing.Pool(max(1, os.cpu_count() or 1)) as pool:
        rows = [r for part in pool.map(replay_symbol, list(data.items())) for r in part]

    by_day = collections.defaultdict(list)
    for r in rows:
        by_day[r["date"]].append(r)
    days = sorted(d for d, rs in by_day.items() if len(rs) >= MIN_NAMES)
    for d in days:
        m = st.mean(r["ret"] for r in by_day[d])
        for r in by_day[d]:
            r["ex"] = r["ret"] - m
    R = [r for d in days for r in by_day[d]]
    print(f"names {len(data)}; days used {len(days)} ({days[0]} .. {days[-1]}); signal-days {len(R)}")

    tier_table(R, "ALL DAYS (overlapping 20-day outcomes)")
    obs, nb, ns = spread(R)
    print(f"Buy tier minus Sell tier: {obs*100:+.3f}%  (n buy {nb}, n sell {ns})")

    random.seed(1)
    perm = []
    for _ in range(args.shuffles):
        pb, ps = [], []
        for d in days:
            rs = by_day[d]
            recs = [r["rec"] for r in rs]
            random.shuffle(recs)
            for r, rec in zip(rs, recs):
                if rec in BUY:
                    pb.append(r["ex"])
                elif rec in SELL:
                    ps.append(r["ex"])
        perm.append(st.mean(pb) - st.mean(ps))
    p_one = sum(x >= obs for x in perm) / len(perm)
    p_two = sum(abs(x) >= abs(obs) for x in perm) / len(perm)
    print(f"permutation ({args.shuffles} within-day shuffles): null mean {st.mean(perm)*100:+.3f}%, "
          f"sd {st.pstdev(perm)*100:.3f}%; p one-sided {p_one:.3f}; two-sided {p_two:.3f}")

    sel = days[::H]
    no = [r for d in sel for r in by_day[d]]
    tier_table(no, f"NON-OVERLAPPING (every {H}th day, {len(sel)} days)")
    s2, nb2, ns2 = spread(no)
    print(f"Buy minus Sell, non-overlapping: {s2*100:+.3f}%  (n buy {nb2}, n sell {ns2})")

    print("\nBuy minus Sell by year (overlapping):")
    by_year = collections.defaultdict(list)
    for r in R:
        by_year[r["date"].year].append(r)
    for y in sorted(by_year):
        s, b, s_n = spread(by_year[y])
        print(f"  {y}: {s*100:+.3f}%  (buy n={b}, sell n={s_n})")

    ic_all = [spearman([r["avg"] for r in by_day[d]], [r["ex"] for r in by_day[d]]) for d in days]
    ic_no = [spearman([r["avg"] for r in by_day[d]], [r["ex"] for r in by_day[d]]) for d in sel]
    t = st.mean(ic_no) / (st.stdev(ic_no) / math.sqrt(len(ic_no))) if len(ic_no) > 1 else float("nan")
    print(f"\nIC, average vote vs excess return: all days {st.mean(ic_all):+.4f}; "
          f"non-overlapping {st.mean(ic_no):+.4f} (t {t:+.2f}, {len(ic_no)} days)")

    print("\nSetups (overlapping; a name can carry several):")
    tags = collections.defaultdict(list)
    for r in R:
        for tag in r["setups"]:
            tags[tag].append(r["ex"])
    for tag, v in sorted(tags.items()):
        print(f"  {tag:<18} n={len(v):>6}  mean excess {st.mean(v)*100:+.3f}%  hit {sum(x > 0 for x in v)/len(v)*100:.1f}%")


if __name__ == "__main__":
    main()
