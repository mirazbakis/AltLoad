# Troubleshooting

When something fails, open **Settings › Logs** (the gear at the top right) and tap **Copy**, or tap **Copy Log** on the error screen. Paste it into an [issue](https://github.com/mirazbakis/AltLoad/issues). Emails are masked, and passwords, codes, tokens and pairing files are never logged.

## Connecting to this iPhone

### "Can't connect to this iPhone" or "Connection refused"

- LocalDevVPN must be connected, and no other VPN or proxy app on. iOS runs one VPN at a time.
- Developer Mode must be on.
- This iPhone must be paired in **Tools › Pair**.
- Allow Local Network access if AltLoad asks. AltLoad uses it to find the port the pairing service is on.

If it still fails, turn LocalDevVPN off and on, or pair again.

### "Couldn't open a tunnel to this device after 3 tries"

The pairing service answered, but the connection after it stalled. This mostly happens right after LocalDevVPN connects.

- Turn LocalDevVPN off and on, wait a few seconds, and try again.
- Update AltLoad. Since 1.8.0, AltLoad sets up one connection to the iPhone at a time, so an install and the JIT tab no longer stall each other.

### "This iPhone no longer accepts the pairing file"

The iPhone no longer trusts the saved pairing, for example after resetting its settings. Pair again in **Tools › Pair**.

## Signing in

### Sign-in fails

Leave **Settings › Anisette** on **Automatic**. If sign-in still fails, tap **Reset Anisette Data** and try again a few minutes later.

### SideStore says "503 Service Temporarily Unavailable"

Since 20 November 2026 Apple turns away SideStore's default client info. AltLoad gives a SideStore it installs or refreshes settings that Apple accepts. If it still happens, connect LocalDevVPN, open **Tools › Pairing Files**, tap **Place** next to SideStore, then **Fix SideStore Sign-In** (also an action in Shortcuts). Then close SideStore in the app switcher, open it and sign in.

- If SideStore still shows 503, restart your iPhone. iOS can keep using an app's old settings until then.
- If it says -22410 or -45061, open SideStore's **Settings › User Customizations**, tap **Reset adi.pb** with **Keep header customizations** on, and sign in again.

### "Sign-ins are paused"

After two wrong passwords in a row, a locked account, or Apple's "too many requests", AltLoad pauses sign-ins for that Apple ID for a while so Apple doesn't lock it. Wait for the time AltLoad shows.

## Installing

### "Not enough available App IDs"

A free Apple ID can create 10 App IDs a week, and each app extension normally needs one. On the install screen, before you sign in, set **App Extensions** to **Keep, Use Main Profile** or **Remove Extensions**. **Tools › App IDs** shows which are in use and when they free up.

### "Certificate limit reached"

Free Apple IDs get only a few development certificates. If SideStore is installed, tap **Use SideStore's Certificate** to sign with its certificate and revoke nothing, or import another app's .p12 in **Tools › Certificates**. Otherwise AltLoad asks which one to revoke. Apps signed with it elsewhere stop opening until they're signed again.

### A store won't download

If a store's sources are all down, AltLoad uses the copy it downloaded last time. With no copy, get the IPA another way and use **Install IPA from Files** in the Install tab's **…** menu.

### An app from a source won't download

- "The download wasn't an IPA": the source's link leads to a web page, not the file. Tell the source's owner.
- "The source returned HTTP 404": the file was moved or removed. Pull down on Sources to read the source again.

See [Sources](SOURCES.md) for how sources work.

### The app closes as soon as it opens

Trust your Apple ID in **Settings › General › VPN & Device Management**. If it still closes, the signature may have expired: refresh it in AltLoad.

## Mobile data

Without Wi-Fi, iOS only lets AltLoad connect in Airplane Mode. Follow AltLoad's steps: turn Airplane Mode on with LocalDevVPN connected, wait for it to connect, then turn mobile data back on. Wi-Fi needs none of this.

## altpair

### **Pair with AltLoad** doesn't appear

Check Developer Mode is on, leave the Developer Mode screen and open it again while altpair waits. If the shell app was closed in the background, run `altpair --repair`.

### "LocalDevVPN isn't connected"

Open LocalDevVPN and tap Connect, then run `altpair` again. If it is connected, add `--verbose` and include the output in an issue.

More detail is in [altpair/README.md](../altpair/README.md).
