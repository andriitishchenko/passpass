cask "passpass" do
  version "1.0.0"
  sha256 "6ccd7bde16bae342844d35d92e25900b2ca8f0e82e1ccc1397888980f81e9079"

  url "https://github.com/andriitishchenko/passpass/releases/download/v#{version}/passpass-#{version}.pkg"
  name "passpass"
  desc "Enters a saved password into the active system password dialog"
  homepage "https://github.com/andriitishchenko/passpass"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  pkg "passpass-#{version}.pkg"

  uninstall pkgutil: "io.github.andriitishchenko.passpass"

  zap trash: "~/Library/Logs/passpass.log"
end
