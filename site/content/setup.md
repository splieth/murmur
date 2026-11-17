---
title: "Set it up"
description: "How to install whisper-sidecar on your computer, connect it to your iPhone with Tailscale and point Murmur at it."
lede: "You need about half an hour and a computer you are allowed to install software on. The steps are written for a Mac."
---

1. **Install whisper-sidecar on your computer.**

   This is the program that turns speech into text. It needs [Homebrew](https://brew.sh). Open Terminal and run:

   ```
   brew install uv ffmpeg
   git clone https://github.com/splieth/whisper-sidecar
   cd whisper-sidecar
   make install
   cp config.example.yaml config.yaml
   ```

   Open `config.yaml` in a text editor. On a Mac with Apple silicon, set `backend` to `mlx-whisper`. Put a long random password into `api_token`. This command prints one:

   ```
   openssl rand -hex 32
   ```

   Then start the server. It comes back by itself after every restart of the computer:

   ```
   make service-install
   ```

   The first start downloads the speech model, which can take a few minutes.

2. **Connect phone and computer with Tailscale.**

   [Tailscale](https://tailscale.com) builds a private network between your own devices. The phone reaches the computer from anywhere, and the computer stays closed to the rest of the internet. Install Tailscale on the computer and on the iPhone and sign in with the same account on both. Then run this on the computer:

   ```
   tailscale serve --bg 7702
   ```

   It prints an address like `https://my-mac.example.ts.net`. That is the address of your server.

3. **Get Murmur onto your iPhone.**

   Murmur is not on the App Store yet. Until it is, the app has to be built with Xcode from its source code. {{< source >}} The README there lists what you need and how to build it.

4. **Tell Murmur where the server is.**

   Open Murmur. In the settings, enter the address from step 2 and the password from step 1, then tap "Check connection". If everything fits, it shows the name of the speech model.

5. **Put the Dictate control where you want it.**

   Record something in the app first, so that iOS asks for the microphone once. Then open Control Center, touch and hold an empty spot, choose "Add a Control" and search for Dictate. On iPhones with an Action Button you can assign it under Settings, Action Button, Controls.

## If something does not work

- "Check connection" fails: see whether Tailscale is switched on on the iPhone and whether the computer is awake.
- "The sidecar did not accept the API token": the password in Murmur differs from the one in `config.yaml`.
- A recording says "Could not transcribe": swipe it to the left and tap "Try again".
- Nothing happens for a while: the computer may be asleep. Murmur keeps the recording until the server answers.
