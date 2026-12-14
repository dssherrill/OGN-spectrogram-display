#!/usr/bin/env bash
set -e

# How to Use It on Each Pi
#   1. Install Nginx manually (sudo apt update && sudo apt install nginx -y).
#   2. Save this script above to setup-ogn-web.sh (nano setup-ogn-web.sh), 
#      make it executable (chmod +x setup-ogn-web.sh), 
#      and run ./setup-ogn-web.sh—or paste the entire block directly into your SSH terminal.
#

STATION_NAME=$(hostname)

echo "Creating web directory for ${STATION_NAME}..."
sudo mkdir -p /var/www/ogn

echo "Writing /var/www/ogn/index.html..."
sudo tee /var/www/ogn/index.html > /dev/null << EOF
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>${STATION_NAME} - OGN Spectrograms</title>
    <style>
        body {
            background-color: #121212;
            color: #e0e0e0;
            font-family: system-ui, -apple-system, sans-serif;
            text-align: center;
            margin: 20px;
        }
        .controls {
            display: flex;
            flex-wrap: wrap;
            justify-content: center;
            gap: 10px;
            margin-bottom: 20px;
        }
        button, a.btn {
            background-color: #2c2c2c;
            color: #e0e0e0;
            border: 1px solid #444;
            padding: 8px 16px;
            border-radius: 6px;
            cursor: pointer;
            font-size: 14px;
            text-decoration: none;
            display: inline-block;
        }
        button:hover, a.btn:hover {
            background-color: #3a3a3a;
        }
        .container {
            display: flex;
            flex-wrap: wrap;
            justify-content: center;
            gap: 20px;
        }
        .panel {
            background: #1e1e1e;
            padding: 15px;
            border-radius: 8px;
            box-shadow: 0 4px 6px rgba(0,0,0,0.3);
        }
        .hidden {
            display: none;
        }
        img {
            max-width: 100%;
            height: auto;
            border: 1px solid #333;
            display: block;
            margin-top: 10px;
        }
        .plot {
            display: grid;
            grid-template-columns: auto auto;
            justify-content: center;
            margin-top: 10px;
        }
        .plot img {
            grid-column: 2;
            grid-row: 1;
            margin: 0;
            border: 0;
            outline: 1px solid #555;
            max-width: calc(100vw - 170px);
        }
        .plot svg {
            display: block;
            overflow: visible;
        }
        .plot .yaxis { grid-column: 1; grid-row: 1; }
        .plot .xaxis { grid-column: 2; grid-row: 2; }
        .plot .overlay { grid-column: 2; grid-row: 1; pointer-events: none; justify-self: start; align-self: start; }
        .overlay text { font-size: 11px; font-weight: bold; paint-order: stroke; stroke: #000; stroke-width: 3px; }
        .opts { font-size: 13px; margin-left: 12px; }
        .axis line { stroke: #888; stroke-width: 1; }
        .axis text { fill: #bbb; font-size: 11px; }
        .axis .title { fill: #e0e0e0; font-size: 12px; }
        .caption {
            font-size: 12px;
            color: #999;
            margin-top: 6px;
            white-space: pre-line;
        }
    </style>
</head>
<body>
    <h2>OGN Ground Station Spectrograms &mdash; ${STATION_NAME}</h2>
    <div class="controls">
        <button id="toggleGsmBtn" onclick="toggleGsm()">Show GSM Calibration</button>
        <a class="btn" href="/status8080" target="_blank">RF Status (8080)</a>
        <a class="btn" href="/status8081" target="_blank">Decoder Status (8081)</a>
        <label class="opts"><input type="checkbox" id="hopToggle" checked onchange="redrawAll()"> Show expected FLARM/OGN hop channels</label>
    </div>

    <div class="container">
        <div class="panel">
            <h3>OGN RF (Port 8080)</h3>
            <div class="plot">
                <svg class="yaxis axis" id="yaxis-spec8080"></svg>
                <img id="spec8080" alt="OGN 8080 Spectrogram">
                <svg class="overlay" id="overlay-spec8080"></svg>
                <svg class="xaxis axis" id="xaxis-spec8080"></svg>
            </div>
            <div class="caption" id="caption-spec8080"></div>
        </div>
        <div class="panel">
            <h3>Decoder (Port 8081)</h3>
            <div class="plot">
                <svg class="yaxis axis" id="yaxis-spec8081"></svg>
                <img id="spec8081" alt="Decoder 8081 Spectrogram">
                <svg class="overlay" id="overlay-spec8081"></svg>
                <svg class="xaxis axis" id="xaxis-spec8081"></svg>
            </div>
            <div class="caption" id="caption-spec8081"></div>
        </div>
        <div id="gsmPanel" class="panel hidden">
            <h3>GSM Calibration (Port 8080)</h3>
            <img id="gsm8080" alt="GSM Calibration Spectrogram">
        </div>
    </div>

    <script>
        let gsmVisible = false;
        let gsmTimer = null;

        // Used when the server does not pass the spectrogram file name header.
        const DEFAULT_INFO = { freq: 915.0, rate: 2.0, epoch: null, assumed: true };
        // Flip these if a known signal shows the axes are mirrored.
        const FREQ_REVERSED = false;
        const TIME_NEWEST_AT_TOP = false;

        // FLARM/OGN hop plan 2 (USA/Canada), from ogn-rf freqplan.h.
        const HOP_PLAN = { base: 902.2, step: 0.4, channels: 65 };
        // Overwritten from the RF status page (/status8080) when it is reachable.
        const rfStatus = { startOffset: 0.35, ntpErrMs: null, freqCorrPpm: null };
        const SLOT_START = [0.4, 0.8];      // assumed FLARM slot starts, seconds after the UTC second
        const SLOT_LEN = 0.4;
        const HOP_HALF_BAND = 0.1;          // MHz drawn either side of an expected channel

        function hopHash(t) {
            t = t >>> 0;
            t = (((t << 15) >>> 0) + (~t >>> 0)) >>> 0;
            t = (t ^ (t >>> 12)) >>> 0;
            t = (t + ((t << 2) >>> 0)) >>> 0;
            t = (t ^ (t >>> 4)) >>> 0;
            t = Math.imul(t, 2057) >>> 0;
            return (t ^ (t >>> 16)) >>> 0;
        }

        function hopChannel(second, slot, ogn) {
            const n = HOP_PLAN.channels;
            let ch = hopHash(((second << 1) >>> 0) + slot) % n;
            if (!ogn) return ch;
            if (slot) {
                let c1 = hopHash((second << 1) >>> 0) % n + 1;
                if (c1 >= n) c1 -= 2;
                let c2 = c1 + 1;
                if (c2 >= n) c2 -= 2;
                return c2 === ch ? c1 : c2;
            }
            ch += 1;
            if (ch >= n) ch -= 2;
            return ch;
        }

        function expectedHops(second) {
            const hops = [];
            for (const ogn of [0, 1]) {
                for (const slot of [0, 1]) {
                    hops.push({
                        name: (ogn ? 'OGN' : 'FLARM') + ' slot ' + slot,
                        tag: (ogn ? 'O' : 'F') + slot,
                        color: ogn ? '#4dd0e1' : '#ffb300',
                        slot: slot,
                        freq: HOP_PLAN.base + HOP_PLAN.step * hopChannel(second, slot, ogn)
                    });
                }
            }
            return hops;
        }

        function drawHops(imgId, info, f0, f1, w, h, timeSpan, xOf, yOf) {
            const overlay = document.getElementById('overlay-' + imgId);
            if (!overlay) return '';
            overlay.setAttribute('width', w);
            overlay.setAttribute('height', h);
            overlay.innerHTML = '';
            if (!info.epoch || !document.getElementById('hopToggle').checked) return '';

            let shapes = '';
            const parts = [];
            for (const hop of expectedHops(info.epoch)) {
                const inView = hop.freq + HOP_HALF_BAND > f0 && hop.freq - HOP_HALF_BAND < f1;
                parts.push(hop.name + ' ' + hop.freq.toFixed(1) + (inView ? ' (in view)' : ''));
                if (!inView) continue;
                const xa = xOf(hop.freq - HOP_HALF_BAND), xb = xOf(hop.freq + HOP_HALF_BAND);
                const ya = yOf(SLOT_START[hop.slot] - rfStatus.startOffset);
                const yb = yOf(SLOT_START[hop.slot] - rfStatus.startOffset + SLOT_LEN);
                const x = Math.min(xa, xb), y = Math.min(ya, yb);
                shapes += '<rect x="' + x + '" y="' + y + '" width="' + Math.abs(xb - xa) + '" height="' + Math.abs(yb - ya) +
                          '" fill="' + hop.color + '" fill-opacity="0.08" stroke="' + hop.color + '" stroke-dasharray="4 3"/>' +
                          '<text x="' + (x + 3) + '" y="' + (y + 13) + '" fill="' + hop.color + '">' + hop.tag + '</text>';
            }
            overlay.innerHTML = shapes;
            return 'Expected hop MHz: ' + parts.join(', ');
        }

        const axisInfo = {};
        const blobUrls = {};

        // File name looks like 3B3_914.991MHz_2.0Msps_1797269181sec.png
        function parseInfo(header) {
            const m = /([0-9.]+)MHz_([0-9.]+)Msps_[ ]*([0-9]+)sec/.exec(header || '');
            return m ? { freq: +m[1], rate: +m[2], epoch: +m[3], assumed: false } : null;
        }

        function pickStep(steps, spanUnits, pixels, minPixels) {
            for (const s of steps) {
                if (s / spanUnits * pixels >= minPixels) return s;
            }
            return steps[steps.length - 1];
        }

        function tickLine(x1, y1, x2, y2) {
            return '<line x1="' + x1 + '" y1="' + y1 + '" x2="' + x2 + '" y2="' + y2 + '"/>';
        }

        function drawAxes(imgId) {
            const img = document.getElementById(imgId);
            const xAxis = document.getElementById('xaxis-' + imgId);
            const yAxis = document.getElementById('yaxis-' + imgId);
            if (!xAxis || !yAxis) return;

            const w = img.clientWidth, h = img.clientHeight;
            if (!w || !h || !img.naturalWidth) return;

            const info = axisInfo[imgId] || DEFAULT_INFO;
            const f0 = info.freq - info.rate / 2;
            const f1 = info.freq + info.rate / 2;
            // Each image row advances half an FFT length, and the FFT length equals the image width.
            const timeSpan = img.naturalHeight * (img.naturalWidth / 2) / (info.rate * 1e6);
            const xOf = f => {
                const x = (f - f0) / info.rate * w;
                return FREQ_REVERSED ? w - x : x;
            };
            const yOf = t => {
                const y = t / timeSpan * h;
                return TIME_NEWEST_AT_TOP ? h - y : y;
            };

            let xs = '';
            const fStep = pickStep([0.01, 0.02, 0.05, 0.1, 0.25, 0.5, 1], info.rate, w, 70);
            for (let k = Math.ceil(f0 / fStep - 1e-9); k * fStep <= f1 + 1e-9; k++) {
                const f = k * fStep;
                const x = xOf(f);
                xs += tickLine(x, 0, x, 6) +
                      '<text x="' + x + '" y="20" text-anchor="middle">' + f.toFixed(fStep >= 1 ? 0 : 2) + '</text>';
            }
            xs += '<text class="title" x="' + (w / 2) + '" y="38" text-anchor="middle">Frequency (MHz)</text>';
            xAxis.setAttribute('width', w);
            xAxis.setAttribute('height', 44);
            xAxis.innerHTML = xs;

            let ys = '';
            const tStep = pickStep([0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5], timeSpan, h, 40);
            for (let k = 0; k * tStep <= timeSpan + 1e-9; k++) {
                const t = k * tStep;
                const y = yOf(t);
                ys += tickLine(52, y, 58, y) +
                      '<text x="48" y="' + (y + 4) + '" text-anchor="end">' + t.toFixed(tStep < 0.01 ? 3 : 2) + '</text>';
            }
            ys += '<text class="title" transform="translate(10 ' + (h / 2) + ') rotate(-90)" text-anchor="middle">Time (s)</text>';
            yAxis.setAttribute('width', 58);
            yAxis.setAttribute('height', h);
            yAxis.innerHTML = ys;

            const hopText = drawHops(imgId, info, f0, f1, w, h, timeSpan, xOf, yOf);

            const caption = document.getElementById('caption-' + imgId);
            if (caption) {
                let text = info.freq.toFixed(3) + ' MHz centre, ' + info.rate.toFixed(1) + ' MHz span, ' +
                           timeSpan.toFixed(3) + ' s';
                if (info.epoch) {
                    text = new Date(info.epoch * 1000).toISOString().slice(0, 19).replace('T', ' ') + ' UTC \u00b7 ' + text;
                } else if (info.assumed) {
                    text = 'Assumed: ' + text +
                           '\nNo X-Spectrogram-Info header from the server, so the capture time is unknown and no hop boxes can be drawn.';
                }
                if (hopText) text += '\n' + hopText;
                if (rfStatus.ntpErrMs !== null) {
                    text += '\nNTP error ' + rfStatus.ntpErrMs + ' ms' +
                            (rfStatus.ntpErrMs > 20 ? ' (too large to trust the hop timing)' : '') +
                            ', frequency correction ' + rfStatus.freqCorrPpm + ' ppm';
                }
                caption.textContent = text;
            }
        }

        function redrawAll() {
            for (const id of ['spec8080', 'spec8081']) drawAxes(id);
        }

        async function refreshStatus() {
            try {
                const resp = await fetch('/status8080', { cache: 'no-store' });
                if (!resp.ok) throw new Error('HTTP ' + resp.status);
                const html = await resp.text();
                const num = label => {
                    const m = new RegExp(label.replace(/[.]/g, '[.]') + '</td><td[^>]*><b>([^<]*)</b>').exec(html);
                    return m ? parseFloat(m[1]) : NaN;
                };
                const start = num('RF.OGN.StartTime');
                if (isFinite(start)) rfStatus.startOffset = start;
                const ntp = num('NTP est. error');
                if (isFinite(ntp)) rfStatus.ntpErrMs = ntp;
                const corr = num('Frequency correction');
                if (isFinite(corr)) rfStatus.freqCorrPpm = corr;
                redrawAll();
            } catch (err) {
                // Keep the defaults when the status page cannot be read.
            }
            setTimeout(refreshStatus, 30000);
        }

        const resizeObserver = new ResizeObserver(entries => {
            for (const entry of entries) drawAxes(entry.target.id);
        });
        for (const id of ['spec8080', 'spec8081']) {
            resizeObserver.observe(document.getElementById(id));
        }

        function showImage(imgId, blob, info) {
            const img = document.getElementById(imgId);
            const oldUrl = blobUrls[imgId];
            const url = URL.createObjectURL(blob);
            blobUrls[imgId] = url;
            axisInfo[imgId] = info || axisInfo[imgId] || DEFAULT_INFO;
            img.onload = () => {
                if (oldUrl) URL.revokeObjectURL(oldUrl);
                drawAxes(imgId);
            };
            img.src = url;
        }

        async function refreshImage(imgId, delayMs, isGsm = false) {
            if (isGsm && !gsmVisible) return;

            let nextDelay = delayMs;
            try {
                const resp = await fetch('/' + imgId + '.png?t=' + Date.now(), { cache: 'no-store' });
                if (!resp.ok) throw new Error('HTTP ' + resp.status);
                const info = parseInfo(resp.headers.get('X-Spectrogram-Info'));
                const blob = await resp.blob();
                if (isGsm && !gsmVisible) return;
                showImage(imgId, blob, info);
            } catch (err) {
                nextDelay = 5000;
            }

            if (isGsm && !gsmVisible) return;
            const timer = setTimeout(() => refreshImage(imgId, delayMs, isGsm), nextDelay);
            if (isGsm) gsmTimer = timer;
        }

        function toggleGsm() {
            const panel = document.getElementById('gsmPanel');
            const btn = document.getElementById('toggleGsmBtn');
            gsmVisible = !gsmVisible;

            if (gsmVisible) {
                panel.classList.remove('hidden');
                btn.textContent = 'Hide GSM Calibration';
                refreshImage('gsm8080', 15000, true);
            } else {
                panel.classList.add('hidden');
                btn.textContent = 'Show GSM Calibration';
                clearTimeout(gsmTimer);
            }
        }

        setTimeout(() => refreshImage('spec8080', 10000), 500);
        setTimeout(() => refreshImage('spec8081', 10000), 2500);
        refreshStatus();
    </script>
</body>
</html>
EOF

echo "Writing /etc/nginx/sites-available/ogn..."
sudo tee /etc/nginx/sites-available/ogn > /dev/null << 'EOF'
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    root /var/www/ogn;
    index index.html;

    server_name _;

    location / {
        try_files $uri $uri/ =404;
        add_header Cache-Control "no-store, no-cache, must-revalidate";
    }

    location = /status8080 {
        set $args "";
        proxy_pass http://localhost:8080/;
        proxy_http_version 1.1;
        proxy_set_header Host localhost:8080;
        proxy_set_header Connection "";
        add_header Cache-Control "no-store, no-cache, must-revalidate";
    }

    location = /status8081 {
        set $args "";
        proxy_pass http://localhost:8081/;
        proxy_http_version 1.1;
        proxy_set_header Host localhost:8081;
        proxy_set_header Connection "";
        add_header Cache-Control "no-store, no-cache, must-revalidate";
    }

    location = /spec8080.png {
        set $args "";
        proxy_pass http://localhost:8080/spectrogram.png;
        proxy_http_version 1.1;
        proxy_set_header Host localhost:8080;
        proxy_set_header Connection "";
        proxy_hide_header Content-Type;
        proxy_hide_header Content-Disposition;
        add_header Content-Type image/png;
        add_header X-Spectrogram-Info $upstream_http_content_disposition;
        add_header Cache-Control "no-store, no-cache, must-revalidate";
    }

    location = /gsm8080.png {
        set $args "";
        proxy_pass http://localhost:8080/gsm-spectrogram.png;
        proxy_http_version 1.1;
        proxy_set_header Host localhost:8080;
        proxy_set_header Connection "";
        proxy_hide_header Content-Type;
        proxy_hide_header Content-Disposition;
        add_header Content-Type image/png;
        add_header Cache-Control "no-store, no-cache, must-revalidate";
    }

    location = /spec8081.png {
        set $args "";
        proxy_pass http://localhost:8081/spectrogram.png;
        proxy_http_version 1.1;
        proxy_set_header Host localhost:8081;
        proxy_set_header Connection "";
        proxy_hide_header Content-Type;
        proxy_hide_header Content-Disposition;
        add_header Content-Type image/png;
        add_header X-Spectrogram-Info $upstream_http_content_disposition;
        add_header Cache-Control "no-store, no-cache, must-revalidate";
    }
}
EOF

echo "Enabling site and restarting Nginx..."
sudo rm -f /etc/nginx/sites-enabled/default
sudo ln -sf /etc/nginx/sites-available/ogn /etc/nginx/sites-enabled/ogn
sudo nginx -t
sudo systemctl restart nginx

echo "Verifying endpoints..."
curl -m 5 -s -o /dev/null -w "Status check (/spec8080.png): %{http_code}\n" "http://localhost/spec8080.png?t=123"
curl -m 5 -s -o /dev/null -w "Status check (/status8080):   %{http_code}\n" "http://localhost/status8080"
