#!/usr/bin/env bash
# Free game claims for one region, from two public feeds. No account, no key.
#
#   Epic  : store-site-backend-static.ak.epicgames.com/freeGamesPromotions
#   Prime : feed.eikowagenknecht.com/lootscraper_amazon_game.xml  (LootScraper)
#
# Cover art is downloaded once into ~/.cache/shaun-free-games and referenced by
# local path, so the panel renders offline and never re-fetches artwork.
#
# Output: one JSON array of
#   {source, state, title, url, image, start, end, error}

set -uo pipefail

country="${FREE_GAMES_COUNTRY:-ZA}"
locale="${FREE_GAMES_LOCALE:-en-US}"
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/shaun-free-games"
mkdir -p "$cache_dir"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# --- artwork cache ---------------------------------------------------------
# Refuse to write through a symlinked cache root (could redirect elsewhere).
cache_safe() {
  [ -d "$cache_dir" ] && [ ! -L "$cache_dir" ]
}

cache_image() {
  local url="$1"
  [ -n "$url" ] || { printf ''; return 0; }
  if ! cache_safe; then
    echo "shaun-free-games: cache_dir is a symlink; refusing to write art" >&2
    printf ''
    return 0
  fi
  local name ext out
  name=$(printf '%s' "$url" | md5sum | cut -c1-16)
  ext="${url##*.}"
  ext="${ext%%\?*}"
  case "$ext" in png|jpg|jpeg|webp) ;; *) ext=jpg ;; esac
  out="$cache_dir/$name.$ext"
  if [ ! -s "$out" ]; then
    # Cap each transfer and reject non-image payloads (HTML error pages).
    curl -sS --max-time 25 --max-filesize 5242880 -o "$out.part" "$url" 2>/dev/null \
      && case "$(file -b --mime-type "$out.part" 2>/dev/null)" in
        image/png|image/jpeg|image/gif|image/webp) mv "$out.part" "$out" ;;
        *) rm -f "$out.part" ;;
      esac
  fi
  [ -s "$out" ] && printf '%s' "$out" || printf ''
}

# --- artwork cache prune (keep under ~40 MB) --------------------------------
prune_cache() {
  [ -d "$cache_dir" ] || return 0
  # Refuse to prune through a symlinked cache root (could point elsewhere).
  [ -L "$cache_dir" ] && { echo "shaun-free-games: cache_dir is a symlink; refusing to prune" >&2; return 0; }
  python3 - "$cache_dir" <<'PY' || true
import os, sys
cache_dir = sys.argv[1]
limit = 40 * 1024 * 1024
IMAGE_EXT = {".png", ".jpg", ".jpeg", ".webp"}
total = 0
files = []
for name in os.listdir(cache_dir):
    p = os.path.join(cache_dir, name)
    try:
        st = os.stat(p)
    except OSError:
        continue
    if not os.path.isfile(p):
        continue
    # Only artwork images are eligible for pruning; leave other files alone.
    if os.path.splitext(name)[1].lower() not in IMAGE_EXT:
        continue
    total += st.st_size
    files.append((st.st_mtime, p))
if total > limit:
    files.sort(key=lambda t: t[0])
    for mtime, p in files:
        if total <= limit:
            break
        try:
            sz = os.path.getsize(p)
            os.unlink(p)
            total -= sz
        except OSError:
            pass
PY
}

# --- Epic ------------------------------------------------------------------
curl -sS --max-time 25 --max-filesize 8388608 -o "$work/epic.json" \
  "https://store-site-backend-static.ak.epicgames.com/freeGamesPromotions?locale=$locale&country=$country&allowCountries=$country" \
  2>/dev/null || true

