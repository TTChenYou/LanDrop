# LanDrop release signing

Author: `ttchenyou`

Contact: `ttchenyou@gmail.com`

Never commit a `.pfx`, `.p12`, `.jks`, `.keystore`, password, or
`android/key.properties` file.

## Windows Authenticode

A trusted Windows publisher name requires a code-signing certificate issued to
the publisher by a trusted certificate authority. A locally generated
self-signed certificate can test the workflow, but other computers will not
trust it and it will not remove SmartScreen warnings.

After obtaining a PFX certificate, set its password only in the current
PowerShell process and run:

```powershell
$password = Read-Host "PFX password" -AsSecureString
.\scripts\build_signed_windows.ps1 `
  -PfxPath C:\secure\ttchenyou-code-signing.pfx `
  -PfxPassword $password
```

The script signs the inner `lan_drop.exe`, builds the portable wrapper, signs
the outer portable EXE, applies an RFC 3161 SHA-256 timestamp, and verifies both
signatures.

## Android release signing

Create an Android upload key in Android Studio or with `keytool`, then copy
`android/key.properties.example` to `android/key.properties` and replace its
four placeholder values. The Gradle release configuration automatically uses
that key when the private properties file exists.

Without `android/key.properties`, local release builds intentionally fall back
to the debug key and print a warning. Debug-signed APKs are for testing only and
cannot be published as a production release.

Keep the Android signing/upload key backed up securely. Future updates must use
the same signing identity, subject to the selected app-store signing model.

The portable EXE contains this APK and offers it to Android phones that open the
browser page. An installed app can only be updated by an APK with the same key,
so decide on the release key before handing the app out widely.
