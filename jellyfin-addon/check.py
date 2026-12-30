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
episodes = a.call(
    "GET", f"/Items?userId={a.id}&Recursive=true&IncludeItemTypes=Episode&SortBy=SeriesSortName,ParentIndexNumber,IndexNumber"
)[1]["Items"]
first, second, third = episodes[:3]
for episode in (first, second, third):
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

badges = {"night-owl": [1, first["SeriesName"]], "triple-bill": [2, "Not on this server"], "early-bird": [3]}
a.row("badges-main", {"badges": json.dumps(badges)})
seen = json.loads(b.profile(a.id)["Badges"])
check("badges are passed on, titles only where the other has them", seen == {**badges, "triple-bill": [2]})
check("their owner gets them whole", json.loads(a.profile(a.id)["Badges"]) == badges)

# Turning it off.
a.call("POST", "/Sessions/Playing", {"ItemId": first["Id"], "PositionTicks": 0})
a.row("privacy-main", {"public": "false"})
hidden, page = b.people()["addon-a"], b.profile(a.id)
check("a private person shows a name alone", hidden["Private"] and not hidden["Online"] and not {"Now", "Latest", "LastSeen"} & set(hidden))
check("and an empty page", set(page) == {"Person"} and not {"Now", "Latest", "LastSeen"} & set(page["Person"]))
check("the administrator sees no more", set(admin.profile(a.id)) == {"Person"})
check("they still see their own", "Now" in a.people()["addon-a"] and "Totals" in a.profile(a.id))
a.row("privacy-main", {"public": "true"})
check("and can turn it on again", "Now" in b.people()["addon-a"])
a.call("POST", "/Sessions/Playing/Stopped", {"ItemId": first["Id"], "PositionTicks": 0})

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
