#!/usr/bin/env python3
"""Tries the add-on on a throwaway Jellyfin that has it installed.

Never run it against a real server: it makes accounts and changes history.
Needs an administrator "alex" with the password "pw", and at least one series.

    python3 jellyfin-addon/check.py [http://127.0.0.1:8096]
"""
import json
import sys
import time
import urllib.error
import urllib.request

BASE = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8096"


def call(method, path, token=None, body=None, device="check", ok=True):
    auth = f'MediaBrowser Client="check", Device="check", DeviceId="{device}", Version="1"'
    request = urllib.request.Request(
        BASE + path,
        method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "Authorization": auth + (f', Token="{token}"' if token else "")},
    )
    try:
        with urllib.request.urlopen(request) as answer:
            data = answer.read()
            status = answer.status
    except urllib.error.HTTPError as error:
        if ok:
            raise SystemExit(f"{method} {path}: {error.code} {error.read()[:300]}")
        return error.code, None
    return status, json.loads(data) if data[:1] in (b"{", b"[") else data


class Account:
    def __init__(self, name, device=None):
        self.device = device or f"check-{name}"
        _, answer = call("POST", "/Users/AuthenticateByName", body={"Username": name, "Pw": "pw"}, device=self.device)
        self.token, self.id = answer["AccessToken"], answer["User"]["Id"]

    def call(self, method, path, body=None, ok=True):
        return call(method, path, self.token, body, self.device, ok)

    def row(self, row_id, values):
        self.call(
            "POST",
            f"/DisplayPreferences/{row_id}?userId={self.id}&client=lgscobra.xyz",
            {"Id": row_id, "Client": "lgscobra.xyz", "CustomPrefs": values},
        )

    def people(self, profile="main"):
        return {p["Name"]: p for p in self.call("GET", f"/Lgscobra/People?profile={profile}")[1]["People"]}

    def profile(self, person, profile="main"):
        return self.call("GET", f"/Lgscobra/People/{person}?profile={profile}")[1]


def check(what, good):
    print(("ok    " if good else "FAILED ") + what)
    if not good:
        raise SystemExit(1)


admin = Account("alex")
known = {u["Name"] for u in admin.call("GET", "/Users")[1]}
for name in ("addon-a", "addon-b"):
    if name not in known:
        admin.call("POST", "/Users/New", {"Name": name, "Password": "pw"})
a, b = Account("addon-a"), Account("addon-b")
for account in (a, b):
    account.row("privacy-main", {})
    account.row("viewer-profiles", {})
    account.row("look-main", {})
episodes = a.call(
    "GET", f"/Items?userId={a.id}&Recursive=true&IncludeItemTypes=Episode&SortBy=SeriesSortName,ParentIndexNumber,IndexNumber"
)[1]["Items"]
first, second, third = episodes[:3]
slipped, skipped, seen_out, taken_off = episodes[3:7]
for episode in episodes[:7]:
    a.call("DELETE", f"/UserPlayedItems/{episode['Id']}?userId={a.id}")

check("nobody without an account gets in", call("GET", "/Lgscobra/People", ok=False)[0] == 401)
check("both accounts are listed", {"addon-a", "addon-b"} <= set(b.people()))
check("only the asker is marked as such", [n for n, p in b.people().items() if p["Me"]] == ["addon-b"])

# What an account plays, told to the server by any Jellyfin app.
a.call("POST", "/Sessions/Playing", {"ItemId": first["Id"], "PositionTicks": 0})
a.call("POST", "/Sessions/Playing/Progress", {"ItemId": first["Id"], "PositionTicks": 6_000_000_000, "IsPaused": True})
now = b.people()["addon-a"]["Now"]
check("others see what plays, how far and paused", (now["ItemId"], now["PositionTicks"], now["Paused"]) == (first["Id"], 6_000_000_000, True))
a.call("POST", "/Sessions/Playing/Stopped", {"ItemId": first["Id"], "PositionTicks": 6_000_000_000})
check("and that it stopped", "Now" not in b.people()["addon-a"])

before = b.profile(a.id)["Totals"]
a.call("POST", f"/UserPlayedItems/{second['Id']}?userId={a.id}")
after = b.profile(a.id)
check("a finished episode counts at once", after["Totals"]["Episodes"] == before["Episodes"] + 1)
place = after["Series"][0]
check("the series says which episode", (place["EpisodeId"], place["Number"], place["Finished"]) == (second["Id"], second["IndexNumber"], True))
b.call("POST", f"/UserPlayedItems/{second['Id']}?userId={b.id}")
check("what both watched is found", b.profile(a.id)["Shared"]["Series"] == 1)

