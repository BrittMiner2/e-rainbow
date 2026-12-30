# E Rainbow Growth Fee Protocol — Design

Aerick's proposal, 2026-12-30: route a special small fee from swaps into a
token that automatically stakes or has a chance to grow; the user obtains it
after a period whether it grows or not. And: should we have fees to keep it
running? Short answer: **yes, a small opt-in fee, split so most of it is the
user's own growth money and a minority keeps the protocol running.** Numbers
below. Nothing here is deployed to mainnet; contracts are testnet-ready and
unaudited.

## How it works

1. **Opt-in only.** E Rainbow's default stays 0% wallet fee. The user turns
   on "Growth Fee" in the wallet and sees the exact fee before signing.
2. On a swap, the wallet routes `fee = swapAmountIn × feeBps / 10000`
   (default **0.15%**, hard-capped in code at **0.25%**) of the input token
   to `ERainbowFeeRouter`.
3. The router splits the fee:
   - **40% operations** → E Network treasury (keeps it running).
   - **60% user growth** → `ERainbowGrowthVault`, swapped via an
     allowlisted DEX router into a staking token and staked through an
     allowlisted staking adapter, locked for the user's chosen period
     (**30 / 90 / 180 / 365 days**).
4. **After the period the user claims whatever the position is worth** —
   principal plus staking rewards, or less than principal if the token
   fell. Growth is never guaranteed; the claim always pays out.
5. **Early exit** is always available with a disclosed **5% penalty**
   (hard-capped at 10%) to treasury. Pause blocks new deposits, never
   claims — users can always exit.

Safety rails in code: DEX/adapter allowlists only (no arbitrary calls),
slippage floor (`minGrowthOut`) and deadline on every swap, reentrancy
guards, safe-ERC20 handling, fee and penalty hard caps governance cannot
exceed, full event trail (`FeeRouted`, `Deposited`, `Claimed`) for audit.

## Fee recommendation, with numbers

**Recommended: 0.15% total, 40% operations / 60% user growth.**

Per $1,000 swap: fee $1.50 → $0.60 operations, $0.90 into the user's own
locked growth position. The user keeps the majority; the protocol earns
0.06% of opt-in volume.

Operations revenue by monthly opt-in swap volume:

| Opt-in volume/mo | Fee collected | Operations (40%) | User growth (60%) |
|---:|---:|---:|---:|
| $10,000 | $15 | $6 | $9 |
| $100,000 | $150 | $60 | $90 |
| $1,000,000 | $1,500 | $600 | $900 |
| $10,000,000 | $15,000 | $6,000 | $9,000 |
| $100,000,000 | $150,000 | $60,000 | $90,000 |

Context: Rainbow charges a swap fee shown in-app with no fixed published
rate; Rabby 0.25%, Zerion 0.67% on in-app swaps. A 0.15% opt-in fee where
60% returns to the user as a staked position is cheaper than all three and
tells a better story: the fee builds the user's stack, not just ours.

What operations revenue must cover: RPC/API keys, CI, app-store fees,
support, audit amortisation, legal. At $1M/mo opt-in volume ($600/mo ops)
it covers infrastructure; at $10M/mo ($6,000/mo) it funds a small team
part-time. Below that, it is a community feature, not a business — which is
fine, and honest to say.

Alternatives considered: 0.10% (ops 0.04% — too thin to sustain), 0.25%
at the cap (ops 0.10% — competitive but heavier on users; keep as ceiling,
not default), 50/50 split (ops share capped at 50% in code; 40/60 reads
better and keeps user majority). Early-exit penalties and any future
adapter revenue-share are secondary, never the model.

## Growth token choice

Adapter pattern keeps this flexible: one allowlisted adapter per venue
(liquid-staking token, staking vault, ENET staking once ENET is deployed
and audited). Launch candidates must be liquid, audited, and boring;
volatile mid-caps are for the paper book, not user lockups. The vault
records principal and live value separately so the wallet can always show
"you put in X, it is worth Y, unlocks on Z" — grown or not.

## Risks and legal gates (counsel required before mainnet)

