.PHONY: build clean
build:
	DEVELOPER_DIR="/Volumes/Extreme/Applications/Xcode-27.2.0.app/Contents/Developer" ./scripts/install-local.sh --no-launch

clean:
	rm -rf ./build
