# The cask for hleinone/homebrew-tap (Casks/scanman.rb), for Scanman 0.4.0 on: copy it there,
# with the version and sha256 from the release's notes.
cask "scanman" do
  version "0.4.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/hleinone/scanman/releases/download/v#{version}/Scanman-#{version}.zip"
  name "Scanman"
  desc "Scan, check, order and OCR printed and handwritten documents"
  homepage "https://github.com/hleinone/scanman"

  # Only the application's own releases (tags v1.2.3), never the spelling helper's and
  # dictionary's (spell-helper-<n>, spell-data-<n>).
  livecheck do
    url :url
    regex(/^v?(\d+(?:\.\d+)+)$/i)
    strategy :github_releases
  end

  depends_on macos: ">= :big_sur"

  app "Scanman.app"

  uninstall quit: "me.hleinone.Scanman"

  # The documents in ~/Documents/Scanman 2 are the user's and stay. The Claude API key, if one
  # was saved, stays in the login keychain (service "Scanman", account "anthropic-api-key").
  zap trash: [
    "~/Library/Application Support/me.hleinone.Scanman",
    "~/Library/Caches/me.hleinone.Scanman",
    "~/Library/HTTPStorages/me.hleinone.Scanman",
    "~/Library/Preferences/me.hleinone.Scanman.plist",
    "~/Library/Saved Application State/me.hleinone.Scanman.savedState",
    "~/Library/WebKit/me.hleinone.Scanman",
  ]
end
