---
title: "Privacy"
description: "What Murmur, whisper-sidecar and this website do with your data."
lede: "Murmur was built so that recordings stay with the person who made them. This page says where each piece of data goes."
---

## The app

Murmur has no account, no analytics and no advertising. Its author receives nothing from it.

- A recording is stored on your iPhone until it has been transcribed, and deleted once the transcript is saved. If the server cannot be reached, the recording waits on the phone.
- Recordings are sent to one place only: the server address you entered in the settings.
- Transcripts are saved as text files in your iCloud Drive. Apple stores them under the terms of your iCloud account.
- The server password is kept in the iPhone's keychain.
- If you link a transcript to a contact, you choose it from the contact list that iOS shows. Murmur never sees that list. It receives the one contact you chose and writes that contact's name into the transcript's file.
- The microphone is used while you record and at no other time. iOS shows its own indicator during a recording.

## The server

whisper-sidecar runs on your own computer. With the local speech models it sends your recordings nowhere. It can also be set up to use OpenAI's service; in that case your recordings go to OpenAI, and their terms apply. It keeps a recording only for as long as it takes to transcribe it.

Murmur's settings have a switch, "Transcribe with OpenAI", that asks a server with a local speech model to pass your recordings on to OpenAI all the same. It is off unless you turn it on, and it only works if the server has been given an OpenAI key.

## This website

This site sets no cookies, has no visitor statistics and loads nothing from other servers. It is hosted by Netlify, which, like every web host, sees the IP address of the device that requests a page.

## Questions

Questions about the app are best raised as an issue in the [Murmur repository](https://github.com/splieth/murmur/issues). For the server, use the [whisper-sidecar repository](https://github.com/splieth/whisper-sidecar/issues).
