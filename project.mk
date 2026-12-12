# The app is an Xcode project that XcodeGen writes, next to a Swift package
# with everything that can be tested without a phone.
SETUP = command -v xcodegen >/dev/null || brew install xcodegen
TEST = cd Kit && swift test
BUILD = xcodegen && xcodebuild -project Murmur.xcodeproj -scheme Murmur \
	-destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -quiet build
