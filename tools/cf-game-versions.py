#!/usr/bin/env python3
"""Which CurseForge game versions a release is marked for.

    cf-game-versions.py cf-versions.json live.txt TYPE_ID   prints a JSON list of ids
    cf-game-versions.py --test                              runs the checks below

cf-versions.json is CurseForge's /api/game/versions. live.txt is Blizzard's
version service for the product (lines of Region|...|BuildId|VersionsName|...),
and may be empty or missing. The answer is the live version plus any newer one
CurseForge lists: it lists a patch before the patch is live, and an updater
refuses a file marked only for a version newer than the player's game. Regions
can differ during a patch day, so "live" is the oldest of them. With no live
version to go by, the two newest.
"""
import json
import re
import sys


def ver(name):
    return tuple(int(n) for n in re.findall(r"\d+", name))


def pick(versions, live_text, type_id):
    v = sorted((x for x in versions if x.get("gameVersionTypeID") == type_id), key=lambda x: ver(x["name"]))
    if not v:
        sys.exit("no CurseForge game version of type %d" % type_id)
    builds = re.findall(r"\|(\d+\.\d+\.\d+)\.\d+\|", live_text)
    live = min(map(ver, builds)) if builds else None
    if any(ver(x["name"]) == live for x in v):
        return [x for x in v if ver(x["name"]) >= live], live
    return v[-2:], None


def test():
    cf = [
        {"id": 1, "gameVersionTypeID": 5, "name": "12.1.0"},
        {"id": 10, "gameVersionTypeID": 7, "name": "1.60.0"},
        {"id": 11, "gameVersionTypeID": 7, "name": "1.60.1"},
        {"id": 14, "gameVersionTypeID": 7, "name": "1.60.2"},
        {"id": 12, "gameVersionTypeID": 7, "name": "1.60.10"},
    ]
    head = "Region!STRING:0|BuildConfig!HEX:16|CDNConfig!HEX:16|KeyRing!HEX:16|BuildId!DEC:4|VersionsName!String:0|ProductConfig!HEX:16\n## seqn = 1\n"
    line = "%s|aa|bb||71619|%s.71619|cc\n"
    def ids(text):
        return [x["id"] for x in pick(cf, text, 7)[0]]
    assert ids(head + line % ("us", "1.60.1")) == [11, 14, 12], "live and newer, by version not id"
    assert ids(head + line % ("us", "1.60.2") + line % ("eu", "1.60.1")) == [11, 14, 12], "oldest region"
    assert ids(head + line % ("us", "1.60.10")) == [12], "newest is live"
    assert ids("") == [14, 12], "no live version: the two newest"
    assert ids(head + line % ("us", "1.61.0")) == [14, 12], "live not listed yet: the two newest"
    print("cf-game-versions: 5 checks pass")


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        test()
        sys.exit()
    try:
        live_text = open(sys.argv[2]).read()
    except OSError:
        live_text = ""
    keep, live = pick(json.load(open(sys.argv[1])), live_text, int(sys.argv[3]))
    if not live:
        print("::warning::Live game version not found; marking for the newest CurseForge versions.", file=sys.stderr)
    print("CurseForge game versions:", ", ".join(x["name"] for x in keep), file=sys.stderr)
    print(json.dumps([x["id"] for x in keep]))
