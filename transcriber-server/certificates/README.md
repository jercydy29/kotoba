# Apple subscription trust root

`AppleRootCA-G3.cer` was downloaded from https://www.apple.com/certificateauthority/AppleRootCA-G3.cer on 2026-09-20, linked by Apple's official PKI page.

DER SHA-256: `63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179`.

This public root certificate is not a secret. Vercel includes it in both subscription-aware functions. Review certificate changes against Apple's PKI independently; never trust a certificate supplied in a client request as a root.
