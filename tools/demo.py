"""Record the real Settings page and setup session with kwin, kitty and pillow."""

import argparse
import base64
import io
import json
import os
import select
import shutil
import subprocess
import tempfile
import time
from contextlib import ExitStack, contextmanager
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = "setup-chromium-sync.sh"
WIDTH = 890
SIGN_IN = "Sign in to Chromium"
SECRET = "fake-demo-secret"


@contextmanager
def running(command, env, **options):
    with subprocess.Popen(command, env=env, cwd=env["HOME"], stderr=subprocess.DEVNULL, **options) as process:
        try:
            yield process
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()


def wait_for(test, message):
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        result = test()
        if result:
            return result
        time.sleep(0.08)
    raise RuntimeError(message)


@contextmanager
def terminal(home, env):
    address = f"unix:{home}/kitty.sock"
    options = [
        "linux_display_server=wayland",
        "allow_remote_control=socket-only",
        "remember_window_size=no",
        "initial_window_width=99c",
        "initial_window_height=29c",
        "window_padding_width=12",
        "font_family=MesloLGS Nerd Font Mono",
        "font_size=12",
        "background=#101620",
        "foreground=#e4edf7",
        "color10=#79e6bc",
        "color14=#81d6ff",
        "cursor=#79e6bc",
        "cursor_blink_interval=0",
        "shell_integration=disabled",
        "update_check_interval=0",
    ]
    command = ["kitty", "-c", "NONE", "--listen-on", address]
    for option in options:
        command.extend(["-o", option])
    command.extend(["-e", "bash", "--noprofile", "--norc", "-i"])

    def remote(action, *args, data=None):
        return subprocess.check_output(
            ["kitten", "@", "--to", address, action, *args],
            env=env, timeout=5, input=data,
        )

    def screen():
        result = remote("get-text").decode().rstrip()
        if SECRET in result or str(home) in result or str(Path.home()) in result:
            raise RuntimeError("Unexpected private text in kitty")
        return result

    def send(text):
        remote("send-text", "--stdin", data=text.encode())

    def capture(expected):
        wait_for(lambda: screen().endswith(expected.rstrip()), f"Expected {expected!r} in kitty")
        time.sleep(0.06)
        return Image.open(io.BytesIO(remote("screenshot"))).convert("RGB")

    with ExitStack() as stack:
        server = [
            "kwin_wayland", "--virtual", "--width", "1440", "--height", "900",
            "--no-lockscreen", "--no-global-shortcuts", "--no-kactivities",
            "--socket", env["WAYLAND_DISPLAY"],
        ]
        stack.enter_context(running(server, env))
        wait_for((home / env["WAYLAND_DISPLAY"]).exists, "Virtual display did not start")
        stack.enter_context(running(command, env))
        wait_for((home / "kitty.sock").exists, "kitty did not start")
        yield send, capture


class DevTools:
    """Use Chromium's private NUL-delimited DevTools pipe, with no listening port."""

    def __init__(self, process):
        self.process = process
        self.buffer = bytearray()
        self.seq = 0
        self.session = None

    def call(self, method, **params):
        self.seq += 1
        request = {"id": self.seq, "method": method, "params": params}
        if self.session:
            request["sessionId"] = self.session
        self.process.stdin.write(json.dumps(request).encode() + b"\0")
        self.process.stdin.flush()
        deadline = time.monotonic() + 10
        while True:
            while 0 not in self.buffer:
                remaining = deadline - time.monotonic()
                if remaining <= 0 or not select.select([self.process.stdout], [], [], remaining)[0]:
                    raise TimeoutError(method)
                chunk = os.read(self.process.stdout.fileno(), 65536)
                if not chunk:
                    raise RuntimeError(f"chromium exited during {method}")
                self.buffer.extend(chunk)
            end = self.buffer.index(0)
            reply = json.loads(self.buffer[:end])
            del self.buffer[:end + 1]
            if reply.get("id") == self.seq:
                if "error" in reply:
                    raise RuntimeError(reply["error"])
                return reply["result"]


