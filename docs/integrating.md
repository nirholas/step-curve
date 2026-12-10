# Integrating StepCurve

## From Solidity

The hook is constructed with the chain's `PoolManager` and the ladder (`new StepCurveHook{salt: salt}(poolManager, startPriceX96, stepX96, minPriceX96, stepSize, swapFeeBps, shareName, shareSymbol)`), at an address carrying the `0x2a88` bits. See the README for the units.

```solidity
import {StepCurveHook} from "step-curve/src/hooks/StepCurveHook.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";

PoolKey memory key = PoolKey({
    currency0: currencyA,          // must sort below currency1
    currency1: currencyB,
    fee: 3000,
    tickSpacing: 60,
    hooks: IHooks(address(hook))
});

poolManager.initialize(key, startingSqrtPriceX96);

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

## From TypeScript

`@hookforge/sdk` is not published to npm. Build it from a clone of [HookForge](https://github.com/nirholas/hookforge) (`npm run build -w @hookforge/registry -w @hookforge/sdk`).

```ts
import {getHook, hookAddress, poolKeyFor, poolId} from "@hookforge/sdk";

const hook = getHook("step-curve");
const address = hookAddress("step-curve", 8453);              // Base
const key = poolKeyFor({
  hook: address,
  currencyA: USDC,
  currencyB: WETH,
  tickSpacing: 60,
});
console.log(poolId(key));
```

## Identifying the hook from an address

Any caller holding only a hook address can find out what it is, without a registry:

```solidity
IHookMetadata(hookAddress).hookName();   // "StepCurve"
IHookMetadata(hookAddress).specURI();    // points at hook.json
```

The permission bits are in the address itself, so a caller can also decode what the hook participates in with no call at all:

```ts
import {permissionsOf} from "@hookforge/sdk";
permissionsOf(address);
```

## Things that will bite you

- **A deposit moves the quote.** The price follows the hook's currency0 reserve, so adding or removing liquidity shifts the ladder, and a deposit, buy and withdrawal in one transaction takes value from the providers already in the pool. Do not point a pool at this hook if arbitrary depositors can add liquidity.
- **Liquidity only goes through the hook.** Adding or removing it through the `PoolManager` reverts with `LiquidityOnlyViaHook`. One hook serves exactly one pool.
- **A swap over 256 bands reverts** with `SwapTooLarge` rather than filling partially.
- **Deterministic addresses are not deployments.** An address published before a deploy is where the hook *will* be. There is no code at it until the deploy runs.

More at https://step-curve.pages.dev.
