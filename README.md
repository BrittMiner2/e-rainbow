# E Rainbow — E Network Wallet

E Rainbow is The E Network's enhancement of the open-source Rainbow wallet
([rainbow-me/rainbow](https://github.com/rainbow-me/rainbow), GPL-3.0).
Forked in public, built in public: come onboard, read the code, open issues,
and help shape a wallet for the E Network community — E School, ENET, and
the builders gathering around them.

**Live now vs roadmap only:** Live now: a debug, stub-labelled, testnet-only build for an empty burner wallet, with ENET labelled not deployed and a 0% wallet fee policy, network fee only. Roadmap only, not live: the opt-in Growth Fee and everything tied to it, gated behind audit, multisig, timelock, and counsel before any mainnet step. Never import a real seed, never put real funds in a debug build.

## What E Rainbow adds

- **E Network screen** in Settings ("E Rainbow · E Network"): vibrant
  indigo/emerald/gold/magenta identity, live links, honest labels.
- **Chain presets**: Polygon Amoy testnet (80002) and GIWA Sepolia (91342)
  with public RPC, explorer, and faucet routes.
- **Airdrop gathering board**: ranked testnet routes (Writ Fi, Elyon with a
  caution badge, QMS, Kenomic, Mulle) with scam screens.
- **ENET watchlist**: labelled NOT DEPLOYED, empty contract, no price —
  nothing is claimed before it is real.
- **0% wallet fee policy**: network fee only; swap direct on a DEX and skip
  in-app swap fees.
- **Burner rules built in**: empty wallet, never your main wallet, never a
  deployer wallet, seed on paper only.

## ⚠️ Burner-only warning

This is an unaudited fork in active development. Debug builds use stub
configuration (`.env.debug.example`, labelled DEBUG_STUB) and the upstream
package name `me.rainbow`. **Never import a real seed phrase and never put
real funds in a debug build.** Use a throwaway empty burner wallet for
testnets only. A release build with its own package name, keys, and signing
is on the roadmap; until it ships and is verified, treat every build here
as testnet-only.

## Build it (Android debug, GitHub Actions)

This repo carries the E Network **overlay** (`overlay/`, applied on top of
upstream Rainbow pinned at commit `312b3d2`) plus the build pipeline. Every
push to `main` runs the **E Rainbow Android Debug** workflow
(`.github/workflows/e-rainbow-android-debug.yml`): no secrets required, it
clones upstream, applies the overlay, installs the labelled debug stubs,
typechecks, runs the E Network tests, embeds the JS bundle, builds an arm64
debug APK, and publishes it with its SHA-256 as a GitHub Release. Local build notes:
[docs/e-rainbow-debug-build.md](docs/e-rainbow-debug-build.md).

## Roadmap

1. Verified debug APK from CI, testnet burner session (Amoy + GIWA Sepolia).
2. Replace every stub with a real public route or remove the feature
   honestly — no placeholders in a release bundle.
3. Own package name (`com.thenetwork.erainbow`), release signing, GitHub
   Release with install guide.
4. ENET wiring only after Amoy deployment is verified on-chain.
5. E School / hub deep links, community quests, public issue board.
6. **Growth Fee protocol** (opt-in): a small fee (default 0.15%, capped
   0.25%) only on unstable-asset swaps/buys — never stable transfers,
   receives, or holds — split 40% operations / 60% into the user's own
   locked, auto-staked growth position, claimable after 30–365 days grown
   or not. Treasury-funded discount tiers (up to 50% off, pool-capped,
   publicly accounted) and vested speculation-token rewards for in-app
   buys (capped, anti-wash, no promised value). Contracts and tests in
   [`contracts/`](contracts/docs/growth-fee-protocol.md); non-custodial
   DeFi, testnet-first, audit + multisig + timelock + counsel gates
   before mainnet.

## License and credit

GPL-3.0, same as upstream. Upstream copyright notices and the full license
text are preserved in [LICENSE](LICENSE); fork attribution and changes are
in [NOTICE-E-RAINBOW.md](NOTICE-E-RAINBOW.md). This fork is not Rainbow
Studio's app and does not claim Rainbow's branding. Upstream setup docs
live in the [rainbow-me/rainbow](https://github.com/rainbow-me/rainbow)
repository.

Built by The E Network — Aerick, founder. Early means witness and builder.

## Hub integration
The E Network hub recommends E Rainbow in-app (E School, ENET, checkout badge) and deep-links via the `erainbow://` scheme (home, burner-setup, growth-vault, airdrops, enet, swap; parser in `overlay/src/features/e-network/eNetwork.ts`). Hub is non-custodial: public read-only address only, speculation credits and E Points fee-discount tiers earned in the hub, quests reward installing and using E Rainbow, airdrop board synced both ways.
