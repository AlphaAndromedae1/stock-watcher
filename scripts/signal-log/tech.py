"""Line-by-line port of Indicators.swift, TechnicalAnalyzer.swift and SetupScanner.swift.

NaN semantics match the Swift code, including sma(): its running sum is never reset after a NaN,
so sma() of a series that starts with NaN is NaN everywhere after that point.
"""
import math

NAN = float("nan")

def isfin(x):
    return x == x and x not in (float("inf"), float("-inf"))

def last_finite(a):
    for v in reversed(a):
        if isfin(v):
            return v
    return None

def last_two_finite(a):
    f = [v for v in a if isfin(v)]
    if len(f) < 2:
        return None
    return f[-2], f[-1]

def last_three_finite(a):
    f = [v for v in a if isfin(v)]
    if len(f) < 3:
        return None
    return f[-3], f[-2], f[-1]

def sma(src, period):
    n = len(src)
    out = [NAN] * n
    if period <= 0 or n < period:
        return out
    s = 0.0
    for i in range(n):
        s += src[i]
        if i >= period:
            s -= src[i - period]
        if i >= period - 1:
            out[i] = s / period
    return out

def sma_nan_safe(src, period):
    """Same as sma() but a window containing a NaN gives NaN, instead of poisoning every later value."""
    n = len(src)
    out = [NAN] * n
    if period <= 0 or n < period:
        return out
    for i in range(period - 1, n):
        w = src[i - period + 1:i + 1]
        if all(isfin(v) for v in w):
            out[i] = sum(w) / period
    return out

def ema(src, period):
    n = len(src)
    out = [NAN] * n
    start = next((i for i, v in enumerate(src) if isfin(v)), None)
    if period <= 0 or start is None or n - start < period:
        return out
    k = 2.0 / (period + 1)
    prev = 0.0
    for j in range(period):
        prev += src[start + j]
    prev /= period
    out[start + period - 1] = prev
    for i in range(start + period, n):
        v = src[i]
        if not isfin(v):
            out[i] = prev
            continue
        prev = (v - prev) * k + prev
        out[i] = prev
    return out

def wma(src, period):
    n = len(src)
    out = [NAN] * n
    if period <= 0 or n < period:
        return out
    denom = period * (period + 1) // 2
    for i in range(period - 1, n):
        s = 0.0
        ok = True
        for j in range(period):
            v = src[i - j]
            if not isfin(v):
                ok = False
                break
            s += v * (period - j)
        out[i] = s / denom if ok else NAN
    return out

