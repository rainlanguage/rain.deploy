// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {IResourceKind, Resource} from "../../../src/interface/IResourceKind.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../../src/concrete/kind/OwnerResourceKind.sol";
import {TimelockDeclaration, TimelockResourceKind} from "../../../src/concrete/kind/TimelockResourceKind.sol";
import {DeclaredStateBundleScript} from "../../../src/abstract/DeclaredStateBundleScript.sol";
import {DeclaredStateConvergesTest} from "../../../src/abstract/DeclaredStateConvergesTest.sol";
import {DeclaredState, LibDeclaredState} from "../../../src/lib/LibDeclaredState.sol";
import {LibMigrationRegistryDeploy} from "../../../src/generated/LibMigrationRegistryDeploy.sol";
import {LibPreStateCheckerDeploy} from "../../../src/generated/LibPreStateCheckerDeploy.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {ExampleTimelockBundleScript} from "../../concrete/ExampleTimelockBundleScript.sol";
import {MockOwnable} from "../../concrete/MockOwnable.sol";
import {LibForkSafe} from "../../lib/LibForkSafe.sol";

struct ConvergesFixture {
    Safe safe;
    OwnerResourceKind ownerKind;
    TimelockResourceKind timelockKind;
    TimelockController timelock;
    MockOwnable owned;
}

/// A Safe-owned vault moved to a new owner directly, and a Safe-proposed
/// timelock granting a new proposer through its batch, on Base and Arbitrum.
contract DeclaredStateConvergesTimelockAndOwnerTest is DeclaredStateConvergesTest {
    uint256 internal constant BASE_CHAIN_ID = 8453;
    uint256 internal constant ARBITRUM_CHAIN_ID = 42161;
    uint256 internal constant BASE_FORK_BLOCK = 73180000;
    uint256 internal constant ARBITRUM_FORK_BLOCK = 535200000;
    uint256 internal constant DELAY = 2 days;
    bytes32 internal constant SALT = keccak256("declared-state-converges");

    error NoForkBlock(uint256 chainId);

    ConvergesFixture internal sFixture;
    address internal sNext;
    address internal sNewProposer;
    string internal sPathName = "converges";
    uint256 internal sUnownedOn;
    bool internal sScriptOmitsVault;

    function setUp() public override {
        super.setUp();
        sNext = makeAddr("next");
        sNewProposer = makeAddr("newProposer");
        vm.createSelectFork(LibRainDeploy.BASE, BASE_FORK_BLOCK);
        sFixture = deployFixture();
    }

    function one(address account) internal pure returns (address[] memory) {
        address[] memory list = new address[](1);
        list[0] = account;
        return list;
    }

    function deployFixture() internal returns (ConvergesFixture memory) {
        if (LibPreStateCheckerDeploy.PRE_STATE_CHECKER_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/PreStateChecker.sol/PreStateChecker.json"));
        }
        if (LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS.code.length == 0) {
            LibRainDeploy.etchAndDeployZoltu(vm, vm.getCode("out/MigrationRegistry.sol/MigrationRegistry.json"));
        }
        address[] memory owners = new address[](2);
        owners[0] = makeAddr("owner0");
        owners[1] = makeAddr("owner1");
        Safe safe = LibForkSafe.deploy(owners, 2);
        return ConvergesFixture({
            safe: safe,
            ownerKind: new OwnerResourceKind{salt: SALT}(),
            timelockKind: new TimelockResourceKind{salt: SALT}(),
            timelock: new TimelockController{salt: SALT}(DELAY, one(address(safe)), one(address(0)), address(0)),
            owned: new MockOwnable{salt: SALT}(address(safe))
        });
    }

    function governance() internal view returns (Resource memory) {
        address[] memory proposers = new address[](2);
        proposers[0] = address(sFixture.safe);
        proposers[1] = sNewProposer;
        return Resource({
            kind: IResourceKind(address(sFixture.timelockKind)),
            label: "governance",
            data: abi.encode(
                TimelockDeclaration({
                    timelock: address(sFixture.timelock),
                    minDelay: DELAY,
                    proposers: proposers,
                    executors: one(address(0)),
                    cancellers: one(address(sFixture.safe))
                })
            )
        });
    }

    function vault() internal view returns (Resource memory) {
        return Resource({
            kind: IResourceKind(address(sFixture.ownerKind)),
            label: "vault",
            data: abi.encode(OwnerDeclaration({target: address(sFixture.owned), owner: sNext}))
        });
    }

    function resources(bool withVault) internal view returns (Resource[] memory) {
        Resource[] memory list = new Resource[](withVault ? 2 : 1);
        list[0] = governance();
        if (withVault) list[1] = vault();
        return list;
    }

    function stateOn(uint256 chainId) internal view returns (DeclaredState memory) {
        return DeclaredState({chainId: chainId, rootSafe: address(sFixture.safe), resources: resources(true)});
    }

    function declaredStates() internal view override returns (DeclaredState[] memory) {
        DeclaredState[] memory states = new DeclaredState[](2);
        states[0] = stateOn(BASE_CHAIN_ID);
        states[1] = stateOn(ARBITRUM_CHAIN_ID);
        return states;
    }

    function fork(uint256 chainId) internal override {
        if (chainId == BASE_CHAIN_ID) {
            vm.createSelectFork(LibRainDeploy.BASE, BASE_FORK_BLOCK);
        } else if (chainId == ARBITRUM_CHAIN_ID) {
            vm.createSelectFork(LibRainDeploy.ARBITRUM_ONE, ARBITRUM_FORK_BLOCK);
        } else {
            revert NoForkBlock(chainId);
        }
        assertEq(keccak256(abi.encode(deployFixture())), keccak256(abi.encode(sFixture)));
        if (block.chainid == sUnownedOn) {
            vm.prank(address(sFixture.safe));
            sFixture.owned.transferOwnership(makeAddr("stranger"));
        }
        assertGt(LibDeclaredState.plan(vm, stateOn(block.chainid)).calls.length, 0);
    }

    function bundleScript() internal override returns (DeclaredStateBundleScript) {
        ExampleTimelockBundleScript script = new ExampleTimelockBundleScript(sFixture.safe);
        vm.createDir(script.BUNDLE_DIR(), true);
        script.setPathName(sPathName);
        script.setResources(resources(!sScriptOmitsVault));
        return script;
    }

    function testAResourceTheRootSafeCannotMoveOnALaterChainFails() external {
        sPathName = "unowned";
        sUnownedOn = ARBITRUM_CHAIN_ID;
        try this.testEveryDeclaredChainConverges() {
            revert("converged");
        } catch (bytes memory err) {
            bytes memory selector = new bytes(4);
            bytes memory args = new bytes(err.length - 4);
            for (uint256 i = 0; i < err.length; i++) {
                if (i < 4) selector[i] = err[i];
                else args[i - 4] = err[i];
            }
            assertEq(selector, abi.encodePacked(DeclaredStateBundleScript.TimelockExecuteFailed.selector));
            (, bytes memory reason) = abi.decode(args, (bytes32, bytes));
            assertEq(
                reason, abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(sFixture.timelock))
            );
        }
    }

    function testADeclaredResourceTheRunLeavesFailsTheReplan() external {
        sPathName = "omits-vault";
        sScriptOmitsVault = true;
        vm.expectRevert(bytes("base: 1 != 0"));
        this.testEveryDeclaredChainConverges();
    }
}