# Opened by mistake. The server itself says "never watched, played just now".
OLD = "2026-01-10T20:00:00Z"
SECOND = 10_000_000


def play(account, episode, start, end, seconds):
    account.call("POST", "/Sessions/Playing", {"ItemId": episode["Id"], "PositionTicks": start})
    time.sleep(seconds)
    account.call("POST", "/Sessions/Playing/Progress", {"ItemId": episode["Id"], "PositionTicks": end})
    account.call("POST", "/Sessions/Playing/Stopped", {"ItemId": episode["Id"], "PositionTicks": end})


a.call("POST", f"/UserPlayedItems/{slipped['Id']}?userId={a.id}&datePlayed={OLD}")
before, listed = a.profile(a.id), b.people()["addon-a"]
play(a, slipped, 0, 2 * SECOND, 1)
own = a.call("GET", f"/UserItems/{slipped['Id']}/UserData?userId={a.id}")[1]
check("the server forgets a watched title that is opened again", not own["Played"] and own["LastPlayedDate"] > OLD)
after = a.profile(a.id)
check("their page does not", after["Totals"] == before["Totals"] and after["Days"] == before["Days"])
check("and nothing moves to the top", (after["Recent"], b.people()["addon-a"]["Latest"]) == (before["Recent"], listed["Latest"]))
play(a, skipped, 0, int(skipped["RunTimeTicks"] * 0.97), 1)
own = a.call("GET", f"/UserItems/{skipped['Id']}/UserData?userId={a.id}")[1]
check("one skipped to its end is no watched one", own["Played"] and a.profile(a.id)["Totals"] == before["Totals"])
play(a, seen_out, seen_out["RunTimeTicks"] - 10 * SECOND, seen_out["RunTimeTicks"] - 4 * SECOND, 6)
check("one whose end was watched is", a.profile(a.id)["Totals"]["Episodes"] == before["Totals"]["Episodes"] + 1)
a.call("POST", f"/UserPlayedItems/{skipped['Id']}?userId={a.id}")
check("and so is one marked by hand", a.profile(a.id)["Totals"]["Episodes"] == before["Totals"]["Episodes"] + 2)

# Their own look, and what they take off their page.
page = b.profile(a.id)
dated = sum(m["WatchedTicks"] for m in page["Months"])
check("hours and days add up to the months", len(page["Hours"]) == 24 and sum(page["Hours"]) == dated == sum(d["WatchedTicks"] for d in page["Days"]))
films = b.call("GET", f"/Items?userId={b.id}&Recursive=true&IncludeItemTypes=Movie&Limit=5")[1]["Items"]
for month, film in enumerate(films[:2], 2):
    a.call("POST", f"/UserPlayedItems/{film['Id']}?userId={a.id}&datePlayed=2026-{month:02}-01T20:00:00Z")
    b.call("DELETE", f"/UserPlayedItems/{film['Id']}?userId={b.id}")
check("what they saw and the other did not is a tip", {f["Id"] for f in films[:2]} <= set(b.profile(a.id)["Tips"]))
check("their own page has none", not {"Tips", "Shared"} & set(a.profile(a.id)))
a.row("look-main", {"line": "  Hello\n there " + "x" * 200, "light": "teal", "picks": f"{films[0]['Id']},nonsense,{films[1]['Id']}"})
page = b.profile(a.id)
check("their line is one line, and short", page["Person"]["Line"].startswith("Hello there x") and len(page["Person"]["Line"]) == 100)
check("so are light and picks passed on", (page["Person"]["Light"], page["Picks"]) == ("teal", [f["Id"] for f in films[:2]]))
a.row("look-main", {"light": "<b>", "removed": json.dumps({films[0]["Id"]: int(time.time() * 1000), second["SeriesId"]: int(time.time() * 1000)})})
page, person = b.profile(a.id), b.people()["addon-a"]
off = {films[0]["Id"], first["Id"], second["Id"]}
check("a title taken off is gone everywhere", not off & ({r["ItemId"] for r in page["Recent"]} | set(page["Tips"])) and second["SeriesId"] not in {s["SeriesId"] for s in page["Series"]} and person["Latest"]["ItemId"] not in off)
check("only its owner is told", "Removed" not in page and films[0]["Id"] in a.profile(a.id)["Removed"] and "Light" not in person)
# Apart from the others: titles marked in one go carry no date.
again = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + 60))
a.call("POST", f"/UserPlayedItems/{films[0]['Id']}?userId={a.id}&datePlayed={again}")
check("watched again, it is back", films[0]["Id"] in {r["ItemId"] for r in b.profile(a.id)["Recent"]})
a.row("look-main", {})

