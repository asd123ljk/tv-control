"""tvbridge: puts the Samsung TV's brightness into Apple Home.

Runs in the background on the PC. Shows up in Apple Home as a light called
"TV Brightness". The light's percentage maps onto the TV's own 0-50 scale:

    Night   1%   -> TV 0
    Dim    20%   -> TV 10
    Normal 70%   -> TV 35
    Max   100%   -> TV 50
    Turning the light off also means Night (TV 0).

Two ways to step Night -> Dim -> Normal -> Max -> Night:
  * press mute twice on the Apple TV (or Samsung) remote: mute, then unmute
    within 3 seconds. Sound only cuts for a moment.
  * the "TV Brightness Step" button in Apple Home (one tap per step).

What it does by itself:
  * Samsung saves brightness per picture mode (SDR, HDR, game...). When the
    TV switches mode, the level you last chose is applied to the new mode,
    so leaving game mode no longer jumps to full brightness.
  * If you change brightness with the TV remote, it adopts that as your level.
  * If the TV is switched on during the night hours, it starts at Night.

Files (all in this folder): config.json, token.txt, tvbridge.log,
tvbridge.state (your last level), accessory.state (Apple Home pairing).
"""

import http.client
import json
import logging
import logging.handlers
import os
import socket
import ssl
import sys
import threading
import time
from datetime import datetime

from pyhap.accessory import Accessory, Bridge
from pyhap.accessory_driver import AccessoryDriver
from pyhap.const import CATEGORY_LIGHTBULB, CATEGORY_SWITCH

HERE = os.path.dirname(os.path.abspath(__file__))
TV_PORT = 1516
POLL_SECONDS = 3

DEFAULT_CONFIG = {
    "tv_ip": "192.168.1.201",
    "pincode": "031-45-154",
    "homekit_port": 51826,
    "levels": {"night": 0, "dim": 10, "normal": 35, "max": 50},
    "night_hours": {"enabled": True, "start": "23:00", "end": "07:00"},
    "mute_step": {"enabled": True, "within_seconds": 3},
}

log = logging.getLogger("tvbridge")


# ---------------------------------------------------------------- settings

def load_config():
    path = os.path.join(HERE, "config.json")
    cfg = json.loads(json.dumps(DEFAULT_CONFIG))
    try:
        with open(path) as f:
            user = json.load(f)
        for k, v in user.items():
            if isinstance(v, dict) and isinstance(cfg.get(k), dict):
                cfg[k].update(v)
            else:
                cfg[k] = v
    except FileNotFoundError:
        with open(path, "w") as f:
            json.dump(cfg, f, indent=2)
    return cfg


def read_token():
    with open(os.path.join(HERE, "token.txt"), encoding="utf-8-sig") as f:
        return f.read().strip()


def load_level():
    try:
        with open(os.path.join(HERE, "tvbridge.state")) as f:
            return int(json.load(f)["level"])
    except Exception:
        return None


def save_level(level):
    try:
        with open(os.path.join(HERE, "tvbridge.state"), "w") as f:
            json.dump({"level": level}, f)
    except OSError:
        log.warning("could not save level")


# ------------------------------------------------- percent <-> TV 0..50 scale

def pct_to_level(pct):
    pct = max(1, min(100, int(pct)))
    return round((pct - 1) * 50 / 99)


def level_to_pct(level):
    level = max(0, min(50, int(level)))
    return round(level * 99 / 50) + 1


# ------------------------------------------------------------------- TV link

class TVError(Exception):
    pass


class TV:
    """Talks to the TV's IP Remote service (JSON-RPC over HTTPS, port 1516)."""

    def __init__(self, host, token):
        self.host = host
        self.token = token
        self.lock = threading.Lock()  # the TV handles one connection at a time
        self.legacy_tls = False

    def _ctx(self):
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE  # the TV's certificate is self-signed
        if self.legacy_tls:
            ctx.set_ciphers("DEFAULT:@SECLEVEL=0")
        return ctx

    def call(self, method, params=None, timeout=6):
        body = {"jsonrpc": "2.0", "id": 1, "method": method,
                "params": {"AccessToken": self.token, **(params or {})}}
        payload = json.dumps(body).encode()
        with self.lock:
            for attempt in (0, 1):
                conn = http.client.HTTPSConnection(self.host, TV_PORT, timeout=timeout, context=self._ctx())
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
                    if attempt == 0 and not self.legacy_tls and "dh key too small" in str(e).lower():
                        self.legacy_tls = True
                        continue
                    raise TVError(f"TLS: {e}")
                except OSError as e:
                    raise TVError(f"unreachable: {e}")
                finally:
                    conn.close()
        try:
            data = json.loads(raw)
        except json.JSONDecodeError:
            raise TVError(f"bad reply: {raw[:120]!r}")
        err = data.get("error")
        if err is None and "code" in data and "result" not in data:
            err = data
        if err:
            if err.get("code") == -32700:
                raise TVError("token rejected (pair again with tv-test.ps1)")
            raise TVError(f"{method}: {err.get('code')} {err.get('message')}")
        return data.get("result") or {}

    def is_on(self):
        try:
            return self.call("powerControl", timeout=3).get("power") == "powerOn"
        except TVError:
            return False

    def picture_mode(self):
        return self.call("pictureModeControl").get("pictureMode")

    def backlight(self):
        return int(self.call("backlightControl")["backlight"])

    def set_backlight(self, level):
        return int(self.call("backlightControl", {"backlight": int(level)})["backlight"])