- **Securities risk:** a pooled, managed, yield-bearing position can look
  like an investment contract. Mitigations: user chooses lock and adapter,
  position is individual (non-transferable record, no pooled share token),
  no promised or marketed yield, no discretionary management. Still needs
  securities counsel opinion before mainnet.
- **Money transmission / custody:** contracts are non-custodial in design
  (user signs, user claims), but fee routing plus lockups may still trigger
  state MTL analysis. Counsel gate.
- **Tax:** staking rewards and early-exit penalties are taxable events for
  users in many jurisdictions; wallet must surface records, not advice.
- **Smart-contract risk:** unaudited. Mainnet gates: independent audit,
  multisig owner, timelock on governance changes, bug bounty, testnet soak
  on Amoy/GIWA Sepolia with the burner rules.
- **Market risk:** growth token can depreciate; disclosed in UI with the
  exact sentence: "You will get this position back after the lock period,
  worth more or less than you put in. Growth is not guaranteed."
- **Adapter/DEX risk:** allowlist governance is a trust point; timelock
  plus public allowlist changes on-chain via events.

## Status

- Contracts: `contracts/src/ERainbowFeeRouter.sol`,
  `contracts/src/ERainbowGrowthVault.sol`, `contracts/src/Interfaces.sol`
  (GPL-3.0, dependency-free).
- Tests: `contracts/test/run-tests.js` — 23/23 passing locally
  (solc 0.8.26 + ganache): fee split math, allowlist enforcement, happy
  path swap+stake, +10% yield claim, early-exit penalty, depreciated
  matured claim, pause-never-blocks-claims, governance caps, slippage and
  lock-period guards.
- Next: Amoy testnet deploy with mock adapter, wallet UI toggle + quote
  display, real adapter for a liquid staking venue, counsel review, audit.
  No mainnet, no real funds until every gate clears.

## Fee policy update (Aerick, 2026-12-30 02:31 EST)

Implemented in contracts + tests (44/44 passing):

- **Unstable-only fees.** Fee applies only to `Swap`/`Buy` trades where at
  least one side is non-stable (governance stable-token registry).
  Stable-to-stable swaps, plain transfers, receives, and holds quote 0 and
  revert if routed (`FeeNotApplicable`). Moving stablecoins, receiving, and
  holding are always protocol-fee-free.
- **Treasury-funded discounts.** Governance sets a discount tier from
  published treasury health (suggested >12mo runway → 25% off, >24mo → 50%
  off; hard cap 50%). Treasury pre-funds a per-token subsidy pool; user pays
  gross minus discount, pool tops ops/growth back to gross. Per-token
  30-day epoch cap + pool balance bound every subsidy; it scales down
  automatically and can never mint or overdraw. Transparent accounting:
  `SubsidyFunded`/`FeeRouted` events plus public `subsidyPool`,
  `epochSubsidyUsed`, `totalSubsidyPaid`, `totalFeesRouted`, `totalOpsPaid`,
  `totalGrowthRouted` views. Example: $10,000 buy at 50% tier → user pays
  $7.50 instead of $15, treasury subsidises $7.50, ops still receives $6,
  user growth still receives $9.
- **Speculation-token rewards** (`ERainbowSpecRewards.sol`): in-app buys
  accrue rewards at default 0.50% of notional in reward units (hard cap
  2%), router-only accrual after a qualifying fee route. Anti-wash/Sybil:
  per-user epoch cap 1,000, global epoch cap 1,000,000, 1-hour cooldown,
  minimum buy 10; vesting 30-day cliff then linear 90 days; escrow-funded
  allocation, accrual stops when exhausted, never mints. Rewards are
  speculative, may be worth zero, UI must say so; no promised value.
- **DeFi / licensing posture, honestly:** non-custodial design (user signs
  everything; contracts hold only fee split, user's own vault position,
  reward escrow; no pooled balances, no discretionary management, no
  promised yield) minimises licensing burden, and DeFi routing means
  licensing is not an exact must at this stage — but that is not a legal
  conclusion. Securities / money-transmission / state counsel review
  remains a named mainnet gate alongside audit, multisig + timelock, and
  testnet soak. No mainnet launch on the assumption DeFi needs no license.
