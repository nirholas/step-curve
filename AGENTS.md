# AGENTS.md

Operating notes for AI coding agents (Claude Code, Codex, Cursor, Copilot and others) working in this repository. Everything here is derived from the files actually in the tree, so trust it over guesses, and update it when the facts change.

## What this repository is

StepCurve is a Uniswap v4 custom-curve hook that replaces the pool's swap maths with a ladder of fixed-price bands of currency0 inventory: the quote is constant inside a band, falls by a fixed step when a band is crossed, and each band fills at its own price with no slippage.

- Homepage: https://step-curve.pages.dev
- Source: https://github.com/nirholas/step-curve
- Primary language: Solidity
- License: Apache License 2.0 (see the LICENSE file)

## Repository layout

- `src/hooks/StepCurveHook.sol`: the hook (callbacks `beforeInitialize`, `beforeAddLiquidity`, `beforeRemoveLiquidity`, `beforeSwap`, `beforeSwapReturnsDelta`; mask `0x2a88`). Constructor takes the `PoolManager` and the ladder.
- `src/base/ForgeCurveHook.sol`: OpenZeppelin `BaseCustomCurve` plus the ERC-20 liquidity share and metadata. `src/base/ForgeMetadata.sol`: on-chain `IHookMetadata`.
- `src/libraries/Chains.sol`, `src/interfaces/IHookMetadata.sol`: PoolManager address book and the metadata interface. `src/demo/`: faucet tokens and a router for the local demo.
- `test/StepCurveHook.t.sol` (hook tests, including a fuzz test), `test/StepCurveHook.invariant.t.sol` (stateful invariants: reserves match an independent ledger, claims are fully backed, shares are fully accounted for, joining or leaving never dilutes, round trips never pay, every holder can exit) and `test/DeployScript.t.sol` (the deploy script's environment parsing).
- `script/Deploy.s.sol`: mines a CREATE2 salt and deploys, reading the ladder from the environment (`.env.example`). `script/DeployLocal.s.sol`: local anvil demo.
- `hook.json`: generated manifest that `specURI()` points at. `web/`: the static site (`node web/build.mjs`, output in the gitignored `web/dist`). `docs/`: deploying and integrating notes.
- `lib/`: git submodules (forge-std, v4-core, v4-periphery, uniswap-hooks, openzeppelin-contracts, prb-math, solmate).

## Setup

```bash
git clone --recurse-submodules https://github.com/nirholas/step-curve
cd step-curve
```

## Commands

| Task | Command |
|---|---|
| build | `forge build` |
| test | `forge test` |
| build the site | `node web/build.mjs` |

There is no npm install step: `package.json` only holds metadata and script aliases.

## Rules for this repo

- The hook has no owner and no admin function. Do not add one.
- The hook holds funds (reserves as ERC-6909 claims). Any change to the quote or to share accounting needs a test against a real `PoolManager`.
- The quote is a function of the currency0 reserve, so a deposit moves it. `test_knownLimitation_aDepositBuyWithdrawRoundTripTakesValueFromExistingProviders` pins that; if you change the design, flip the test.
- Compute the address mask from the permissions (`0x2a88`) and keep `script/Deploy.s.sol` `FLAGS` equal to it.
- `hook.json` is generated from the contract NatSpec. Keep the two in step, and never claim a deployment: `deployments` is empty.

## Conventions

- `.env` files are gitignored; never commit credentials, and read configuration from environment variables.
- Commit messages follow Conventional Commits (`type(scope): summary`), matching the existing history.
- Read the surrounding code before adding to it, and match its naming, file organisation and error-handling style.
- Keep `README.md` accurate: if a change alters behaviour, commands or configuration, update the docs in the same commit.
- Do not leave TODO comments, stub functions, placeholder data or commented-out code behind. Finish what you start or leave it out.
- Small, focused commits with a subject line that describes the change, not the act of committing.

## Where to raise things

- Bugs and feature requests: https://github.com/nirholas/step-curve/issues
- Questions and ideas: https://github.com/nirholas/step-curve/discussions
- Security issues: report privately at https://github.com/nirholas/step-curve/security/advisories/new, never in a public issue.
