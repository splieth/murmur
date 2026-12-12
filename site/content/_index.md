---
title: "Murmur"
headline: "Say it out loud. Your own computer writes it down."
lede: "Murmur is an iPhone app for dictation. It sends what you say to a small server on your own Mac or PC and puts the text into your iCloud Drive. With the standard setup, the recording never leaves your own devices."
---

{{< phones >}}
{{< phone name="home" alt="The Murmur app with a list of transcripts, some with a contact and tags, and a red record button" text="Everything you dictated, newest first." >}}
{{< phone name="recording" alt="Murmur while recording, with a timer, moving sound bars and a stop button" text="While you talk, the bars show what the microphone hears." >}}
{{< phone name="transcript" alt="A single transcript in Murmur with a contact, two tags and a Copy button" text="Say who it is from, tag it, copy the text." >}}
{{< /phones >}}

## How it works

1. **You talk.** Press the red button and say what is on your mind, be it a shopping list or the first draft of an email.
2. **Your computer transcribes.** The app sends the recording to [whisper-sidecar](https://github.com/splieth/whisper-sidecar), a small program on your own Mac or PC. It runs Whisper, a speech recognition model that works on your computer without the internet.
3. **You get a text file.** A moment later the text is in the app and in the Murmur folder in iCloud Drive, where your other devices and apps can read it. The recording is then deleted from the phone.

## Three ways to dictate

- Press the red button in the app.
- Add the Dictate control to Control Center, the lock screen or the Action Button. It records without opening the app, and the Dynamic Island shows that it is running.
- Share a voice message, or any other audio or video file, to Murmur from another app.

## Contacts and tags

Link a transcript to one of your contacts, for example the person who sent you a voice message, and give it tags. The list in the app can then be narrowed to one contact or one tag. Both are written at the top of the text file in a form that Obsidian and similar tools read, so they travel with the file.

## What you need

- An iPhone with iOS 18 or later.
- A Mac or PC that is switched on while you dictate. A Mac with Apple silicon is a good fit.
- [whisper-sidecar](https://github.com/splieth/whisper-sidecar) on that computer. It is free and open source.
- [Tailscale](https://tailscale.com) on both, so the phone finds the computer from anywhere. It has a free plan for personal use.

If the computer is off or out of reach, Murmur keeps the recording and sends it the next time you open the app.

Setting this up takes about half an hour and a few commands in a terminal. [The setup page](setup/) goes through it step by step.

## Where things stand

Murmur is a private project and not on the App Store yet. Until it is, the app has to be built with Xcode. {{< source >}} The server side, [whisper-sidecar](https://github.com/splieth/whisper-sidecar), is on GitHub too.
