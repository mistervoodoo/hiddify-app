# Test credentials in this repository

The repository contains one public test key pair, inherited from the upstream Hiddify project:

- `android/app/src/androidTest/assets/mtls_client.p12`
- `android/app/src/androidTest/assets/mtls_client.crt`

## What it is

- A **self-signed** certificate (`CN=HiddifyClient`) and its private key, stored together in a
  PKCS#12 container. The `.crt` file is the public half of the same pair.
- It was created only for tests and is committed on purpose, even though `.gitignore` ignores
  `*.p12` and `*.crt`, so that the smoke tests get a client certificate without generating one.

## What it is used for

- `android/app/src/androidTest/java/com/hiddify/hiddify/MtlsGrpcSmokeTest.kt` loads the container
  into a `KeyStore` and performs a TLS handshake with a local gRPC server on loopback
  (`127.0.0.1`).
- The iOS smoke test (`ios/RunnerTests/MtlsGrpcSmokeTest.swift`) looks for the same
  `mtls_client.p12` resource in its test bundle. The tracked copies are under
  `android/app/src/androidTest/assets/`.

The tests never connect to an external server.

## Why it is not a secret

- The certificate is self-signed: no certificate authority issued it, so trusting it grants nothing
  outside the test.
- The container password is a public literal in the test source. It is intentionally not repeated
  in this document.
- The key is not used in production code, does not sign releases, and does not give access to any
  real service, account or API.

## Rules

- Do not reuse this certificate or key for real connections, servers or signing.
- Do not replace it with a real key.
- If a test needs a different fixture, generate a new self-signed pair for the test.
- A scanner may flag the file. That is expected: it is a documented test fixture, not a leaked
  credential.