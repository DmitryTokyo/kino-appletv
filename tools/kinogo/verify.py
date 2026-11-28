#!/usr/bin/env python3
"""Проверка рецепта Kinogo: swift-скрипт отдаёт ссылку, ffprobe подтверждает поток.

Мастер-плейлист cinemap раскидывает варианты по разным CDN-хостам, и часть
хостов с этой сети временами не отвечает. Поэтому мастер разбираем сами и
проверяем варианты от лучшего к худшему с таймаутом на каждый.
"""

import json
import os
import pathlib
import re
import subprocess
import sys
import time
import urllib.request

ROOT = str(pathlib.Path(__file__).resolve().parents[2])
PROBE = f"{ROOT}/.tmp/kinogo/probe"
QUERY = sys.argv[1] if len(sys.argv) > 1 else "матрица"
UA = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Version/17.4 Safari/605.1.15"
)
HEADERS = {"User-Agent": UA, "Referer": "https://cinemar.cc/"}


def build_probe():
    """Собирает swift-скрипт из настоящих файлов апки — тест не дублирует код."""
    os.makedirs(os.path.dirname(PROBE), exist_ok=True)
    subprocess.run(
        [
            "swiftc",
            "-o",
            PROBE,
            f"{ROOT}/KinotV/Sources/HTTP.swift",
            f"{ROOT}/KinotV/Sources/VideoSource.swift",
            f"{ROOT}/KinotV/Sources/MovieInfo.swift",
            f"{ROOT}/KinotV/Sources/KinogoExtractor.swift",
            f"{ROOT}/tools/kinogo/probe.swift",
        ],
        check=True,
    )


def resolve_once():
    started = time.time()
    out = subprocess.run([PROBE, QUERY], capture_output=True, text=True, timeout=120)
    print(out.stdout.strip())
    url = next((line[4:] for line in out.stdout.splitlines() if line.startswith("URL=")), None)
    if out.returncode != 0 or not url:
        sys.exit(f"probe failed: {out.returncode} {out.stderr}")
    print(f"resolve: {time.time() - started:.1f}s")
    return url


def master_variants(url):
    req = urllib.request.Request(url, headers=HEADERS)
    body = urllib.request.urlopen(req, timeout=20).read().decode()
    variant_urls = [
        urllib.request.urljoin(url, line.strip())
        for line in body.splitlines()
        if line.strip() and not line.startswith("#")
    ]
    order = {"1080": 0, "720": 1, "480": 2, "360": 3, "240": 4}
    return sorted(variant_urls, key=lambda u: next((v for k, v in order.items() if f"/{k}.mp4" in u), 9))


def probe_variant(url, timeout=25):
    cmd = [
        "ffprobe",
        "-v",
        "error",
        "-rw_timeout",
        "15000000",
        "-show_entries",
        "format=duration,format_name",
        "-show_entries",
        "stream=codec_type,codec_name,width,height",
        "-of",
        "json",
        "-headers",
        f"Referer: https://cinemar.cc/\r\nUser-Agent: {UA}\r\n",
        url,
    ]
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return None
    data = json.loads(res.stdout or "{}")
    fmt = data.get("format", {})
    video = [s for s in data.get("streams", []) if s.get("codec_type") == "video" and s.get("width")]
    audio = [s for s in data.get("streams", []) if s.get("codec_type") == "audio"]
    if fmt.get("format_name") != "hls" or float(fmt.get("duration") or 0) <= 0 or not video or not audio:
        return None
    return fmt, video[0], len(audio)


build_probe()

for attempt in (1, 2):
    print(f"--- попытка {attempt} ---")
    url = resolve_once()
    variants = master_variants(url)
    print(f"вариантов: {len(variants)}")
    confirmed = None
    for variant in variants:
        started = time.time()
        got = probe_variant(variant)
        name = re.search(r"/(\d+)\.mp4", variant)
        print(
            f"  {name.group(1) if name else '?'}p: {'живой' if got else 'нет'} ({time.time() - started:.1f}s)"
        )
        if got:
            fmt, video, audio = got
            print(
                f"    ffprobe: hls, duration={fmt['duration']}s, "
                f"{video['codec_name']} {video['width']}x{video['height']}, дорожек {audio}"
            )
            confirmed = variant
            break
    if not confirmed:
        sys.exit("ffprobe: ни один вариант не подтвердился")
    time.sleep(2)

print("OK: два resolve подряд дали играбельный HLS")
