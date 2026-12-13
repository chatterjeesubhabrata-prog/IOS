# MyEnAb for iPhone (iOS 17+)

Native SwiftUI app for MyEnAb. It uses the same live server as the website and the Android app
(`https://myenab-backend-production.up.railway.app/api`), the same accounts and the same data.
No third-party libraries.

## What's in version 1.0

| Area | Status |
|---|---|
| Sign in (email + password), create account, verify email, forgot password | ✔ |
| Stay signed in (refresh token in the iOS Keychain, renewed once at a time; password never stored) | ✔ |
| Home feed, hashtags, post page, comments and replies, reactions, repost, save, share, delete own post | ✔ |
| New post (Everyone / Connections only, #hashtags) | ✔ |
| Profiles, edit profile, connect / accept / decline / remove, follow, message | ✔ |
| My network (requests, connections, suggestions), find people | ✔ |
| Messages with live updates (WebSocket): ticks, typing, online, replies; group chats (create, rename, add/remove members, leave) | ✔ |
| Alerts (all / activity / network / messages), mark all read | ✔ |
| Forums (browse, search, discuss, start a discussion), events (attend, create), resources (share), directory | ✔ |
| Safety: report post / comment / message / member / discussion, block, mute, blocked list, community guidelines | ✔ |
| Delete account in the app (App Store guideline 5.1.1(v)) | ✔ |
| Admin dashboard (administrator only): users & visits, publishing approval, SEO pages, link health | ✔ |
| Number on the app icon (unread messages + friend requests + other notifications) | ✔ see below |
| Sign in with Google | ✘ not in v1 (see below) |
| Live push notifications when the app is closed | ✘ needs a server change (see below) |

### The number on the app icon

The app sets the icon number from the same unread total as the website header
(`/notifications/unread-counts` + pending friend requests):

* every time the app opens or comes back to the foreground, and live while it is open;
* in the background through iOS **Background App Refresh**. iOS decides how often this runs
  (usually a few times a day, more for apps used often). New unread items found then are shown
  as notifications.

For an instant number and alerts while the app is closed (like WhatsApp), the server must send
**Apple Push Notifications (APNs)**. That is a backend change (store each iPhone's push token,
send a push with `badge` set when something new happens) and was left out on purpose.

Settings → **App icon number** shows whether notifications, icon badges and Background App
Refresh are allowed, when the count was last checked, and buttons to fix them.

### Why there is no Google sign-in yet

Apple requires apps that offer Google sign-in to also offer **Sign in with Apple** (App Store
guideline 4.8). That needs a small server addition. Until then, members who joined with Google
can use the website or set a password with "Forgot password?".

### Administrator area

Shown only when `/auth/me` returns `is_admin: true` (the same check as www.myenab.com/admin).
The screen checks `/seo-admin/access` again, and the server answers 404 to everyone else.
Destructive actions (remove permanently, reset page settings) ask for confirmation; declining
or removing needs a note to the author, like the website. Nothing from the website's admin page
is missing; the chart is the native iOS chart with a "Show as table" option.

## Project layout

```
ios/
  project.yml            XcodeGen spec (the .xcodeproj is generated, not committed)
  MyEnAb/App/            app entry, session state (AppModel), tabs and navigation, demo data
  MyEnAb/Core/           API client + token renewal, models, WebSocket, badge, text/time helpers
  MyEnAb/Features/       screens: auth, feed, people, messages, alerts, explore, menu/settings, safety, admin
  MyEnAb/UI/             shared views (post card, avatar, loading/error states, composer)
  MyEnAb/Resources/      app icon, logo, accent colour, privacy manifest (PrivacyInfo.xcprivacy)
  MyEnAbTests/           unit tests (models, token renewal, icon number, admin gating, links, text)
  MyEnAbUITests/         screen tests on sample data + Apple accessibility audit + screenshots
../.github/workflows/ios.yml   builds and tests on a GitHub macOS runner
```

## Building

iPhone apps can only be built on a Mac with Xcode 16 or newer.

**On GitHub (no Mac needed):** pushing a branch that changes `ios/` runs `.github/workflows/ios.yml`
on a macOS runner. It generates the project, runs the unit tests and the screen tests on an
iPhone simulator, builds the release configuration, and uploads two artifacts:
`ios-screenshots` (simulator screenshots, including the largest text size) and
`ios-test-results`. It can also be started by hand from the repository's **Actions** tab.

**On a Mac:**

```
brew install xcodegen
cd ios
xcodegen generate
open MyEnAb.xcodeproj
```

Run the `MyEnAb` scheme on a simulator. Launch arguments for testing without an account:
`-demo` (signed in as a sample administrator, offline sample data) or `-demoLoggedOut`.
Sample data exists only in debug builds.

## Publishing on the App Store (owner's steps)

1. **Apple Developer Program** – enrol at developer.apple.com/programs (US$99 a year). For the
   foundation, enrol as an **organisation**: Apple asks for the **D-U-N-S number** (the same one
   applied for for Google Play), a website on the organisation's domain and an email on that domain.
   Only the account holder can enrol, accept Apple's agreements and pay.
2. **Bundle ID** – in Certificates, Identifiers & Profiles create the App ID `com.myenab.app`
   (Capabilities: Background Modes → Background fetch; add Push Notifications later if APNs is built).
3. **Team id** – put the 10-character Team ID in `project.yml` (`DEVELOPMENT_TEAM`) or in Xcode.
4. **App Store Connect** – create the app (name MyEnAb, primary language English, bundle id
   `com.myenab.app`, SKU e.g. `myenab-ios`).
5. **Signing for CI** (optional, to upload from GitHub): create an App Store Connect API key and
   store it as GitHub repository secrets; then a release job can archive and upload to TestFlight.
   Alternatively archive from Xcode on a Mac (Product → Archive → Distribute).
6. **TestFlight** – install the TestFlight app on an iPhone and test before review.
7. **App Privacy ("nutrition label")** – mirror the Android Data safety answers:
   * Data linked to the user, used for App Functionality only, **no tracking**:
     Name, Email address, User ID, Coarse location (the city you type), Health & fitness →
     *Health* (optional disability categories), Other user content (posts, comments, forum posts),
     Emails or text messages (in-app messages).
   * No advertising, no analytics SDKs, no data sold.
   * Data can be deleted in the app (Settings → Delete my account).
8. **Review information** – give Apple a demo account (email + password) that is not an
   administrator, and explain: user-generated content is moderated (report, block, mute in the
   app; reports reviewed within 24 hours); account deletion is in Settings.
9. **Age rating** – user-generated content and messaging: answer the questionnaire honestly
   (unrestricted web access: no; user-generated content: yes).
10. **Screenshots** – 6.9" iPhone screenshots are required; the CI `ios-screenshots` artifact is a
    starting point (take final ones from a 6.9" simulator such as iPhone 16 Pro Max).
11. **Export compliance** – the app uses only standard HTTPS (`ITSAppUsesNonExemptEncryption = NO`).

## Known limits of version 1.0

* Built and reviewed on Windows; the first compile and test run happen on the GitHub Mac runner.
* No photo upload in posts yet (pictures already in posts are shown).
* Sign in with Google and live push notifications need server work (see above).
