# Plans: test signals and hop-aware image refresh

Status: planning only, nothing built. Written 2026-12-14. Part 1 (test signals) is first.
Part 2 (hop-aware image refresh) is the last section, "Hop-aware image refresh".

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

## Hop-aware image refresh

Idea: the page requests an image only when the capture it will receive should contain an
expected FLARM or OGN hop channel inside the 2 MHz window. The page already has the hop hash, so
it can predict the channels for any future UTC second.

### How the server answers a request (measured 2026-12-14)
Twenty requests from the Pi (`curl` to `http://localhost/spec8080.png`, 3 s apart, reading the
`X-Spectrogram-Info` epoch) showed the following. One or two browser windows with the page open
were running during the first 15 or so samples and were closed at about the 16th (request
start 1797301800.52). Their own image requests share the server's work, so they distort the
earlier samples.

- **Steady response time.** The response arrives about 2.44-2.60 s after the epoch second of the
  capture it carries, whatever the request time. That is about 1.2-1.35 s after the capture
  ends (epoch + 1.25 s). The four samples after the browsers closed were tighter, 2.44-2.46 s
  (about 1.2 s after the capture ends). The slower samples, up to 2.60 s, came while the
  browsers were open. So the post-capture latency is easy to estimate:
  `arrival time - (epoch + 1.25 s)`.
- **Only one request phase was sampled.** The loop locked onto the server's response timing, so
  every request landed 0.44-0.68 s into a second. At that phase:
  - 14 of 20 got the capture of the current second, which was in progress when the request
    arrived. This includes all four samples after the browsers closed.
  - 3 got the previous second's capture, although it had ended about 0.2 s earlier. All three
    were before the browsers closed or at the moment they closed, so they may be requests
    joining an image that a browser had already triggered, not a real decision boundary.
  - 2 got the next second's capture, consistent with a skipped capture (live time is 83-92%).
  - 1 got a capture from 2.4 s earlier, answered in 0.12 s, again probably joining an image a
    browser had triggered.
- **What is supported.** A request that arrives during a capture (0.45-0.68 s into the
  capture's second) gets that capture, unless the capture was skipped. Nothing else is
  established.
- **Not supported yet.** My earlier model, that the server picks the capture about 1.5 s after
  the epoch second, rests on the three "previous second" samples. Those may be browser
  artifacts. Treat it as a hypothesis until the phase scan below is run with no browsers open.
- **Consequence for scheduling.** Until the scan is done, aim requests at the tested region:
  about T + 0.55 s for capture T. If the scan confirms a wider window, aim at its middle.
- **Other clients matter.** Any open page, including a second window or another user, makes
  image requests of its own and can trigger an image for a capture the targeted page didn't
  choose. The targeted page should accept whatever epoch it receives and read it from the header.

### Design
1. Each refresh cycle, choose a target second T: the first second at least a few seconds ahead
   for which a predicted channel is in view. Selectable: FLARM boxes only, or FLARM and OGN.
2. Send the request at about T + 0.55 s by the Pi's clock (revise after the phase scan).
3. When the response arrives, read the epoch. If it isn't T (a skipped capture or a timing miss),
   record the miss and re-aim. Track the hit rate.
4. Keep estimating the latency, `arrival - (epoch + 1.25 s)`, and use it to set the minimum
   spacing between requests. A latency that drifts from about 1.2 s suggests a clock offset
   or a change in server load.
5. Keep the minimum interval at about 10 s. Image generation takes about 1 s and may
   reduce the receiver's live time. Compare Live Time on the status page with and without
   frequent requests.
6. Make it a checkbox, off by default ("Only fetch captures with an expected hop in view"), so
   the unbiased view of the band stays available.
7. Treat the two panels separately. The 8081 decoder panel's timing has not been measured. It
   probably lags the 8080 panel.

Expected benefit: today perhaps a quarter to a third of images have some expected box in view,
and about 15% have an F box. Targeted requests could make nearly all of them show a box, apart
from skipped captures (about 10%).

### Better experiment before building
Close every browser window showing the page first, since other clients' requests join the same
image. This script (syntax-checked, not run) requests at 10 evenly spaced phases of the second,
four times each, and prints the request start time, response end time and the epoch served. It
takes a few minutes. Run it for `spec8080.png` and then again for `spec8081.png`.

```
python3 - <<'EOF'
import time, urllib.request, re
for k in range(40):
    now = time.time()
    time.sleep(int(now) + 4 + (k % 10) / 10.0 - now)
    s = time.time()
    r = urllib.request.urlopen('http://localhost/spec8080.png')
    h = r.headers['X-Spectrogram-Info']
    r.read()
    e = time.time()
    print('%.3f %.3f %s' % (s, e, re.search(r'(\d+)sec', h).group(1)))
EOF
```

What to look for, for each request phase p (seconds past the UTC second X):
- Which capture is served: X - 1, X, or X + 1. This gives the range of phases that reliably gets
  a given capture, and whether the switch between X - 1 and X is sharp. The hypothesis is a
  switch at p of about 0.5, but it may be an artifact of the browsers.
- The response end time minus the epoch, which should stay near 2.44-2.5 s with no browsers open.

### Open questions
- Which request phases reliably get which capture, on 8080 and on 8081?
- Does the earlier apparent switch at about 0.5 s survive with no browsers open?
- Does frequent requesting reduce the receiver's live time?
- Is a PC clock accurate enough, or is the `/time` endpoint worth adding?
