<div align="center">

<img src="assets/castle.svg" width="480" alt="A blue castle with chromium's icon as its round window. The gate is shut and has three keyholes. A fox sits outside, looking up at it.">

# chromium-google-sync

</div>

If you ever have a jetson, a raspberry pi or anything else that runs linux on arm64, you must have realised at some point that there was no chrome for it. google makes chrome for practically everything with a screen(I assume fridges are next), and what your board got was chromium, which looks the same, opens the same, but sadly it has no button for your google account.

And as soon as you say that out loud, some stinky firefox user walks in (I don't know how they know), they whisper on your ears and ask why you don't just use firefox instead? because that one does have a button.

Well, cuz I have a castle in chrome, yeah a real one. All my stuff is in there, and at this point I've lost track of what's in which room, so no thanks, I'm not moving out just because the neighbour has a nicer gate.

So back in June 2026 I sat down and wrote a script that gives chromium its button back, and this page is where it lives.

Anyway, chrome has been released.

It happened on **21 July 2026**, which is 42 days after I put the script here. So if you only came for your bookmarks, just run this on your jetson or raspberry pi and forget about the rest of the page:

```sh
curl -fLO https://dl.google.com/linux/direct/google-chrome-stable_current_arm64.deb &&
sudo apt install ./google-chrome-stable_current_arm64.deb
```

**Still want chromium?** Then you're in the right place, because the script still works and I've just rewritten it. You do need [your own keys from google](#if-youre-staying-on-chromium) first, which is about half an hour of clicking. This is the settings page before and after:

![chromium's settings with no way to sign in, the script asking for three keys, and the same page with a Sign in to Chromium button](docs/demo.gif)

## Where the button went

Turns out it never left. When chromium starts it looks for three keys from google, and if they aren't there it just hides the button without telling you anything. So you go through the settings twice looking for something that isn't there, and after a while you start wondering if you only imagined it on the other computer.

chrome has those keys because, well, google puts them in. Other people's builds used to be able to sync too, until google [stopped that](https://blog.chromium.org/2021/01/limiting-private-api-availability-in.html) in March 2021. On a PC nobody really cared, since you could just install chrome instead. But on an arm board there was no chrome to install, and it stayed like that for another five years.

Luckily you can still bring your own keys. chromium's docs allow it for developers, as long as your account is in a group for testers, so I became a developer and it actually worked. Then I put the script on github and felt very clever for a while.

```text
                    _______________
                   /               \
                  |    R. I. P.     |
                  |                 |
                  |   the reason    |
                  |  for this repo  |
                  |                 |
                  |   9 Jun 2026    |
                  |  21 Jul 2026    |
           \|/    |                 |    \|/
        ____|_____|_________________|_____|____
```

I've had yoghurt that lasted longer.

To be fair, google did [say it was coming](https://blog.google/chromium/bringing-chrome-to-arm64-linux-devices/) back in March, so I can't even complain. Then it showed up three weeks late and without much noise, and five days after that the download page was [still giving raspberry pi owners the version for intel](https://www.omgubuntu.co.uk/2026/07/chrome-arm64-linux-available). If you missed the whole thing, that's probably why.

## The firefox thing

The firefox user is still here, by the way, and would like to point out that firefox can import your stuff from chrome.

And that's true, but you can also move a castle if you number all the stones first and rent enough trucks. Then you spend your weekends standing in a field trying to work out which one goes above the kitchen door, and I only wanted to get into the one I already have.

## More about chrome on arm64

The command at the top also works on ubuntu and debian. If you're on fedora, use this one instead:

```sh
sudo dnf install https://dl.google.com/linux/direct/google-chrome-stable_current_aarch64.rpm
```

Both of them add google's repository, so after that chrome updates together with the rest of your system. It doesn't have to be a very new system either, [anything from](https://support.google.com/chrome/a/answer/7100626) ubuntu 18.04, debian 10, fedora 39 or opensuse 15.5 is fine as long as it's 64-bit.

I should say that I haven't tried it on a jetson myself since then because I've sold my jetson. ram got so stupidly expensive this year that my board was worth more every time I looked at it, and I looked at it a lot, and at some point I just couldn't hold it anymore. What I did was check that ubuntu 22.04, which is what jetpack 6 runs, has everything the package asks for, and it does. So it should work, but if it doesn't, please [tell me](https://github.com/clover1417/chromium-google-sync/issues).

## If you're staying on chromium

Maybe your system is 32-bit and chrome doesn't support it, or if you are a masochist, OR you just want the open source one. If you have a raspberry pi and watch a lot of videos, chromium was also [the better one](https://forums.raspberrypi.com/viewtopic.php?t=399940) in August, at least that's what one of the people who build it says. Or you've simply decided you're staying, in which case I'm not going to argue, since I'm the one with the castle.

One thing before you start. Use the same google account for all of this, the one you want to sync.

### 1. Join two google groups

- [google-browser-signin-testaccounts](https://groups.google.com/a/chromium.org/g/google-browser-signin-testaccounts) lets your account sign in to chromium
- [chromium-dev](https://groups.google.com/a/chromium.org/g/chromium-dev) makes the sync API show up in the next step

Press **Join group** on both, and while you're there, turn off the emails for chromium-dev, because they talk a lot. The first group may say that you can't see its content even after you've joined. Don't worry about that, it's normal.

google groups is blocked in some places, so if you can't open it, use a VPN for this step. Or send an empty email to `google-browser-signin-testaccounts+subscribe@chromium.org` and another one to `chromium-dev+subscribe@chromium.org`, then reply to the confirmations.

### 2. Get three keys from google

This part is in the [google cloud console](https://console.cloud.google.com/). It's made for companies, so it looks like a lot, but you only need five things in there:

1. Create a project. The name doesn't matter.
2. In [the API library](https://console.cloud.google.com/apis/library), enable **Chrome Sync API** and **Safe Browsing API**. If you can't find the first one, google hasn't noticed yet that you joined chromium-dev, so give it a while.
3. In the [google auth platform](https://console.cloud.google.com/auth/overview), press **Get started**. Give the app any name, choose **External**, enter your email address.
4. Under [Clients](https://console.cloud.google.com/auth/clients), create a client of the type **Desktop app**. That's your **client ID** and **client secret**. Copy the secret right away, google only shows it once.
5. Under [Credentials](https://console.cloud.google.com/apis/credentials), create an **API key**. If it asks what the key is for, pick the two APIs from before.

While you're searching around you'll probably find keys on some forum that you can just paste in. Please don't. They belong to chrome or debian, and the chrome team says it's [against their policies and may break without notice](https://groups.google.com/a/chromium.org/g/chromium-packagers/c/SG6jnsP4pWM). Besides, these work like your passwords, so you really want your own.

By the way, there might be a shorter way by now. google has a [Personal mode](https://support.google.com/cloud/answer/15544987#personal-mode-onboarding) for apps that only you use, and it does 1, 3 and 4 in one go. It also doesn't make you sign in again after seven days, which can happen with the way above. I haven't tried it with chromium though, and I couldn't find anybody who has. So if you do, [let me know](https://github.com/clover1417/chromium-google-sync/issues), I'd love to delete half of this page.

### 3. Run the script

```sh
curl -fsSLO https://raw.githubusercontent.com/clover1417/chromium-google-sync/main/setup-chromium-sync.sh
bash setup-chromium-sync.sh
```

The first thing it does is ask if you wouldn't rather have chrome, so say `y` to keep going and then paste the three keys. On debian and raspberry pi os it also needs your password once.

It works with chromium from snap and from the packages of debian, ubuntu, raspberry pi os, arch, fedora and opensuse. The one from flatpak doesn't work.

The keys go into one file that only you can read, and nothing except chromium gets them.

If you have more than one board, you can pass the keys in and then it won't ask anything:

```sh
GOOGLE_API_KEY=AIza... \
GOOGLE_DEFAULT_CLIENT_ID=...apps.googleusercontent.com \
GOOGLE_DEFAULT_CLIENT_SECRET=GOCSPX-... \
bash setup-chromium-sync.sh
```

That puts the secret in your shell history, so clear it afterwards.

### 4. Sign in

Now close every chromium window and open it again. If everything went well, there's a **Sign in to Chromium** button under **Settings > You and Google**. Sign in, turn on sync, and then wait a bit. The first time it can take up to half an hour before anything shows up, so don't start over just because it's empty.

To see if chromium really got your keys, leave it open and run:

```sh
bash setup-chromium-sync.sh check
```

And that's it, the castle is open. You could have had the same thing from chrome half an hour ago, but I did mention that.

## If the button is still missing

Run `check` first. If it says chromium has no keys, there's probably still a window open from before, or you started it in a way that skips the script. So close everything and then open it from the application menu.

If the keys are fine and there's still no button, go to **Settings > You and Google > Google services** and turn on **Allow Chromium sign-in**.

If the button is there but nothing happens when you sign in, start chromium from a terminal and look for `Cannot turn Sync On for invalid account`. That means your account isn't in the first group, or it only just joined, because that can take a few hours. Also check that you used the same account everywhere. That one is easy to get wrong.

And if you have to sign in again every week, that's the seven days thing from step 2.

## If you used the old script

Then run the new one. It finds your old keys, asks if you want to keep them and removes the old file.

I'd do it soon, to be honest. The old one put your client secret in a place where every program you opened could read it. And on debian and raspberry pi os it didn't even do anything, because chromium there loads debian's own keys over yours, so it would tell you it was done and nothing had changed. I had only tried it on a jetson with the snap, where it does work.

## Remove it

```sh
bash setup-chromium-sync.sh remove
```

This takes out everything the script added. Your bookmarks and your profile stay where they are. And if you're done with it completely, delete the project in the cloud console too.

## What I've tested

- **June 2026:** everything on this page, all the way to synced bookmarks, on a jetson with ubuntu 22.04 and chromium 149 from snap. That was the old script.
- **December 2026:** the new script, on my laptop with made-up keys. The button comes back in chromium 162, and with the launcher from debian's chromium 156 package. I haven't run it on a board, because I don't have one anymore, or gone through the whole sign-in again.

All of this only works because google lets developers do it, and they could change their mind any day. In that case there'll be a second gravestone up there.

## Thanks

[learning to pi](https://www.learningtopi.com/sbc/chromium-sync/) worked out the two groups and wrote it all down back in 2023, and also promised to drop the whole convoluted process in a heartbeat if google ever released chrome for arm64 linux. Well, now you can.

The round window in the castle is chromium's [own icon](https://chromium.googlesource.com/chromium/src/+/HEAD/chrome/app/theme/chromium/product_logo.svg).

And to the firefox users: fine, you were right. I'm keeping the castle.
