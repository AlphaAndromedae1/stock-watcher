# Do the app's Buy and Sell ratings predict the next 20 trading days?

Result of `backtest_tiers.py` on the 70 names in the TSX catalogue, 2021-10-19 to 2026-11-05 (1,268 days, 88,279
rating-days).

## Answer

No reliable edge. Across the full sample the Buy tiers (Strong Buy and Buy) did **worse** than the Sell tiers
(Sell and Strong Sell) by 0.10% over 20 days. On the 64 non-overlapping days the gap is -0.04%. The sign flips from
year to year, and the rank correlation between the average vote and the next 20 days' excess return is about zero.

| Tier | n | Mean 20-day excess return | Hit rate |
|---|---:|---:|---:|
| Strong Buy | 23,981 | -0.099% | 49.1% |
| Buy | 22,501 | +0.014% | 48.8% |
| Neutral | 6,807 | +0.020% | 48.6% |
| Sell | 20,001 | +0.087% | 48.7% |
| Strong Sell | 14,989 | +0.011% | 49.2% |

Buy minus Sell, by year: 2021 +0.21%, 2022 +0.20%, 2023 -0.33%, 2024 -0.17%, 2025 +0.42%, 2026 -0.77%.

Information coefficient (per-day rank correlation of the average vote with the excess return): -0.003 over all days;
-0.004 on the non-overlapping days (t = -0.21 on 64 days).

Setups: breakout20, reclaimMA20 and oversoldBounce show no edge. bullFlag shows +0.44% excess (50.1% hit) on 2,554
signal-days. That is a single tag, unadjusted for the number of tags tested.

### Permutation test

Ratings were shuffled across names within each day, 1,000 times, to get the spread expected by chance. The observed
Buy-minus-Sell spread of -0.099% sits about two standard deviations below the shuffled mean (sd 0.048%). Two-sided
p = 0.03, one-sided p = 0.98. The overlapping 20-day windows make this p-value optimistic, and the non-overlapping
spread is only -0.04%, so the sign is weak evidence and the effect is small. Either way, the rating does not show a
Buy advantage.

## Method

- **Rating:** rebuilt on each day D from the trailing year of raw daily bars ending on D, the window the app's
  `range=1y` request gives. Uses the Python port in `tech.py` (`fixed=True`, the same mode the logger uses).
- **Outcome:** enter at the adjusted open on D+1, exit at the adjusted close on D+20 (adjusted with Yahoo's
  dividend/split factor). The horizon of 20 days was fixed before the run.
- **Excess return:** the outcome minus the mean outcome of all names rated on the same day. Days with fewer than 20
  names are dropped.
- **No look-ahead:** the rating for D uses bars up to and including D only.

## Validation of the harness

- **Replay vs the phone's log, 2026-12-02:** the phone logged all 70 names for that day. The replayed recommendation
  matches for 70 of 70 names. The average vote matches exactly for 68 of 70. The other two (TFII.TO, WN.TO) differ by
  one indicator's vote, and the closes match exactly. WN.TO's OBV is only about 28,000 shares from flipping, so a
  volume revision after the close would explain it. The phone does not store volume, so this can't be confirmed.
- **Port vs Swift test vector:** `AnalysisTests.testStochasticsAreCountedInTheRating` expects 28 votes for a synthetic
  300-bar series. The Python port gives 28, with both stochastics counted.
- **Final bars:** all 70 saved files were written between 18:47 and 18:55 Toronto on 2026-12-03, after the close and after the 16:30 margin. Judged at save time, no file's newest bar is unfinished, so none is dropped.
- **Prices:** the phone's adjusted prices agree with Yahoo's history up to a per-name, per-month factor, which is the
  dividend adjustment. Within each name-month the factor is constant (median spread 0.0).

## Limits

- **Survivorship:** the 70 names are today's catalogue. Delisted or removed names are missing, which tends to flatter
  any strategy.
- **Costs:** no commissions, spreads or slippage. Ratings flip often, so turnover is high, and costs would make any
  small gap worse.
- **Sample:** 70 names over about five years. Overlapping 20-day windows reduce the effective sample size.
- **Data:** volume and high/low come from Yahoo's current history, which can be revised after the close.
- **Alerts are not tested here.** The app's rating alerts fire on the rating level (Buy or Strong Buy, or Sell or Strong Sell) with a 6-hour debounce, and they rate the candles that include today's unfinished bar. Intraday alert ratings are therefore not what this backtest measures.
- **Not financial advice.** This tests the app's own rule on past data. It does not show that the rule will work in
  the future.

## How to rerun

Download one Yahoo daily chart JSON per catalogue symbol into a folder, then:

```bash
python3 scripts/signal-log/backtest_tiers.py --raw DIR
```

The phone's signal log is not needed for the backtest. It is only needed to check the harness against the app.

## Follow-up checks (exploratory)

These were run after the main result. No thresholds were changed.

- **Newey-West t-stat on the daily Buy-minus-Sell spread** (1,267 days, lag 19 for the overlapping 20-day outcomes):
  mean -0.086%, standard error 0.277%, t = -0.31. At 80% power and a 5% two-sided test, the smallest effect this sample
  can detect is about 2.8 standard errors, roughly 0.8%. An earlier draft of this summary said 0.3%, which was wrong.
- **Rank correlation (IC) by group**, daily, Newey-West: full rating -0.003 (t -0.22); oscillators only -0.0005 (t -0.07);
  moving averages only +0.0001 (t +0.01). Neither group has a signal, and they don't cancel: the two group averages
  are positively correlated across names (+0.40).
- **Tier flip rate:** a name changes tier between consecutive trading days 44.5% of the time. Any rule built on these
  tiers would carry heavy turnover, and costs would be large.
- **Ichimoku:** the rule could not be checked against TradingView's published Technical Ratings text, because that site
  could not be reached from this environment. The base-line vote is one of 28 votes, so it moves the average by at most
  0.07 on the -1 to +1 scale. It can't create an edge on its own.
