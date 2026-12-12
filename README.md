# Ennvo Android (Flutter)

High-speed, lag-free native Android client for **Ennvo**, built modularly in Flutter with Ennvo's Royal Blue (`#0A84FF` / `#2563EB`) visual identity.

## Included Modules (Step-by-Step Build)
1. **Authentication (`lib/screens/auth/auth_screen.dart`, `lib/services/auth_service.dart`)**
   - Liquid blue wave header matching Ennvo Web
   - Sign In via Email or `@username` + Password (`Remember me`)
   - Sign Up with city presets + GPS coordinate detection (`geolocator`)
   - Google Sign-In + new-user onboarding (`@username` & city)
   - Password Reset & instant offline cached user hydration
2. **Reels (`lib/screens/reels/`)**
   - Vertical snapping `PageView.builder` with `REEL_WINDOW = 1` video controller lifecycle & instant disposal
   - `Following` & `For You` tabs + category filters (`All`, `Trending`, `Music`, `Comedy`, `Gaming`, `Tech`, `Lifestyle`)
   - Ennvo Blue Heart (`#0A84FF`) likes & double-tap heart burst, Repost, Bookmark Save, Follow/Following toggle, Share sheet, Clean Zoom (long-press), Tap Play/Pause, Mute toggle, Video Scrubber & Rotating Audio Disc
   - Real-time Firestore Comments sheet with 0ms optimistic replies, Creator badge & Blue Heart comment likes

## Automated APK Build (GitHub Actions)
Every push to `main` runs `.github/workflows/build-apk.yml` to execute `flutter analyze`, `flutter test`, and `flutter build apk --release`, attaching `Ennvo-Android.apk` as both a Workflow Artifact and the `latest` GitHub Release.
