#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

# Keep the generated Xcode project in sync with project.yml.
xcodegen -c -q

DERIVED="$ROOT_DIR/DerivedData"
BUILD_OUT="$ROOT_DIR/build"
BUILD_TS="$(date +"%Y%m%d_%H%M%S")"
APP_NAME="TCLMenuRemote_${BUILD_TS}.app"
APP_PATH="$BUILD_OUT/$APP_NAME"

rm -rf "$DERIVED"
mkdir -p "$BUILD_OUT"

xcodebuild \
  -project TCLMenuRemote.xcodeproj \
  -scheme TCLMenuRemote \
  -configuration Release \
  -destination "platform=macOS" \
  -derivedDataPath "$DERIVED" \
  build \
  >/dev/null

cp -R "$DERIVED/Build/Products/Release/TCLMenuRemote.app" "$APP_PATH"
PY_LIB_DIR="$APP_PATH/Contents/Resources/python/site-packages"
PY_BIN="${PYTHON3_BIN:-$(command -v python3 || true)}"
PY_REQUIREMENTS_FILE="$ROOT_DIR/scripts/requirements-bundled-python.txt"

if [[ -z "$PY_BIN" ]]; then
  echo "python3 not found. Install Python 3 or set PYTHON3_BIN."
  exit 1
fi

if [[ ! -f "$PY_REQUIREMENTS_FILE" ]]; then
  echo "Missing Python requirements file: $PY_REQUIREMENTS_FILE"
  exit 1
fi

rm -rf "$APP_PATH/Contents/Resources/python"
mkdir -p "$PY_LIB_DIR"
PIP_DISABLE_PIP_VERSION_CHECK=1 \
  "$PY_BIN" -m pip install --upgrade --no-compile --target "$PY_LIB_DIR" \
  --requirement "$PY_REQUIREMENTS_FILE" >/dev/null

# Re-sign after embedding Python site-packages.
codesign --force --deep --sign - --timestamp=none "$APP_PATH"

echo "Built: $APP_PATH"
