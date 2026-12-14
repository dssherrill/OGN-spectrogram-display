# OGN spectrogram display

A small web page that shows the RF and decoder spectrograms from an
[Open Glider Network](https://www.glidernet.org/) ground station (RTLSDR-OGN 0.3.2 on a
Raspberry Pi), with time and frequency axes drawn over the images. It can also mark where
FLARM and OGN transmissions are expected, which helps check the receiver's frequency and
timing calibration.

The GSM calibration spectrogram can be shown but has no axes yet.

## Contents

| File | Purpose |
|---|---|
| `index.html` | The page. Served by nginx from `/var/www/ogn/`. |
| `ogn` | nginx site config (`/etc/nginx/sites-available/ogn`). |
| `setup-ogn-web.sh` | Installs both of the above on a Pi. It embeds copies of the page and the nginx config. |
| `Test data/` | Saved spectrograms for testing the axes without a Pi (`3B3_*.png`, raw images from the station), and page screenshots from the T-Beam check (`screenshot_*.png`). |

## Install

1. Install nginx on the Pi: `sudo apt update && sudo apt install nginx -y`.
2. Copy `setup-ogn-web.sh` to the Pi, make it executable (`chmod +x setup-ogn-web.sh`) and run
   it. It writes `/var/www/ogn/index.html` and the nginx config, enables the site, and
   restarts nginx.
3. Open `http://<pi-hostname>/`.

Re-run the script after any change to the page or the nginx config.

The script proxies the station's built-in web servers (ports 8080 for the RF processor and
8081 for the decoder), so both `ogn-rf` and `ogn-decode` must be running with their HTTP
status pages enabled.

## What the page shows

- **Axes:** frequency along the bottom, time down the left, with ticks that adapt to the
  displayed size.
- **Caption:** capture time (UTC), centre frequency, span and duration, plus the NTP error and
  frequency correction read from the RF status page. The NTP line warns when the error is
  above 20 ms.
- **Expected hop boxes:** dashed boxes for the FLARM (orange, F0/F1) and OGN (cyan, O0/O1)
  channels expected during the capture, drawn only when the channel is inside the 2 MHz window.
  A checkbox turns them off.

### How the images map to axes

| | RF (port 8080) | Decoder (port 8081) |
|---|---|---|
| Size | 1024 x 3516 | 4096 x 879 |
| Frequency | x-axis, 2.0 MHz centred on the header frequency | same |
| Time | y-axis, about 0.9 s, oldest at top (assumed) | same |

Image width equals the FFT length and each row advances half an FFT, so
time span = rows x (width / 2) / sample rate. The capture starts `RF.OGN.StartTime` (0.350 s)
after the UTC second and lasts `RF.OGN.SensTime` (0.900 s).

### Where the page gets its data

- **`X-Spectrogram-Info` header:** the capture time and centre frequency come from this
  response header. nginx copies it from the upstream `Content-Disposition` header, whose file
  name looks like `3B3_914.991MHz_2.0Msps_1797269181sec.png`. Without it the page assumes
  915.0 MHz and draws no hop boxes. To check:
  `curl -s -D - -o /dev/null http://<pi>/spec8080.png`. Don't use `curl -I`: `ogn-rf` rejects
  HEAD requests and nginx answers 400.
- **`/status8080`:** polled every 30 s for the capture start offset, NTP error and frequency
  correction.

## Using FLARM to check calibration

In the USA, FLARM and OGN hop across 65 channels at 902.2 + 0.4 x n MHz, and the channel for
each slot is a hash of the UTC second (`FreqHopHash` in the `ogn-rf` source, `freqplan.h`).
This page ports that hash to JavaScript, so the capture time tells it which channel to expect.

The receiver's centre frequency is fixed (`RF.OGN.CenterFreq = 915.0`, shown as 914.991 MHz
after 28125 Hz raster rounding), so the window covers only 5 of the 65 channels: 914.2, 914.6,
915.0, 915.4 and 915.8 MHz. Each slot lands in the window about 8% of the time, so the boxes
appear only occasionally.

When a box appears:

- A real FLARM burst should fall inside the F0 or F1 box. If bursts are in the right slot but
  mirrored, flip `FREQ_REVERSED` or `TIME_NEWEST_AT_TOP` at the top of the page script.
- The burst's offset from the channel centre gives the SDR frequency error:
  ppm = offset (MHz) / 915 x 1e6.
- Keep the NTP error small. The hop channel depends on the UTC second, so a clock that is
  seconds off makes the prediction meaningless.

Slot timing (slot 0 from 0.4 s, slot 1 from 0.8 s, 0.4 s each, both using the channel of the
same UTC second) matches Moshe Braner's SoftRF documentation, and one capture agrees with it
(see Findings).

A SoftRF device in "Latest" mode transmits the FLARM protocol, so it appears in the F boxes. It
appears in the O boxes only if its `altprotocol` setting is OGNTP.

## Maintenance notes

- `index.html` and the page inside `setup-ogn-web.sh` carry the same JavaScript. Keep them in
  sync. The same goes for `ogn` and the nginx config inside the script.
- The page inside the script is in an unquoted heredoc, so the page code must not contain `$`,
  backticks or backslash escapes other than `\u00b7`.

## Open items

- [ ] Confirm the orientation and slot timing with more FLARM bursts. One capture agrees, but
      a single match could be chance.
- [ ] Estimate the SDR frequency error by averaging the offsets of several bursts from their
      channel centres. The one measurement so far is about 5 ppm, from an eyeballed screenshot.
- [ ] Add a hover readout (frequency and time under the cursor) and a centre tick in each box,
      to make those offsets easier to read.
- [ ] Axes for the GSM calibration panel.
- [ ] Possible test-signal source for calibrating the axes. See `TEST-SIGNAL-PLAN.md`.

## Findings so far

**Saved captures.** Two captures (epochs 1797269148 and 1797269181, in `Test data/`) show bursts
near the 400 kHz channel grid, within about 0.04 MHz of 915.0, 915.4 and 914.6 MHz. The hash
predicted FLARM and OGN channels outside the window for both, so those bursts are probably other
ISM-band users. The channel grid is symmetric about 915.0 MHz, so it can't show whether the
frequency axis is mirrored.

**FLARM check with a T-Beam.** A T-Beam running Moshe Braner's SoftRF fork in "Latest" mode,
with no alternate protocol, was placed near the receiver. In the capture at 19:53:06 UTC the F0
box was predicted at 915.4 MHz. A compact, saturated burst about 6 ms long appeared inside the
box, at about 0.22 s (the slot-0 window is 0.05-0.45 s), centred within roughly 5 kHz of the
box centre. A random burst would land on this channel only about 1 time in 65, so this supports
the hop hash, the Pi's clock and both axis orientations. After the T-Beam was powered off,
captures with F boxes in view (20:16:49, 20:19:49 and 20:23:02 UTC) showed only wide bursts
(0.7 MHz or more) that cross the boxes. Those look like other users of the band, not FLARM.
Signals in the O boxes were not centred. A T-Beam in "Latest" mode doesn't send there, so
they are probably other interference. The screenshots in `Test data/` show the match
(`screenshot_tbeam-on_...19-53-06utc.png`) and two captures after power-off with F boxes in view
(`screenshot_tbeam-off_...`).

## License

MIT. See `LICENSE`.
