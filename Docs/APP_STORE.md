# App Store notes

## Listing
- **Name:** Vagoo ("Rail" until 2.5), App Store id 6755895103.
- **Subtitle:** Treni in Tempo Reale.
- **Platform:** iPhone. Free, no in-app purchases.
- **Privacy policy URL:** https://francescoparadiso.com/privacy-policy/vagoo (see `PRIVACY.md`).
- **Description, keywords, promotional text, what's new, pictures:** in App Store Connect, in Italian.
- **Pictures:** `Images/Screenshots`, taken by `scripts/screenshots.sh`: iPhone Pro (1206 × 2622) and iPhone Duo open (2853 × 2007). No transparency, or the upload is refused.
- **Header and search results pictures** (iOS 27): `header.png` and `search_results.png` in `Images/Banners`, drawn by `scripts/banners.swift`.
- **Icon:** `Vagoo/AppIcon.icon` (Icon Composer).

## Names that must stay "Rail"
Changing any of these would cut people off from their saved trains, or make a new app:
- Bundle IDs `com.francescoparadis.Rail` and `.RailWidget`.
- iCloud container `iCloud.Rail`, App Group `group.com.francescoparadis.Rail`, the Core Data container name `Rail` and its files.
- Links `rail://` and `railapp://`, already sent to people.

## App Privacy ("nutrition label")
Answer: **Data Not Collected.**
- Data stays on the iPhone and in the user's private iCloud database, with no developer access.
- Invitations go from user to user through CloudKit sharing.
- No analytics, advertising or tracking. Answer "No" to tracking.

## Export compliance
Vagoo only uses the encryption provided by iOS (HTTPS, CloudKit): no non-exempt encryption.

## Review risks
1. **Third-party services.** Times come from the public services of Trenitalia, ViaggiaTreno and Italo; the description says the app is independent and not affiliated.
2. **Tickets.** They are bought on the railway's own website, opened inside the app: travel is a real-world service, so no in-app purchase.
3. **Mailbox.** Optional, with an app password. The rest of the app works without it.
4. **Invitations need iCloud.** Reviewers may test without a second Apple Account.

## Before submitting
- [ ] CloudKit Console › container `iCloud.Rail` › Schema › **Deploy Schema Changes** to Production, whenever the Core Data model changes.
- [ ] TestFlight over the version on the store: the saved trains, passes and emails must still be there.
- [ ] Join an invited train on a real iPhone.
- [ ] Privacy policy page online.

## Xcode Cloud
Its only workflow is turned off and still looks for `Rail.xcodeproj` and the scheme `Rail`: give it the new names before turning it on.
