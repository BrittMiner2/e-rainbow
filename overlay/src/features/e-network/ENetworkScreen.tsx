import React from 'react';
import { Linking, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';

import { AIRDROP_BOARD, BURNER_RULES, ENET_WATCHLIST, E_NETWORK_PRESETS, E_NETWORK_THEME, FEE_POLICY } from './eNetwork';

const t = E_NETWORK_THEME;

export function ENetworkScreen() {
  return (
    <ScrollView style={styles.root} contentContainerStyle={styles.content} testID="e-network-screen">
      <Text style={styles.hero}>E RAINBOW</Text>
      <Text style={styles.sub}>E Network Wallet (Rainbow fork, GPL-3.0). Testnet-first, burner-safe, zero wallet fee.</Text>

      <Text style={styles.heading}>Preset networks</Text>
      {E_NETWORK_PRESETS.map(p => (
        <View key={p.chainId} style={styles.card}>
          <Text style={styles.cardTitle}>
            {p.name} · {p.chainId} ({p.chainIdHex})
          </Text>
          <Text style={styles.body}>Native: {p.nativeCurrency.symbol} · RPC: {p.rpcUrls[0]}</Text>
          <Text style={styles.body}>Explorer: {p.blockExplorerUrls[0]}</Text>
          <Pressable onPress={() => Linking.openURL(p.faucetUrl)}>
            <Text style={styles.link}>Get free test tokens: {p.faucetUrl}</Text>
          </Pressable>
          <Text style={styles.muted}>
            Verified {p.verifiedOn}; {p.source}
          </Text>
        </View>
      ))}

      <Text style={styles.heading}>Airdrop gathering board</Text>
      <Text style={styles.body}>Points are not tokens. Nothing here is promised. Check official terms and US eligibility before connecting.</Text>
      {AIRDROP_BOARD.map(entry => (
        <View key={entry.rank} style={styles.card}>
          <Text style={styles.cardTitle}>
            {entry.rank}. {entry.name} · {entry.chain}
          </Text>
          {entry.caution ? <Text style={styles.caution}>{entry.caution}</Text> : null}
          <Text style={styles.body}>{entry.summary}</Text>
          <Pressable onPress={() => Linking.openURL(entry.officialUrl)}>
            <Text style={styles.link}>{entry.officialUrl}</Text>
          </Pressable>
        </View>
      ))}

      <Text style={styles.heading}>ENET watchlist</Text>
      <View style={styles.card}>
        <Text style={styles.cardTitle}>
          {ENET_WATCHLIST.symbol} · {ENET_WATCHLIST.status}
        </Text>
        <Text style={styles.body}>{ENET_WATCHLIST.note}</Text>
      </View>

      <Text style={styles.heading}>Fees, honestly</Text>
      <View style={styles.card}>
        <Text style={styles.body}>Wallet fee: {FEE_POLICY.walletFeePercent}%</Text>
        <Text style={styles.body}>{FEE_POLICY.sends}</Text>
        <Text style={styles.body}>{FEE_POLICY.swaps}</Text>
        <Text style={styles.body}>{FEE_POLICY.testnet}</Text>
      </View>

      <Text style={styles.heading}>Burner rules</Text>
      <View style={styles.card}>
        {BURNER_RULES.map(rule => (
          <Text key={rule} style={styles.body}>
            • {rule}
          </Text>
        ))}
      </View>
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  root: { backgroundColor: t.background, flex: 1 },
  content: { padding: 20, paddingBottom: 48 },
  hero: { color: t.gold, fontSize: 34, fontWeight: '900', letterSpacing: 1 },
  sub: { color: t.muted, fontSize: 15, marginBottom: 8, marginTop: 6 },
  heading: { color: t.emerald, fontSize: 20, fontWeight: '800', marginBottom: 10, marginTop: 24 },
  card: {
    backgroundColor: t.surface,
    borderColor: t.turquoise,
    borderRadius: 16,
    borderWidth: 1,
    marginBottom: 12,
    padding: 16,
  },
  cardTitle: { color: t.text, fontSize: 16, fontWeight: '700', marginBottom: 6 },
  body: { color: t.text, fontSize: 14, lineHeight: 20, marginBottom: 4 },
  muted: { color: t.muted, fontSize: 12, marginTop: 4 },
  caution: { color: t.magenta, fontSize: 14, fontWeight: '700', marginBottom: 4 },
  link: { color: t.turquoise, fontSize: 14, marginTop: 4, textDecorationLine: 'underline' },
});
