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
if [ -L "$cache_dir" ]; then
  printf 'Free Games cache directory must not be a symlink: %s\n' "$cache_dir" >&2
  exit 1
fi
mkdir -p "$cache_dir"
cache_dir=$(realpath "$cache_dir")

max_entries="${FREE_GAMES_MAX_ENTRIES:-200}"
max_cache_mb="${FREE_GAMES_CACHE_MB:-200}"
max_cache_bytes=$((max_cache_mb * 1024 * 1024))

cache_bytes() { du -sb "$cache_dir" 2>/dev/null | awk '{print $1}'; }

prune_cache() {
  local bytes old
  bytes=$(cache_bytes)
  [ "${bytes:-0}" -le "$max_cache_bytes" ] && return 0
  while [ "${bytes:-0}" -gt "$max_cache_bytes" ]; do
    old=$(find "$cache_dir" -maxdepth 1 -type f \( -iname 'sg-*.png' -o -iname 'sg-*.jpg' -o -iname 'sg-*.jpeg' -o -iname 'sg-*.webp' \) -printf '%T@ %p\n' 2>/dev/null | sort -n | head -n1 | cut -d' ' -f2-)
    [ -n "$old" ] || return 1
    rm -f -- "$old" || return 1
    bytes=$(cache_bytes)
  done
  return 0
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

artwork_url_ok() {
  local u="$1" hostpart host
  [[ "$u" == https://* ]] || return 1
  [[ "$u" != *"@"* ]] || return 1
  hostpart="${u#https://}"
  hostpart="${hostpart%%/*}"
  [[ "$hostpart" == *:* ]] && return 1
  host="${hostpart,,}"
  case "$host" in
    m.media-amazon.com|*.amazon.com|cdn1.epicgames.com|cdn2.unrealengine.com|*.epicgames.com|*.unrealengine.com) return 0 ;;
  esac
  return 1
}

# --- artwork cache ---------------------------------------------------------
cache_image() {
  local url="$1"
  [ -n "$url" ] || { printf ''; return 0; }
  artwork_url_ok "$url" || { printf ''; return 0; }
  local name ext out
  name=$(printf '%s' "$url" | md5sum | cut -c1-16)
  ext="${url##*.}"
  ext="${ext%%\?*}"
  case "$ext" in png|jpg|jpeg|webp) ;; *) ext=jpg ;; esac
  out="$cache_dir/sg-$name.$ext"
  case "$out" in
    "$cache_dir"/sg-*.png|"$cache_dir"/sg-*.jpg|"$cache_dir"/sg-*.jpeg|"$cache_dir"/sg-*.webp) ;;
    *) printf ''; return 0 ;;
  esac
  if [ -L "$out" ]; then rm -f "$out"; fi
  prune_cache || { printf ''; return 0; }
  if [ ! -s "$out" ]; then
    prune_cache || { printf ''; return 0; }
    if curl -g -sS --max-time 25 --max-filesize 5242880 --url "$url" -o "$out.part" 2>/dev/null; then
      mv "$out.part" "$out" || { rm -f "$out.part"; printf ''; return 0; }
      prune_cache || { rm -f "$out"; printf ''; return 0; }
    else
      rm -f "$out.part"
    fi
  fi
  [ -s "$out" ] && printf '%s' "$out" || printf ''
}

# --- Epic ------------------------------------------------------------------
curl -g -sS --max-time 25 --max-filesize 8388608 -o "$work/epic.json" \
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

if [ -s "$work/epic.jsonl" ]; then
  head -n "$max_entries" "$work/epic.jsonl" > "$work/epic.jsonl.tmp" && mv "$work/epic.jsonl.tmp" "$work/epic.jsonl"
fi

# --- Prime Gaming / Luna ---------------------------------------------------
curl -g -sS --max-time 25 --max-filesize 8388608 -o "$work/prime.xml" \
  "https://feed.eikowagenknecht.com/lootscraper_amazon_game.xml" 2>/dev/null || true

if [ -s "$work/prime.xml" ]; then
  python3 - "$work/prime.xml" "$max_entries" > "$work/prime.jsonl" 2>/dev/null <<'PY' || true
import html, json, re, sys

max_entries = int(sys.argv[2]) if len(sys.argv) > 2 else 200
seen = 0

try:
    raw = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except Exception:
    sys.exit(0)

for ent in re.findall(r"<entry>(.*?)</entry>", raw, re.S):
    if seen >= max_entries:
        break
    m = re.search(r"<title>(.*?)</title>", ent, re.S)
    if not m:
        continue
    title = html.unescape(m.group(1)).strip()
    title = re.sub(r"^Amazon Prime \([^)]*\)\s*-\s*", "", title).strip()
    if not title:
        continue
    seen += 1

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
while IFS= read -r row; do
  [ -n "$row" ] || continue
  img=$(printf '%s' "$row" | jq -r '.image // ""')
  local_img=$(cache_image "$img")
  printf '%s' "$row" | jq -c --arg p "$local_img" '.image = $p'
done < "$work/rows.jsonl" > "$work/final.jsonl"

jq -s 'unique_by(.source + "|" + .state + "|" + .title)' "$work/final.jsonl"
