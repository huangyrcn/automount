class Keymount < Formula
  desc "Keychain-based SMB auto-mounter for macOS"
  homepage "https://github.com/ray/KeyMount"
  url "https://github.com/ray/KeyMount/archive/refs/tags/v0.1.0.tar.gz"
  sha256 "REPLACE_WITH_TARBALL_SHA256"
  license "MIT"
  depends_on :macos
  depends_on xcode: ["15.0", :build]

  def install
    system "make", "sign"
    prefix.install "KeyMount.app"
    bin.write_exec_script "#{prefix}/KeyMount.app/Contents/MacOS/keymount"
  end

  def caveats
    <<~EOS
      KeyMount is a menu-bar app. Launch it once from:
        #{prefix}/KeyMount.app
      and enable "Open at login" in Preferences.

      Because the Homebrew build is ad-hoc signed, macOS will ask you to
      re-authorize the Keychain item once after each `brew upgrade keymount`
      (one "Always Allow" click). This does not happen on normal launches.
    EOS
  end

  test do
    assert_predicate prefix/"KeyMount.app/Contents/MacOS/keymount", :executable?
  end
end
