# Kalino POS

Restaurant billing app for Android phones, Android tablets and the web.
iPhones and iPads use the web app with Safari's "Add to Home Screen".

## Features

- **Billing:** quick bills, dine-in/takeaway/delivery, discount, Cash/UPI/Card/Credit, GST (CGST + SGST), UPI QR on the bill
- **Tables & KOT:** running table orders, KOT for newly added items only, kitchen notes, KOT list and reprint
- **Sale, Purchase, Estimate and Order lists:** edit, cancel, convert estimate/order to a bill, WhatsApp and PDF sharing
- **Stock:** opening stock + purchases - sales, low-stock alerts
- **Expenses, Money In and Money Out:** party balances and statements, WhatsApp payment reminders
- **Reports:** sales, payment modes, profit and loss, GST summary, top items, day-wise sales, expenses; export to PDF or Excel (CSV)
- **Backup and restore**, Bluetooth thermal printing (58 / 80 mm) or PDF printing
- **Cloud sync** (Firebase, free plan): works offline, syncs live across phones, tablets and the web
- **Staff logins:** Owner, Manager and Staff roles with invite codes; the database rules in `firestore.rules` enforce them

## Free build setup (one time)

You don't need a laptop or Android Studio. GitHub builds the app for free.

1. Create a free account at github.com.
2. Create a new repository named `kalino-pos`.
   - **Public**: the web app is hosted free at `https://YOURNAME.github.io/kalino-pos/`, and the APK has a download link anyone can open.
   - **Private**: the APK still builds, but downloading it needs a GitHub login, and free web hosting moves to Firebase in step 5.
3. Upload every file in this folder, including the hidden `.github` folder.
4. For a public repository, go to **Settings → Pages → Source** and choose **GitHub Actions**.
5. Open the **Actions** tab. A build starts automatically and takes about 10 minutes. A green tick means it worked. If you see a red cross, open it and send a screenshot of the red step.

## Install on Android

Open on the phone: `https://github.com/YOURNAME/kalino-pos/releases/latest/download/KalinoPOS.apk`

When Android asks, allow "Install unknown apps" for your browser or WhatsApp.
Later builds install over the old app and keep your data, because every build uses the same signing key in `android_signing/`.

## Bluetooth printer

1. Pair the printer in the phone's Bluetooth settings. The PIN is usually 0000 or 1234.
2. In the app, go to **Settings → Printer**, choose the paper size, then tap **Choose** and pick the printer.
3. Tap **Test print**.

## Important for now

- In step 1, data lives on each device separately. Step 5 adds cloud sync and backup.
- Clearing the app's data or uninstalling the app deletes the bills.
- Before selling this app to other shops, replace the signing key with a private one.

## Code map

```
lib/main.dart              app start, theme
lib/data/models.dart       Item, Party, Sale, Settings, GST maths
lib/data/store.dart        saves to the local database
lib/print/                 bill layout, thermal printer, PDF
lib/ui/                    screens
.github/workflows/         free cloud build (APK + web)
```
