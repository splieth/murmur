# Dictator

An iOS app that records what you say and sends it to
[whisper-sidecar](https://github.com/splieth/whisper-sidecar). The
transcript is saved as a Markdown file in the Dictator folder in iCloud
Drive.

There are three ways to get audio into it:

- the record button in the app,
- the Dictate control, which you can put in Control Center, on the lock
  screen or on the Action Button, and which records without opening the
  app,
- the share sheet, for audio and video files from other apps.

A recording is deleted once its transcript is saved. If the sidecar
cannot be reached, the recording stays in the app and is sent again the
next time you open it.

## Build

You need Xcode 26, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and
a paid Apple Developer account, because of iCloud. The app runs on iOS 18
and later.

    echo "DEVELOPMENT_TEAM = ABCDE12345" > Local.xcconfig
    xcodegen
    open Dictator.xcodeproj

All identifiers start with `com.splieth`. To build under your own
account, search for that prefix and replace it.

## Connecting to the sidecar

Enter the address and the API token of your sidecar in the app's
settings.

The sidecar listens on `127.0.0.1`, which the simulator can reach as
`127.0.0.1:7702`. For a phone, publish the sidecar in your tailnet:

    tailscale serve --bg 7702

Then use the `https://<machine>.<tailnet>.ts.net` address it prints.
Every device in the tailnet can reach the sidecar after that, so set
`transcription_server.api_token` in its config.

## Tests

    cd Kit && swift test

The tests fake the sidecar. One test talks to a real one if you tell it
where it is:

    DICTATOR_SIDECAR=127.0.0.1:7702 DICTATOR_AUDIO=note.m4a \
        swift test --filter LiveTests

## License

MIT, see [LICENSE](LICENSE).
