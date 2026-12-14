# Plan: test signals for calibrating the spectrograms

Status: planning only, nothing built. Written 2026-12-14.

## Idea
Use the T-Beam (Moshe Braner's SoftRF fork) to emit a known signal at known times, so the
spectrogram axes can be checked against ground truth instead of waiting for a real FLARM burst
to land in the receiver's window.

## What a test signal would add
- **Always in view.** The receiver's window covers about 8% of the FLARM channels per slot,
  so real bursts appear only occasionally. A carrier at a fixed in-window frequency would
  appear in nearly every capture (the receiver's live time is 83-92%).
- **Known timing.** The T-Beam has GPS time, so it can fire at exact offsets after the UTC
  second. Real FLARM bursts only tell us the slot (a window of about 400 ms).
- **Both axes at once.** A staircase pattern shows mirroring, scale and direction
  unambiguously. Example: five short carriers on 914.2, 914.6, 915.0, 915.4 and 915.8 MHz,
  100 ms apart, in an asymmetric order so any flip is visible.
- **The decoder image.** The 8081 image's scale is assumed (same span as the raw image) and
  has not been verified. A test pattern would check it.

## What it would not add
- **No better frequency accuracy.** The T-Beam's own crystal limits it. I don't know the
  T-Beam v1.x crystal's accuracy and believe it has no TCXO. The ppm measurement from the
  19:53:06 capture (about 5 ppm) is already near that limit.
- **The receiver already has a better reference.** Its GSM calibration uses real GSM carriers,
  which are far more accurate than the T-Beam. That is the right tool for the ppm correction.
  The page would need axes on the GSM panel to use it.
- **Time precision isn't needed.** The hop boxes are 400 ms wide, so a timing uncertainty of
  about +/-200 ms is fine for current use.

So the value is mostly validation and a repeatable test, not a tighter calibration.

## Options, cheapest first
1. **Log, don't invent.** SoftRF computes each transmit's random time and channel in advance
   (see the MB "under the hood" notes on time slots). Log the UTC second, millisecond offset and
   channel to the serial port. This gives exact ground truth for every real FLARM burst, with no
   new emissions. Limit: bursts only land in the window about 8% of the time.
2. **Standalone T-Beam sketch.** Use RadioLib on the T-Beam's SX1276. RadioLib's
   `transmitDirect()` sends an unmodulated carrier on SX127x modules in FSK mode. Trigger it from
   the GPS PPS and a button. This is much simpler than changing SoftRF, whose flash and RAM are
   nearly full, and it leaves the FLARM setup untouched.
3. **Modify SoftRF.** Most work, hardest to keep merged with upstream, no real gain over 2.

## Suggested pattern (for option 2)
- Trigger: button press starts the pattern, which repeats every second for a set time (for
  example 30 s) so the page catches it in many captures.
- Timing: each second, anchored to the PPS, with carriers at fixed offsets from the second.
  The receiver's capture runs from 0.35 s to 1.25 s after each UTC second, so keep the pattern
  inside that interval, for example at 0.45-0.95 s.
- Frequencies: the five channel centres above, in an asymmetric order. Each carrier about
  20-50 ms long.
- Level: lowest power, with distance or an attenuator, because the T-Beam saturated the
  receiver when close.

## Page changes that would go with it
- Draw the expected test pattern as markers (like the hop boxes), selectable from a checkbox.
- Optionally detect the peaks and report offsets in kHz and ms. This also needs the hover
  readout and centre ticks listed in the README's open items.

## Cautions
- **Regulatory.** FLARM hops, and a fixed carrier is a different kind of emitter. Short,
  low-power bursts are probably fine under FCC Part 15, but I'm not certain of the limits.
  Check before transmitting, and keep the duty cycle tiny.
- **Near-field overload.** Use the lowest power and a long distance, or an attenuator.

## Recommended order
1. Add the hover readout and centre ticks to the page, and collect more T-Beam bursts to test
   the 5 ppm result. This costs nothing in hardware.
2. Add the serial logging (option 1) if exact timing is wanted.
3. Build the standalone test-signal sketch (option 2) only if a repeatable test or a regression
   check for the page is wanted.

## Open decisions
- Which option to pursue, if any.
- Whether to extend the GSM panel with axes and use it for the ppm correction.
- Regulatory comfort level for a fixed-frequency carrier.
