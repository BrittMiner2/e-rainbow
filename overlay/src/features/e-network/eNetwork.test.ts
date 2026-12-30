import { describe, expect, it } from 'vitest';

import { AIRDROP_BOARD, BURNER_RULES, ENET_WATCHLIST, E_NETWORK_PRESETS, FEE_POLICY, presetByChainId } from './eNetwork';

describe('E Network presets', () => {
  it('includes Amoy 80002 and GIWA Sepolia 91342 with matching hex', () => {
    expect(presetByChainId(80002)?.chainIdHex).toBe('0x13882');
    expect(presetByChainId(91342)?.chainIdHex).toBe('0x164ce');
    for (const p of E_NETWORK_PRESETS) {
      expect(parseInt(p.chainIdHex, 16)).toBe(p.chainId);
      expect(p.testnet).toBe(true);
      expect(p.rpcUrls[0]).toMatch(/^https:\/\//);
    }
  });
});

describe('honesty gates', () => {
  it('ENET stays not deployed with empty contract and no price', () => {
    expect(ENET_WATCHLIST.status).toBe('NOT DEPLOYED');
    expect(ENET_WATCHLIST.contractAddress).toBe('');
    expect(ENET_WATCHLIST.priceUsd).toBeNull();
  });
  it('wallet fee is zero and board is ranked with caution on Elyon', () => {
    expect(FEE_POLICY.walletFeePercent).toBe(0);
    expect(AIRDROP_BOARD.map(e => e.rank)).toEqual([1, 2, 3, 4, 5]);
    expect(AIRDROP_BOARD[1].caution).toContain('CAUTION');
  });
  it('burner rules forbid main wallet and deployer', () => {
    expect(BURNER_RULES.join(' ')).toContain('699e');
    expect(BURNER_RULES.join(' ')).toContain('empty burner');
  });
});
