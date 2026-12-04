#!/usr/bin/env python3
"""tvctl: control a Samsung S93C over the local network (IP Control, port 1516).

No installs needed: plain Python 3.8+.

Setup on the TV (one time):
  Settings > All Settings > Connection > Network > Expert Settings > IP Remote: On

Usage:
  python3 tvctl.py pair <tv-ip>      # TV shows a prompt: press Allow
  python3 tvctl.py status            # power, input, picture mode, brightness
  python3 tvctl.py brightness 8      # set brightness (0-50)
  python3 tvctl.py brightness        # read brightness
  python3 tvctl.py probe             # read-only test of what this TV supports

The TV IP and access token are saved in tvctl.json next to this script.
"""

import http.client
import json
import os
import ssl
import sys

PORT = 1516
CONFIG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tvctl.json")


class TVError(Exception):
    pass


def load_config():
    try:
        with open(CONFIG) as f:
            return json.load(f)
    except FileNotFoundError:
        return {}


def save_config(cfg):
    with open(CONFIG, "w") as f:
        json.dump(cfg, f, indent=2)


def _ssl_context(legacy):
    # The TV uses a self-signed certificate, so it cannot be verified.
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    if legacy:
        ctx.set_ciphers("DEFAULT:@SECLEVEL=0")
    return ctx


def call(host, method, params=None, token=None, timeout=10):
    """Send one JSON-RPC request to the TV and return its result."""
    body = {"jsonrpc": "2.0", "id": 1, "method": method}
    p = dict(params or {})
    if token:
        p = {"AccessToken": token, **p}
    if p:
        body["params"] = p
    payload = json.dumps(body).encode()

    last_err = None
    for legacy in (False, True):
        conn = http.client.HTTPSConnection(host, PORT, timeout=timeout, context=_ssl_context(legacy))
        try:
            conn.putrequest("POST", "/", skip_accept_encoding=True)
            conn.putheader("Accept", "application/json")
            conn.putheader("Content-Type", "application/json")
            conn.putheader("Content-Length", str(len(payload)))
            conn.endheaders()
            conn.send(payload)
            raw = conn.getresponse().read().decode("utf-8", "replace")
            break
        except ssl.SSLError as e:
            last_err = e
            continue  # retry once with older TLS settings
        except OSError as e:
            raise TVError(f"Can't reach the TV at {host}:{PORT} ({e}). Is it on, and is IP Remote enabled?")
        finally:
            conn.close()
    else:
        raise TVError(f"TLS error talking to the TV: {last_err}")

    try:
        data = json.loads(raw)
    except json.JSONDecodeError:
        raise TVError(f"Unexpected reply: {raw[:200]!r}")

    err = data.get("error")
    if err is None and "code" in data and "result" not in data:
        err = data  # the TV sometimes sends errors without the usual wrapper
    if err:
        code = err.get("code")
        msg = err.get("message")
        if code == -32700 and token:
            raise TVError("The TV rejected the saved token. Run 'pair' again.")
        if code == -32601:
            raise TVError(f"{method}: not supported right now (code -32601)")
        if code == -32002:
            raise TVError(f"{method}: refused in the current picture mode or state (code -32002)")
        raise TVError(f"{method}: error {code} {msg}")
    return data.get("result", {})


def need_config():
    cfg = load_config()
    if not cfg.get("host") or not cfg.get("token"):
        sys.exit("Not paired yet. Run: python3 tvctl.py pair <tv-ip>")
    return cfg


def cmd_pair(args):
    if not args:
        sys.exit("Usage: python3 tvctl.py pair <tv-ip>")
    host = args[0]
    print("Look at the TV and press Allow (waiting up to 60 seconds)...")
    result = call(host, "createAccessToken", timeout=60)
    token = result.get("AccessToken")
    if not token:
        sys.exit(f"No token in the reply: {result}")
    save_config({"host": host, "token": token})
    print("Paired. Token saved to tvctl.json")


def cmd_status(args):
    cfg = need_config()
    h, t = cfg["host"], cfg["token"]
    try:
        print("Power:     ", call(h, "powerControl", token=t))
    except TVError as e:
        print("Power:      ?", e)
    try:
        s = call(h, "getTVStates", token=t)
        for k in ("inputSource", "pictureMode", "soundMode", "volume"):
            if k in s:
                print(f"{k + ':':<11} {s[k]}")
    except TVError as e:
        print("TV states:  ?", e)
    try:
        print("Brightness:", call(h, "backlightControl", token=t))
    except TVError as e:
        print("Brightness: ?", e)


def cmd_brightness(args):
    cfg = need_config()
    h, t = cfg["host"], cfg["token"]
    if not args:
        print(call(h, "backlightControl", token=t))
        return
    value = int(args[0])
    if not 0 <= value <= 50:
        sys.exit("Brightness must be 0 to 50")
    print(call(h, "backlightControl", {"backlight": value}, token=t))


def cmd_probe(args):
    """Read-only calls, to learn what this TV model answers to."""
    cfg = need_config()
    h, t = cfg["host"], cfg["token"]
    reads = [
        "powerControl",
        "getTVStates",
        "getVideoStates",
        "backlightControl",
        "brightnessControl",
        "contrastControl",
        "colorToneControl",
        "pictureModeControl",
        "gameModeControl",
        "energySavingControl",
    ]
    for m in reads:
        try:
            print(f"OK   {m}: {json.dumps(call(h, m, token=t))}")
        except TVError as e:
            print(f"--   {e}")


COMMANDS = {
    "pair": cmd_pair,
    "status": cmd_status,
    "brightness": cmd_brightness,
    "probe": cmd_probe,
}


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in COMMANDS:
        print(__doc__)
        sys.exit(1)
    try:
        COMMANDS[sys.argv[1]](sys.argv[2:])
    except TVError as e:
        sys.exit(f"Error: {e}")


if __name__ == "__main__":
    main()
