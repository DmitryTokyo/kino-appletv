#!/usr/bin/env python3
"""Проверка цепочки Kinogo: swift-проба отдаёт мастер-плейлист, ffprobe подтверждает поток.

Адреса сайта и плеера берутся из config/sources.json (KINOTV_SOURCES, если задан).
Мастер-плейлист раскидывает варианты по разным CDN-хостам, и часть хостов с этой
сети временами не отвечает. Поэтому мастер разбираем сами и проверяем варианты
от лучшего к худшему с таймаутом на каждый.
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
CONFIG_PATH = os.environ.get("KINOTV_SOURCES", f"{ROOT}/config/sources.json")
UA = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Version/17.4 Safari/605.1.15"
)


def load_source():
    """Первый включённый источник kinogo: его хосты нужны для Referer в ffprobe."""
    try:
        config = json.load(open(CONFIG_PATH, encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        sys.exit(
            f"конфиг не прочитан ({CONFIG_PATH}): {error}\n"
            "Локальный конфиг создаёт tools/setup.sh из config/sources.example.json."
        )
    source = next(
        (
            item
            for item in config.get("sources", [])
            if item.get("enabled", True) and item.get("kind") == "kinogo"
        ),
        None,
    )
    if not source:
        sys.exit(f"в {CONFIG_PATH} нет включённого источника kinogo")
    return source


SOURCE = load_source()
PLAYER_HOST = SOURCE["playerHosts"][0]
REFERER = f"https://{PLAYER_HOST}/"
HEADERS = {"User-Agent": UA, "Referer": REFERER}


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
            f"{ROOT}/KinotV/Sources/SourcesConfig.swift",
            f"{ROOT}/KinotV/Sources/CatalogSection.swift",
            f"{ROOT}/KinotV/Sources/CatalogCollection.swift",
            f"{ROOT}/KinotV/Sources/ListingFilter.swift",
            f"{ROOT}/KinotV/Sources/KinogoRecipe.swift",
            f"{ROOT}/KinotV/Sources/KinogoInline.swift",
            f"{ROOT}/KinotV/Sources/KinogoExtractor.swift",
            f"{ROOT}/KinotV/Sources/RecipeCheck.swift",
            f"{ROOT}/tools/kinogo/probe.swift",
        ],
        check=True,
    )


def resolve_once():
    started = time.time()
    out = subprocess.run(
        [PROBE, QUERY, CONFIG_PATH], capture_output=True, text=True, timeout=180
    )
    print(out.stdout.strip())
    url = next((line[7:] for line in out.stdout.splitlines() if line.startswith("MASTER=")), None)
    if out.returncode != 0 or not url:
        sys.exit(f"probe failed: {out.returncode} {out.stderr}")
    print(f"resolve: {time.time() - started:.1f}s")
    return url


def master_playlist(url):
    """Мастер-плейлист и его варианты. Свой GET: ffprobe на мастере у нового
    CDN (interkh) виснет, а простой запрос отвечает за секунду."""
    req = urllib.request.Request(url, headers=HEADERS)
    body = urllib.request.urlopen(req, timeout=20).read().decode()
    variants = [
        urllib.request.urljoin(url, line.strip())
        for line in body.splitlines()
        if line.strip() and not line.startswith("#")
    ]
    order = {"1080": 0, "720": 1, "480": 2, "360": 3, "240": 4}
    variants.sort(key=lambda u: next((v for k, v in order.items() if f"/{k}.mp4" in u), 9))
    # У datavex звук — отдельные дорожки EXT-X-MEDIA, внутри варианта его нет.
    audio = re.search(r'#EXT-X-MEDIA:TYPE=AUDIO[^\n]*?URI="([^"]+)"', body)
    audio_url = urllib.request.urljoin(url, audio.group(1)) if audio else None
    return variants, audio_url


def probe(url, want_video=True, want_audio=True, timeout=45):
    """ffprobe по ссылке: hls, длительность и запрошенные виды дорожек."""
    cmd = [
        "ffprobe",
        "-v",
        "error",
        "-rw_timeout",
        "20000000",
        "-show_entries",
        "format=duration,format_name",
        "-show_entries",
        "stream=codec_type,codec_name,width,height",
        "-of",
        "json",
        "-headers",
        f"Referer: {REFERER}\r\nUser-Agent: {UA}\r\n",
        url,
    ]
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return None
    data = json.loads(res.stdout or "{}")
    fmt = data.get("format", {})
    # У плейлиста с несколькими `programs` дорожки лежат внутри программ,
    # у одиночного варианта — на верхнем уровне.
    streams = list(data.get("streams", []))
    for program in data.get("programs", []):
        streams += program.get("streams", [])
    video = [s for s in streams if s.get("codec_type") == "video" and s.get("width")]
    audio = [s for s in streams if s.get("codec_type") == "audio"]
    ok = fmt.get("format_name") == "hls" and float(fmt.get("duration") or 0) > 0
    ok = ok and (bool(video) or not want_video) and (bool(audio) or not want_audio)
    if not ok:
        reason = res.stderr.strip().splitlines()
        detail = (
            f"rc={res.returncode} format={fmt.get('format_name')} dur={fmt.get('duration')}"
            f" video={len(video)} audio={len(audio)}"
        )
        print(f"    ffprobe: {detail}" + (f" | {reason[-1][:120]}" if reason else ""))
        return None
    return fmt, video[0] if video else None, len(audio)


def check_playlist(url):
    """Подтверждает поток целиком: видео в варианте и звук.

    У cinemap звук лежит внутри варианта, у datavex — отдельной дорожкой,
    поэтому после неудачи пробуем вариант без звука и первую звуковую дорожку
    по отдельности.
    """
    variants, audio_url = master_playlist(url)
    print(f"вариантов: {len(variants)}, звук: {'дорожкой' if audio_url else 'внутри'}")
    for variant in variants:
        started = time.time()
        got = probe(variant)
        if got:
            print(f"  вариант: живой ({time.time() - started:.1f}s)")
            return got
        if audio_url:
            video = probe(variant, want_audio=False, timeout=25)
            sound = probe(audio_url, want_video=False, timeout=25) if video else None
            if video and sound:
                print(f"  вариант: живой, видео + дорожка звука ({time.time() - started:.1f}s)")
                return video[0], video[1], sound[2]
        print(f"  вариант: нет ({time.time() - started:.1f}s)")
    return None


build_probe()

for attempt in (1, 2):
    print(f"--- попытка {attempt} ---")
    url = resolve_once()
    confirmed = check_playlist(url)
    if not confirmed:
        sys.exit("ffprobe: ни один вариант не подтвердился")
    fmt, video, audio = confirmed
    print(
        f"  ffprobe: hls, duration={fmt['duration']}s, "
        f"{video['codec_name']} {video['width']}x{video['height']}, дорожек {audio}"
    )
    time.sleep(2)

print("OK: два resolve подряд дали играбельный HLS")
