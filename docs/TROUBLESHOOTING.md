# Troubleshooting

When something doesn't work, start with **Settings › Fix My Connection**. It checks everything an install needs and shows what to do about each problem.

If it still fails, open **Settings › Logs** (the gear at the top right) and tap **Copy**, or tap **Copy Log** on the error screen. Paste it into an [issue](https://github.com/mirazbakis/AltLoad/issues). Emails are masked, and passwords, codes, tokens and pairing files are never logged.

## Connecting to this iPhone

### "Can't connect to this iPhone" or "Connection refused"

- The AltLoad tunnel must be on in [WireGuard](https://apps.apple.com/app/wireguard/id1441195209), and no other VPN or proxy app on. iOS runs one VPN at a time. In **Settings › VPN**, tap **Add to WireGuard** if the tunnel isn't there yet.
- The **AltLoad DNS** profile must be installed. Every install route needs it.
- Developer Mode must be on.
- This iPhone must be paired in **Tools › Pair**.
- Allow Local Network access if AltLoad asks. AltLoad uses it to find the port the pairing service is on.

If it still fails, turn AltLoad off and on in WireGuard, or pair again.

### "Couldn't open a tunnel to this device after 3 tries"

The pairing service answered, but the connection after it stalled. This mostly happens right after the tunnel connects.

- Turn AltLoad off and on in WireGuard, wait a few seconds, and try again.
- Update AltLoad. Since 1.8.0, AltLoad sets up one connection to the iPhone at a time, so an install and the JIT tab no longer stall each other.

### "This iPhone no longer accepts the pairing file"

The iPhone no longer trusts the saved pairing, for example after resetting its settings. Pair again in **Tools › Pair**.

## Signing in

### Sign-in fails

Leave **Settings › Anisette** on **Automatic**. If sign-in still fails, tap **Reset Anisette Data** and try again a few minutes later. Don't reset it more than you have to: Apple asks for a new code afterwards.

You stay signed in: AltLoad keeps Apple's token and uses it for installs, refreshes and updates until it ends or Apple refuses it. Only then does it sign in again, and Apple may ask for a code. **Reset Anisette Data** and **Sign out** end it early.

A server you pick in Settings is the only one AltLoad uses. **Automatic** goes on to the others when one fails.

### "Apple's sign-in server is busy" (503)

Apple's sign-in server answered 503, which means it's busy. Wait about 10 minutes and try again. Resetting anisette data doesn't help here, and it makes Apple ask for a new code.

### SideStore says "503 Service Temporarily Unavailable"

Since 20 November 2026 Apple turns away SideStore's default client info. AltLoad gives a SideStore it installs or refreshes settings that Apple accepts. If it still happens, switch the AltLoad tunnel on, open **Tools › Pairing Files**, tap **Place** next to SideStore, then **Fix SideStore Sign-In** (also an action in Shortcuts). Then close SideStore in the app switcher, open it and sign in.

- If SideStore still shows 503, restart your iPhone. iOS can keep using an app's old settings until then.
- If it says -22410 or -45061, open SideStore's **Settings › User Customizations**, tap **Reset adi.pb** with **Keep header customizations** on, and sign in again.

### Apple turned down the sign-in

AltLoad stops at the first refusal, so your account isn't locked by more tries. Check the Apple ID and the password. If both are right, Apple may be limiting sign-ins, so wait a while. Automatic refresh doesn't use that Apple ID again until a refresh you start yourself works.

## Installing

### "Not enough available App IDs"

A free Apple ID can create 10 App IDs a week, and each app extension normally needs one. On the install screen, before you sign in, set **App Extensions** to **Keep, Use Main Profile** or **Remove Extensions**. **Tools › App IDs** shows which are in use and when they free up.

### "Certificate limit reached"

Free Apple IDs get only a few development certificates. If SideStore is installed, tap **Use SideStore's Certificate** to sign with its certificate and revoke nothing. Otherwise AltLoad asks which one to revoke. Apps signed with it elsewhere stop opening until they're signed again.

### Use a certificate I already have instead of revoking

Tap **Use a Certificate I Have** on the certificate-limit screen, or open **Tools › Certificates › Import Certificate or Key**. You can import a .p12 or just the private key (a PEM file, a raw PKCS#8 or PKCS#1 key file, or base64 text of the key). The key has to belong to a certificate that's on your Apple ID, for example one SideStore or a computer tool made. AltLoad then signs with it and revokes nothing.

### A store won't download

If a store's sources are all down, AltLoad uses the copy it downloaded last time. With no copy, get the IPA another way and use **Install IPA from Files** in the Install tab's **…** menu.

### An app from a source won't download

- "The download wasn't an IPA": the source's link leads to a web page, not the file. Tell the source's owner.
- "The source returned HTTP 404": the file was moved or removed. Pull down on Sources to read the source again.

See [Sources](SOURCES.md) for how sources work.

### The app closes as soon as it opens

Trust your Apple ID in **Settings › General › VPN & Device Management**. If it still closes, the signature may have expired: refresh it in AltLoad.

## Mobile data

Without Wi-Fi, iOS only lets AltLoad connect in Airplane Mode. Follow AltLoad's steps: turn Airplane Mode on with the AltLoad tunnel on, wait for it to connect, then turn mobile data back on. Wi-Fi needs none of this.

## altpair

### **Pair with AltLoad** doesn't appear

Check Developer Mode is on, leave the Developer Mode screen and open it again while altpair waits. If a-Shell was closed in the background, open altpair and pair again. In iSH, run `altpair --repair`.

### "The VPN isn't connected"

Switch on AltLoad in WireGuard, or LocalDevVPN if you use a-Shell, then try again. If it is connected, run `altpair --doctor` in a-Shell, or `altpair --verbose` in iSH, and include the output in an issue.

More detail is in [altpair/README.md](../altpair/README.md).
