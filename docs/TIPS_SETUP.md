# Support KetoClub: setting up the tips

What the owner sets up so the "Support KetoClub" page can take tips, and how a
person checks one end to end. The design is `architecture.md` D51 (issue #676).

## What the app expects

| Tip | Amount | Product id (both stores) | Type |
|---|---|---|---|
| Small tip | ₪5 | `ketoclub.tip.small` | Consumable |
| Medium tip | ₪10 | `ketoclub.tip.medium` | Consumable |
| Large tip | ₪20 | `ketoclub.tip.large` | Consumable |

The ids are written once, in `TipSize` (`lib/services/support/tip_store.dart`).
Change them there and in both stores together, or the page answers "This tip
isn't on sale in the store yet".

A tip unlocks nothing. Do not describe any product as unlocking a feature, and
never put a tip in the same screen or prompt as Premium (#664).

The page shows the price the store answers with (in the buyer's own currency),
and the owner's shekel amounts only until the store answers. Pick the price
tier closest to ₪5, ₪10 and ₪20 in each store.

## App Store Connect (iOS)

1. The **Paid Apps agreement** must be active (Business → Agreements), with
   banking and tax details, or no in-app purchase can be sold or even tested.
2. In the app's page: **Monetization → In-App Purchases → +**, type
   **Consumable**, once per row of the table above. Reference name, for example
   "Tip – small"; **Product ID** exactly as in the table.
3. For each: price (the ₪5/₪10/₪20 tiers), a display name and description in
   English and Hebrew (for example "Small tip" / "טיפ קטן", "A thank-you for
   KetoClub. It unlocks nothing."), and a review screenshot of the Support page.
4. Submit the three products with the next app version: the first in-app
   purchases of an app must go to review together with a build.
5. In Xcode, the Runner target needs the **In-App Purchase** capability
   (Signing & Capabilities → + Capability). Nothing in `Info.plist`.

## Google Play Console (Android)

1. A **payments profile** must be linked to the developer account (Setup →
   Payments profile), or products cannot be created.
2. Upload a build that includes `in_app_purchase` to any testing track first:
   Play enables the products page only once the app has a build with the
   billing library. The plugin adds the `com.android.vending.BILLING`
   permission itself.
3. **Monetize with Play → Products → In-app products → Create product**, once
   per row of the table above: **Product ID** exactly as in the table, a name
   and description in English and Hebrew, the price, then **Activate**.
   Consumption is decided by the app (it consumes every tip), so there is no
   "consumable" switch to set in the console.

## Web build

The web build cannot sell in-app purchases. It links to the owner's Buy Me a
Coffee page instead, given at build time:

```bash
flutter build web --dart-define=KETOCLUB_TIP_URL=https://buymeacoffee.com/<page>
```

Only an `https` address with a host is accepted. Without it the web build shows
no Support row, no page and no card. A phone never uses this address, whatever
it holds: Apple rejects an external tip link (App Review guideline 3.1.1), and
Google Play exempts only tax-exempt donations.

## Person-run sandbox check

Not done yet. Needs the products above, one iPhone and one Android phone.

**iOS (sandbox).**

1. App Store Connect → Users and Access → Sandbox → add a **sandbox tester**.
2. On the iPhone: Settings → App Store → Sandbox Account → sign in as that
   tester.
3. Install a build from Xcode or TestFlight. Open Settings → About → Support
   KetoClub. The three buttons show the store's prices (not "₪5", "₪10",
   "₪20" exactly as the owner typed them; if they do, the store did not
   answer: check the product ids and the agreement).
4. Tap the small tip and confirm in the sheet. Expect the thanks card.
5. Tap the medium tip and cancel the sheet. Expect no message and the buttons
   back.
6. Kill the app during a third purchase, after confirming; relaunch, and check
   in App Store Connect's sandbox history that the transaction was finished
   (the app finishes unfinished tips once it starts listening, after its
   first frame).

**Android (license testing).**

1. Play Console → Setup → License testing → add the tester's Google account,
   and add it to the testing track the build is on.
2. Install the build from that track (not a debug `flutter run`, whose
   signature Play does not know). Open Settings → About → Support KetoClub.
3. Tap the small tip and pay with the test card "Test card, always approves".
   Expect the thanks card. Tap it again: a consumable can be bought again, so
   a second tip must also go through.
4. Pay with "Test card, always declines". Expect "The store reported a problem
   with the purchase."
5. Pay with "Slow test card, approves after a few minutes". Expect "Your tip is
   waiting for the store to approve it."

**The one-time card, on either phone.** On a fresh install, open a menu and
mark a dish "How did it go? → It worked". Expect the "Glad it worked!" card
under the dishes; tap "Not now", mark another dish: no card. Reinstall to see
it again.

Record the result (device, OS version, store, what was seen) on issue #676.
