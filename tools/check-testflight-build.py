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
    groups = request("betaGroups", {
        "filter[builds]": build_id,
        "fields[betaGroups]": "isInternalGroup,hasAccessToAllBuilds",
        "limit": 200,
    })
    return {group["id"]: group["attributes"] for group in groups}


def upload_state(app_id, version, number):
    # Failed uploads may never appear under /builds.
    uploads = request(f"apps/{app_id}/buildUploads", {
        "filter[cfBundleShortVersionString]": version,
        "filter[cfBundleVersion]": number,
        "filter[platform]": "IOS",
    })
    for upload in uploads:
        state = upload["attributes"].get("state") or {}
        if state.get("state") == "FAILED":
            for error in state.get("errors") or []:
                print(f"Apple upload error {error.get('code')}: {error.get('description')}", flush=True)
            sys.exit(f"Apple rejected the upload for TipStroke {version} ({number}).")
        if state.get("state"):
            print(f"Apple upload status: {state['state']}", flush=True)


def check(bundle_id, version, number):
    app, = request("apps", {"filter[bundleId]": bundle_id})
    filters = {"filter[app]": app["id"], "filter[preReleaseVersion.version]": version}
    previous_number = os.environ.get("INHERIT_INTERNAL_GROUPS_FROM", "").strip()
    targets = {}
    if previous_number:
        previous, = request("builds", {**filters, "filter[version]": previous_number})
        targets = {key: attrs for key, attrs in groups_for(previous["id"]).items() if attrs["isInternalGroup"]}
        auto = sum(bool(attrs.get("hasAccessToAllBuilds")) for attrs in targets.values())
        print(f"Prior build {previous_number}: {len(targets)} internal groups, {auto} with access to all builds", flush=True)
    inspect_upload = True
    started_valid = None
    last_attempt = {}
    deadline = time.monotonic() + 40 * 60
    while time.monotonic() < deadline:
        try:
            builds = request("builds", {**filters, "filter[version]": number})
            if not builds:
                if inspect_upload:
                    try:
                        upload_state(app["id"], version, number)
                    except requests.HTTPError as error:
                        if error.response.status_code not in (400, 403, 404):
                            raise
                        print(f"Upload details unavailable ({error.response.status_code}). Continuing build checks.", flush=True)
                        inspect_upload = False
                print(f"Waiting for Apple to list TipStroke {version} ({number})", flush=True)
            else:
                build, = builds
                state = build["attributes"]["processingState"]
                print(f"TipStroke {version} ({number}): {state}", flush=True)
                if state in {"FAILED", "INVALID"}:
                    sys.exit("Apple could not process this build.")
                if state == "VALID":
                    now = time.monotonic()
                    if started_valid is None:
                        started_valid = now
                    groups = groups_for(build["id"])
                    beta = request("builds/" + build["id"] + "/buildBetaDetail")["attributes"]
                    internal = sum(attrs["isInternalGroup"] for attrs in groups.values())
                    print(f"Internal: {beta['internalBuildState']} ({internal} linked groups)", flush=True)
                    print(f"External: {beta['externalBuildState']} ({len(groups) - internal} linked groups)", flush=True)
                    missing = targets.keys() - groups.keys()
                    # Apple can mark a build VALID before automatic group assignment.
                    if internal and not missing and beta['internalBuildState'] == 'IN_BETA_TESTING':
                        return
                    if not targets and now - started_valid >= 300:
                        sys.exit(f"Build {number} is valid but internal testing is not active with a linked group after five minutes. Check TestFlight group access.")
                    if now - started_valid >= 120:
                        for group_id in missing:
                            if targets[group_id].get("hasAccessToAllBuilds") or now - last_attempt.get(group_id, -600) < 120:
                                continue
                            last_attempt[group_id] = now
                            try:
                                request(f"betaGroups/{group_id}/relationships/builds", add_build=build["id"])
                            except requests.HTTPError as error:
                                if error.response.status_code not in (409, 422):
                                    raise
                                for detail in error.response.json().get("errors", []):
                                    print(f"Apple assignment response: {detail.get('code')}: {str(detail.get('detail', ''))[:350]}", flush=True)
        except requests.HTTPError as error:
            if error.response.status_code != 429 and error.response.status_code < 500:
                raise
        except (requests.Timeout, requests.ConnectionError):
            pass
        time.sleep(30)
    sys.exit(f"Apple has not confirmed processing and internal tester membership for build {number} after 40 minutes.")


if __name__ == "__main__":
    if sys.argv[1] == "--existing":
        check("de.khonager.tipstroke", sys.argv[2], sys.argv[3])
    else:
        with ZipFile(sys.argv[1]) as archive:
            info = plistlib.loads(archive.read("Payload/TipStroke.app/Info.plist"))
        check(info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"])
