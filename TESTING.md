# Test Floor Plan on your iPhone

This guide puts the app on your own iPhone with a **free Apple ID**. You need a Mac and a USB cable. Setup takes about an hour, mostly downloads.

**Your phone:** any iPhone with iOS 16 or newer works for laser measuring. Room scanning (LiDAR) needs an iPhone 12 Pro or Pro Max or newer.

## 1. Install the tools on your Mac

1. **Xcode:** install it from the Mac App Store. It's a big download. Open it once and let it finish installing its components.
2. **Flutter:** follow the macOS steps at https://docs.flutter.dev/get-started/install/macos, choosing iOS as the target. When you're done, `flutter doctor` in Terminal should show a tick for Xcode.
3. **CocoaPods:** in Terminal, run `brew install cocoapods`. If you don't have Homebrew, run `sudo gem install cocoapods` instead.

## 2. Get the app's code

In Terminal:

```sh
git clone https://github.com/nishtique/Creating.git
cd Creating
flutter pub get
cd ios && pod install && cd ..
```

No git? On the GitHub page, click **Code**, then **Download ZIP**. Unzip it, `cd` into the folder, and run the last two lines.

## 3. Sign the app with your Apple ID

1. Run `open ios/Runner.xcworkspace`. Open the `.xcworkspace` file, not the `.xcodeproj`.
2. In Xcode, go to **Xcode > Settings > Accounts**, click **+**, and sign in with your Apple ID.
3. In the left sidebar, click **Runner** at the top. Then click the **Runner** target and open the **Signing & Capabilities** tab.
4. Tick **Automatically manage signing**. For **Team**, choose *Your Name (Personal Team)*.
5. Change **Bundle Identifier** to something unique, such as `com.yourname.floorplan`. The original ID belongs to someone else, so Xcode shows an error until you change it.

## 4. Prepare your iPhone

1. Plug it into the Mac, unlock it, and tap **Trust** when it asks.
2. Turn on Developer Mode: go to **Settings > Privacy & Security > Developer Mode**, switch it on, and restart. Confirm when the phone asks.

## 5. Install the app

In Terminal, in the `Creating` folder, run:

```sh
flutter run --release
```

Choose your iPhone if it asks. Use `--release`, because a debug build won't open once the cable is unplugged.

The first time, the phone says the developer isn't trusted. Go to **Settings > General > VPN & Device Management**, tap your Apple ID, then tap **Trust**. Then open **Floor Plan** from the Home Screen.

## Good to know

- **The app stops opening after 7 days.** That's a limit of free Apple IDs. To renew it, plug in and run `flutter run --release` again.
- To get the latest version, run `git pull` and then `flutter run --release`.
- **Laser:** turn on Bluetooth on a Leica DISTO (or Bosch GLM), then tap the laser button in the app.
- **Room scan:** on the house plan, tap **LiDAR scan**, then **Whole house**. Walk slowly and tap **Next room** as you go.
- Please send any problems or screenshots back to whoever sent you this link.
