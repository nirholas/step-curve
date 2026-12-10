# StepCurve

StepCurve is a Uniswap v4 custom-curve hook that replaces the pool's swap maths with a ladder of fixed-price bands of currency0 inventory: the quote is constant inside a band, falls by a fixed step when a band is crossed, and each band fills at its own price with no slippage.

**Unaudited.** No third party has reviewed this code. This repository publishes no deployed address: `hook.json` lists none, so you mine a salt and deploy your own copy. One known design flaw is described under "Where it does not help": read it before putting money behind a pool.

- **Site:** https://step-curve.pages.dev
- **Catalogue:** https://hookforge.pages.dev
- **Contract:** [`src/hooks/StepCurveHook.sol`](src/hooks/StepCurveHook.sol)
- **Licence:** Apache-2.0

## What it does

| | |
| --- | --- |
| Callbacks | `beforeInitialize`, `beforeAddLiquidity`, `beforeRemoveLiquidity`, `beforeSwap`, `beforeSwapReturnsDelta` (5 of 14) |
| Address mask | `0x2a88` (`BEFORE_INITIALIZE` 1<<13, `BEFORE_ADD_LIQUIDITY` 1<<11, `BEFORE_REMOVE_LIQUIDITY` 1<<9, `BEFORE_SWAP` 1<<7, `BEFORE_SWAP_RETURNS_DELTA` 1<<3) |
| Swap maths | Replaced. The hook quotes and settles every swap itself; the pool's own curve is not used. |
| Fee | A fixed `swapFeeBps`, set at deployment, taken from the currency the trader did not specify and left in the reserves for the providers. |
| Funds | Held. Both reserves sit at the `PoolManager` as ERC-6909 claims owned by the hook, and providers redeem them with ERC-20 shares. |
| Pools served | Exactly one per deployed hook. |
| Liquidity | Fungible ERC-20 shares through the hook's `addLiquidity` and `removeLiquidity`. The first deposit mints the geometric mean of what it supplied and locks 1,000 shares in the hook for good. Every later deposit is priced against the existing supply, pays its pro-rata slice of each reserve rounded up, and takes nothing of a side a swap has emptied. |
| Admin | None. No owner, no pause, no upgrade path. The ladder is fixed at construction. |

## What it does not do

- It does not make an outside price move smaller than one step untradeable. It fills the rest of the band at the band's price.
- It does not keep the quote independent of deposits and withdrawals: the quote follows the currency0 reserve.
- It does not serve more than one pool, and does not accept liquidity added through the `PoolManager` (`LiquidityOnlyViaHook`).
- It does not use ticks, ranges or an oracle, and it does not move the ladder after deployment.
- It does not fill part of a swap that is too big: more than 256 bands reverts.
- It does not hold you harmless past the ladder: below the last step it keeps buying at the floor price.

## How it works

A constant-product pool changes its quote on every swap, by whatever amount the swap moved the reserves. This pool quotes on a ladder instead. The quote is constant across a band of currency0 inventory `stepSize` wide and falls by `stepX96` when the band is crossed:

```
price(reserve0) = max(minPriceX96, startPriceX96 - (reserve0 / stepSize) * stepX96)
```

`reserve0` is the hook's own reserve of currency0, so the price depends on how much currency0 the pool holds, not on a stored position. Within a band the pool is a constant-sum market maker at a fixed price: it fills at exactly the quote with no slippage. A swap that crosses bands walks them, filling each at its own price. A small trade sees a firm quote and no slippage, and a large trade sees the depth the ladder was configured with.

What the ladder gives providers is a fixed size and price for each fill. It does not make small price moves untradeable. An outside price less than one step away from the quote can still be traded against, for up to the rest of the band, and the providers lose the difference between the band's price and the outside price on that inventory. A smaller `stepX96` shrinks that difference per band.

