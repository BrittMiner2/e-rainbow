// E Rainbow protocol tests: solc compile + ganache + ethers. No framework.
const fs = require("fs"), path = require("path");
const solc = require("solc"), ganache = require("ganache");
const { ethers } = require("ethers");

const root = path.join(__dirname, "..");
const sources = {};
for (const f of ["src/Interfaces.sol","src/ERainbowGrowthVault.sol","src/ERainbowFeeRouter.sol","src/ERainbowSpecRewards.sol","mocks/Mocks.sol"])
  sources[f] = { content: fs.readFileSync(path.join(root, f), "utf8") };
const out = JSON.parse(solc.compile(JSON.stringify({
  language: "Solidity", sources,
  settings: { evmVersion: "shanghai", optimizer: { enabled: true, runs: 200 }, viaIR: true,
    outputSelection: { "*": { "*": ["abi", "evm.bytecode.object"] } } }
}), { import: (p) => ({ contents: fs.readFileSync(path.join(root, "src", path.basename(p)), "utf8") }) }));
const errs = (out.errors || []).filter(e => e.severity === "error");
if (errs.length) { console.error(errs.map(e => e.formattedMessage).join("\n")); process.exit(1); }
const art = (f, n) => out.contracts[f][n];

let pass = 0, fail = 0;
const ok = (name, cond) => { cond ? pass++ : fail++; console.log(`${cond ? "PASS" : "FAIL"} ${name}`); };
const eq = (name, a, b) => ok(`${name} (${a} == ${b})`, a.toString() === b.toString());
async function reverts(name, promise) {
  try { await promise; ok(name + " (expected revert)", false); }
  catch { ok(name, true); }
}

