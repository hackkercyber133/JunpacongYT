"""Junpacong API - jembatan antara app Flutter dan YouTube Music (ytmusicapi).

Hanya menyediakan metadata + videoId. Audio diputar di app lewat YouTube IFrame.
"""
import os
import re
import time
from typing import Any, Callable, Optional

from fastapi import Depends, FastAPI, Header, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from ytmusicapi import YTMusic

API_KEY = os.getenv("JUNPACONG_API_KEY")  # kosong = tanpa proteksi (dev lokal)
CACHE_TTL = int(os.getenv("CACHE_TTL", "300"))  # detik

# Bahasa Indonesia belum didukung parser ytmusicapi, jadi bahasa "en" + wilayah ID.
yt = YTMusic(language="en", location="ID")

app = FastAPI(title="Junpacong API", version="1.0")
app.add_middleware(
    CORSMiddleware, allow_origins=["*"], allow_methods=["GET"], allow_headers=["*"]
)


def check_key(x_api_key: Optional[str] = Header(default=None)) -> None:
    if API_KEY and x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="API key salah")


# ---------- cache sederhana ----------
_cache: dict[str, tuple[float, Any]] = {}


def cached(key: str, fn: Callable[[], Any]) -> Any:
    now = time.time()
    hit = _cache.get(key)
    if hit and now - hit[0] < CACHE_TTL:
        return hit[1]
    try:
        value = fn()
    except HTTPException:
        raise
    except Exception as e:  # YouTube ganti format / jaringan error
        raise HTTPException(status_code=502, detail=f"YouTube Music error: {e}")
    if len(_cache) > 500:
        _cache.clear()
    _cache[key] = (now, value)
    return value


# ---------- normalisasi ----------
def _hires(url: Optional[str]) -> Optional[str]:
    # cover YT Music kecil (60px); minta versi 544px
    if url and "=w" in url:
        return re.sub(r"=w\d+-h\d+", "=w544-h544", url)
    return url


def _thumb(item: dict) -> Optional[str]:
    t = item.get("thumbnails") or item.get("thumbnail") or []
    if isinstance(t, list) and t:
        return _hires(t[-1].get("url"))
    return None


def _names(lst: Any) -> list[str]:
    if not isinstance(lst, list):
        return []
    return [a["name"] for a in lst if isinstance(a, dict) and a.get("name")]


def norm(item: dict, fallback_thumb: Optional[str] = None) -> dict:
    album = item.get("album")
    artists = _names(item.get("artists"))
    if not artists and isinstance(item.get("artist"), str):
        artists = [item["artist"]]
    if not artists and isinstance(item.get("author"), str):
        artists = [item["author"]]
    return {
        "type": item.get("resultType") or item.get("type") or "song",
        "videoId": item.get("videoId"),
        "browseId": item.get("browseId"),
        "playlistId": item.get("playlistId"),
        "title": item.get("title") or item.get("artist"),
        "artists": artists,
        "album": album.get("name") if isinstance(album, dict) else None,
        "duration": item.get("duration") or item.get("length"),
        "thumbnail": _thumb(item) or fallback_thumb,
    }


def norm_list(items: Any, fallback_thumb: Optional[str] = None) -> list[dict]:
    if isinstance(items, dict):
        items = items.get("items") or items.get("results") or []
    return [norm(i, fallback_thumb) for i in (items or []) if isinstance(i, dict)]


# ---------- endpoint ----------
@app.get("/health")
def health():
    return {"ok": True}


@app.get("/search", dependencies=[Depends(check_key)])
def search(
    q: str = Query(min_length=1),
    filter: Optional[str] = Query(
        default="songs",
        description="songs | videos | albums | artists | playlists | kosong = semua",
    ),
    limit: int = Query(default=20, ge=1, le=50),
):
    f = filter or None
    data = cached(f"s:{q}:{f}:{limit}", lambda: yt.search(q, filter=f, limit=limit))
    return {"results": norm_list(data)}


@app.get("/suggest", dependencies=[Depends(check_key)])
def suggest(q: str = Query(min_length=1)):
    return {"suggestions": cached(f"sg:{q}", lambda: yt.get_search_suggestions(q))}


@app.get("/artist/{channel_id}", dependencies=[Depends(check_key)])
def artist(channel_id: str):
    d = cached(f"ar:{channel_id}", lambda: yt.get_artist(channel_id))
    return {
        "name": d.get("name"),
        "description": d.get("description"),
        "thumbnail": _thumb(d),
        "songs": norm_list(d.get("songs")),
        "albums": norm_list(d.get("albums")),
        "singles": norm_list(d.get("singles")),
    }


@app.get("/album/{browse_id}", dependencies=[Depends(check_key)])
def album(browse_id: str):
    d = cached(f"al:{browse_id}", lambda: yt.get_album(browse_id))
    cover = _thumb(d)
    return {
        "title": d.get("title"),
        "artists": _names(d.get("artists")),
        "year": d.get("year"),
        "thumbnail": cover,
        "tracks": norm_list(d.get("tracks"), cover),
    }


@app.get("/playlist/{playlist_id}", dependencies=[Depends(check_key)])
def playlist(playlist_id: str, limit: int = Query(default=100, ge=1, le=300)):
    d = cached(f"pl:{playlist_id}:{limit}", lambda: yt.get_playlist(playlist_id, limit=limit))
    return {
        "title": d.get("title"),
        "thumbnail": _thumb(d),
        "tracks": norm_list(d.get("tracks")),
    }


@app.get("/charts", dependencies=[Depends(check_key)])
def charts(country: str = Query(default="ID", min_length=2, max_length=4)):
    d = cached(f"ch:{country}", lambda: yt.get_charts(country))
    out: dict[str, list[dict]] = {}
    for key in ("songs", "videos", "artists", "trending"):
        if key in d:
            out[key] = norm_list(d[key])
    return out


@app.get("/moods", dependencies=[Depends(check_key)])
def moods():
    return cached("moods", lambda: yt.get_mood_categories())


@app.get("/mood/{params}", dependencies=[Depends(check_key)])
def mood_playlists(params: str):
    d = cached(f"md:{params}", lambda: yt.get_mood_playlists(params))
    return {"playlists": norm_list(d)}


@app.get("/next/{video_id}", dependencies=[Depends(check_key)])
def next_tracks(video_id: str, limit: int = Query(default=25, ge=1, le=50)):
    """Lagu berikutnya / radio (untuk autoplay)."""
    d = cached(
        f"nx:{video_id}:{limit}",
        lambda: yt.get_watch_playlist(videoId=video_id, limit=limit),
    )
    return {"tracks": norm_list(d.get("tracks"))}


@app.get("/lyrics/{video_id}", dependencies=[Depends(check_key)])
def lyrics(video_id: str):
    def load():
        wp = yt.get_watch_playlist(videoId=video_id)
        lid = wp.get("lyrics")
        return yt.get_lyrics(lid) if lid else None

    d = cached(f"ly:{video_id}", load)
    if not d:
        raise HTTPException(status_code=404, detail="Lirik tidak tersedia")
    return {"lyrics": d.get("lyrics"), "source": d.get("source")}