# -------------------------------------------------------------- brain/worker

def in_night_hours(cfg, now=None):
    nh = cfg["night_hours"]
    if not nh.get("enabled"):
        return False
    now = (now or datetime.now()).strftime("%H:%M")
    start, end = nh["start"], nh["end"]
    if start <= end:
        return start <= now < end
    return now >= start or now < end


class Controller:
    """Keeps the TV at the level you chose and reports changes to Apple Home."""

    def __init__(self, tv, cfg):
        self.tv = tv
        self.cfg = cfg
        self.chosen = load_level()
        self.request = None          # level asked for from Apple Home
        self.want = None             # level we are trying to get the TV to
        self.want_tries = 0
        self.was_on = None
        self.off_since = None
        self.last_mode = None
        self.last_seen = None
        self.on_change = None        # callback(level) -> updates Apple Home
        self.wake = threading.Event()
        self.req_lock = threading.Lock()

    def ask(self, level):
        with self.req_lock:
            self.request = int(level)
        self.wake.set()

    def cycle(self):
        """Next step up: Night -> Dim -> Normal -> Max -> Night."""
        steps = sorted(set(int(v) for v in self.cfg["levels"].values()))
        with self.req_lock:
            current = self.request if self.request is not None else self.chosen
            if current is None:
                current = steps[0]
            nxt = next((s for s in steps if s > current), steps[0])
            self.request = nxt
        log.info("cycle %s -> %s", current, nxt)
        self.wake.set()

    def _choose(self, level, why):
        if level != self.chosen:
            log.info("level -> %s (%s)", level, why)
        self.chosen = level
        save_level(level)

    def step(self):
        with self.req_lock:
            req, self.request = self.request, None
        if req is not None:
            self._choose(req, "Apple Home")
            self.want, self.want_tries = req, 0

        on = self.tv.is_on()
        if not on:
            if self.was_on is not False:
                log.info("TV off or unreachable")
                self.off_since = time.monotonic()
            self.was_on = False
            self.last_mode = None
            return

        first_look = self.was_on is None
        just_on = self.was_on is False
        self.was_on = True
        mode = self.tv.picture_mode()
        level = self.tv.backlight()

        if first_look:
            # Bridge just started (or recovered): take the TV as it is.
            log.info("TV seen (mode %s, brightness %s)", mode, level)
            if self.want is None:
                self._choose(level, "current TV setting")
        elif just_on:
            off_for = time.monotonic() - (self.off_since or 0)
            log.info("TV on after %.0fs (mode %s, brightness %s)", off_for, mode, level)
            # Ignore short network blips; only a real switch-on counts.
            if off_for > 60 and in_night_hours(self.cfg):
                self._choose(self.cfg["levels"]["night"], "TV switched on during night hours")
            if self.chosen is not None and self.want is None:
                self.want, self.want_tries = self.chosen, 0
        elif mode != self.last_mode:
            log.info("picture mode %s -> %s (brightness %s)", self.last_mode, mode, level)
            if self.chosen is not None:
                self.want, self.want_tries = self.chosen, 0
        elif self.want is None and level != self.last_seen and self.last_seen is not None:
            self._choose(level, "changed on the TV")

        self.last_mode = mode

        if self.want is not None:
            if level == self.want:
                self.want = None
            elif self.want_tries < 5:
                self.want_tries += 1
                try:
                    level = self.tv.set_backlight(self.want)
                    log.info("set brightness %s in mode %s", level, mode)
                except TVError as e:
                    log.warning("could not set brightness: %s", e)
                if level == self.want:
                    self.want = None
            else:
                log.warning("gave up setting %s in mode %s", self.want, mode)
                self.want = None

        if level != self.last_seen:
            self.last_seen = level
            if self.on_change:
                self.on_change(level)

    def watch_mute(self):
        """Mute then unmute within a few seconds (e.g. press mute twice on the
        Apple TV remote) = one brightness step."""
        opts = self.cfg["mute_step"]
        if not opts.get("enabled"):
            return
        window = float(opts.get("within_seconds", 3))
        last = None
        muted_at = None
        failures = 0
        while True:
            time.sleep(0.1)  # quick enough to catch a fast double press
            if not self.was_on:
                last = muted_at = None
                continue
            try:
                muted = self.tv.call("muteControl", timeout=2).get("mute") == "muteOn"
                failures = 0
            except TVError as e:
                failures += 1
                if failures == 20:
                    log.warning("mute watch: TV keeps refusing (%s)", e)
                time.sleep(1)
                continue
            if last is not None and muted != last:
                now = time.monotonic()
                if muted:
                    muted_at = now
                elif muted_at is not None and now - muted_at <= window:
                    log.info("mute pressed twice: next step")
                    self.cycle()
                    muted_at = None
                else:
                    muted_at = None
            last = muted

    def run_forever(self):
        while True:
            try:
                self.step()
            except TVError as e:
                log.warning("TV: %s", e)
                self.was_on = None
            except Exception:
                log.exception("unexpected error")
            self.wake.wait(POLL_SECONDS)
            self.wake.clear()