@contextmanager
def settings(home, env, size, installed):
    executable = home / (".local/bin/chromium" if installed else "bin/chromium")
    # chromium reads commands on fd 3 and writes replies on fd 4.
    command = [
        "bash", "-c", 'exec "$@" 3<&0 4>&1 </dev/null >/dev/null', "--",
        executable, "--headless", "--remote-debugging-pipe", "--no-first-run",
        "--disable-background-networking", "--force-dark-mode",
        f"--user-data-dir={home}/profile", "about:blank",
    ]
    with running(command, env, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as process:
        dev = DevTools(process)
        targets = dev.call("Target.getTargets")["targetInfos"]
        page = next(t["targetId"] for t in targets if t["type"] == "page")
        dev.session = dev.call("Target.attachToTarget", targetId=page, flatten=True)["sessionId"]
        width, height = size
        scale = width / 844
        dev.call("Emulation.setDeviceMetricsOverride", width=844, height=round(height / scale),
                 deviceScaleFactor=scale, mobile=False)
        dev.call("Page.navigate", url="chrome://settings/people")

        def ready():
            nodes = dev.call("Accessibility.getFullAXTree")["nodes"]
            names = {node.get("name", {}).get("value") for node in nodes}
            if not {"You and Google", "Import bookmarks and settings"} <= names:
                return False
            return (SIGN_IN in names) if installed else ("Your Chromium" in names and SIGN_IN not in names)

        wait_for(ready, "Unexpected chromium Settings page")
        time.sleep(0.6)
        if not ready():
            raise RuntimeError("Sign-in state changed while the page was loading")
        shot = dev.call("Page.captureScreenshot", format="png")
        image = Image.open(io.BytesIO(base64.b64decode(shot["data"]))).convert("RGB")
        print(f"Settings: {SIGN_IN} {'visible' if installed else 'absent'}", flush=True)
        yield image
        dev.session = None
        dev.call("Browser.close")
        process.wait(timeout=10)


def record(home, env):
    frames = []
    with terminal(home, env) as (send, capture):
        def hold(expected, ms):
            frames.append((capture(expected), ms))

        def type_command(command):
            for i in range(0, len(command), 2):
                send(command[i:i + 2])
                hold("$ " + command[:i + 2], 70 if i + 2 < len(command) else 480)
            send("\r")

        size = capture("$").size
        with settings(home, env, size, False) as page:
            frames.append((page, 2500))
        type_command(f"bash {SCRIPT}")
        hold("[y/N]", 3300)
        send("y")
        hold("[y/N] y", 450)
        send("\r")
        hold("API key:", 1300)
        send("fake-demo-api-key")
        hold("fake-demo-api-key", 650)
        send("\r")
        hold("Client ID:", 500)
        send("fake-demo.apps.googleusercontent.com")
        hold("fake-demo.apps.googleusercontent.com", 950)
        send("\r")
        secret_prompt = "Client secret (hidden while you type):"
        hold(secret_prompt, 600)
        send(SECRET)
        hold(secret_prompt, 650)
        send("\r")
        hold("Then run this to make sure: bash setup-chromium-sync.sh check\n\n$", 2900)
        with settings(home, env, size, True) as page:
            frames.append((page, 3600))
            type_command(f"bash {SCRIPT} check")
            hold("is running with your keys.\n$", 3300)
        send("exit\r")
    return frames


def encode(frames, output):
    first = frames[0][0]
    size = WIDTH, round(WIDTH * first.height / first.width)
    scaled = [im.resize(size, Image.Resampling.LANCZOS) for im, _ in frames]
    # Keep unchanged text pixel-identical between keystrokes and retain small accent colors.
    tile = WIDTH // 4, size[1] // 4
    sample = Image.new("RGB", (tile[0], tile[1] * len(scaled)))
    for i, im in enumerate(scaled):
        sample.paste(im.resize(tile, Image.Resampling.NEAREST), (0, i * tile[1]))
    palette = sample.quantize(256, method=Image.Quantize.MAXCOVERAGE)
    images = [im.quantize(palette=palette, dither=Image.Dither.NONE) for im in scaled]
    data = io.BytesIO()
    images[0].save(
        data, format="GIF", save_all=True, append_images=images[1:],
        duration=[ms for _, ms in frames], loop=0, optimize=True,
    )
    gif = Image.open(data)
    if gif.width != WIDTH or data.getbuffer().nbytes >= 3_000_000 or gif.info["loop"] != 0:
        raise RuntimeError("Check GIF size and loop")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(data.getvalue())
    print(f"{output}: {gif.width}x{gif.height}, {gif.n_frames} frames, {data.getbuffer().nbytes} bytes")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("chromium", type=Path)
    parser.add_argument("output", type=Path, nargs="?", default=ROOT / "docs/demo.gif")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="sync-demo-") as tmp:
        home = Path(tmp)
        (home / "bin").mkdir()
        (home / "bin/chromium").symlink_to(args.chromium.resolve(strict=True))
        shutil.copyfile(ROOT / SCRIPT, home / SCRIPT)
        env = {
            "HOME": tmp,
            "PATH": f"{tmp}/.local/bin:{tmp}/bin:/usr/local/bin:/usr/bin:/bin",
            "TMPDIR": tmp,
            "XDG_RUNTIME_DIR": tmp,
            "XDG_DATA_DIRS": f"{tmp}/share:/usr/share",
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=/dev/null",
            "WAYLAND_DISPLAY": "wayland-demo",
            "LANG": "C.UTF-8",
            "LIBGL_ALWAYS_SOFTWARE": "1",
            "HISTFILE": "/dev/null",
            "PS1": r"\[\033[1;92m\]$ \[\033[0m\]",
        }
        frames = record(home, env)
    encode(frames, args.output)


if __name__ == "__main__":
    main()
