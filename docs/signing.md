# Signing

Tinycast Mini signs every build with a **stable self-signed identity** called
`Tinycast Mini Self-Signed`. Keeping the _same_ identity on every build is what makes macOS remember
the Accessibility and Input Monitoring grants across rebuilds; ad-hoc signing changes every build and
macOS forgets them. There is no Developer ID, notarization or release pipeline: the fork is built
locally.

## Create the `Tinycast Mini Self-Signed` identity (once)

Run these in a terminal. They generate a self-signed code-signing certificate and import it into your
login keychain:

```sh
# Generate a self-signed code-signing cert (10-year, codeSigning use).
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout /tmp/tcm-key.pem -out /tmp/tcm-cert.pem \
  -subj "/CN=Tinycast Mini Self-Signed" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning"

# Bundle it as a .p12. The explicit SHA-1/3DES algorithms are what `security import` can read:
# OpenSSL 3's defaults (AES, SHA-256) make it fail with "MAC verification failed".
openssl pkcs12 -export -inkey /tmp/tcm-key.pem -in /tmp/tcm-cert.pem \
  -name "Tinycast Mini Self-Signed" -out /tmp/tcm.p12 -passout pass:tinycast \
  -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1

# Import into the login keychain so codesign can use it without prompting.
security import /tmp/tcm.p12 -k ~/Library/Keychains/login.keychain-db \
  -P tinycast -A -T /usr/bin/codesign

rm -f /tmp/tcm-key.pem /tmp/tcm-cert.pem /tmp/tcm.p12
```

Verify it's there:

```sh
security find-identity -p codesigning | grep "Tinycast Mini Self-Signed"
```

`find-identity -v` lists it as invalid (`CSSMERR_TP_NOT_TRUSTED`) because nothing vouches for a
self-signed certificate. `codesign` signs with it anyway, and that is all a local build needs.

Now local builds (Xcode, `xcodebuild`) sign with it, and you grant Accessibility and Input Monitoring
once.