# The scene at the top of a page: which one it is, and cutting it.
film = max(films, key=lambda f: f["RunTimeTicks"])
a.row("look-main", {"banner": f"{film['Id']}@20000@35"})
wanted = {"ItemId": film["Id"], "AtMs": 20000, "Focus": 35}
check("others are told of their scene", b.people()["addon-a"].get("Banner") == b.profile(a.id)["Person"].get("Banner") == wanted)
for nonsense in ("", "x", film["Id"], f"{film['Id']}@-1@50", f"{film['Id']}@1", f"{b.id}@20000@50"):
    a.row("look-main", {"banner": nonsense})
    check(f"{nonsense[-6:]!r} is no scene", "Banner" not in b.people()["addon-a"])
a.row("look-main", {"banner": f"{film['Id']}@20000@35"})


def scene(account, piece, item=film["Id"]):
    """Asks until it is there, or cannot be; answers with how it stands and the picture."""
    until = time.time() + 180
    while (state := account.call("GET", f"/Lgscobra/Scenes/{item}/{piece}")[1]["State"]) == "Making" and time.time() < until:
        pass
    picture = account.call("GET", f"/Lgscobra/Scenes/{item}/{piece}/Picture", ok=state == "Ready")
    return state, picture[1] if state == "Ready" else picture[0]


route = f"/Lgscobra/Scenes/{film['Id']}"
check("nobody without an account has scenes cut", {call("GET", f"{route}/{p}", ok=False)[0] for p in ("overview", "overview/Picture")} == {401})
check("nor of what is no piece or no film", {b.call("GET", p, ok=False)[0] for p in (f"{route}/loop", f"{route}/loop-1-2", f"{route}/all-1", f"{route}/loop-1x", f"/Lgscobra/Scenes/{b.id}/overview", f"/Lgscobra/Scenes/{first['SeriesId']}/overview")} == {404})
check("past the end there is none", scene(b, f"loop-{film['RunTimeTicks'] // 10_000}") == ("Failed", 404))
check("one that was not asked for has no picture", b.call("GET", f"{route}/still-20123/Picture", ok=False)[0] == 404)
for piece in ("overview", "near-0", "still-20000", "draft-20000", "loop-20000"):
    state, picture = scene(b, piece)
    frames = picture.count(b"ANMF") if state == "Ready" else 0
    check(f"{piece} is cut", state == "Ready" and picture[:4] == b"RIFF" and picture[8:12] == b"WEBP" and (frames >= 90) == piece.startswith(("draft", "loop")))


def everything(account, yes):
    policy = admin.call("GET", f"/Users/{account.id}")[1]["Policy"]
    admin.call("POST", f"/Users/{account.id}/Policy", {**policy, "EnableAllFolders": yes, "EnabledFolders": []})


everything(b, False)
check("who may not see the film gets nothing of it", "Banner" not in b.people()["addon-a"] and {b.call("GET", f"{route}/{p}", ok=False)[0] for p in ("loop-20000", "loop-20000/Picture")} == {404})
everything(b, True)
check("and who may again, does", b.people()["addon-a"].get("Banner") == wanted)

badges = {"night-owl": [1, first["SeriesName"]], "triple-bill": [2, "Not on this server"], "early-bird": [3]}
a.row("badges-main", {"badges": json.dumps(badges)})
seen = json.loads(b.profile(a.id)["Badges"])
check("badges are passed on, titles only where the other has them", seen == {**badges, "triple-bill": [2]})
check("their owner gets them whole", json.loads(a.profile(a.id)["Badges"]) == badges)

# Turning it off.
a.call("POST", "/Sessions/Playing", {"ItemId": first["Id"], "PositionTicks": 0})
a.row("privacy-main", {"public": "false"})
a.row("look-main", {"line": "Hi", "light": "teal", "banner": f"{film['Id']}@20000@35"})
hidden, page = b.people()["addon-a"], b.profile(a.id)
check("a private person shows a name alone", hidden["Private"] and not hidden["Online"] and not {"Now", "Latest", "LastSeen"} & set(hidden))
check("and an empty page", set(page) == {"Person"} and not {"Now", "Latest", "LastSeen"} & set(page["Person"]))
check("the administrator sees no more", set(admin.profile(a.id)) == {"Person"})
check("nor their line or scene", not {"Line", "Light", "Banner"} & set(hidden) | {"Banner"} & set(page["Person"]))
check("they still see their own", "Now" in a.people()["addon-a"] and "Totals" in a.profile(a.id))
a.row("privacy-main", {"public": "true"})
check("and can turn it on again", "Now" in b.people()["addon-a"])
a.call("POST", "/Sessions/Playing/Stopped", {"ItemId": first["Id"], "PositionTicks": 0})

