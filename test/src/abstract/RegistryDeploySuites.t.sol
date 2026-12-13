// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../../test/lib/LibEncodableDeploySuite.sol";
import {GeneratedContract} from "../../../src/abstract/BuildScript.sol";
import {DeployDeclaration, DeploySuite, UnknownDeploymentSuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {RegistryDeploySuites} from "../../../src/abstract/RegistryDeploySuites.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeploySnapshot} from "../../../src/lib/LibRainDeploySnapshot.sol";
import {RainDeployDeclarationChecks} from "../../../src/abstract/RainDeployDeclarationChecks.sol";
import {BuildHarness} from "../../concrete/BuildHarness.sol";

/// @title RegistryDeploySuitesTest
/// @notice This repo's declaration against `script/Build.sol`'s generated contracts: what it declares deployable is
/// the frozen releases of what Build builds, never the build output itself.
contract RegistryDeploySuitesTest is RegistryDeploySuites, RainDeployDeclarationChecks {
    BuildHarness internal sBuild;

    function setUp() external {
        sBuild = new BuildHarness("");
    }

    function externalSuiteByName(string memory requested) external view returns (EncodableDeploySuite memory) {
        return LibEncodableDeploySuite.encodable(suiteByName(declaration(), requested));
    }

    /// No generated contract declares a deploy-time dependency, in what Build builds or in any release of it: a
    /// declared dependency takes the suite off every network where that address lacks the exact code.
    function testNoGeneratedContractOrReleaseDeclaresADependency() external view {
        GeneratedContract[] memory generated = sBuild.externalGeneratedContracts();
        for (uint256 i = 0; i < generated.length; i++) {
            assertEq(generated[i].dependencies.length, 0, generated[i].suite);
        }
        DeploySuite[] memory released = declaration().released;
        for (uint256 i = 0; i < released.length; i++) {
            assertEq(released[i].dependencies.get().length, 0, released[i].suite);
        }
    }

    /// Build's keys are `config-registry` then `migration-registry`, and each is refused by every deploy lookup:
    /// the build output is not deployable.
    function testGeneratedContractKeyIsNotDeployable() external {
        GeneratedContract[] memory generated = sBuild.externalGeneratedContracts();
        assertEq(generated[0].suite, "config-registry");
        assertEq(generated[1].suite, "migration-registry");
        string memory valid = suiteNames(declaration());
        for (uint256 i = 0; i < generated.length; i++) {
            vm.expectRevert(abi.encodeWithSelector(UnknownDeploymentSuite.selector, generated[i].suite, valid));
            this.externalSuiteByName(generated[i].suite);
        }
    }

    /// Every declared suite is a release: a generated contract's key or the retired `AddressRegistry` key, an at sign,
    /// and a tag; every generated contract has one release declared per frozen release it appears in, so one added
    /// since the last release has none.
    function testEveryDeclaredSuiteIsATaggedReleaseOfABuiltOrRetiredKey() external view {
        GeneratedContract[] memory generated = sBuild.externalGeneratedContracts();
        DeploySuite[] memory released = declaration().released;
        uint256[] memory releasesPerGenerated = new uint256[](generated.length);
        for (uint256 i = 0; i < released.length; i++) {
            string[] memory parts = vm.split(released[i].suite, "@");
            assertEq(parts.length, 2, released[i].suite);
            assertTrue(LibRainDeploySnapshot.isTag(parts[1]), released[i].suite);
            bool known = keccak256(bytes(parts[0])) == keccak256(bytes(ADDRESS_REGISTRY_SUITE));
            for (uint256 j = 0; j < generated.length; j++) {
                if (keccak256(bytes(parts[0])) == keccak256(bytes(generated[j].suite))) {
                    known = true;
                    releasesPerGenerated[j]++;
                }
            }
            assertTrue(known, released[i].suite);
        }
        for (uint256 j = 0; j < generated.length; j++) {
            assertEq(
                releasesPerGenerated[j],
                LibRainDeploySnapshot.recordPathsForContract(
                    vm, LibRainDeploySnapshot.LIB_FS_ROOT, generated[j].contractName
                )
                .length,
                generated[j].suite
            );
        }
    }

    /// The manual deploy offers every declared suite key, each once, and nothing else.
    function testEverySuiteKeyIsADispatchOption() external view {
        checkDispatchChoicesAreTheSuiteKeys(declaration());
    }

    /// Every suite is declared on exactly the supported networks, `zerog` included, so any can be dispatched to
    /// any of them.
    function testEverySuiteIsDeployableOnEverySupportedNetwork() external view {
        DeployDeclaration memory d = declaration();
        string[] memory supported = LibRainDeploy.supportedNetworks();
        assertEq(keccak256(abi.encode(d.networks)), keccak256(abi.encode(supported)));
        DeploySuite[] memory suites = allSuites(d);
        for (uint256 i = 0; i < suites.length; i++) {
            assertEq(keccak256(abi.encode(suites[i].networks)), keccak256(abi.encode(supported)), suites[i].suite);
            for (uint256 j = 0; j < supported.length; j++) {
                assertTrue(requiresSuiteOn(suites[i], supported[j]), suites[i].suite);
            }
        }
        assertGt(d.released.length, 1);
        assertTrue(requiresSuiteOn(suiteByName(d, "address-registry@0_1_7"), LibRainDeploy.ZEROG));
        assertTrue(requiresSuiteOn(suiteByName(d, "config-registry@0_1_37"), LibRainDeploy.ZEROG));
        assertTrue(requiresSuiteOn(suiteByName(d, "migration-registry@0_1_7"), LibRainDeploy.ZEROG));
    }
}
