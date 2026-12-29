# Builds Vagoo/Resources/rails.bin, the rail network the app finds the tracks in, from OpenStreetMap.
# Usage: python3 scripts/rails.py            downloads the tracks (about 80 MB) and writes the file
#        python3 scripts/rails.py FILE.json  uses tracks already downloaded
#
# A train can't turn back in the middle of a line. So every junction has two sides, and a train
# that comes in from one can only leave by the other: this is worked out here, once, from the angles.
#
# The file, little endian:
#   "RAIL", version, how many junctions, how many tracks (UInt32 each)
#   for every track: junction and side it starts from and it ends at (UInt32 each: junction * 2 + side),
#     how many points it has (UInt16), how much it costs per metre, in sixteenths (UInt16)
#   for every track, its points: latitude and longitude in units of 0.00001 degrees, the first
#     as Int32, the others as Int16 steps from the one before
import json, math, os, struct, sys, urllib.parse, urllib.request
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
OUTPUT = os.path.join(HERE, "..", "Vagoo", "Resources", "rails.bin")

# Italy, with its lines closed for works or being built, and the lines just over the border with stations in
# stations.csv: Ticino, Tenda, Modane
KINDS = '["railway"~"^(rail|narrow_gauge|light_rail)$"]["service"!~"^(yard|spur)$"]'
QUERY = f"""[out:json][timeout:170];area["ISO3166-1"="IT"][admin_level=2]->.a;
(way{KINDS}(area.a);way["railway"="construction"]["construction"~"^(rail|railway|narrow_gauge|light_rail)$"][!"service"](area.a);way{KINDS}(45.75,8.35,46.6,9.2);way{KINDS}(43.7,7.35,44.3,7.7);way{KINDS}(45.0,6.55,45.25,7.1););
out body;>;out skel qt;"""

TOLERANCE = 6      # metres a track may move when its points are thinned out
HEADING = 25       # metres over which the direction of a track at a junction is measured


def metres(a, b):
    # flat, right for short distances: east and north from a to b
    return (b[1] - a[1]) * 111195 * math.cos(math.radians(a[0])), (b[0] - a[0]) * 111195


def length(points):
    return sum(math.hypot(*metres(a, b)) for a, b in zip(points, points[1:]))


def heading(points):
    # the direction a track leaves its first point in
    total = 0
    for a, b in zip(points, points[1:]):
        total += math.hypot(*metres(a, b))
        if total >= HEADING:
            break
    east, north = metres(points[0], b)
    size = math.hypot(east, north) or 1
    return east / size, north / size


def simplify(points):
    # Douglas-Peucker: drops the points closer than TOLERANCE to the line without them
    keep = {0, len(points) - 1}
    stack = [(0, len(points) - 1)]
    while stack:
        first, last = stack.pop()
        ex, ey = metres(points[first], points[last])
        size = ex * ex + ey * ey
        worst, at = 0, None
        for i in range(first + 1, last):
            px, py = metres(points[first], points[i])
            share = max(0, min(1, (px * ex + py * ey) / size)) if size else 0
            distance = math.hypot(px - ex * share, py - ey * share)
            if distance > worst:
                worst, at = distance, i
        if worst > TOLERANCE:
            keep.add(at)
            stack += [(first, at), (at, last)]
    return [points[i] for i in sorted(keep)]


def cost(tags):
    # how much worse than a main line a metre of this track is: trains keep to the main lines
    if tags["railway"] == "construction":
        return 3
    if tags.get("service"):
        return 2.5
    if tags.get("usage") in ("industrial", "military", "tourism"):
        return 4
    return 1 if tags.get("usage") == "main" else 1.15


def load():
    if len(sys.argv) > 1:
        return json.load(open(sys.argv[1]))["elements"]
    data = urllib.parse.urlencode({"data": QUERY}).encode()
    request = urllib.request.Request("https://overpass-api.de/api/interpreter", data, {"User-Agent": "rail-network-builder/1.0"})
    return json.load(urllib.request.urlopen(request, timeout=180))["elements"]