# --------------------------------------------------------------- Apple Home

class TVBrightness(Accessory):
    category = CATEGORY_LIGHTBULB

    def __init__(self, driver, name, controller):
        super().__init__(driver, name)
        self.controller = controller
        self.night = controller.cfg["levels"]["night"]
        self.fallback = controller.cfg["levels"]["normal"]
        info = self.get_service("AccessoryInformation")
        info.configure_char("Manufacturer", value="tv-control")
        info.configure_char("Model", value="Samsung brightness")
        serv = self.add_preload_service("Lightbulb", chars=["On", "Brightness"])
        self.char_on = serv.configure_char("On", value=True)
        self.char_pct = serv.configure_char("Brightness", value=level_to_pct(controller.chosen or 0))
        serv.setter_callback = self.from_home
        controller.on_change = self.from_tv

    def from_home(self, chars):
        if chars.get("On") is False:
            level = self.night
        elif "Brightness" in chars:
            level = pct_to_level(chars["Brightness"])
        else:  # turned on without a percentage
            level = self.controller.chosen if self.controller.chosen else self.fallback
        log.info("Apple Home asked for %s", chars)
        self.controller.ask(level)

    def from_tv(self, level):
        self.char_on.set_value(True)
        self.char_pct.set_value(level_to_pct(level))


class TVCycle(Accessory):
    """A button: each press moves the TV to the next brightness step."""

    category = CATEGORY_SWITCH

    def __init__(self, driver, name, controller):
        super().__init__(driver, name)
        self.controller = controller
        serv = self.add_preload_service("Switch")
        self.char_on = serv.configure_char("On", value=False, setter_callback=self.pressed)

    def pressed(self, value):
        if not value:
            return
        self.controller.cycle()
        # Flip back off almost at once, and tell Apple Home immediately (no
        # 0.5 s batching), so a quick second press is not seen as "already on".
        self.driver.loop.call_later(0.1, self._reset)

    def _reset(self):
        self.char_on.set_value(False, should_notify=False)
        self.publish(False, self.char_on, None, True)


def lan_address(tv_ip):
    """The PC's own address on the TV's network (not the VPN one)."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect((tv_ip, TV_PORT))
        return s.getsockname()[0]
    finally:
        s.close()


def setup_logging():
    handler = logging.handlers.RotatingFileHandler(
        os.path.join(HERE, "tvbridge.log"), maxBytes=500_000, backupCount=1, encoding="utf-8")
    handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
    root = logging.getLogger()
    root.setLevel(logging.INFO)
    root.addHandler(handler)
    if sys.stderr and sys.stderr.isatty():
        root.addHandler(logging.StreamHandler())
    logging.getLogger("pyhap").setLevel(logging.WARNING)
    logging.getLogger("zeroconf").setLevel(logging.WARNING)


def main():
    setup_logging()
    cfg = load_config()
    tv = TV(cfg["tv_ip"], read_token())
    controller = Controller(tv, cfg)

    address = lan_address(cfg["tv_ip"])
    driver = AccessoryDriver(
        address=address,
        port=int(cfg["homekit_port"]),
        persist_file=os.path.join(HERE, "accessory.state"),
        pincode=cfg["pincode"].encode(),
    )
    bridge = Bridge(driver, "TV Control")
    bridge.add_accessory(TVBrightness(driver, "TV Brightness", controller))
    bridge.add_accessory(TVCycle(driver, "TV Brightness Step", controller))
    driver.add_accessory(accessory=bridge)

    threading.Thread(target=controller.run_forever, daemon=True).start()
    threading.Thread(target=controller.watch_mute, daemon=True).start()
    log.info("started on %s:%s, TV at %s, pairing code %s",
             address, cfg["homekit_port"], cfg["tv_ip"], cfg["pincode"])
    driver.start()


if __name__ == "__main__":
    main()
