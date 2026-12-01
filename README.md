# Maa Chamunda Vegetable — Flutter starter

This is a **starter source project**, not a finished production app or installable APK/IPA.

## Included in this starter
- Vegetable catalog demo
- Cart with quantity controls
- Gujarati / Hindi / English language switch for key shop labels
- Checkout form
- Delivery fee calculation demo:
  - Below ₹499: ₹10 per started kilometre
  - ₹499 or more: first 3 km free, then ₹10 per started kilometre
- COD and a UPI selection placeholder
- Admin dashboard placeholder

## Business details supplied
- Shop: Near Chamunda Mata Mandir, Zadeshwar Road, Bharuch, Gujarat
- Contact 1: 9106827825
- Contact 2: 8488008535
- UPI ID: 9106827825-t6c3@axl

Contact numbers and UPI ID are intentionally not embedded in the public-facing source UI beyond the UPI demo note. Configure production contact display and payment verification securely before release.

## Run on your computer
1. Install Flutter SDK and Android Studio.
2. In a terminal, create a fresh Flutter project:
   `flutter create maa_chamunda_vegetable`
3. Replace the generated `lib/main.dart` with this package's `lib/main.dart`.
4. Replace the generated `pubspec.yaml` with this package's `pubspec.yaml`.
5. Run:
   `flutter pub get`
   `flutter run`

## Important production work still required
- Firebase project, database rules, cloud functions and admin authentication
- Real product catalogue, inventory and order storage
- Google Maps / Routes API key and actual road-distance calculation
- Decide how fractional kilometre distance is rounded (this starter rounds up)
- Payment gateway integration with server-side payment verification; do not treat a UPI intent or screenshot as proof of payment
- Admin-only authorization and secure secrets management
- Privacy policy, terms, customer consent and data protection
- Device testing, Android signing, and iOS build/signing through macOS + Xcode
- App Store / Play Store accounts and publishing

The sample prices and product list are placeholders. Update them to your actual shop prices.