The pool is a custom curve (OpenZeppelin's `BaseCustomCurve`). It holds both reserves as ERC-6909 claims at the `PoolManager`, and liquidity providers hold fungible ERC-20 shares that they get from and redeem with the hook itself: there are no ticks and no ranges, because the ladder is the range.

## Prior art

Constant-sum hooks (Uniswap's own constant-sum example, the StableSwap and Orbital submissions) replace the curve with a different continuous one. Bancor's Carbon quotes discrete asymmetric ladders, off v4. Discrete tick pricing is universal outside crypto. A v4 custom curve that is constant-sum inside a band and steps between bands, so each band fills at one price and the depth is exactly what was configured, is the contribution here.

## Where it does not help

- **A deposit moves the quote.** The price is a function of the hook's currency0 reserve, so adding or removing liquidity shifts the ladder even when it is done in the pool's own ratio, and the first deposit decides where on the ladder the pool opens. Anyone can add liquidity, so a depositor can add, trade against the shifted quote and withdraw in one transaction and leave with value taken from the providers already in the pool. A test (`test_knownLimitation_aDepositBuyWithdrawRoundTripTakesValueFromExistingProviders`) pins this: on the test pool, which holds 50 currency0 and 100 currency1, a deposit of the same size, a buy of 49 currency0 and a full withdrawal leaves the depositor about 6 currency1 ahead after the 0.30% fee. Do not deploy this hook where arbitrary depositors can add liquidity until the ladder is tracked from swaps instead of from the reserve.
- **Small outside moves are still tradeable.** The ladder fixes the size and price of each fill, not whether it happens (see "How it works").
- **The ladder bounds the price, not the loss.** Past the last step the pool keeps filling at `minPriceX96` until it runs out of currency1, and at the top it sells its currency0 at `startPriceX96` until none is left. The ladder is fixed at deployment.
- **Gas grows with the bands crossed.** A swap over `MAX_STEPS` (256) bands reverts with `SwapTooLarge` instead of filling partially; a swap of exactly 256 fills. Size `stepSize` against the trades the pool expects.
- **One pool per hook.** The hook binds to the first pool that initializes with it, and liquidity can only be added or removed through the hook.

## Using it

The constructor takes the chain's Uniswap v4 `PoolManager` and the whole ladder, none of which can change afterwards. The address must carry the `0x2a88` permission bits, so it is deployed with a mined CREATE2 salt (`script/Deploy.s.sol` mines it, resolves the `PoolManager` from the chain id and reads the ladder from the environment, see `.env.example`).

```solidity
StepCurveHook hook = new StepCurveHook{salt: salt}(
    poolManager,
    uint256(2) << 96,        // startPriceX96: 2 currency1 per currency0 at the top of the ladder
    uint256(1 << 96) / 100,  // stepX96: the price falls 0.01 per band
    uint256(1 << 96) / 2,    // minPriceX96: the ladder bottoms out at 0.5
    1e18,                    // stepSize: one band per 1 currency0
    30,                      // swapFeeBps: 0.30%
    "Step Curve LP",
    "STEP-LP"
);

poolManager.initialize(key, startingSqrtPriceX96); // key.hooks = IHooks(address(hook))

// Liquidity goes through the hook, not through a router. Approve both tokens to the hook first.
hook.addLiquidity(
    BaseCustomAccounting.AddLiquidityParams({
        amount0Desired: 50e18,
        amount1Desired: 100e18,
        amount0Min: 0,
        amount1Min: 0,
        deadline: block.timestamp + 1 hours,
        tickLower: 0,
        tickUpper: 0,
        userInputSalt: bytes32(0)
    })
);
```

The hook quotes from its own reserves, so the price passed to `initialize` does not change what it quotes. With the terms above and a first deposit of 50 currency0 and 100 currency1, the pool holds 50 bands of currency0 and opens at 1.50 currency1 per currency0 (2 minus 50 times 0.01).

`removeLiquidity` takes `BaseCustomAccounting.RemoveLiquidityParams` with a `liquidity` amount of shares, and returns a pro rata slice of both reserves. Read-only helpers: `priceAt(reserve0)`, `currentPriceX96()`, `quote(zeroForOne, exactInput, amount)` (net of fee), `quoteGross`, `quoteFee`, `reserves()` and `reserve(currency)`.

### Parameters

| Constructor argument | Type | Units and limits |
| --- | --- | --- |
| `poolManager` | `IPoolManager` | The chain's Uniswap v4 `PoolManager`. |
| `_startPriceX96` | `uint256` | Q96 price of one raw unit of currency0 in raw units of currency1, at the top of the ladder. Non-zero. |
| `_stepX96` | `uint256` | Q96 amount the price falls per band. |
| `_minPriceX96` | `uint256` | Q96 floor the price never goes below. Non-zero and not above the start price. |
| `_stepSize` | `uint256` | Width of one band in raw units of currency0. Non-zero. |
| `_swapFeeBps` | `uint256` | Swap fee in basis points, below 10000. |
| `shareName`, `shareSymbol` | `string` | Name and symbol of the ERC-20 liquidity share. |

The constructor reverts with `InvalidLadder` for a zero `_stepSize`, start or minimum price, a minimum above the start, or a fee of 10000 or more.

## What it reverts with

| Error | Meaning |
| --- | --- |
| `AlreadyInitialized()` | Hook was already initialized. |
| `AmountTooSmall()` | A deposit was too small to mint any shares, or a withdrawal too small to return anything. |
| `ERC20InsufficientAllowance(address,uint256,uint256)` | Indicates a failure with the `spender`’s `allowance`. Used in transfers. |
| `ERC20InsufficientBalance(address,uint256,uint256)` | Indicates an error related to the current `balance` of a `sender`. Used in transfers. |
| `ERC20InvalidApprover(address)` | Indicates a failure with the `approver` of a token to be approved. Used in approvals. |
| `ERC20InvalidReceiver(address)` | Indicates a failure with the token `receiver`. Used in transfers. |
| `ERC20InvalidSender(address)` | Indicates a failure with the token `sender`. Used in transfers. |
| `ERC20InvalidSpender(address)` | Indicates a failure with the `spender` to be approved. Used in approvals. |
| `ExpiredPastDeadline()` | A liquidity modification order was attempted to be executed after the deadline. |
| `InsufficientInitialLiquidity()` | The first deposit must exceed the permanently locked minimum. |
| `InsufficientReserves()` | The ladder cannot fill this swap: the pool has run out of the currency being bought. |
| `InvalidLadder()` | A constructor argument was zero or inconsistent. |
| `InvalidNativePayer(address)` | The native currency was settled on behalf of a `payer` other than the contract paying it. |
| `InvalidNativeValue()` | Native currency was not sent with the correct amount. |
| `LiquidityOnlyViaHook()` | Liquidity was attempted to be added or removed via the `PoolManager` instead of the hook. |
| `PoolNotInitialized()` | Pool was not initialized. |
| `SafeERC20FailedOperation(address)` | An operation with an ERC-20 token failed. |
| `SwapTooLarge()` | The swap would cross more than `MAX_STEPS` bands. Split it, or the pool needs a wider `stepSize`. |
| `TooMuchSlippage()` | Principal delta of liquidity modification resulted in too much slippage. |

## The callbacks it claims

Uniswap v4 reads a hook's permissions from the low fourteen bits of its own address, which is why deploying one means mining a CREATE2 salt. This hook claims 5 of the fourteen:

- `beforeInitialize`
- `beforeAddLiquidity`
- `beforeRemoveLiquidity`
- `beforeSwap`
- `beforeSwapReturnsDelta`

Mask: `0x2a88`, so every deployment of this hook has an address ending in those bits.

## It says what it is, on-chain

Every hook in this family implements `IHookMetadata`: four view functions that let an indexer, a wallet, a router or an agent identify a hook from its address alone, with no registry in the loop.

```bash
cast call $HOOK "hookName()(string)"    # StepCurve
cast call $HOOK "hookVersion()(string)" # 1.0.0
cast call $HOOK "specURI()(string)"     # the machine-readable manifest
cast call $HOOK "hookTags()(string[])"  # curve, custom-curve, discrete-pricing, mev, oracle-free
```

The manifest this repository ships as [`hook.json`](hook.json) is what `specURI()` points at.

## Build and test

```bash
git clone --recurse-submodules https://github.com/nirholas/step-curve
cd step-curve
forge build
forge test
```

Solidity 0.8.26, EVM version `cancun` (Uniswap v4 requires transient storage). The tests were run with Foundry 1.10.1.

## Deploy

```bash
# Dry run: mines the salt and prints the address without sending anything.
forge script script/Deploy.s.sol --rpc-url $RPC_URL

# For real.
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify
```

Needs `PRIVATE_KEY`, the ladder (`START_PRICE_X96`, `STEP_X96`, `MIN_PRICE_X96`, `STEP_SIZE`, `SWAP_FEE_BPS`) and the share token (`SHARE_NAME`, `SHARE_SYMBOL`) in the environment, and a funded deployer on the target chain. `.env.example` lists example values. See [`docs/deploying.md`](docs/deploying.md).

## Status

**Unaudited.** The hook builds on OpenZeppelin's `BaseCustomCurve` from the `uniswap-hooks` library and is tested against a real `PoolManager`. No third party has reviewed it. It has a known design flaw (a deposit moves the quote, see "Where it does not help"), so do not put money behind a pool that arbitrary depositors can add to.

Not affiliated with Uniswap Labs.

## FAQ

### What is the StepCurve hook?

A Uniswap v4 custom-curve hook (`StepCurveHook`) that quotes every swap from a ladder: the price is constant across a band of `stepSize` currency0 and falls by `stepX96` per band, between `startPriceX96` and `minPriceX96`. It holds the reserves itself and serves exactly one pool.

### How is it different from a constant-product or constant-sum pool?

A constant-product pool changes its price continuously with the reserves. This pool is constant-sum inside each band (a fixed price, no slippage) and steps to a lower price between bands. See "Prior art" above.

### Does it stop arbitrage?

No. It changes the shape of it. An outside price less than one step from the quote is still tradeable, for up to the rest of the band, at the band's price, and the providers bear the difference. The ladder fixes the size and price of each fill, not whether it happens. A smaller `stepX96` makes each band's mispricing smaller.

### What price units does it use?

Q96 fixed-point, raw units of currency1 per raw unit of currency0. `startPriceX96 = 2 << 96` means one raw unit of currency0 is worth two raw units of currency1 at the top of the ladder. If the tokens have different decimals, scale accordingly.

### How do providers deposit and withdraw?

Through the hook, not the `PoolManager`: approve both tokens to the hook, call `addLiquidity` with the amounts, and call `removeLiquidity` with a number of shares to get a pro rata slice of both reserves back. Adding liquidity through the `PoolManager` reverts with `LiquidityOnlyViaHook`. The shares are ordinary ERC-20 tokens. The first deposit must be large enough to mint more than the 1,000 shares that are locked in the hook permanently.

### Does a deposit change the price?

Yes. The quote is a function of the hook's currency0 reserve, so any deposit or withdrawal shifts the ladder, even in the pool's own ratio. A depositor can add liquidity, buy at the lowered ladder and withdraw in one transaction and take value from the providers already in the pool. The test suite pins this as a known limitation, and the first deposit also decides where on the ladder the pool opens.

### What happens when the price runs past the ladder?

The ladder bounds the price, not the loss. Below the last step the pool keeps buying currency0 at `minPriceX96` until its currency1 is gone; at the top it sells currency0 at `startPriceX96` until none is left, and a swap it cannot fill reverts with `InsufficientReserves`.

### What fee does it charge?

`swapFeeBps`, fixed at deployment. It is taken from the currency the trader did not specify and left in the reserves, so it accrues to providers as shares that are worth more. `quoteFee` returns it for a given swap. The tests initialize the pool with a key fee of 0.

### Which permission bits does it need?

`beforeInitialize`, `beforeAddLiquidity`, `beforeRemoveLiquidity`, `beforeSwap` and `beforeSwapReturnsDelta`: mask `0x2a88`. The `PoolManager` rejects a pool whose hook address does not carry exactly those bits, which is why deployment mines a CREATE2 salt.

### Is it audited or deployed?

It is unaudited, and this repository lists no live deployment. Run `forge test` for the 22 tests (one is a 512-run fuzz test), then deploy with `script/Deploy.s.sol`, which takes the ladder from `START_PRICE_X96`, `STEP_X96`, `MIN_PRICE_X96`, `STEP_SIZE`, `SWAP_FEE_BPS`, `SHARE_NAME` and `SHARE_SYMBOL` in the environment.

<!-- three.ws:growth -->
## More from the same author

- [All repositories by nirholas](https://github.com/nirholas/nirholas#readme): the full catalog, grouped by topic
- [three.ws](https://three.ws): the platform for 3D AI agents with Solana wallets, a skill marketplace and x402 payments
- Questions or ideas: [open an issue](https://github.com/nirholas/step-curve/issues) or [start a discussion](https://github.com/nirholas/step-curve/discussions)

<!-- /three.ws:growth -->

<!-- nirholas:watermark -->

---

<p align="center">
  Built by <a href="https://github.com/nirholas"><b>nirholas</b></a> · <a href="https://x.com/nichxbt">@nichxbt</a> · <a href="https://github.com/nirholas">github.com/nirholas</a>
</p>

<!-- /nirholas:watermark -->
