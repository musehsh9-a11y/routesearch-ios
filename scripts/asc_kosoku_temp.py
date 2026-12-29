#!/usr/bin/env python3
"""Temporary ASC helper for kosoku-traffic app (6853127611). No secrets printed."""
import os, sys, time, json, urllib.request, urllib.error
import jwt

APP_ID = "6853127611"
BASE = "https://api.appstoreconnect.apple.com"

def token():
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ISSUER_ID"], "iat": now, "exp": now + 900,
         "aud": "appstoreconnect-v1"},
        os.environ["KEY_CONTENT"], algorithm="ES256",
        headers={"kid": os.environ["KEY_ID"], "typ": "JWT"})

TOK = token()

def req(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    r = urllib.request.Request(BASE + path, data=data, method=method,
        headers={"Authorization": f"Bearer {TOK}",
                 "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(r) as resp:
            raw = resp.read()
            return resp.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raw = e.read().decode(errors="replace")
        print(f"HTTP {e.code} {method} {path}: {raw[:1500]}")
        return e.code, {}

def get(path):
    return req("GET", path)[1]

def inspect():
    app = get(f"/v1/apps/{APP_ID}?include=appInfos")
    a = app.get("data", {}).get("attributes", {})
    print("APP:", a.get("name"), a.get("bundleId"), "sku:", a.get("sku"),
          "primaryLocale:", a.get("primaryLocale"))
    for inc in app.get("included", []):
        print(" included:", inc["type"], inc["id"],
              json.dumps(inc.get("attributes", {}), ensure_ascii=False)[:300])
    builds = get(f"/v1/builds?filter[app]={APP_ID}&sort=-uploadedDate&limit=6&include=preReleaseVersion")
    vers = {i["id"]: i["attributes"].get("version") for i in builds.get("included", [])}
    for b in builds.get("data", []):
        at = b["attributes"]
        prv = (b.get("relationships", {}).get("preReleaseVersion", {}).get("data") or {})
        print("BUILD", b["id"], at.get("version"), "marketing:", vers.get(prv.get("id")),
              at.get("processingState"), at.get("uploadedDate"), "expired:", at.get("expired"))
    versions = get(f"/v1/apps/{APP_ID}/appStoreVersions?limit=5")
    for v in versions.get("data", []):
        at = v["attributes"]
        print("VERSION", v["id"], at.get("versionString"), at.get("appStoreState"),
              at.get("platform"), "releaseType:", at.get("releaseType"))
        locs = get(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")
        for l in locs.get("data", []):
            la = l["attributes"]
            print("  LOC", l["id"], la.get("locale"),
                  "desc:", repr((la.get("description") or "")[:60]),
                  "kw:", repr(la.get("keywords")),
                  "support:", la.get("supportUrl"),
                  "marketing:", la.get("marketingUrl"),
                  "promo:", repr((la.get("promotionalText") or "")[:40]))
            sets = get(f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets")
            for s in sets.get("data", []):
                shots = get(f"/v1/appScreenshotSets/{s['id']}/appScreenshots")
                print("    SHOTSET", s["attributes"].get("screenshotDisplayType"),
                      "count:", len(shots.get("data", [])))
        rd = get(f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail")
        print("  REVIEW_DETAIL:", json.dumps((rd.get("data") or {}).get("attributes", {}),
                                             ensure_ascii=False)[:500])
        brel = get(f"/v1/appStoreVersions/{v['id']}/build")
        print("  VERSION_BUILD:", (brel.get("data") or {}).get("id"))
    infos = get(f"/v1/apps/{APP_ID}/appInfos?include=primaryCategory,secondaryCategory,primarySubcategoryOne,primarySubcategoryTwo")
    for inc in infos.get("included", []):
        print(" CATINC:", inc["type"], inc["id"], inc.get("attributes", {}))
    for info in infos.get("data", []):
        print("APPINFO", info["id"], info["attributes"].get("appStoreState"),
              info["attributes"].get("ageRatingDeclaration"))
        ilocs = get(f"/v1/appInfos/{info['id']}/appInfoLocalizations")
        for l in ilocs.get("data", []):
            la = l["attributes"]
            print("  INFOLOC", l["id"], la.get("locale"), "name:", la.get("name"),
                  "subtitle:", la.get("subtitle"), "privacyUrl:", la.get("privacyPolicyUrl"))
        ard = get(f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
        print("  CATS:", json.dumps(info.get("relationships", {}), ensure_ascii=False)[:600])
        print("  AGE:", json.dumps((ard.get("data") or {}).get("attributes", {}),
                                    ensure_ascii=False)[:800])
    prices = get(f"/v1/apps/{APP_ID}/appPriceSchedule")
    print("PRICE_SCHEDULE:", json.dumps(prices.get("data", {}), ensure_ascii=False)[:300])
    subs = get(f"/v1/apps/{APP_ID}/reviewSubmissions?limit=5")
    for s in subs.get("data", []):
        print("SUBMISSION", s["id"], s["attributes"].get("state"),
              s["attributes"].get("submittedDate"))

if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "inspect"
    if mode == "inspect":
        inspect()
    else:
        print("unknown mode", mode)
