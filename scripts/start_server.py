"""Set up and start the dashboard server on this computer, and keep it running in the background.

  python3 scripts/start_server.py            # install Pillow if needed, create keys, start as a background service
  python3 scripts/start_server.py --stop     # stop and remove the background service
  python3 scripts/start_server.py --info     # print the studio link and API key again

macOS uses launchd, Linux uses a systemd user service, Termux (Android) uses a loop started with termux-wake-lock."""
import json, os, platform, shutil, socket, subprocess, sys, time, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SERVER = os.path.join(ROOT, "server", "server.py")
PY = sys.executable
LABEL = "com.kindle-trmnl.server"


def local_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("8.8.8.8", 80))
        return s.getsockname()[0]
    finally:
        s.close()


def has_pillow(py):
    return subprocess.run([py, "-c", "import PIL"], capture_output=True).returncode == 0


def ensure_pillow():
    """Return a Python that has Pillow: this one, or a private .venv in the repo if the system blocks installs."""
    global PY
    venv_py = os.path.join(ROOT, ".venv", "Scripts" if os.name == "nt" else "bin", "python")
    if os.path.exists(venv_py) and has_pillow(venv_py):
        PY = venv_py
        return
    if has_pillow(PY):
        return
    if "com.termux" in PY:
        subprocess.run(["pkg", "install", "-y", "python-pillow"], check=True)
        return
    if subprocess.run([PY, "-m", "pip", "install", "--user", "--quiet", "pillow"], capture_output=True).returncode == 0 and has_pillow(PY):
        return
    subprocess.run([PY, "-m", "venv", os.path.join(ROOT, ".venv")], check=True)
    subprocess.run([venv_py, "-m", "pip", "install", "--quiet", "pillow"], check=True)
    PY = venv_py


def keys():
    out = subprocess.run([PY, SERVER, "--print-keys"], capture_output=True, text=True, check=True).stdout
    return json.loads(out.strip().splitlines()[-1])


def start():
    log = os.path.join(ROOT, "server", "server.log")
    if platform.system() == "Darwin":
        plist = os.path.expanduser(f"~/Library/LaunchAgents/{LABEL}.plist")
        open(plist, "w").write(f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>{LABEL}</string>
  <key>ProgramArguments</key><array><string>{PY}</string><string>{SERVER}</string></array>
  <key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>{log}</string><key>StandardErrorPath</key><string>{log}</string>
</dict></plist>""")
        subprocess.run(["launchctl", "unload", plist], capture_output=True)
        subprocess.run(["launchctl", "load", plist], check=True)
    elif shutil.which("systemctl") and "com.termux" not in PY:
        unit = os.path.expanduser("~/.config/systemd/user/kindle-trmnl.service")
        os.makedirs(os.path.dirname(unit), exist_ok=True)
        open(unit, "w").write(f"[Unit]\nDescription=Kindle dashboard\n[Service]\nExecStart={PY} {SERVER}\nRestart=always\n"
                              f"[Install]\nWantedBy=default.target\n")
        subprocess.run(["systemctl", "--user", "daemon-reload"], check=True)
        subprocess.run(["systemctl", "--user", "enable", "--now", "kindle-trmnl"], check=True)
    else:  # Termux or anything else: a background loop
        subprocess.run(["sh", "-c", "termux-wake-lock 2>/dev/null; true"])
        subprocess.Popen(["sh", "-c", f"while true; do '{PY}' '{SERVER}' >> '{log}' 2>&1; sleep 5; done"],
                         start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def stop():
    if platform.system() == "Darwin":
        plist = os.path.expanduser(f"~/Library/LaunchAgents/{LABEL}.plist")
        subprocess.run(["launchctl", "unload", plist], capture_output=True)
        if os.path.exists(plist):
            os.remove(plist)
    elif shutil.which("systemctl"):
        subprocess.run(["systemctl", "--user", "disable", "--now", "kindle-trmnl"], capture_output=True)
    subprocess.run(["pkill", "-f", SERVER], capture_output=True)
    print(json.dumps({"stopped": True}))


def info(k):
    ip = local_ip()
    base = f"http://{ip}:{k['port']}"
    ok = False
    for _ in range(20):
        try:
            ok = json.loads(urllib.request.urlopen(base + "/health", timeout=2).read()).get("ok", False)
            break
        except Exception:
            time.sleep(1)
    print(json.dumps({"running": ok, "server_url": base, "studio": f"{base}/studio?k={k['studio_token']}",
                      "api_key": k["device_key"]}, indent=2))


if __name__ == "__main__":
    if "--stop" in sys.argv:
        stop()
    else:
        ensure_pillow()
        k = keys()
        if "--info" not in sys.argv:
            start()
        info(k)
