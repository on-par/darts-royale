#!/usr/bin/env python3
"""Build, sign, upload to TestFlight and hand the build to an internal tester.

    TESTER=<email of someone on the App Store Connect team> ./testflight.py [--notes "..."] [--reuse-export | --finish]

--finish skips building and uploading, and completes the build already uploaded.
Uses the API key in ~/.appstoreconnect and the "Darts Royale App Store" profile.
The app record must already exist in App Store Connect: Apple has no API for creating one.
"""
import json, os, subprocess, sys, time
from pathlib import Path

REPO = Path(__file__).resolve().parent
T7 = Path(os.environ.get("DARTS_T7", "/Volumes/DartsT7"))
OUT = T7 / "release"
ASC = Path.home() / ".appstoreconnect"
BUNDLE, PROFILE, TEAM, GROUP = "com.onpar.dartsroyale", "Darts Royale App Store", "Q7LB49TPBS", "Team"


def api(method, path, body=None, ok=()):
    args = [str(ASC / "bin/asc"), method, path] + ([json.dumps(body)] if body else [])
    text, _, status = subprocess.run(args, capture_output=True, text=True).stdout.rpartition("\nHTTP ")
    code, data = int(status or 0), json.loads(text) if text.strip() else {}
    if code >= 300 and code not in ok or code == 0:
        sys.exit(f"{method} {path.split('?')[0]} failed ({code}): " + "; ".join(e.get("detail", "") for e in data.get("errors", [])))
    return data


def run(*args):
    r = subprocess.run([str(a) for a in args], cwd=REPO, capture_output=True, text=True)
    if r.returncode:
        sys.exit(f"{args[0]} failed:\n" + (r.stdout + r.stderr)[-3000:])
    return r.stdout + r.stderr


def option(name):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else None


def main():
    tester = os.environ.get("TESTER") or sys.exit("Set TESTER to the tester's email.")
    apps = api("GET", f"/v1/apps?filter[bundleId]={BUNDLE}")["data"]
    if not apps:
        sys.exit(f"No app record for {BUNDLE}. Create it at https://appstoreconnect.apple.com/apps first.")
    app = apps[0]["id"]
    user = next((u for u in api("GET", "/v1/users?limit=200")["data"] if u["attributes"]["username"].lower() == tester.lower()), None)
    if not user:
        sys.exit("That tester isn't on the App Store Connect team, so they can't be an internal tester.")

    # An internal tester must be able to see the app, or Apple answers "Tester(s) cannot be assigned"
    if not user["attributes"]["allAppsVisible"] and not any(a["id"] == app for a in api("GET", f"/v1/users/{user['id']}/visibleApps?limit=200")["data"]):
        api("POST", f"/v1/users/{user['id']}/relationships/visibleApps", {"data": [{"type": "apps", "id": app}]})

    ipa = OUT / "export/DartsRoyale.ipa"
    builds = api("GET", f"/v1/builds?filter[app]={app}&limit=200")["data"]
    number = str(max([int(b["attributes"]["version"]) for b in builds] or [0]) + 1)
    if "--reuse-export" in sys.argv or "--finish" in sys.argv:
        number = subprocess.run(["plutil", "-extract", "ApplicationProperties.CFBundleVersion", "raw", str(OUT / "DartsRoyale.xcarchive/Info.plist")], capture_output=True, text=True, check=True).stdout.strip()
    else:
        print(f"Building {number}")
        run("xcodegen", "generate", "--quiet")
        run("xcodebuild", "-project", "DartsRoyale.xcodeproj", "-scheme", "DartsRoyale", "-configuration", "Release", "-destination", "generic/platform=iOS",
            "-derivedDataPath", T7 / "DerivedData", "-archivePath", OUT / "DartsRoyale.xcarchive", f"CURRENT_PROJECT_VERSION={number}", "CODE_SIGN_STYLE=Manual",
            "CODE_SIGN_IDENTITY=Apple Distribution", f"PROVISIONING_PROFILE_SPECIFIER={PROFILE}", "-quiet", "archive")
        opts = {"method": "app-store-connect", "destination": "export", "teamID": TEAM, "signingStyle": "manual", "signingCertificate": "Apple Distribution",
                "provisioningProfiles": {BUNDLE: PROFILE}, "uploadSymbols": True, "manageAppVersionAndBuildNumber": False}
        import plistlib
        (OUT / "ExportOptions.plist").write_bytes(plistlib.dumps(opts))
        run("xcodebuild", "-exportArchive", "-archivePath", OUT / "DartsRoyale.xcarchive", "-exportOptionsPlist", OUT / "ExportOptions.plist", "-exportPath", OUT / "export")

    if "--finish" not in sys.argv:
        env = dict(l.split("=", 1) for l in (ASC / "ship-it.env").read_text().splitlines() if "=" in l)
        print(f"Uploading build {number}")
        log = run("xcrun", "altool", "--upload-app", "-f", ipa, "-t", "ios", "--apiKey", env["ASC_KEY_ID"], "--apiIssuer", env["ASC_ISSUER_ID"])
        if "No errors uploading" not in log and "UPLOAD SUCCEEDED" not in log:
            sys.exit("Upload did not report success:\n" + log[-2000:])

    groups = [g for g in api("GET", f"/v1/apps/{app}/betaGroups")["data"] if g["attributes"]["isInternalGroup"]]
    group = groups[0]["id"] if groups else api("POST", "/v1/betaGroups", {"data": {"type": "betaGroups", "attributes": {"name": GROUP, "isInternalGroup": True, "hasAccessToAllBuilds": True},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]["id"]
    members = api("GET", f"/v1/betaGroups/{group}/betaTesters?limit=200")["data"]
    if not any((m["attributes"]["email"] or "").lower() == tester.lower() for m in members):
        api("POST", "/v1/betaTesters", {"data": {"type": "betaTesters", "attributes": {"email": tester, "firstName": user["attributes"]["firstName"], "lastName": user["attributes"]["lastName"]}, "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": group}]}}}})
    print("Tester added. Waiting for Apple to process the build.")

    for _ in range(60):
        b = api("GET", f"/v1/builds?filter[app]={app}&filter[version]={number}")["data"]
        state = b[0]["attributes"]["processingState"] if b else "NOT VISIBLE YET"
        if state == "VALID":
            break
        if state in ("FAILED", "INVALID"):
            sys.exit(f"Apple rejected the build: {state}")
        time.sleep(20)
    else:
        sys.exit(f"Still {state} after 20 minutes. Check App Store Connect.")
    notes = option("--notes")
    if notes:
        loc = api("GET", f"/v1/builds/{b[0]['id']}/betaBuildLocalizations")["data"]
        if loc:
            api("PATCH", f"/v1/betaBuildLocalizations/{loc[0]['id']}", {"data": {"type": "betaBuildLocalizations", "id": loc[0]["id"], "attributes": {"whatsNew": notes}}})
        else:
            api("POST", "/v1/betaBuildLocalizations", {"data": {"type": "betaBuildLocalizations", "attributes": {"locale": "en-US", "whatsNew": notes}, "relationships": {"build": {"data": {"type": "builds", "id": b[0]["id"]}}}}})
    detail = api("GET", f"/v1/builds/{b[0]['id']}/buildBetaDetail")["data"]["attributes"]
    print(f"Build {number} is ready. Internal testing: {detail['internalBuildState']}")


main()
