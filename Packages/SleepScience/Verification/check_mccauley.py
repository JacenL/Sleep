"""Reproduce plotted predictions in McCauley et al., Sleep 36 (2013), 1987–97.

https://doi.org/10.5665/sleep.3246
Tables 1–2 (Eqs. 2–7), supplemental section 3, Figs. 1 and 6.
Hours from midnight on day 0, scheduled time in bed, fixed circadian phase.
All results are predicted lapses on a 10-minute PVT. See docs/RESEARCH.md
for the figure readings. No inputs from the app or other model versions.

The printed parameters are rounded. The second half asks whether one set of
values inside that rounding gives Fig. 1 (left) and Fig. 6 together, then
tests that set on Fig. 1 (right), which it has not seen. It is a check on the
equations. The app uses the printed values.
"""

from math import exp, expm1, pi, sin
from typing import NamedTuple


# Table 2 estimates, with half a unit of the last printed digit. Eq. 4 uses
# Ac from p. 1988, not a fitted sleep rate.
PRINTED = {
    "ALPHA_W": (-0.028, 0.0005), "ALPHA_S": (-0.26, 0.005),
    "BETA": (-0.26, 0.005), "ETA_W": (0.0074, 0.00005), "AC": (0.84, 0.005),
    "MU_W": (0.33, 0.005), "MU_S": (-1.5, 0.05), "PHASE": (21.2, 0.05),
    "LAMBDA_W": (0.49, 0.005), "XI": (1.09, 0.005),
}
PERIOD = 24


def use(shift):
    """Set the parameters, each moved by a share (−1 to 1) of its rounding."""
    values = {k: v + shift.get(k, 0) * half for k, (v, half) in PRINTED.items()}
    values["ETA_S"] = values["AC"] / (values["AC"] - 1) * values["ETA_W"]
    values["LAMBDA_S"] = -values["LAMBDA_W"]
    globals().update(values)


use({})

# Study A1 and Fig. 6 share a periodic 23:30–07:30 baseline.
WAKE = 7.5
BASE_WAKE, BASE_BED = 16, 8


class State(NamedTuple):
    p: float  # PVT lapses
    u: float  # allostatic modulation
    k: float  # circadian amplitude


def run(start, initial, hours, awake, steps):
    """One constant sleep/wake interval. Keep the clock running across days."""
    alpha = ALPHA_W if awake else ALPHA_S
    mu = MU_W if awake else MU_S
    offset = 0 if awake else ALPHA_S * BETA / ETA_S  # Eq. 5b

    def drivers(t):
        # Exact Eqs. 3 and 7 from the state at this interval's start.
        if awake:
            u = initial.u * exp(ETA_W * t)
            k = XI / (1 + (XI / initial.k - 1) * exp(-LAMBDA_W * t))
        else:
            u = initial.u * exp(ETA_S * t) + expm1(ETA_S * t) / ETA_S
            k = initial.k * exp(LAMBDA_S * t)
        return u, k

    def forcing(t):
        u, k = drivers(t)
        c = sin(2 * pi * (start + t - PHASE) / PERIOD)  # Eq. 6
        return alpha * BETA * u + k * (c + mu) + offset

    # Eq. 2 is linear in p. Propagate its homogeneous term exactly and
    # integrate exp(alpha * (end - t)) * forcing(t) by Simpson's rule.
    dt = 1 / steps
    half, full = exp(alpha * dt / 2), exp(alpha * dt)
    p, left = initial.p, forcing(0)
    curve = [p]
    for i in range(hours * steps):
        mid, right = forcing((i + 0.5) / steps), forcing((i + 1) / steps)
        p = full * p + dt / 6 * (full * left + 4 * half * mid + right)
        curve.append(p)
        left = right
    return State(p, *drivers(hours)), curve


