// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.26;

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";

import {StepCurveHook} from "src/hooks/StepCurveHook.sol";
import {DeployStepCurve} from "script/Deploy.s.sol";
import {ForgeTest} from "./utils/ForgeTest.sol";

/// @notice The deploy script takes the pool's ladder and share token from the environment, because all of it is a
/// constructor argument that cannot change after deployment. The script used to declare those as unset state
/// variables, so it mined and deployed with zeros and the hook's constructor rejected every run. These tests pin how
/// the terms are read and that the terms read are ones the hook's constructor accepts.
/// @dev Process environment variables are shared by every test Foundry runs in parallel, so exactly one test touches
/// the environment.
contract DeployScriptTest is ForgeTest {
    uint160 internal constant FLAGS = uint160(
        Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
            | Hooks.BEFORE_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG
    );

    DeployStepCurve internal script;

    function setUp() public {
        setUpForge();
        script = new DeployStepCurve();
    }

    function test_readsTheLadderAndShareTokenFromTheEnvironmentAndTheHookAcceptsThem() public {
        vm.setEnv("START_PRICE_X96", "158456325028528675187087900672");
        vm.setEnv("STEP_X96", "792281625142643375935439503");
        vm.setEnv("MIN_PRICE_X96", "39614081257132168796771975168");
        vm.setEnv("STEP_SIZE", "1000000000000000000");
        vm.setEnv("SWAP_FEE_BPS", "30");
        vm.setEnv("SHARE_NAME", "Step Curve LP");
        vm.setEnv("SHARE_SYMBOL", "STEP-LP");

        DeployStepCurve.Terms memory t = script.termsFromEnv();
        assertEq(t.startPriceX96, uint256(2) << 96);
        assertEq(t.stepX96, uint256(1 << 96) / 100);
        assertEq(t.minPriceX96, uint256(1 << 96) / 2);
        assertEq(t.stepSize, 1e18);
        assertEq(t.swapFeeBps, 30);
        assertEq(t.shareName, string("Step Curve LP"));
        assertEq(t.shareSymbol, string("STEP-LP"));

        StepCurveHook hook = StepCurveHook(
            deployHookTo(
                "src/hooks/StepCurveHook.sol:StepCurveHook",
                FLAGS,
                abi.encode(
                    address(manager),
                    t.startPriceX96,
                    t.stepX96,
                    t.minPriceX96,
                    t.stepSize,
                    t.swapFeeBps,
                    t.shareName,
                    t.shareSymbol
                )
            )
        );
        assertEq(hook.startPriceX96(), t.startPriceX96);
        assertEq(hook.stepSize(), 1e18);
        assertEq(hook.swapFeeBps(), 30);
        assertEq(hook.symbol(), string("STEP-LP"));
    }
}