def build(elements):
    places = {e["id"]: (e["lat"], e["lon"]) for e in elements if e["type"] == "node"}
    ways = [e for e in elements if e["type"] == "way" and all(n in places for n in e["nodes"]) and len(e["nodes"]) > 1]

    # the ways cut at every place where they meet: (nodes, cost)
    uses = defaultdict(int)
    for way in ways:
        for i, node in enumerate(way["nodes"]):
            uses[node] += 1 if 0 < i < len(way["nodes"]) - 1 else 2
    pieces = []
    for way in ways:
        price, start = cost(way["tags"]), 0
        for i in range(1, len(way["nodes"])):
            if uses[way["nodes"][i]] > 1:
                pieces.append((way["nodes"][start:i + 1], price))
                start = i

    # the pieces leaving every node: (piece, whether from its last point, direction)
    ends = defaultdict(list)
    for i, (nodes, _) in enumerate(pieces):
        points = [places[n] for n in nodes]
        ends[nodes[0]].append((i, False, heading(points)))
        ends[nodes[-1]].append((i, True, heading(points[::-1])))

    # the two sides of every node; two lines that only cross become two nodes
    side = {}      # (piece, from its last point) -> (node, which of the lines crossing there, side)
    for node, there in ends.items():
        lines = [there]
        if len(there) == 4:
            first = there[0][2]
            across = min(there[1:], key=lambda e: e[2][0] * first[0] + e[2][1] * first[1])
            rest = [e for e in there[1:] if e is not across]
            straight = lambda a, b: a[2][0] * b[2][0] + a[2][1] * b[2][1] < -0.97
            apart = abs(first[0] * rest[0][2][0] + first[1] * rest[0][2][1]) < 0.9
            if straight(there[0], across) and straight(*rest) and apart:
                lines = [[there[0], across], rest]
        for line, group in enumerate(lines):
            # the axis the tracks lie along, whichever way each points
            x = sum(d[0] * d[0] - d[1] * d[1] for *_, d in group)
            y = sum(2 * d[0] * d[1] for *_, d in group)
            axis = math.atan2(y, x) / 2
            for piece, last, d in group:
                side[piece, last] = (node, line, int(d[0] * math.cos(axis) + d[1] * math.sin(axis) > 0))

    # where just two pieces meet, one on each side, they are one track
    joined = defaultdict(list)
    for end, (node, line, which) in side.items():
        joined[node, line].append((end, which))
    onward = {}
    for there in joined.values():
        if len(there) == 2 and there[0][1] != there[1][1] and there[0][0][0] != there[1][0][0]:
            onward[there[0][0]], onward[there[1][0]] = there[1][0], there[0][0]
    tracks, done = [], set()
    def follow(piece, last):
        # from this end to the other, and on until a junction: (points, cost in metres, end reached)
        points, total, first = [], 0, (piece, last)
        while True:
            done.add(piece)
            nodes, price = pieces[piece]
            part = [places[n] for n in (nodes[::-1] if last else nodes)]
            points += part if not points else part[1:]
            total += length(part) * price
            out = (piece, not last)
            if out not in onward or onward[out][0] in done:
                return points, total, first, out
            piece, last = onward[out]
    for end in side:
        if end not in onward and end[0] not in done:
            tracks.append(follow(*end))
    for piece in range(len(pieces)):
        if piece not in done:
            tracks.append(follow(piece, False))

    # dead ends of sidings lead nowhere: cut until none is left
    while True:
        count = defaultdict(int)
        for _, _, a, b in tracks:
            count[side[a][:2]] += 1
            count[side[b][:2]] += 1
        kept = [t for t in tracks if not ((count[side[t[2]][:2]] == 1 or count[side[t[3]][:2]] == 1) and t[1] > 2 * length(t[0]))]
        if len(kept) == len(tracks):
            break
        tracks = kept

    numbers = {}
    result = []
    for points, total, a, b in tracks:
        size = length(points)
        if size == 0:
            continue
        a, b = [numbers.setdefault(side[e][:2], len(numbers)) * 2 + side[e][2] for e in (a, b)]
        result.append((a, b, simplify(points), round(total / size * 16)))
    return len(numbers), result


def write(junctions, tracks, path):
    head, body = b"", b""
    parts, heads = [], []
    for a, b, points, price in tracks:
        whole = [(round(p[0] * 1e5), round(p[1] * 1e5)) for p in points]
        # a step has to fit 16 bits: a long straight one is cut in equal parts
        steps = [whole[0]]
        for p, q in zip(whole, whole[1:]):
            parts_needed = max(1, math.ceil(max(abs(q[0] - p[0]), abs(q[1] - p[1])) / 32000))
            steps += [(p[0] + (q[0] - p[0]) * i // parts_needed, p[1] + (q[1] - p[1]) * i // parts_needed) for i in range(1, parts_needed + 1)]
        heads.append(struct.pack("<IIHH", a, b, len(steps), price))
        parts.append(struct.pack("<ii", *steps[0]))
        parts += [struct.pack("<hh", q[0] - p[0], q[1] - p[1]) for p, q in zip(steps, steps[1:])]
    data = b"RAIL" + struct.pack("<III", 1, junctions, len(tracks)) + b"".join(heads) + b"".join(parts)
    open(path, "wb").write(data)
    print(f"{junctions} junctions, {len(tracks)} tracks, {sum(len(t[2]) for t in tracks)} points, {len(data) / 1e6:.2f} MB")


if __name__ == "__main__":
    write(*build(load()), OUTPUT)