def baseline(steps):
    """Solve the triangular daily fixed point in S10–S13 at awakening."""
    def cycle(state):
        bedtime, _ = run(WAKE, state, BASE_WAKE, True, steps)
        return run(WAKE + BASE_WAKE, bedtime, BASE_BED, False, steps)[0]

    # The sleep branch adds (exp(eta_s * sleep) - 1) / eta_s to u.
    u = (expm1(ETA_S * BASE_BED) / ETA_S
         / -expm1(ETA_W * BASE_WAKE + ETA_S * BASE_BED))
    k = (XI * expm1(LAMBDA_W * BASE_WAKE + LAMBDA_S * BASE_BED)
         / expm1(LAMBDA_W * BASE_WAKE))
    # With periodic u and k, the intercept of the daily p map is p_end
    # from zero. Its slope is exp(alpha_w * wake + alpha_s * sleep).
    intercept = cycle(State(0, u, k)).p
    p = intercept / -expm1(ALPHA_W * BASE_WAKE + ALPHA_S * BASE_BED)
    state = State(p, u, k)
    if max(abs(a - b) for a, b in zip(state, cycle(state))) > 1e-10:
        raise ArithmeticError("Baseline does not repeat after 24 hours")
    return state


def predict(steps):
    initial = baseline(steps)
    # Fig. 1, lower left. Max of the scheduled two-hourly predictions
    # on each day between midnight ticks, omitting the first two tests.
    _, curve = run(WAKE, initial, 88, True, steps)
    peaks = [
        max(curve[h * steps] for h in range(4, 88, 2)
            if (WAKE + h) // PERIOD == day)
        for day in (1, 2, 3)
    ]

    # Fig. 6. Both begin at 07:30 on day 0. The first gray bars start
    # on day 1, at 03:30 (blue) and 15:30 (red). Ignore the mean dots.
    state, _ = run(WAKE, initial, 20, True, steps)
    blue = []
    for day in range(1, 9):
        wake = WAKE + day * PERIOD
        state, _ = run(wake - 4, state, 4, False, steps)
        state, curve = run(wake, state, 20, True, steps)
        blue.append(min(curve))

    state, curve = run(WAKE, initial, 32, True, steps)
    red = [max(curve)]
    for day in range(1, 8):
        wake = WAKE + 12 + day * PERIOD
        state, _ = run(wake - 4, state, 4, False, steps)
        state, curve = run(wake, state, 20, True, steps)
        red.append(max(curve))
    return initial, (peaks, blue, red)


# Approximate readings on the figures' lapse axes, never passed into predict.
FIGURES = (
    ("Fig. 1  88 h awake, daily test peaks", (17.1, 23.4, 27.9)),
    ("Fig. 6  nighttime sleep, waking minima",
     (4.6, 5.5, 6.4, 7.3, 8.2, 9.0, 9.9, 10.7)),
    ("Fig. 6  daytime sleep, waking maxima",
     (17.0, 17.0, 17.7, 18.6, 19.5, 20.3, 21.2, 22.0)),
)


def bedtimes(hours, steps):
    """Fig. 1, lower right. Lapses at each bedtime of 14 short nights and two
    recovery nights of 8 h, always up at 07:30."""
    state, peaks = baseline(steps), []
    for night in range(16):
        bed = hours if night < 14 else 8
        state, curve = run(WAKE, state, PERIOD - bed, True, steps)
        peaks.append(curve[-1])
        state, _ = run(WAKE + PERIOD - bed, state, bed, False, steps)
    return peaks


# The tops of the spikes, measured from the page image between the 0 and 30
# ticks. One pixel is about 0.02 lapses.
HELD_OUT = {
    4: (11.59, 12.53, 13.46, 14.34, 15.25, 16.12, 17.01, 17.88, 18.68, 19.51,
        20.36, 21.19, 22.01, 22.83, 18.16, 16.38),
    6: (8.69, 8.82, 9.18, 9.54, 9.87, 10.19, 10.41, 10.68, 10.88, 11.08, 11.27,
        11.42, 11.57, 11.68, 9.23, 8.99),
    8: (6.15,) * 16,
}


def rounding(steps=6):
    """Least squares within the rounding, on the effect of each parameter."""
    def flat(shift):
        use(shift)
        return [x for group in predict(steps)[1] for x in group]

    gap = [a - b for a, b in zip(flat({}), (x for _, r in FIGURES for x in r))]
    effect = {k: [(a - b) / 2 for a, b in zip(flat({k: 1}), flat({k: -1}))]
              for k in PRINTED}
    shift = dict.fromkeys(PRINTED, 0.0)
    for _ in range(4000):
        for k, own in effect.items():
            rest = [g + sum(effect[j][i] * shift[j] for j in effect if j != k)
                    for i, g in enumerate(gap)]
            best = -sum(a * b for a, b in zip(rest, own)) / sum(b * b for b in own)
            shift[k] = max(-1, min(1, best))
    return shift


def worst(pairs):
    return max(abs(a - b) for a, b in pairs)


def check_rounding():
    shift = rounding()
    print("\nOne set of values inside the rounding, chosen on the three rows above")
    use(shift)
    print("  " + ", ".join(f"{k} {globals()[k]:.5g}" for k in PRINTED))
    fitted = worst((a, b) for group, (_, r) in zip(predict(60)[1], FIGURES)
                   for a, b in zip(group, r))
    print(f"  largest difference from those rows: {fitted:.2f} lapses")
    print("Fig. 1  14 short nights then two of 8 h, at each bedtime, not used above")
    unseen = []
    for hours, readings in HELD_OUT.items():
        use(shift)
        inside = worst(zip(bedtimes(hours, 12), readings))
        use({})
        printed = worst((a / b, 1) for a, b in zip(bedtimes(hours, 12), readings))
        unseen.append(inside)
        print(f"  {hours} h: largest difference {inside:.2f} lapses"
              f" ({100 * printed:.1f}% with the printed values)")
    use({})
    if fitted > 0.1 or max(unseen) > 0.25:
        raise ArithmeticError("Rounding does not explain the difference")


def waking_average(wake, nights, steps=12):
    """Mean lapses 2–14 h after waking, as in Fig. 6's dots, after nights of
    the given hours, less the same for 8 h. The app shows this difference."""
    global WAKE
    usual, WAKE = WAKE, wake
    state, values = baseline(steps), []
    for hours in (*nights, None):
        after, curve = run(wake, state, PERIOD - (hours or 8), True, steps)
        day = curve[2 * steps:14 * steps + 1]
        values.append(sum(day) / len(day))
        if hours:
            state, _ = run(wake + PERIOD - hours, after, hours, False, steps)
    WAKE = usual
    return values[-1] - values[0]


def main():
    state, results = predict(60)
    refined_state, refined = predict(120)
    print(f"Eq. 4: eta_s {ETA_S:.5f}/h, critical wake {AC * PERIOD:.2f} h")
    print(f"Baseline at 07:30: p {state.p:.6f}, u {state.u:.6f}, k {state.k:.6f}")
    print("Lapses, signed difference = computed minus approximate figure reading")
    changes = [abs(state.p - refined_state.p)]
    for (label, readings), values, fine in zip(FIGURES, results, refined):
        if len(readings) != len(values) or len(values) != len(fine):
            raise ValueError("Incomplete comparison")
        print(label)
        print("  figure  ", " ".join(f"{x:6.1f}" for x in readings))
        print("  computed", " ".join(f"{x:6.2f}" for x in values))
        print("  diff    ", " ".join(f"{a-b:+6.2f}" for a, b in zip(values, readings)))
        changes.extend(abs(a - b) for a, b in zip(values, fine))
    print(f"Largest change from 60 s to 30 s sampling: {max(changes):.3g} lapses")
    check_rounding()
    print("\nExtra lapses, 2-14 h after waking, beside 8 h every night")
    print("  up at   1 x 6 h  7 x 6 h  14 x 6 h  14 x 7 h  7 x 6 h then 7 x 8 h")
    for wake in (6, 7.5, 9, 10.5, 12):
        row = [waking_average(wake, n) for n in
               ([6], [6] * 7, [6] * 14, [7] * 14, [6] * 7 + [8] * 7)]
        print(f"  {wake:5.1f}   " + "   ".join(f"{x:6.2f}" for x in row))


if __name__ == "__main__":
    main()
