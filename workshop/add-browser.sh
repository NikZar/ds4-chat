# Runs inside the VM (safe to repeat): code=BASE64 of browser.py comes before
# these lines, then bash -s NAME. Only a button of the app calls this.
# The browser comes from Google, is downloaded by the VM and not by the project,
# and must be exactly the one that was tried with this version of the app.
set -euo pipefail
version=159.0.8154.112
bytes=130065932
sum=c9133d3f2ab193c266b6b5611e65d30813c8168896e15d00440df4030757bd00
name=${1:-}
[[ $name =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] || { echo "Invalid name" >&2; exit 2; }
dir=$HOME/projects/$name store=/var/cache/ds4-browser
zip=$store/$version.zip
[ -d "$dir" ] || { echo "The project is not there" >&2; exit 2; }
inside() { /snap/bin/workshop -p "$dir" exec --uid 0 --gid 0 agent -- "$@"; }
good() { [ "$(sudo stat -c %s "$zip" 2>/dev/null)" = $bytes ] && [ "$(sudo sha256sum "$zip" | cut -d' ' -f1)" = $sum ]; }

sudo mkdir -p "$store"
if ! good; then
    echo "==> Downloading the browser"
    sudo find "$store" -mindepth 1 -delete
    sudo curl -fsS --proto =https --retry 2 --connect-timeout 20 --max-time 1500 --max-filesize $bytes -o "$zip" \
        "https://storage.googleapis.com/chrome-for-testing-public/$version/linux-arm64/chrome-headless-shell-linux-arm64.zip" </dev/null \
        || { echo "The browser cannot be downloaded" >&2; exit 11; }
    good || { sudo rm -f "$zip"; echo "The downloaded browser is not the expected one: it was thrown away" >&2; exit 12; }
fi
echo "==> Adding the libraries it needs"
inside bash -lc 'export DEBIAN_FRONTEND=noninteractive
    p="libasound2t64 libatk1.0-0t64 libatk-bridge2.0-0t64 libatspi2.0-0t64 libdbus-1-3 libgbm1 libglib2.0-0t64 libnspr4 libnss3 libxcomposite1 libxdamage1 libxext6 libxfixes3 libxkbcommon0 libxrandr2 fontconfig fonts-liberation fonts-noto-color-emoji"
    dpkg -s $p >/dev/null 2>&1 || { apt-get update -qq && apt-get install -y -qq --no-install-recommends $p; }' </dev/null >/dev/null 2>&1 \
    || { echo "Its libraries could not be added: the project must be able to read ports.ubuntu.com" >&2; exit 13; }
echo "==> Putting the browser in the project"
sudo cat "$zip" | inside python3 -I -c '
import os, shutil, sys, tempfile, zipfile
new, place = "/opt/ds4-browser.new", "/opt/ds4-browser"
for d in (new, new + ".zip"): shutil.rmtree(d, ignore_errors=True)
with tempfile.TemporaryFile() as f:
    shutil.copyfileobj(sys.stdin.buffer, f)
    with zipfile.ZipFile(f) as z: z.extractall(new)
inner, = os.listdir(new)
for n in os.listdir(os.path.join(new, inner)):
    if n.startswith("chrome-headless-shell") or ".so" in n: os.chmod(os.path.join(new, inner, n), 0o755)
shutil.rmtree(place, ignore_errors=True)
os.rename(os.path.join(new, inner), place); os.rmdir(new)'
base64 -d <<<"$code" | inside sh -c 'cat > /usr/local/bin/browser && chmod 755 /usr/local/bin/browser'
inside runuser -u workshop -- /opt/ds4-browser/chrome-headless-shell --version </dev/null >/dev/null || { echo "The browser does not start in the project" >&2; exit 14; }
inside sh -c "echo $version > /opt/ds4-browser/ds4-version" </dev/null
echo "Browser ready"