def hma(src, period):
    half = max(1, period // 2)
    sqrtp = max(1, int(math.floor(math.sqrt(period) + 0.5)))
    wh = wma(src, half)
    wf = wma(src, period)
    raw = [2 * a - b if (isfin(a) and isfin(b)) else NAN for a, b in zip(wh, wf)]
    return wma(raw, sqrtp)

def vwma(closes, volumes, period):
    n = len(closes)
    out = [NAN] * n
    if period <= 0 or n < period or len(volumes) != n:
        return out
    for i in range(period - 1, n):
        pv = 0.0
        v = 0.0
        for j in range(period):
            pv += closes[i - j] * volumes[i - j]
            v += volumes[i - j]
        out[i] = pv / v if v > 0 else NAN
    return out

def rsi_value(g, l):
    return 100.0 if l == 0 else 100 - 100 / (1 + g / l)

def rsi(src, period=14):
    n = len(src)
    out = [NAN] * n
    if n <= period:
        return out
    gain = 0.0
    loss = 0.0
    for i in range(1, period + 1):
        ch = src[i] - src[i - 1]
        if ch >= 0:
            gain += ch
        else:
            loss -= ch
    ag = gain / period
    al = loss / period
    out[period] = rsi_value(ag, al)
    for i in range(period + 1, n):
        ch = src[i] - src[i - 1]
        g = ch if ch > 0 else 0.0
        l = -ch if ch < 0 else 0.0
        ag = (ag * (period - 1) + g) / period
        al = (al * (period - 1) + l) / period
        out[i] = rsi_value(ag, al)
    return out

def macd(src, fast=12, slow=26, signal=9):
    ef = ema(src, fast)
    es = ema(src, slow)
    line = [a - b if (isfin(a) and isfin(b)) else NAN for a, b in zip(ef, es)]
    sig = ema(line, signal)
    return line, sig

def stochastic(high, low, close, period=14, smooth_k=3, smooth_d=3, fixed=False):
    sma_fn = sma_nan_safe if fixed else sma
    n = len(close)
    raw = [NAN] * n
    if n < period:
        return sma_fn(raw, smooth_k), sma_fn(sma_fn(raw, smooth_k), smooth_d)
    for i in range(period - 1, n):
        hh = max(high[i - period + 1:i + 1])
        ll = min(low[i - period + 1:i + 1])
        raw[i] = 50.0 if hh - ll == 0 else (close[i] - ll) / (hh - ll) * 100
    k = sma_fn(raw, smooth_k)
    d = sma_fn(k, smooth_d)
    return k, d

def cci(high, low, close, period=20):
    n = len(close)
    out = [NAN] * n
    if n < period:
        return out
    tp = [(high[i] + low[i] + close[i]) / 3 for i in range(n)]
    smatp = sma(tp, period)
    for i in range(period - 1, n):
        if not isfin(smatp[i]):
            continue
        dev = 0.0
        for j in range(period):
            dev += abs(tp[i - j] - smatp[i])
        md = dev / period
        out[i] = 0.0 if md == 0 else (tp[i] - smatp[i]) / (0.015 * md)
    return out

def dmi(high, low, close, period=14):
    n = len(close)
    nan = [NAN] * n
    if n <= period * 2:
        return nan, nan, nan
    tr = [0.0] * n
    pdm = [0.0] * n
    mdm = [0.0] * n
    for i in range(1, n):
        up = high[i] - high[i - 1]
        down = low[i - 1] - low[i]
        pdm[i] = up if (up > down and up > 0) else 0.0
        mdm[i] = down if (down > up and down > 0) else 0.0
        tr[i] = max(high[i] - low[i], abs(high[i] - close[i - 1]), abs(low[i] - close[i - 1]))
    sm_tr = sum(tr[1:period + 1])
    sm_p = sum(pdm[1:period + 1])
    sm_m = sum(mdm[1:period + 1])
    pdi = [NAN] * n
    mdi = [NAN] * n
    dx = [NAN] * n

    def fill(i):
        p = 0.0 if sm_tr == 0 else 100 * sm_p / sm_tr
        m = 0.0 if sm_tr == 0 else 100 * sm_m / sm_tr
        pdi[i] = p
        mdi[i] = m
        s = p + m
        dx[i] = 0.0 if s == 0 else 100 * abs(p - m) / s

    fill(period)
    for i in range(period + 1, n):
        sm_tr = sm_tr - sm_tr / period + tr[i]
        sm_p = sm_p - sm_p / period + pdm[i]
        sm_m = sm_m - sm_m / period + mdm[i]
        fill(i)
    adx = [NAN] * n
    first_dx = period
    adx_start = first_dx + period - 1
    if adx_start < n:
        prev = sum(dx[first_dx:first_dx + period]) / period
        adx[adx_start] = prev
        for i in range(adx_start + 1, n):
            prev = (prev * (period - 1) + dx[i]) / period
            adx[i] = prev
    return pdi, mdi, adx

def awesome(high, low):
    med = [(h + l) / 2 for h, l in zip(high, low)]
    f = sma(med, 5)
    s = sma(med, 34)
    return [a - b if (isfin(a) and isfin(b)) else NAN for a, b in zip(f, s)]

def momentum(src, period=10):
    n = len(src)
    out = [NAN] * n
    if n <= period:
        return out
    for i in range(period, n):
        out[i] = src[i] - src[i - period]
    return out

def stoch_rsi(src, rsi_p=14, stoch_p=14, smooth_k=3, smooth_d=3, fixed=False):
    sma_fn = sma_nan_safe if fixed else sma
    r = rsi(src, rsi_p)
    n = len(src)
    st = [NAN] * n
    for i in range(n):
        if i < stoch_p - 1:
            continue
        win = [v for v in r[i - stoch_p + 1:i + 1] if isfin(v)]
        if len(win) != stoch_p:
            continue
        mn = min(win)
        mx = max(win)
        st[i] = 50.0 if mx - mn == 0 else (r[i] - mn) / (mx - mn) * 100
    k = sma_fn(st, smooth_k)
    d = sma_fn(k, smooth_d)
    return k, d

def williams_r(high, low, close, period=14):
    n = len(close)
    out = [NAN] * n
    if n < period:
        return out
    for i in range(period - 1, n):
        hh = max(high[i - period + 1:i + 1])
        ll = min(low[i - period + 1:i + 1])
        out[i] = -50.0 if hh - ll == 0 else (hh - close[i]) / (hh - ll) * -100
    return out

def obv(close, volume):
    n = len(close)
    out = [NAN] * n
    if n <= 1 or len(volume) != n:
        return out
    run = 0.0
    out[0] = 0.0
    for i in range(1, n):
        if close[i] > close[i - 1]:
            run += volume[i]
        elif close[i] < close[i - 1]:
            run -= volume[i]
        out[i] = run
    return out

def mfi(high, low, close, volume, period=14):
    n = len(close)
    out = [NAN] * n
    if n <= period or len(volume) != n:
        return out
    tp = [(high[i] + low[i] + close[i]) / 3 for i in range(n)]
    rmf = [tp[i] * volume[i] for i in range(n)]
    for i in range(period, n):
        pos = 0.0
        neg = 0.0
        for j in range(i - period + 1, i + 1):
            if j < 1:
                continue
            if tp[j] > tp[j - 1]:
                pos += rmf[j]
            elif tp[j] < tp[j - 1]:
                neg += rmf[j]
        if neg == 0:
            out[i] = 100.0
        else:
            out[i] = 100 - 100 / (1 + pos / neg)
    return out

def ultimate_last(high, low, close, short=7, medium=14, long=28):
    """Only the last value is used by the analyzer, so only that value is computed."""
    n = len(close)
    if n <= long:
        return NAN
    bp = [0.0] * n
    tr = [0.0] * n
    for i in range(1, n):
        mlc = min(low[i], close[i - 1])
        bp[i] = close[i] - mlc
        tr[i] = max(high[i], close[i - 1]) - mlc

    def avg(i, p):
        sb = 0.0
        st = 0.0
        for j in range(p):
            sb += bp[i - j]
            st += tr[i - j]
        return 0.0 if st == 0 else sb / st

    i = n - 1
    a, b, c = avg(i, short), avg(i, medium), avg(i, long)
    return 100 * (4 * a + 2 * b + c) / 7

def bull_bear(high, low, close, period=13):
    e = ema(close, period)
    bull = [h - m if isfin(m) else NAN for h, m in zip(high, e)]
    bear = [l - m if isfin(m) else NAN for l, m in zip(low, e)]
    return bull, bear, e

def midpoint(high, low, period):
    n = len(high)
    out = [NAN] * n
    if n < period:
        return out
    for i in range(period - 1, n):
        hh = max(high[i - period + 1:i + 1])
        ll = min(low[i - period + 1:i + 1])
        out[i] = (hh + ll) / 2
    return out

def ichimoku(high, low, conv_p=9, base_p=26, span_b_p=52):
    conv = midpoint(high, low, conv_p)
    base = midpoint(high, low, base_p)
    span_a = [(a + b) / 2 if (isfin(a) and isfin(b)) else NAN for a, b in zip(conv, base)]
    span_b = midpoint(high, low, span_b_p)
    return conv, base, span_a, span_b

# ---- Analyzer -------------------------------------------------------------

BUY, NEU, SELL = 1, 0, -1

def cross_pair(a, b):
    n = min(len(a), len(b))
    if n < 2:
        return None
    i = n - 1
    if not (isfin(a[i]) and isfin(b[i]) and isfin(a[i - 1]) and isfin(b[i - 1])):
        return None
    return dict(aC=a[i], aP=a[i - 1], bC=b[i], bP=b[i - 1])

def analyze(bars, fixed=False):
    """bars: list of dicts with o,h,l,c,v in date order. Returns (osc, mas, flow)."""
    close = [b["c"] for b in bars]
    high = [b["h"] for b in bars]
    low = [b["l"] for b in bars]
    vol = [b["v"] for b in bars]
    price = close[-1] if close else 0.0
    osc = []
    mas = []

    r = rsi(close, 14)
    p = last_two_finite(r)
    if p:
        prev, curr = p
        s = BUY if (curr < 30 and curr > prev) else (SELL if (curr > 70 and curr < prev) else NEU)
        osc.append(("RSI (14)", curr, s))

    sk, sd = stochastic(high, low, close, fixed=fixed)
    p = cross_pair(sk, sd)
    if p:
        s = BUY if (p["aC"] < 20 and p["aC"] > p["bC"] and p["aP"] < p["bP"]) else \
            (SELL if (p["aC"] > 80 and p["aC"] < p["bC"] and p["aP"] > p["bP"]) else NEU)
        osc.append(("Stochastic %K (14,3,3)", p["aC"], s))

    cc = cci(high, low, close, 20)
    p = last_two_finite(cc)
    if p:
        prev, curr = p
        s = BUY if (curr < -100 and curr > prev) else (SELL if (curr > 100 and curr < prev) else NEU)
        osc.append(("CCI (20)", curr, s))

    pdi, mdi, adx_arr = dmi(high, low, close, 14)
    adx = last_finite(adx_arr)
    di = cross_pair(pdi, mdi)
    if adx is not None and di:
        rising = di["aC"] > di["aP"]
        s = BUY if (adx > 20 and di["aC"] > di["bC"] and rising) else \
            (SELL if (adx > 20 and di["aC"] < di["bC"] and not rising) else NEU)
        osc.append(("Average Directional Index (14)", adx, s))

    ao = awesome(high, low)
    p3 = last_three_finite(ao)
    if p3:
        o2, o1, o0 = p3
        cu = o1 < 0 and o0 > 0
        su = o0 > 0 and o2 > o1 and o1 < o0
        cd = o1 > 0 and o0 < 0
        sd_ = o0 < 0 and o2 < o1 and o1 > o0
        s = BUY if (cu or su) else (SELL if (cd or sd_) else NEU)
        osc.append(("Awesome Oscillator", o0, s))

    mo = momentum(close, 10)
    p = last_two_finite(mo)
    if p:
        prev, curr = p
        s = BUY if curr > prev else (SELL if curr < prev else NEU)
        osc.append(("Momentum (10)", curr, s))

    ml, msig = macd(close)
    p = cross_pair(ml, msig)
    if p:
        s = BUY if p["aC"] > p["bC"] else (SELL if p["aC"] < p["bC"] else NEU)
        osc.append(("MACD (12,26,9)", p["aC"], s))

    sk2, sd2 = stoch_rsi(close, fixed=fixed)
    p = cross_pair(sk2, sd2)
    if p:
        s = BUY if (p["aC"] < 20 and p["aC"] > p["bC"]) else \
            (SELL if (p["aC"] > 80 and p["aC"] < p["bC"]) else NEU)
        osc.append(("Stochastic RSI Fast (3,3,14,14)", p["aC"], s))

    wr = williams_r(high, low, close, 14)
    p = last_two_finite(wr)
    if p:
        prev, curr = p
        s = BUY if (curr < -80 and curr > prev) else (SELL if (curr > -20 and curr < prev) else NEU)
        osc.append(("Williams %R (14)", curr, s))

    uo = ultimate_last(high, low, close)
    if isfin(uo):
        s = BUY if uo > 70 else (SELL if uo < 30 else NEU)
        osc.append(("Ultimate Oscillator (7,14,28)", uo, s))

    bull, bear, bbe = bull_bear(high, low, close, 13)
    pe = last_two_finite(bbe)
    pbe = last_two_finite(bear)
    pbu = last_two_finite(bull)
    if pe and pbe and pbu:
        rising = pe[1] > pe[0]
        buy = rising and pbe[1] < 0 and pbe[1] > pbe[0]
        sell = (not rising) and pbu[1] > 0 and pbu[1] < pbu[0]
        s = BUY if buy else (SELL if sell else NEU)
        osc.append(("Bull Bear Power (13)", pbu[1] + pbe[1], s))

    mf = mfi(high, low, close, vol, 14)
    p = last_two_finite(mf)
    if p:
        prev, curr = p
        s = BUY if (curr < 20 and curr > prev) else (SELL if (curr > 80 and curr < prev) else NEU)
        osc.append(("Money Flow Index (14)", curr, s))

    ob = obv(close, vol)
    obe = ema(ob, 20)
    lo_, le_ = last_finite(ob), last_finite(obe)
    if lo_ is not None and le_ is not None:
        s = BUY if lo_ > le_ else (SELL if lo_ < le_ else NEU)
        osc.append(("On-Balance Volume", None, s))

    def ma_signal(v):
        return BUY if price > v else (SELL if price < v else NEU)

    for per in (10, 20, 30, 50, 100, 200):
        v = last_finite(sma(close, per))
        if v is not None:
            mas.append((f"SMA ({per})", v, ma_signal(v)))
    for per in (10, 20, 30, 50, 100, 200):
        v = last_finite(ema(close, per))
        if v is not None:
            mas.append((f"EMA ({per})", v, ma_signal(v)))

    conv, base, sa, sb = ichimoku(high, low)
    b_, c_, a_, bb_ = last_finite(base), last_finite(conv), last_finite(sa), last_finite(sb)
    if None not in (b_, c_, a_, bb_):
        above = price > max(a_, bb_)
        below = price < min(a_, bb_)
        s = BUY if (price > b_ and c_ > b_ and above) else (SELL if (price < b_ and c_ < b_ and below) else NEU)
        mas.append(("Ichimoku Base Line (9,26,52,26)", b_, s))

    v = last_finite(vwma(close, vol, 20))
    if v is not None:
        mas.append(("Volume Weighted MA (20)", v, ma_signal(v)))

    hm = hma(close, 9)
    p = last_two_finite(hm)
    if p:
        prev, curr = p
        s = BUY if curr > prev else (SELL if curr < prev else NEU)
        mas.append(("Hull Moving Average (9)", curr, s))

    flow_score = 0
    if lo_ is not None and le_ is not None:
        flow_score += 1 if lo_ > le_ else (-1 if lo_ < le_ else 0)
    m_last = last_finite(mf)
    if m_last is not None:
        flow_score += 1 if m_last > 55 else (-1 if m_last < 45 else 0)
    flow = 1 if flow_score > 0 else (-1 if flow_score < 0 else 0)
    return osc, mas, flow

def recommendation(avg):
    if avg >= 0.5:
        return "Strong Buy"
    if avg >= 0.1:
        return "Buy"
    if avg > -0.1:
        return "Neutral"
    if avg > -0.5:
        return "Sell"
    return "Strong Sell"

def setups(bars):
    c = [b["c"] for b in bars]
    n = len(c)
    out = []
    if n < 30:
        return out
    last = c[-1]
    prior = c[-2]
    if not (prior > 0 and c[n - 16] > 0):
        return out
    hi20 = max(c[n - 21:n - 1])
    ma20 = sum(c[n - 20:]) / 20.0
    ma20prev = sum(c[n - 21:n - 1]) / 20.0
    run = c[n - 6] / c[n - 16] - 1
    w5 = c[n - 5:]
    rng5 = (max(w5) - min(w5)) / last
    if last > hi20:
        out.append("breakout20")
    if run > 0.10 and rng5 < 0.05:
        out.append("bullFlag")
    if prior < ma20prev and last > ma20:
        out.append("reclaimMA20")
    rp = last_finite(rsi(c[:-1], 14))
    if rp is not None and rp < 30 and last > prior:
        out.append("oversoldBounce")
    return out

def summary(osc, mas):
    allr = osc + mas
    if not allr:
        return 0.0
    return sum(s for _, _, s in allr) / len(allr)