if [ -s "$work/epic.json" ]; then
  jq -c --arg loc "$locale" '
    .data.Catalog.searchStore.elements[]? | . as $e |
    ([.promotions.promotionalOffers[]?.promotionalOffers[]?
       | select(.discountSetting.discountPercentage == 0)] | first) as $now |
    ([.promotions.upcomingPromotionalOffers[]?.promotionalOffers[]?
       | select(.discountSetting.discountPercentage == 0)] | first) as $next |
    [ (if $now then {
          source: "epic", state: "now", title: $e.title,
          url: (if ($e.offerMappings[0].pageSlug // null) then "https://store.epicgames.com/" + $loc + "/p/" + $e.offerMappings[0].pageSlug
                elif ($e.productSlug // null) then "https://store.epicgames.com/" + $loc + "/p/" + $e.productSlug
                else "https://store.epicgames.com/" + $loc + "/free-games" end),
          image: (([$e.keyImages[]? | select(.type == "OfferImageWide") | .url] | first)
                  // ([$e.keyImages[]? | select(.type == "Thumbnail") | .url] | first) // ""),
          start: $now.startDate, end: $now.endDate } else empty end),
      (if $next then {
          source: "epic", state: "upcoming", title: $e.title,
          url: (if ($e.offerMappings[0].pageSlug // null) then "https://store.epicgames.com/" + $loc + "/p/" + $e.offerMappings[0].pageSlug
                elif ($e.productSlug // null) then "https://store.epicgames.com/" + $loc + "/p/" + $e.productSlug
                else "https://store.epicgames.com/" + $loc + "/free-games" end),
          image: (([$e.keyImages[]? | select(.type == "OfferImageWide") | .url] | first)
                  // ([$e.keyImages[]? | select(.type == "Thumbnail") | .url] | first) // ""),
          start: $next.startDate, end: $next.endDate } else empty end)
    ] | .[]
  ' "$work/epic.json" > "$work/epic.jsonl" 2>/dev/null || true
fi

# --- Prime Gaming / Luna ---------------------------------------------------
curl -sS --max-time 25 --max-filesize 8388608 -o "$work/prime.xml" \
  "https://feed.eikowagenknecht.com/lootscraper_amazon_game.xml" 2>/dev/null || true

if [ -s "$work/prime.xml" ]; then
  python3 - "$work/prime.xml" > "$work/prime.jsonl" 2>/dev/null <<'PY' || true
import html, json, re, sys

try:
    raw = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except Exception:
    sys.exit(0)

for ent in re.findall(r"<entry>(.*?)</entry>", raw, re.S):
    m = re.search(r"<title>(.*?)</title>", ent, re.S)
    if not m:
        continue
    title = html.unescape(m.group(1)).strip()
    title = re.sub(r"^Amazon Prime \([^)]*\)\s*-\s*", "", title).strip()
    if not title:
        continue

    content = html.unescape(ent)
    img = re.search(r'<img[^>]+src="([^"]+)"', content)
    links = re.findall(r'href="([^"]+)"', content)
    claim = next((l for l in links if "luna.amazon.com" in l or "gaming.amazon.com" in l), "")

    text = re.sub(r"<[^>]+>", " ", content)
    mfrom = re.search(r"Offer valid from:\s*([0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9:]+)", text)
    mto = re.search(r"Offer valid to:\s*([0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9:]+)", text)

    def iso(s):
        s = (s or "").strip()
        if not s:
            return ""
        if "T" not in s:
            s = s.replace(" ", "T") + ":00.000Z"
        return s

    print(json.dumps({
        "source": "prime",
        "state": "now",
        "title": title,
        "url": claim,
        "image": img.group(1) if img else "",
        "start": iso(mfrom.group(1) if mfrom else ""),
        "end": iso(mto.group(1) if mto else ""),
    }))
PY
fi

# --- merge -----------------------------------------------------------------
: > "$work/rows.jsonl"
for f in "$work/epic.jsonl" "$work/prime.jsonl"; do
  [ -s "$f" ] || continue
  cat "$f" >> "$work/rows.jsonl"
done

if [ ! -s "$work/rows.jsonl" ]; then
  printf '[]\n'
  exit 0
fi

# Cache each cover and point the row at the local copy.
: > "$work/final.jsonl"
# Prune before downloading too, so we never exceed the cap even if the
# feed returns many new covers in one run.
prune_cache
dl_budget="${FREE_GAMES_MAX_DOWNLOADS:-120}"
dl_done=0
while IFS= read -r row; do
  [ -n "$row" ] || continue
  img=$(printf '%s' "$row" | jq -r '.image // ""')
  local_img=""
  if [ -n "$img" ] && [ "$dl_done" -lt "$dl_budget" ]; then
    local_img=$(cache_image "$img")
    dl_done=$((dl_done + 1))
  fi
  printf '%s' "$row" | jq -c --arg p "$local_img" '.image = $p'
done < "$work/rows.jsonl" > "$work/final.jsonl"

# Keep the artwork cache bounded.
prune_cache

jq -s 'unique_by(.source + "|" + .state + "|" + .title)' "$work/final.jsonl"
