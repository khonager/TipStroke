#!/usr/bin/env python3
"""Report Apple's processing and tester access for the IPA just uploaded."""

import os
import plistlib
import sys
import time
from zipfile import ZipFile

import jwt
import requests


def request(path, filters=None, *, add_build=None):
    now = int(time.time())
    token = jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
        os.environ["ASC_PRIVATE_KEY"],
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"]},
    )
    response = requests.request(
        "POST" if add_build else "GET",
        "https://api.appstoreconnect.apple.com/v1/" + path,
        params=filters,
        json={"data": [{"type": "builds", "id": add_build}]} if add_build else None,
        headers={"Authorization": "Bearer " + token},
        timeout=30,
    )
    response.raise_for_status()
    return response.json()["data"] if response.content else None


def groups_for(build_id):
    groups = request("betaGroups", {"filter[builds]": build_id,
                                    "fields[betaGroups]": "isInternalGroup", "limit": 200})
    return {group["id"]: group["attributes"]["isInternalGroup"] for group in groups}


def check(ipa):
    with ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read("Payload/TipStroke.app/Info.plist"))
    version, number = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    app, = request("apps", {"filter[bundleId]": info["CFBundleIdentifier"]})
    previous_number = os.environ.get("INHERIT_INTERNAL_GROUPS_FROM", "").strip()
    wanted_groups = None
    deadline = time.monotonic() + 40 * 60
    while time.monotonic() < deadline:
        try:
            builds = request("builds", {"filter[app]": app["id"], "filter[version]": number,
                                   "filter[preReleaseVersion.version]": version})
            if builds:
                build, = builds
                state = build["attributes"]["processingState"]
                print(f"TipStroke {version} ({number}): {state}", flush=True)
                if state in {"FAILED", "INVALID"}:
                    sys.exit("Apple could not process this build.")
                if state == "VALID":
                    path = "builds/" + build["id"]
                    groups = groups_for(build["id"])
                    if wanted_groups is None:
                        if previous_number and not groups:
                            previous, = request("builds", {"filter[app]": app["id"],
                                "filter[version]": previous_number, "filter[preReleaseVersion.version]": version})
                            wanted_groups = {key for key, internal in groups_for(previous["id"]).items() if internal}
                        else:
                            wanted_groups = set()
                    missing = wanted_groups - groups.keys()
                    if missing:
                        for group_id in missing:
                            request(f"betaGroups/{group_id}/relationships/builds", add_build=build["id"])
                        time.sleep(20)
                        continue
                    beta = request(path + "/buildBetaDetail")["attributes"]
                    internal = sum(groups.values())
                    print(f"Internal: {beta['internalBuildState']} ({internal} linked groups)")
                    print(f"External: {beta['externalBuildState']} ({len(groups) - internal} linked groups)")
                    return
            else:
                print(f"Waiting for Apple to list TipStroke {version} ({number})", flush=True)
        except requests.HTTPError as error:
            if error.response.status_code != 429 and error.response.status_code < 500:
                raise
        except (requests.Timeout, requests.ConnectionError):
            pass
        time.sleep(30)
    sys.exit(f"Apple has not reported a completed processing state for build {number} after 40 minutes.")


if __name__ == "__main__":
    check(sys.argv[1])
