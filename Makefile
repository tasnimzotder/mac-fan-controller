.PHONY: test build dev demo dmg probe lint format

test:
	./tools/test-blood.sh
	python3 -m unittest discover -s tests-release -v
lint:
	./tools/style.sh
format:
	./tools/style.sh --write
build:
	./tools/build-app.sh
dev: build
	open "dist/Mac Fan Controller.app" --args --show
demo: build
	open "dist/Mac Fan Controller.app" --args --demo --show
dmg:
	./tools/build-dmg.sh
probe: build
	"dist/Mac Fan Controller.app/Contents/MacOS/mac-fan-controller" --probe
