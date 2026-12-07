
#!/bin/bash
set -e

echo "Installing Flutter SDK..."

git clone https://github.com/flutter/flutter.git \
  --branch stable --depth 1

export PATH="$PWD/flutter/bin:$PATH"

echo "Flutter version:"
flutter --version

echo "Getting dependencies..."
flutter pub get

echo "Building Flutter Web..."
flutter build web --release

echo "Build completed successfully!"