# Whose server it is. The one who set it up, until someone goes by the name.
def owners():
    # Not by name: two of them have the same here.
    return [p["Id"] for p in b.call("GET", "/Lgscobra/People?profile=main")[1]["People"] if p["Owner"]]


def named(account, name, **extra):
    profiles = {"main": {"name": name, "at": 1}, **{key: {"name": value, "at": 1} for key, value in extra.items()}}
    account.row("viewer-profiles", {"profiles": json.dumps(profiles)})


def administrator(account, yes):
    policy = admin.call("GET", f"/Users/{account.id}")[1]["Policy"]
    admin.call("POST", f"/Users/{account.id}/Policy", {**policy, "IsAdministrator": yes})


admin.row("viewer-profiles", {})
administrator(b, False)
check("the first administrator is the owner", owners() == [admin.id])
named(a, "Lgscobra")
check("taking the name does not make one it", owners() == [admin.id])
administrator(b, True)
check("nor does being another administrator", owners() == [admin.id])
named(b, "Someone", **{"viewer-00000000-0000-4000-8000-000000000002": " LGSCOBRA"})
check("an administrator who goes by the name is, with that profile", owners() == [f"{b.id}.viewer-00000000-0000-4000-8000-000000000002"])
administrator(b, False)
check("and no longer when they are none", owners() == [admin.id])
b.row("viewer-profiles", {})
renamed = {**b.call("GET", f"/Users/{b.id}")[1], "Name": "Lgscobra"}
admin.call("POST", f"/Users?userId={b.id}", renamed)
check("so is the one account of that name", owners() == [b.id])
admin.call("POST", f"/Users?userId={b.id}", {**renamed, "Name": "addon-b"})
a.row("viewer-profiles", {})

# An extra profile, which the server itself knows nothing of.
extra = "viewer-00000000-0000-4000-8000-000000000001"
a.row(
    "viewer-profiles",
    {"profiles": json.dumps({"main": {"name": "Ana", "at": 1, "avatar": "builtin:star"}, extra: {"name": "Kid", "at": 1, "avatar": "data:image/png;base64,iVBORw0KGgo="}})},
)
stamp = int(time.time() * 1000)
a.row(f"history-{extra}", {"history": json.dumps({third["Id"]: [0, 1, stamp, third["SeriesId"], third["SeasonId"]]})})
people = b.people()
check("extra profiles are listed under their account", people["Kid"]["Account"] == "addon-a" and "Ana" in people)
kid = people["Kid"]["Id"]
check("with their own history", [s["EpisodeId"] for s in b.profile(kid)["Series"]] == [third["Id"]])
check("and photo, open to the app's picture loader", call("GET", f"/Lgscobra/People/{kid}/Photo")[1][:4] == b"\x89PNG")
a.call("POST", "/Lgscobra/Here", {"Profile": extra, "ItemId": first["Id"], "PositionTicks": 0, "Paused": False})
a.call("POST", "/Lgscobra/Here", {"Profile": extra, "PositionTicks": 0})
a.row(f"history-{extra}", {"history": json.dumps({third["Id"]: [0, 1, stamp, third["SeriesId"], third["SeasonId"]], first["Id"]: [600_000, 0, int(time.time() * 1000), first["SeriesId"], first["SeasonId"]]})})
people = b.people()
check("what they opened by mistake stays out as well", people["Kid"]["Latest"]["ItemId"] == third["Id"])
a.call("POST", "/Lgscobra/Here", {"Profile": extra, "ItemId": third["Id"], "PositionTicks": 50, "Paused": False})
people = b.people()
check("what they play is theirs, not the account's", people["Kid"]["Now"]["ItemId"] == third["Id"] and "Now" not in people["Ana"])
check("a profile may only speak for its own account", [n for n, p in b.people(extra).items() if p["Me"]] == ["addon-b"])
a.row(f"privacy-{extra}", {"public": "false"})
people = b.people()
check("each profile has its own switch", people["Kid"]["Private"] and not people["Ana"]["Private"])
check("a stranger's id is no one", b.call("GET", "/Lgscobra/People/nobody", ok=False)[0] == 404)

for account in (a, b):
    admin.call("DELETE", f"/Users/{account.id}")
print("all good")
