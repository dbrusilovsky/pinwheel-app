# App icon

`AppIcon-source.jpg` is the original 1024×1024 artwork.

- **iOS**: used as-is (converted to an opaque PNG), since iOS rounds the corners itself.
- **macOS**: macOS doesn't mask icons, so the artwork is clipped to Apple's
  824pt rounded tile on a transparent 1024 canvas, with a drop shadow:

```sh
swift Design/make-mac-icon.swift Design/AppIcon-source.jpg /tmp/mac-1024.png
cd Pinwheel/Assets.xcassets/AppIcon.appiconset
sips -s format png ../../../Design/AppIcon-source.jpg --out AppIcon-iOS.png
for px in 16 32 64 128 256 512 1024; do sips -z $px $px /tmp/mac-1024.png --out AppIcon-mac-$px.png; done
```
