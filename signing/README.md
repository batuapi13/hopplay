# Approved signing certificate

`release-certificate.sha256` holds the SHA-256 digest of HopPlay's permanent
signing certificate (public data, not a secret). GitHub Actions refuses to
publish, and the Dash build server refuses to sign, unless every APK's single
signer equals it. It is added only after the product owner confirms the
fingerprint of the existing `hopplay-release.jks`. Never commit keystores or
passwords here.
