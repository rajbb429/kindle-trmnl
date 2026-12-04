"""Connect to a jailbroken Kindle running KOReader's SSH server and install the dashboard plugin.

  python3 scripts/setup_kindle.py find                         # list Kindles on this Wi-Fi (port 2222 open)
  python3 scripts/setup_kindle.py install --ip 192.168.1.50    # key + plugin, pointed at this computer's server

Before `install`: on the Kindle, KOReader > ☰ > Network > SSH server, tick "Login without password", start it.
After it succeeds you can untick that and tick "Login with key only" + "Start SSH server with KOReader"."""
import argparse, concurrent.futures, io, json, os, shutil, socket, stat, subprocess, sys, tarfile, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLUGIN = os.path.join(ROOT, "kindle", "trmnl.koplugin")
CFG = os.path.join(ROOT, "server", "config.json")
KO = "/mnt/us/koreader"


def local_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("8.8.8.8", 80))
        return s.getsockname()[0]
    finally:
        s.close()


def find():
    base = ".".join(local_ip().split(".")[:3])

    def probe(i):
        ip = f"{base}.{i}"
        try:
            with socket.create_connection((ip, 2222), timeout=0.6):
                return ip
        except OSError:
            return None

    with concurrent.futures.ThreadPoolExecutor(64) as ex:
        hits = [ip for ip in ex.map(probe, range(1, 255)) if ip]
    print(json.dumps({"this_computer": local_ip(), "kindles_with_ssh": hits}))


def ssh_key():
    for name in ("id_ed25519", "id_rsa"):
        p = os.path.expanduser(f"~/.ssh/{name}")
        if os.path.exists(p) and os.path.exists(p + ".pub"):
            return p
    p = os.path.expanduser("~/.ssh/id_ed25519")
    os.makedirs(os.path.dirname(p), exist_ok=True)
    subprocess.run(["ssh-keygen", "-t", "ed25519", "-N", "", "-f", p, "-C", "kindle-trmnl"], check=True, capture_output=True)
    return p


def ssh(ip, cmd, key=None, data=None, timeout=60):
    opts = ["-p", "2222", "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR",
            "-o", "ConnectTimeout=8"]
    env = dict(os.environ)
    if key:
        opts += ["-i", key, "-o", "BatchMode=yes", "-o", "PreferredAuthentications=publickey"]
    else:  # first connection: KOReader's "Login without password" accepts an empty password
        tmp = tempfile.NamedTemporaryFile("w", suffix=".sh", delete=False)
        tmp.write("#!/bin/sh\necho ''\n")
        tmp.close()
        os.chmod(tmp.name, stat.S_IRWXU)
        env.update({"SSH_ASKPASS": tmp.name, "SSH_ASKPASS_REQUIRE": "force", "DISPLAY": ":0"})
        opts += ["-o", "PreferredAuthentications=password,keyboard-interactive", "-o", "NumberOfPasswordPrompts=1"]
    r = subprocess.run(["ssh", *opts, f"root@{ip}", cmd], input=data, capture_output=True, env=env, timeout=timeout)
    return r.returncode, r.stdout.decode(errors="replace"), r.stderr.decode(errors="replace")


def plugin_tar(server_url, api_key):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        for name in sorted(set(os.listdir(PLUGIN)) | {"server.txt"}):
            if name == "server.txt":
                data = server_url.encode() + b"\n"
                info = tarfile.TarInfo("trmnl.koplugin/server.txt")
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))
                continue
            path = os.path.join(PLUGIN, name)
            data = open(path, "rb").read()
            if name == "main.lua":
                data = data.replace(b"http://SERVER_URL_HERE", server_url.encode())
            if name == "apikey.txt":
                data = api_key.encode() + b"\n"
            if name == "server.txt":
                data = server_url.encode() + b"\n"
            info = tarfile.TarInfo("trmnl.koplugin/" + name)
            info.size = len(data)
            tar.addfile(info, io.BytesIO(data))
    return buf.getvalue()


def install(ip, server_url, api_key):
    key = ssh_key()
    code, out, err = ssh(ip, "echo ok", key=key)
    if code != 0:
        pub = open(key + ".pub", "rb").read()
        code, out, err = ssh(ip, f"mkdir -p {KO}/settings/SSH && cat >> {KO}/settings/SSH/authorized_keys && echo ok", data=pub)
        if code != 0:
            sys.exit(json.dumps({"ok": False, "step": "first login",
                                 "fix": "On the Kindle: KOReader > Network > SSH server: tick 'Login without password', then start the server. "
                                        "Check the IP shown in its popup.", "detail": err.strip()[:300]}))
    fix_saved = (f"[ -f {KO}/settings/trmnl.lua ] && sed -i 's#\\[\"base_url\"\\] = \"[^\"]*\"#[\"base_url\"] = \"{server_url}\"#' "
                 f"{KO}/settings/trmnl.lua; true")  # an older install remembers its old server
    code, out, err = ssh(ip, f"cd {KO}/plugins && tar -xf - && grep -c 'Kindle dash' trmnl.koplugin/main.lua && {fix_saved}",
                         key=key, data=plugin_tar(server_url, api_key))
    if code != 0:
        sys.exit(json.dumps({"ok": False, "step": "copy plugin", "detail": err.strip()[:300]}))
    code, reach, _ = ssh(ip, f"wget -q -T 8 -O - {server_url}/health || echo UNREACHABLE", key=key)
    print(json.dumps({"ok": True, "kindle": ip, "server": server_url, "key": key,
                      "kindle_can_reach_server": "UNREACHABLE" not in reach,
                      "next": "On the Kindle: ☰ > Exit > Restart KOReader. The dashboard starts by itself."}))


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("find")
    i = sub.add_parser("install")
    i.add_argument("--ip", required=True)
    i.add_argument("--server", help="server URL the Kindle should use (default: this computer, port from config)")
    a = p.parse_args()
    if a.cmd == "find":
        return find()
    cfg = json.load(open(CFG))
    server = a.server or f"http://{local_ip()}:{cfg.get('port', 8787)}"
    install(a.ip, server.rstrip("/"), cfg["device_key"])


if __name__ == "__main__":
    if not shutil.which("ssh"):
        sys.exit("ssh is not installed. On Windows, use WSL or install the OpenSSH client.")
    main()
