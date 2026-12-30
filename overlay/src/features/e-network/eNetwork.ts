/**
 * E Rainbow — E Network Wallet (Rainbow fork)
 * Copyright (C) The E Network contributors.
 * Licensed under GPL-3.0, same as upstream Rainbow (rainbow-me/rainbow).
 * Upstream copyright and license notices are preserved in LICENSE.
 */

export const E_NETWORK_THEME = {
  background: '#0B0620',
  surface: '#171038',
  emerald: '#00E59B',
  gold: '#FFC94D',
  magenta: '#FF3FA4',
  turquoise: '#22D3EE',
  text: '#FFFFFF',
  muted: '#B9B3D9',
} as const;

export interface ENetworkPreset {
  chainId: number;
  chainIdHex: string;
  name: string;
  nativeCurrency: { name: string; symbol: string; decimals: 18 };
  rpcUrls: string[];
  blockExplorerUrls: string[];
  faucetUrl: string;
  testnet: true;
  source: string;
  verifiedOn: string;
}

/** Verified 2026-12-30 against Polygon developer docs and GIWA docs. */
export const E_NETWORK_PRESETS: ENetworkPreset[] = [
  {
    chainId: 80002,
    chainIdHex: '0x13882',
    name: 'Polygon Amoy',
    nativeCurrency: { name: 'POL', symbol: 'POL', decimals: 18 },
    rpcUrls: ['https://rpc-amoy.polygon.technology/'],
    blockExplorerUrls: ['https://amoy.polygonscan.com/'],
    faucetUrl: 'https://faucet.polygon.technology/',
    testnet: true,
    source: 'Polygon developer docs',
    verifiedOn: '2026-12-30',
  },
  {
    chainId: 91342,
    chainIdHex: '0x164ce',
    name: 'GIWA Sepolia',
    nativeCurrency: { name: 'Ether', symbol: 'ETH', decimals: 18 },
    rpcUrls: ['https://sepolia-rpc.giwa.io'],
    blockExplorerUrls: ['https://sepolia-explorer.giwa.io'],
    faucetUrl: 'https://faucet.giwa.io',
    testnet: true,
    source: 'GIWA docs; public RPC is rate-limited, not production',
    verifiedOn: '2026-12-30',
  },
];

export interface AirdropBoardEntry {
  rank: number;
  name: string;
  chain: string;
  caution?: string;
  summary: string;
  officialUrl: string;
}

/** Ranked 2026-12-30; points are not tokens, nothing is promised. */
export const AIRDROP_BOARD: AirdropBoardEntry[] = [
  {
    rank: 1,
    name: 'Writ Fi',
    chain: 'GIWA Sepolia (91342)',
    summary: 'Free test options, about 1,000 base points. No token announced, contracts unaudited.',
    officialUrl: 'https://writ.fi/early',
  },
  {
    rank: 2,
    name: 'Elyon Quest',
    chain: 'Elyon testnet (55452774)',
    caution: 'CAUTION: allocation planned, no conversion rate or claim page.',
    summary: 'Connect, faucet, transfer, delegate, badge. Skip daily X grind.',
    officialUrl: 'https://airdrop.elyon.network',
  },
  {
    rank: 3,
    name: 'QMS Testnet 2',
    chain: 'QMS testnet (19480)',
    summary: 'Cleanest official terms. Faucet 10 test QMS. No airdrop promised.',
    officialUrl: 'https://qms.finance',
  },
  {
    rank: 4,
    name: 'Kenomic',
    chain: 'Base / Arbitrum / Ethereum Sepolia',
    summary: 'Design-first points, testnet launch 500. No token verified.',
    officialUrl: 'https://kenomic.ai',
  },
  {
    rank: 5,
    name: 'Mulle Early Access',
    chain: 'GIWA testnet',
    summary: 'First testnet deposit 100 points. Points explicitly promise no token.',
    officialUrl: 'https://mulle.io',
  },
];

/** ENET is not deployed. Empty fields are deliberate; never invent an address or price. */
export const ENET_WATCHLIST = {
  symbol: 'ENET',
  status: 'NOT DEPLOYED',
  chainId: 80002,
  contractAddress: '',
  priceUsd: null,
  note: 'Contract fields stay empty until the Amoy deployment is verified on-chain.',
} as const;

export const FEE_POLICY = {
  walletFeePercent: 0,
  sends: 'Network fee only. This edition adds no wallet fee.',
  swaps:
    'Swap on the DEX directly. In-app swap routes in other wallets can add a markup; always read the fee line before signing.',
  testnet: 'Testnet transactions use free faucet tokens. Nothing real is spent.',
} as const;

export const BURNER_RULES = [
  'Start with an empty burner wallet. Nothing in it at all.',
  'Never connect your main wallet or the ENET deployer (ends 699e) to quest sites.',
  'Seed phrase on paper only, held by Aerick. Never type it into chat, email, or a website.',
  'One identity, one wallet. No Sybil, multi-wallet, fake volume, or VPN evasion.',
  '$0 testnet cap. Any mainnet fee stops and needs explicit approval first.',
  'Disconnect and revoke approvals after every session.',
  'Check official terms and US eligibility before connecting. Stop if excluded.',
] as const;

export function presetByChainId(chainId: number): ENetworkPreset | undefined {
  return E_NETWORK_PRESETS.find(p => p.chainId === chainId);
}

// Hub integration (Dec 30 2026): the E Network hub deep-links here.
// Scheme erainbow:// routes: home, burner-setup, growth-vault, airdrops,
// enet, swap. Hub is non-custodial: it sends only a public read-only
// address param; every signature happens in this app.
export const HUB_DEEP_LINK_SCHEME = 'erainbow://';
export const HUB_ROUTES = ['home', 'burner-setup', 'growth-vault', 'airdrops', 'enet', 'swap'] as const;
export type HubRoute = (typeof HUB_ROUTES)[number];
export function parseHubDeepLink(url: string): { route: HubRoute; address?: string } | null {
  const m = /^erainbow:\/\/([a-z-]+)(?:\?([^#]*))?$/.exec(url.trim());
  if (!m || !(HUB_ROUTES as readonly string[]).includes(m[1])) return null;
  const params = new URLSearchParams(m[2] ?? '');
  const address = params.get('address') ?? undefined;
  return { route: m[1] as HubRoute, address: address && /^0x[0-9a-fA-F]{40}$/.test(address) ? address : undefined };
}
