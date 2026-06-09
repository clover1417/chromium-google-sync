# chromium-google-sync

Turn on **Google Account Sync** (bookmarks, passwords, history, open tabs) in
**Chromium** on **Linux** — including **ARM64** boards and the **snap** build.

Google locked Chrome Sync to official Chrome in 2021. Chromium can still use it,
but you must supply **your own** Google API credentials. This repo automates the
last step: writing those credentials where Chromium picks them up.

---

## One-time prerequisites (do these first)

### 1. Join two Google Groups (required — this is what unblocks sign-in)
- https://groups.google.com/a/chromium.org/g/google-browser-signin-testaccounts
- https://groups.google.com/a/chromium.org/g/chromium-dev

Click **Join group** on each, using the Google account you will sync with.

> If `groups.google.com` is blocked on your network (some countries reset it),
> join with a VPN on, or send an empty email to
> `google-browser-signin-testaccounts+subscribe@chromium.org` and
> `chromium-dev+subscribe@chromium.org`, then **reply** to the confirmation email.

### 2. Create credentials at https://console.cloud.google.com
1. **Create a new project** (any name).
2. **APIs & Services -> Library** -> enable **Chrome Sync API** and **Safe Browsing API**.
   (Chrome Sync API only appears after the `chromium-dev` group membership applies.)
3. **APIs & Services -> Credentials -> Create credentials -> OAuth client ID**
   -> application type **Desktop app**. Gives you a **Client ID** and **Client secret**.
4. **Create credentials -> API key**. Gives you the **API key**.

You now have three values:
- `GOOGLE_API_KEY`            -> `AIza...`
- `GOOGLE_DEFAULT_CLIENT_ID`  -> `...apps.googleusercontent.com`
- `GOOGLE_DEFAULT_CLIENT_SECRET` -> `GOCSPX-...`

---

## Run it

**Paste your 3 values inline (works even via curl):**
```bash
GOOGLE_API_KEY=AIza... \
GOOGLE_DEFAULT_CLIENT_ID=...apps.googleusercontent.com \
GOOGLE_DEFAULT_CLIENT_SECRET=GOCSPX-... \
bash <(curl -fsSL https://raw.githubusercontent.com/clover1417/chromium-google-sync/main/setup-chromium-sync.sh)
```

**Or interactively (it asks for each value):**
```bash
curl -fsSLO https://raw.githubusercontent.com/clover1417/chromium-google-sync/main/setup-chromium-sync.sh
bash setup-chromium-sync.sh
```

The script writes `~/.config/environment.d/50-chrome-sync.conf` (mode `600`),
which the systemd user session loads at login and passes to the Chromium snap.

---

## Activate & verify

**Test immediately (no logout):**
```bash
pkill -f chromium 2>/dev/null; env $(grep -v '^#' ~/.config/environment.d/50-chrome-sync.conf | xargs) chromium &
```

**Permanent:** log out and back in, then:
```bash
printenv | grep -i google
```
You should see all three variables.

Then in Chromium: **Settings -> Turn on sync -> sign in**.
First sync can take up to ~30 minutes on Google's side.

---

## Notes / caveats
- Keep `50-chrome-sync.conf` private (it holds your client secret). It is `chmod 600`.
- Uses a personal Cloud project in **Testing** mode, so Google may occasionally
  ask you to re-authorize. That is normal for this method.
- If **Turn on sync** says it is unavailable, the **Chrome Sync API** was not
  enabled in your project (usually the `chromium-dev` group had not applied yet).
- Tested on Ubuntu 22.04 / aarch64 (NVIDIA Jetson, L4T R36) with snap Chromium 149.

## Credit
Method based on Chromium's official `docs/api_keys.md` and the learningtopi.com
ARM-SBC Chromium-sync write-up.
