# Murmur

An iOS app that records what you say and sends it to
[whisper-sidecar](https://github.com/splieth/whisper-sidecar). The
transcript is saved as a Markdown file in the Murmur folder in iCloud
Drive. The [website](https://murmur.splieth.com) has screenshots and a
step-by-step [setup guide](https://murmur.splieth.com/setup/).

There are three ways to get audio into it:

- the record button in the app,
- the Dictate control, which you can put in Control Center, on the lock
  screen or on the Action Button, and which records without opening the
  app,
- the share sheet, for audio and video files from other apps.

A recording is deleted once its transcript is saved. If the sidecar
cannot be reached, the recording stays in the app and is sent again the
next time you open it.

A transcript can carry the contact it is from and any number of tags.
Both sit at the top of the file as YAML front matter, which Obsidian and
similar tools read:

    ---
    contact: Anna Example
    tags:
      - shopping
    ---
    We're out of parmesan.

Murmur leaves other front matter lines alone, and a transcript without a
contact and tags stays plain text.

## Build

You need Xcode 26, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and
a paid Apple Developer account, because of iCloud. The app runs on iOS 18
and later.

    cat > Local.xcconfig <<EOF
    DEVELOPMENT_TEAM = ABCDE12345
    BUNDLE_PREFIX = com.example
    EOF
    xcodegen
    open Murmur.xcodeproj

`BUNDLE_PREFIX` is the start of every identifier: the bundle IDs, the app
group and the iCloud container. Pick one your developer account can
register. Without it the build uses `com.splieth`, which only works for
the author's account.

## Connecting to the sidecar

Install and start [whisper-sidecar](https://github.com/splieth/whisper-sidecar)
first; the [setup guide](https://murmur.splieth.com/setup/) walks
through it. Then enter its address and API token in the app's settings.

The sidecar listens on `127.0.0.1`, which the simulator can reach as
`127.0.0.1:7702`. For a phone, publish the sidecar in your tailnet:

    tailscale serve --bg 7702

Then use the `https://<machine>.<tailnet>.ts.net` address it prints.
Every device in the tailnet can reach the sidecar after that, so set
`transcription_server.api_token` in its config.

### Transcribing with OpenAI

"Transcribe with OpenAI" in the settings asks the sidecar to pass every
recording on to OpenAI's API and leave its own model alone. That helps
when the local model is slow or busy. The recordings then leave your
computer. The sidecar needs an OpenAI API key for it
(`transcription.openai.api_key` in its config, or `OPENAI_API_KEY` in
its environment); "Check connection" says whether it has one. The
setting is off by default.

## Tests

    cd Kit && swift test

The tests fake the sidecar. One test talks to a real one if you tell it
where it is:

    MURMUR_SIDECAR=127.0.0.1:7702 MURMUR_AUDIO=note.m4a \
        swift test --filter LiveTests

## License

MIT, see [LICENSE](LICENSE).
