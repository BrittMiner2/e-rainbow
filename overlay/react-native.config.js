module.exports = {
  assets: ['./src/assets/fonts'],
  dependencies: {
    'react-native-ios-context-menu': {
      platforms: { android: null },
    },
    // E Rainbow: Branch gated off; no SDK init, no attribution to Rainbow.
    'react-native-branch': {
      platforms: { android: null, ios: null },
    },
  },
  project: {
    android: {},
    ios: {},
  },
};
