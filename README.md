# Kalino POS — Step 1

Restaurant billing app for Android phones, Android tablets and the web.
iPhones and iPads use the web app with Safari's "Add to Home Screen".

## What step 1 includes

- **Item List**: menu items with price, category, GST rate and veg or non-veg mark
- **Party List**: customers and suppliers, with what each one owes
- **New Bill**: tap items to add them, then set dine-in, takeaway or delivery, table number, customer, discount and payment mode (Cash, UPI, Card or Credit). GST is split into CGST and SGST and the total is rounded to the rupee.
- **Sale List**: filter by Today, 7 days, This month or All. Search by bill number or customer. View, print, share as PDF or cancel a bill.
- **Printing**: Android prints straight to a Bluetooth thermal printer (2 inch or 3 inch). Web and PC open the normal print window. Any device can share the bill as a PDF.
- **Dashboard**: today's sales, this month's sales, cash, UPI and card, credit, and money to receive
- **Settings**: business name, address, GSTIN, bill footer, bill number prefix, whether prices include GST, paper size and printer
- **Offline**: works with no internet. Data is saved on the device.

Coming next: KOT and purchases (step 2), expenses and money in/out (step 3), reports (step 4), and cloud sync with login and several phones (step 5).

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
