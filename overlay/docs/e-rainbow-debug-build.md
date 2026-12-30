# E Rainbow — Android debug build packet (stub config)

Rainbow GPL-3.0 fork. This packet makes `assembleDebug` buildable locally and
in GitHub Actions **without any real keys**. Nothing here is release-ready and
nothing is published by it. Prepared 2026-12-30; not yet run end-to-end (the
authoring VM has no JDK/Android SDK and `yarn install` had not completed), so
the first CI run is also the first real test of this packet.

## What an Android debug build actually requires (inspected)

| Requirement | Source | Stub handling |
|---|---|---|
| `.env` file must exist | `android/app/build.gradle` parses `../../.env` line-by-line; `BRANCH_KEY` becomes the Branch manifest placeholder (null breaks manifest merge) | `cp .env.debug.example .env` |
| Env vars in JS | `react-native-dotenv` via babel, `allowUndefined: true`; 39 vars imported in `src/`; `.env.example` is stale (24 vars, missing e.g. `RPC_PROXY_*`, `WC_PROJECT_ID`, `RAINBOW_MASTER_KEY`) | `.env.debug.example` = union of `.env.example` + all 39 code vars + script vars (`GRAPH_ENS_API_KEY`), all labelled `DEBUG_STUB…` / `example.invalid` |
| `android/app/google-services.json` | `com.google.gms.google-services` + `com.google.firebase.crashlytics` plugins applied in `android/app/build.gradle`; package `me.rainbow` (`applicationId`) | `cp android/app/google-services.debug-stub.json.example android/app/google-services.json` (fake project `e-rainbow-debug-stub-do-not-ship`, package `me.rainbow`) |
| Sentry | `app.config.ts` wraps Expo config with `withSentry` (org `rainbow-me`); Sentry Gradle plugin `uploadNativeSymbols = true` | No `SENTRY_AUTH_TOKEN` anywhere; workflow sets `SENTRY_DISABLE_AUTO_UPLOAD=true`; `SENTRY_ENDPOINT` stubbed |
| `src/config/debug.ts` | Gitignored, imported by `src/App.tsx` etc.; postinstall copies `defaultDebug.ts` | Workflow/local steps copy `src/config/defaultDebug.ts` if missing |
| `src/features/network/constants/networks.json` | Gitignored, imported at build time by `backendNetworksStore.ts`; normally `yarn fetch:networks` hits `$METADATA_BASE_URL/v1/graph` | Seeded from `src/features/network/__fixtures__/networks.json` (debug-only data) |
| `src/graphql/__generated__/*` | Imported by `src/graphql/index.ts`; codegen reads remote schemas in `src/graphql/config.js` (metadata, arc — expects API key, arcDev, ENS) | Best-effort codegen step in CI; failure surfaces in typecheck, not hidden |
| Signing | Debug uses `android/keystores/dev.keystore` if present, else committed stock `debug.keystore` (password/alias `android`/`androiddebugkey`) | Stock debug keystore; no dev/upload keystore, ever, in this packet |
| Toolchain | `.node-version` = 22 (engines `^22.12.0 || ^24 || >=26`), `packageManager: yarn@4.13.0` (`.yarn/releases/yarn-4.13.0.cjs`), Gradle wrapper 8.14.3, compile/target SDK 36, build-tools 36.0.0, NDK 27.1.12297006, Kotlin 2.1.20 | CI: Node from `.node-version`, corepack Yarn 4.13.0 (asserted), Temurin JDK 17, SDK packages read from `android/build.gradle` |
| JS bundle in APK | `assembleDebug` is a debuggable variant: RN Gradle plugin skips bundling, Metro serves JS at runtime | CI embeds a bundle first (`react-native bundle --dev true … index.android.bundle`) so the artifact installs standalone |

Upstream's own CI (`.github/actions/setup`) clones the private
`rainbow-me/rainbow-env` repo for `.env` + `google-services.json` and runs
`yarn install --immutable && yarn setup`. This packet deliberately does **not**
use that action, those secrets, or `yarn setup` (which fetches networks data,
runs ENS-key substitution, and optionally pulls private env files).

## Stub files (tracked examples; real files gitignored)

- `.env.debug.example` → copy to `.env`. `IS_TESTING=true`,
  `ENABLE_DEV_MODE=1` deliberately **fail** `scripts/check-env.sh`, so
  `yarn android:bundle` (release) refuses this config. Keep that property.
