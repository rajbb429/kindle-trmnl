"""Find the right Kindle jailbreak from the serial number and firmware, using kindlemodding.org's own data
(the same lists their Jailbreaking Wizard reads).

  python3 scripts/pick_jailbreak.py --serial G000XXXX --firmware 5.18.1.1 [--registered yes|no] [--ads yes|no]

Serial and firmware are on the Kindle under Settings > Device options > Device info."""
import argparse, json, sys, urllib.request

BASE = "https://kindlemodding.org/"


def get(path):
    req = urllib.request.Request(BASE + path, headers={"User-Agent": "kindle-trmnl/1.0"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read())


def serial_info(serial):
    serial = serial.upper().replace(" ", "")
    if len(serial) in (2, 3):
        return 0 if len(serial) == 2 else 1, serial
    if serial.startswith("G"):
        return 1, serial[3:6]
    if serial[:1] in "0123456789ABCDEF":
        return 0, serial[2:4]
    raise ValueError("That doesn't look like a Kindle serial number.")


def vcmp(a, b):
    a, b = [int(x) for x in a.split(".")], [int(x) for x in b.split(".")]
    n = max(len(a), len(b))
    a, b = a + [0] * (n - len(a)), b + [0] * (n - len(b))
    return (a > b) - (a < b)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--serial", required=True)
    p.add_argument("--firmware", required=True)
    p.add_argument("--registered", default="yes", help="can the Kindle be registered to an Amazon account?")
    p.add_argument("--ads", default="unsure", help="does the lock screen show ads? yes / no / unsure")
    a = p.parse_args()
    version, code = serial_info(a.serial)
    models = get("models.json")
    model = next((m for m in models if m.get("serial_version", 0) >= version and code in m.get("device_codes", {})), None)
    if not model:
        sys.exit(json.dumps({"error": "Model not found from that serial. Double-check the first 8 characters."}))
    fw = a.firmware.strip()
    matches = []
    for jb in get("jailbreaks.json"):
        if model["generation_nickname"] not in jb["models"]:
            continue
        if jb.get("registration") and a.registered.lower().startswith("n"):
            continue
        if jb.get("ads") and not a.ads.lower().startswith("y"):
            continue
        for rule in jb["firmwares"]:
            if "all" not in rule["models"] and model["generation_nickname"] not in rule["models"]:
                continue
            if fw in rule["outliers"]["denied"]:
                continue
            if fw in rule["outliers"]["accepted"] or (vcmp(fw, rule["min"]) >= 0 and vcmp(fw, rule["max"]) <= 0):
                matches.append({"name": jb["name"], "guide": BASE.rstrip("/") + "/" + jb["url"].lstrip("/"),
                                "firmware_range": f"{rule['min']} to {rule['max']}",
                                "needs_registration": bool(jb.get("registration")), "needs_ads": bool(jb.get("ads"))})
                break
    legacy = vcmp(fw, "5.16.3") < 0
    print(json.dumps({"model": model.get("amazon_name"), "nickname": model["generation_nickname"], "firmware": fw,
                      "recommended": matches[0] if matches else None, "alternatives": matches[1:],
                      "koreader_install": "KUAL + MRPI (older jailbreak stack)" if legacy else "type ;kpm update then ;kpm install koreader in the home search bar",
                      "note": None if matches else "No jailbreak for this model and firmware yet. Keep the Kindle offline (Airplane Mode) and check back."},
                     indent=2))


if __name__ == "__main__":
    main()
