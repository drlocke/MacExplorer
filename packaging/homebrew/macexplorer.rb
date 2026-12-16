# The Homebrew cask of MacExplorer, published in the tap drlocke/homebrew-tap as Casks/macexplorer.rb.
# It is generated from packaging/homebrew/macexplorer.rb in drlocke/MacExplorer: the release workflow
# fills in the version and the checksum of the disk image (scripts/homebrew-cask.sh) and pushes it to
# the tap. Change the template there, not the copy in the tap.
cask "macexplorer" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/drlocke/MacExplorer/releases/download/v#{version}/MacExplorer-#{version}.dmg"
  name "MacExplorer"
  desc "File manager with the behaviour of Windows File Explorer"
  homepage "https://drlocke.github.io/MacExplorer/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :tahoe

  app "MacExplorer.app"
  binary "#{appdir}/MacExplorer.app/Contents/Resources/mxopen"

  # Homebrew also runs the uninstall directives on every upgrade, so they only quit the app. The
  # reset of the system integration (Finder as the folder handler again, NSFileViewer, the login
  # item, the global shortcut) runs with --zap, before the app is removed.
  uninstall quit: "de.macexplorer.MacExplorer"

  zap script: {
        executable:   "#{appdir}/MacExplorer.app/Contents/MacOS/MacExplorer",
        args:         ["--reset-integration"],
        must_succeed: false,
      },
      trash:  [
        "~/Library/Application Support/MacExplorer",
        "~/Library/Caches/de.macexplorer.MacExplorer",
        "~/Library/HTTPStorages/de.macexplorer.MacExplorer",
        "~/Library/HTTPStorages/de.macexplorer.MacExplorer.binarycookies",
        "~/Library/Logs/MacExplorer",
        "~/Library/Preferences/de.macexplorer.MacExplorer.plist",
        "~/Library/Saved Application State/de.macexplorer.MacExplorer.savedState",
        "~/Library/WebKit/de.macexplorer.MacExplorer",
      ]

  caveats <<~EOS
    MacExplorer is signed with its own certificate and not notarized by Apple. On the first launch,
    macOS refuses to open it: open System Settings > Privacy & Security and click "Open Anyway".

    If MacExplorer is your default file manager, run
      brew uninstall --zap macexplorer
    to uninstall it, or choose Help > Uninstall MacExplorer… in the app; both make Finder the
    default file manager again.
  EOS
end
