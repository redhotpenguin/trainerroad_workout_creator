# HRV and DFA α1: notes for Coach Says

Notes from 2026-12-16.

**Built so far:**

- **The α1 calculation:** `DFAAlpha1` in `WorkoutCore`, with a 2-minute window,
  artifact correction and box sizes 4–16.
- **On the ride screen:** α1 appears under heart rate whenever the heart-rate
  sensor sends RR intervals. A Polar H10 does; a TICKR FIT doesn't.
- **Zone 2 guard:** a setting, on by default.
- **Simulator:** `-simulateBeats YES` makes it send RR intervals, for testing.

**Still to do:** the ramp-test aerobic-threshold estimate and the ride-summary
chart.

## What they are

**HRV (heart-rate variability)** is how much the time between heartbeats (the
RR interval) varies from beat to beat. It is not the heart rate itself.

**DFA α1** (short-term scaling exponent of detrended fluctuation analysis)
measures the *pattern* in that beat-to-beat variation:

| α1 | Roughly where you are |
|---|---|
| ≈ 1.0 | Easy riding |
| ≈ 0.75 | **Aerobic threshold** (VT1, top of Zone 2) |
| ≈ 0.5 | Near the **anaerobic threshold** (VT2) |

Research: Rogers, Gronwald and others, 2020 onward.

## What it's good for

- **Aerobic threshold from one ramp test, without a lab.** Find the power or
  heart rate where α1 crosses 0.75.
- **Zone 2 guard.** Warn when an easy ride stops being easy (α1 below about 0.75).
- **Fatigue.** On a tired day, α1 falls at the same power.

## Limits

- **Clean beat-to-beat data required.** An ECG chest strap is needed. Optical
  sensors (like the TICKR FIT) send no RR intervals at all.
- **About 2-minute windows**, with few artifacts (under about 5% corrected
  beats). It works for steady efforts and ramps, not for short intervals such
  as 30 s on / 30 s off or the reps of a 4×4.
- **Noisy for some riders.** Wet the strap's electrodes: most bad readings
  come from poor contact in the first minutes.

## Which strap

| Strap | Notes |
|---|---|
| **Polar H10** | **Recommended.** The reference strap in most DFA α1 research. RR timing closely matches a medical ECG. Two Bluetooth connections at once (e.g. Coach Says and a watch). |
| Polar H9 | Similar accuracy and cheaper. Only one Bluetooth connection, which is fine if Coach Says is the only thing connecting. |
| Movesense (Medical / Flash) | Streams the raw ECG waveform: research-grade, but needs custom code. Overkill here. |
| Garmin HRM-Pro Plus / HRM 600 | Sends RR over Bluetooth; studied less for DFA α1. |
| Wahoo TICKR (chest version) | Sends RR, but reported to be noisier. |
| Wahoo TICKR FIT (optical, current) | No RR intervals, so no HRV or DFA α1. |

These notes reflect what was known as of mid-2026; check for newer Polar or
Garmin models before buying.

## How Coach Says would use it

If a chest strap is added:

1. Compute α1 over a rolling 2-minute window of RR intervals, with artifact
   correction. Show it only when the artifact rate is low.
2. **Ramp test:** report the power and heart rate where α1 crosses 0.75, as
   an aerobic-threshold estimate, next to the FTP result.
3. **Easy rides:** a quiet "Zone 2 guard" cue when α1 stays below about 0.75.
4. **Ride summary:** α1 against power over the ride, as a fatigue indicator.
   Not shown live during hard intervals.

## Related live metrics (already on the ride screen)

From power, heart rate and cadence; see `docs/ARCHITECTURE.md` (Ride metrics):

- W′ balance
- Rep and recovery notes
- Fade encouragement
- kJ and normalized power

Cardiac drift (power ÷ HR, first half against second half) is planned for the
ride summary.
