cask "automount" do
  version "0.1.0"
  sha256 "PLACEHOLDER"

  url "https://github.com/huangyrcn/automount/releases/download/v#{version}/AutoMount.zip"
  name "AutoMount"
  desc "Keychain-based SMB auto-mounter for macOS"
  homepage "https://github.com/huangyrcn/automount"

  depends_on macos: ">= :ventura"

  app "AutoMount.app"

  zap trash: [
    "~/Library/Application Support/AutoMount",
    "~/Library/Preferences/com.huangyrcn.automount.plist",
  ]

  caveats <<~EOS
    AutoMount is a menu-bar app. After install, launch it from
    /Applications or Spotlight, then add your NAS in Preferences.

    Because this build is unsigned, macOS will ask you to authorize
    Keychain access once on first launch (click "Always Allow").
  EOS
end
