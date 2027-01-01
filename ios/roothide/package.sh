#!/bin/bash
set -euo pipefail

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/Applications"
cp -R roothide/DEBIAN "$stage/"
chmod 755 "$stage/DEBIAN/postinst" "$stage/DEBIAN/prerm"
cp -R "$1" "$stage/Applications/CornerCast.app"
app="$stage/Applications/CornerCast.app"
plugin="$app/PlugIns/Upload.appex"
touch "$app/RootHide.marker" "$plugin/RootHide.marker"

# PlugInKit sees the nested extension as a system app extension on the
# jailbreak. Use RootHide's documented file access entitlements for its IPC.
cp App/CornerCast.entitlements "$stage/app.plist"
for key in com.apple.private.coreservices.canmaplsdatabase com.apple.private.MobileContainerManager.allowed; do
    /usr/libexec/PlistBuddy -c "Add :$key bool true" "$stage/app.plist"
done
cp Upload/Upload.entitlements "$stage/upload.plist"
for key in platform-application com.apple.private.security.no-sandbox \
           com.apple.private.security.storage.AppBundles com.apple.private.security.storage.AppDataContainers; do
    /usr/libexec/PlistBuddy -c "Add :$key bool true" "$stage/upload.plist"
done
/usr/libexec/PlistBuddy -c 'Add :com.apple.private.security.container-required string dev.corner.cast.upload' "$stage/upload.plist"
ldid -S"$stage/upload.plist" "$plugin/Upload"
ldid -S"$stage/app.plist" "$app/CornerCast"
rm "$stage/upload.plist" "$stage/app.plist"
dpkg-deb --root-owner-group -Zgzip --build "$stage" CornerCast-RootHide.deb