- `android/app/google-services.debug-stub.json.example` → copy to
  `android/app/google-services.json`. JSON has no comments, so the warning
  lives in `_comment` and the fake project id. If a future google-services
  plugin rejects unknown fields, delete `_comment` in your local copy only.
- `.gitignore` now also covers `.env.*` (except `.env.example` /
  `.env.debug.example`), `**/google-services.json` (except the stub example),
  `**/GoogleService-Info.plist`, `*.jks`, `*.p8`, `*.p12`,
  `*.mobileprovision`, `.sentryclirc`, `sentry.properties`, and
  `android/keystores/dev.keystore`. Verified with `git check-ignore` /
  `git add --dry-run`: stubs trackable, real `.env` ignored.

## Cloud build (GitHub Actions)

`.github/workflows/e-rainbow-android-debug.yml` — manual
`workflow_dispatch` only (no push trigger, so a fork push never burns minutes
or publishes anything), `contents: read`, no secrets referenced. Steps:
install stub config with marker/gate guards (including asserting
`check-env.sh` fails) → Node from `.node-version` → Yarn 4.13.0 → JDK 17 →
`yarn install --immutable` → best-effort GraphQL codegen → `yarn lint:ts`
(typecheck) → `yarn test src/features/e-network/eNetwork.test.ts` → Android
SDK/NDK provisioning from `android/build.gradle` → embed JS bundle →
`./gradlew :app:assembleDebug` (arch input, default `arm64-v8a`) → rename
`e-rainbow-debug-<sha7>.apk`, SHA-256 file + step summary → upload artifact
(APK + `.sha256`, 14-day retention).

To use: push this branch to a repo you control, open Actions → "E Rainbow
Android Debug (stub config)" → Run workflow. Download the artifact, verify
`sha256sum -c`, then `adb install -r e-rainbow-debug-*.apk`. Package is still
`me.rainbow`, so it conflicts with a stock Rainbow install signed by a
different key — uninstall that first on a test device. Never install a
stub-config debug build as a daily-driver wallet and never import a real seed
into it: backend/analytics are inert, but it is still unaudited fork code.

## Local equivalent

```bash
cp .env.debug.example .env
cp android/app/google-services.debug-stub.json.example android/app/google-services.json
cp -n src/config/defaultDebug.ts src/config/debug.ts
mkdir -p src/features/network/constants
cp -n src/features/network/__fixtures__/networks.json src/features/network/constants/networks.json
corepack enable && yarn install --immutable
yarn graphql-codegen:install && (cd src/graphql && yarn codegen)  # best effort
yarn lint:ts
yarn test src/features/e-network/eNetwork.test.ts
mkdir -p android/app/src/main/assets
yarn react-native bundle --platform android --dev true --entry-file index.js \
  --bundle-output android/app/src/main/assets/index.android.bundle \
  --assets-dest android/app/src/main/res
cd android && ./gradlew :app:assembleDebug -PreactNativeArchitectures=arm64-v8a
sha256sum app/build/outputs/apk/debug/app-debug.apk
```

## What will be inert or broken with stubs (expected)

Firebase/Crashlytics/Analytics (fake project), Branch deep links, AppsFlyer,
PostHog, Sentry reporting, WalletConnect (stub project id), Rainbow backend
features (metadata, token search, RPC proxy, swaps relay/quote signer, cash
platform, notifications, Addys, Bivo, Pinata, Imgix, Etherscan). Screens
backed only by public RPC / local data — including the E Network screen
(Amoy/GIWA presets, airdrop board, ENET NOT DEPLOYED watchlist) — are the
point of this build. Exact runtime behaviour of each stubbed integration is
unverified until the first device run.

## Before any release (separate approval, not this packet)

Own package id/branding decision; own Firebase project + `google-services.json`
via CI secrets; own API keys (never Rainbow's) in a real `.env` via secrets;
`IS_TESTING=false` + `ENABLE_DEV_MODE=0` so `check-env.sh` passes; real
upload keystore via `RNEF_UPLOAD_*` properties; Sentry org/project/token of
your own or plugin removed; fresh `networks.json`/codegen from real endpoints;
GPL-3.0 source offer + NOTICE preserved. The stub files must never be copied
into a release job — the workflow guards exist to catch exactly that.