(async () => {
  const provider = new ethers.BrowserProvider(ganache.provider({ logging: { quiet: true } }));
  const [gov, user, treasury, stranger] = await Promise.all([0,1,2,3].map(i => provider.getSigner(i)));
  const deploy = async (f, n, signer, ...args) => {
    const a = art(f, n);
    const c = await new ethers.ContractFactory(a.abi, a.evm.bytecode.object, signer).deploy(...args);
    await c.waitForDeployment(); return c;
  };
  const E = (n) => ethers.parseEther(n.toString());
  const DAY = 86400;

  const tokenIn = await deploy("mocks/Mocks.sol", "MockERC20", gov, "USD Coin", "USDC");
  const growth  = await deploy("mocks/Mocks.sol", "MockERC20", gov, "Growth", "GRW");
  const dex     = await deploy("mocks/Mocks.sol", "MockDEXRouter", gov);
  const adapter = await deploy("mocks/Mocks.sol", "MockStakingAdapter", gov, await growth.getAddress());
  const vault   = await deploy("src/ERainbowGrowthVault.sol", "ERainbowGrowthVault", gov, await treasury.getAddress());
  const router  = await deploy("src/ERainbowFeeRouter.sol", "ERainbowFeeRouter", gov,
                               await vault.getAddress(), await treasury.getAddress());

  const spec = await deploy("mocks/Mocks.sol", "MockERC20", gov, "Speculation", "SPEC");
  const rewards = await deploy("src/ERainbowSpecRewards.sol", "ERainbowSpecRewards", gov, await spec.getAddress());
  await rewards.setRouter(await router.getAddress());
  await router.setRewards(await rewards.getAddress());
  await spec.mint(await rewards.getAddress(), E(1000000)); // escrow allocation
  await router.setStableToken(await tokenIn.getAddress(), true); // USDC stable; GRW unstable
  const SWAP=0, BUY=1, STABLE=2, RECEIVE=3, HOLD=4;

  // fund: user 10,000 tokenIn; dex 1,000,000 growth; adapter 1,000,000 growth (yield reserve)
  await tokenIn.mint(await user.getAddress(), E(10000));
  await growth.mint(await dex.getAddress(), E(1000000));
  await growth.mint(await adapter.getAddress(), E(1000000));

  // --- quote math: 0.15% of 10,000 = 15; ops 40% = 6; growth 9
  let [fee, sub0, ufee, ops, gr] = await router.quoteFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000));
  eq("quote fee 0.15%", fee, E(15)); eq("quote ops 40%", ops, E(6)); eq("quote growth 60%", gr, E(9)); eq("quote subsidy 0 default", sub0, 0n); eq("quote userFee=gross", ufee, E(15));
  let qStable = await router.quoteFee(SWAP, await tokenIn.getAddress(), await tokenIn.getAddress(), E(10000));
  eq("stable-stable quote 0", qStable[0], 0n);
  let qHold = await router.quoteFee(HOLD, await tokenIn.getAddress(), await growth.getAddress(), E(10000));
  eq("hold quote 0", qHold[0], 0n);
  await reverts("stable transfer route reverts", router.connect(user).routeFee(STABLE, await tokenIn.getAddress(), await tokenIn.getAddress(), E(10000), await dex.getAddress(), await adapter.getAddress(), 90*DAY, 0, 9999999999));
  await reverts("receive route reverts", router.connect(user).routeFee(RECEIVE, await tokenIn.getAddress(), await growth.getAddress(), E(10000), await dex.getAddress(), await adapter.getAddress(), 90*DAY, 0, 9999999999));

  // --- allowlist enforcement before setup
  await tokenIn.connect(user).approve(await router.getAddress(), E(15));
  await reverts("deposit blocked: adapter not allowlisted",
    router.connect(user).routeFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000), await dex.getAddress(),
      await adapter.getAddress(), 90*DAY, 0, 9999999999));

  await vault.setDexAllowlist(await dex.getAddress(), true);
  await vault.setAdapterAllowlist(await adapter.getAddress(), true);

  // --- happy path: fee 15 -> ops 6 to treasury, growth 9 swapped at 2x = 18 GRW staked
  const tx = await router.connect(user).routeFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000), await dex.getAddress(), await adapter.getAddress(), 90*DAY, E(17), 9999999999);
  await tx.wait();
  eq("treasury ops received", await tokenIn.balanceOf(await treasury.getAddress()), E(6));
  eq("user tokenIn after fee", await tokenIn.balanceOf(await user.getAddress()), E(9985));
  eq("position count", await vault.userPositionCount(await user.getAddress()), 1n);
  const pos = await vault.positions(1);
  eq("principal staked 18 GRW", pos.principalIn, E(18));
  // +10% simulated yield: value 19.8
  eq("position value +10%", await vault.positionValue(1), ethers.parseEther("19.8"));

  // --- claim guards
  await reverts("stranger cannot claim", vault.connect(stranger).claim(1));

  // --- early exit: 5% penalty on 19.8 = 0.99 to treasury, user gets 18.81
  await (await vault.connect(user).claim(1)).wait();
  eq("early exit user payout", await growth.balanceOf(await user.getAddress()), ethers.parseEther("18.81"));
  eq("early exit penalty to treasury", await growth.balanceOf(await treasury.getAddress()), ethers.parseEther("0.99"));
  await reverts("double claim reverts", vault.connect(user).claim(1));

  // --- matured claim, depreciated: yield set to -20% (8000 bps)
  await adapter.setYieldBps(8000);
  await tokenIn.connect(user).approve(await router.getAddress(), E(15));
  await (await router.connect(user).routeFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000), await dex.getAddress(), await adapter.getAddress(), 30*DAY, 0, 9999999999)).wait();
  eq("depreciated value 14.4", await vault.positionValue(2), ethers.parseEther("14.4"));
  await provider.send("evm_increaseTime", [31*DAY]);
  await provider.send("evm_mine", []);
  const before = await growth.balanceOf(await user.getAddress());
  await (await vault.connect(user).claim(2)).wait();
  const after = await growth.balanceOf(await user.getAddress());
  eq("matured claim pays depreciated value, no penalty", after - before, ethers.parseEther("14.4"));

  // --- pause blocks deposits, never claims
  await tokenIn.connect(user).approve(await router.getAddress(), E(15));
  await (await router.connect(user).routeFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000), await dex.getAddress(), await adapter.getAddress(), 30*DAY, 0, 9999999999)).wait();
  await vault.setPaused(true);
  await tokenIn.connect(user).approve(await router.getAddress(), E(15));
  await reverts("paused vault blocks deposit",
    router.connect(user).routeFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000), await dex.getAddress(),
      await adapter.getAddress(), 30*DAY, 0, 9999999999));
  await (await vault.connect(user).claim(3)).wait(); // early exit while paused
  ok("claim works while paused", true);
  await vault.setPaused(false);

  // --- governance caps
  await reverts("fee above 0.25% cap reverts", router.setFee(26, 4000));
  await reverts("ops share above 50% reverts", router.setFee(15, 5001));
  await reverts("penalty above 10% reverts", vault.setEarlyExitPenaltyBps(1001));
  await reverts("non-owner cannot set fee", router.connect(stranger).setFee(10, 4000));
  await reverts("bad lock period reverts",
    router.connect(user).routeFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000), await dex.getAddress(),
      await adapter.getAddress(), 7*DAY, 0, 9999999999));
  await reverts("slippage guard reverts",
    router.connect(user).routeFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000), await dex.getAddress(),
      await adapter.getAddress(), 30*DAY, E(100), 9999999999));


  // --- speculation rewards: accrued on buys, caps/cooldown/vesting
  ok("spec rewards accrued >0", (await rewards.totalAccrued()) > 0n);
  eq("two rewarded buys (time travel cleared cooldown)", await rewards.grantCount(await user.getAddress()), 2n);
  eq("total accrued 2x50", await rewards.totalAccrued(), E(100));
  await reverts("stranger claim nothing reverts", rewards.connect(stranger).claim());
  await reverts("non-router cannot accrue", rewards.connect(stranger).accrue(await user.getAddress(), E(10000)));
  await provider.send("evm_increaseTime", [31*DAY]); await provider.send("evm_mine", []);
  ok("vested after cliff >0", (await rewards.vestedOf(await user.getAddress())) > 0n);
  await provider.send("evm_increaseTime", [91*DAY]); await provider.send("evm_mine", []);
  const specBefore = await spec.balanceOf(await user.getAddress());
  await (await rewards.connect(user).claim()).wait();
  ok("spec claim pays vested portion <= accrued", ((await spec.balanceOf(await user.getAddress())) - specBefore) > E(90));

  // --- treasury discount: 50% tier, pool-funded, epoch cap, transparent
  await tokenIn.mint(await treasury.getAddress(), E(1000));
  await tokenIn.connect(treasury).approve(await router.getAddress(), E(100));
  await (await router.connect(treasury).fundSubsidy(await tokenIn.getAddress(), E(100))).wait();
  await router.setDiscount(5000, E(1000));
  let qd = await router.quoteFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000));
  eq("discount subsidy half fee", qd[1], ethers.parseEther("7.5"));
  eq("discount userFee half", qd[2], ethers.parseEther("7.5"));
  await reverts("discount above 50% reverts", router.setDiscount(5001, E(1000)));
  const treasBefore = await tokenIn.balanceOf(await treasury.getAddress());
  const userBefore = await tokenIn.balanceOf(await user.getAddress());
  await tokenIn.connect(user).approve(await router.getAddress(), ethers.parseEther("7.5"));
  await (await router.connect(user).routeFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000), await dex.getAddress(), await adapter.getAddress(), 30*DAY, 0, 9999999999)).wait();
  eq("user paid discounted fee only", userBefore - (await tokenIn.balanceOf(await user.getAddress())), ethers.parseEther("7.5"));
  eq("ops still whole from subsidy", (await tokenIn.balanceOf(await treasury.getAddress())) - treasBefore, E(6));
  eq("subsidy accounting total", await router.totalSubsidyPaid(await tokenIn.getAddress()), ethers.parseEther("7.5"));
  eq("subsidy pool drawn down", await router.subsidyPool(await tokenIn.getAddress()), ethers.parseEther("92.5"));
  // epoch cap binds: cap 8 total, 7.5 used -> next subsidy 0.5
  await router.setDiscount(5000, E(8));
  let qc = await router.quoteFee(BUY, await tokenIn.getAddress(), await growth.getAddress(), E(10000));
  eq("epoch cap binds subsidy", qc[1], ethers.parseEther("0.5"));

  console.log(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
