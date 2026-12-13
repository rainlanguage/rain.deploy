// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibEncodableDeploySuite} from "../../../test/lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DuplicateConstantPrefix,
    DuplicateGeneratedContractName,
    GeneratedContract,
    GeneratedContractNameNotArtifact,
    GeneratedRuntimeCodeExceedsEip170,
    GeneratedSourceCompiles,
    RetiredContract,
    UnqualifiedGeneratedArtifactPath
} from "../../../src/abstract/BuildScript.sol";
import {
    DeployDependency,
    DeploySuite,
    DuplicateDeploySuite,
    NetworkDependency
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployConfig} from "../../../src/lib/LibRainDeployConfig.sol";
import {LibRainDeploySnapshot} from "../../../src/lib/LibRainDeploySnapshot.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {GeneratedContractsBuildScriptHarness} from "../../concrete/GeneratedContractsBuildScriptHarness.sol";
import {MockRuntimeAtEip170} from "../../concrete/MockRuntimeAtEip170.sol";
import {MockRuntimeOverEip170} from "../../concrete/MockRuntimeOverEip170.sol";

contract BuildScriptGeneratedContractsTest is Test {
    string constant ROOT = "test/generated-buildscript-generated-contracts";

    /// A committed record holding `AddressRegistry` releases 0_0_1 and 0_0_2.
    string constant ZOLTU_RECORD_ROOT = "test/fixture-zoltu-record";

    /// Resolves to no artifact.
    string constant UNRESOLVED_ARTIFACT = "src/Shared.sol:Shared";

    function anchored(string memory key, string memory name) internal pure returns (GeneratedContract memory) {
        return GeneratedContract({
            contractName: name,
            constantPrefix: "",
            suite: key,
            artifactPath: string.concat("test/concrete/", name, ".sol:", name),
            dependencies: new NetworkDependency[](0),
            mechanismData: LibRainDeployZoltuMechanism.mechanismData(),
            unanchorableReason: ""
        });
    }

    function unanchorable(string memory key, string memory name) internal pure returns (GeneratedContract memory) {
        return GeneratedContract({
            contractName: name,
            constantPrefix: "",
            suite: key,
            artifactPath: UNRESOLVED_ARTIFACT,
            dependencies: new NetworkDependency[](0),
            mechanismData: LibRainDeployZoltuMechanism.mechanismData(),
            unanchorableReason: "shared artifact"
        });
    }

    function prefixed(GeneratedContract memory generated, string memory prefix)
        internal
        pure
        returns (GeneratedContract memory)
    {
        generated.constantPrefix = prefix;
        return generated;
    }

    function atPath(GeneratedContract memory generated, string memory artifactPath)
        internal
        pure
        returns (GeneratedContract memory)
    {
        generated.artifactPath = artifactPath;
        return generated;
    }

    function retired(string memory name) internal pure returns (RetiredContract memory) {
        return RetiredContract({
            contractName: name,
            template: DeploySuite({
                networks: LibRainDeploy.supportedNetworks(),
                describedByMeta: LibLazyBytes.empty(),
                suite: string.concat("retired-", name),
                creationCode: LibLazyBytes.empty(),
                storedDeployedAddress: address(0),
                storedBytecodeHash: bytes32(0),
                storedRuntimeCode: LibLazyBytes.empty(),
                artifactPath: "src/R.sol:R",
                dependencies: LibLazyBytes.inlined(new NetworkDependency[](0)),
                mechanismData: LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData())
            })
        });
    }

    function one(GeneratedContract memory a) internal pure returns (GeneratedContract[] memory) {
        GeneratedContract[] memory list = new GeneratedContract[](1);
        list[0] = a;
        return list;
    }

    function two(GeneratedContract memory a, GeneratedContract memory b)
        internal
        pure
        returns (GeneratedContract[] memory)
    {
        GeneratedContract[] memory list = new GeneratedContract[](2);
        list[0] = a;
        list[1] = b;
        return list;
    }

    function noRetired() internal pure returns (RetiredContract[] memory) {
        return new RetiredContract[](0);
    }

    function harnessGenerating(GeneratedContract[] memory generatedList, RetiredContract[] memory retiredList)
        internal
        returns (GeneratedContractsBuildScriptHarness)
    {
        return harnessGeneratingAt(ROOT, ROOT, generatedList, retiredList);
    }

    function harnessGeneratingAt(
        string memory root,
        string memory dir,
        GeneratedContract[] memory generatedList,
        RetiredContract[] memory retiredList
    ) internal returns (GeneratedContractsBuildScriptHarness) {
        GeneratedContractsBuildScriptHarness harness = new GeneratedContractsBuildScriptHarness(root, dir);
        harness.declare(abi.encode(generatedList), abi.encode(LibEncodableDeploySuite.encodable(retiredList)));
        return harness;
    }

    function freshDir(string memory dir) internal {
        if (vm.exists(dir)) {
            //forge-lint: disable-next-line(unsafe-cheatcode)
            vm.removeDir(dir, true);
        }
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.createDir(dir, true);
    }

    function testAcceptsAnAnchoredContractWhoseQualifiedArtifactResolves() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(one(anchored("a", "MockDeployable")), noRetired());
        string[] memory names = harness.externalSnapshotContractNames();
        assertEq(names.length, 1);
        assertEq(names[0], "MockDeployable");
    }

    function checkRefusesUnqualifiedPath(GeneratedContract memory generated, string memory path) internal {
        GeneratedContractsBuildScriptHarness harness = harnessGenerating(one(atPath(generated, path)), noRetired());
        vm.expectRevert(abi.encodeWithSelector(UnqualifiedGeneratedArtifactPath.selector, generated.contractName, path));
        harness.externalSnapshotContractNames();
    }

    function testRefusesABareContractNameAsArtifactPath() external {
        checkRefusesUnqualifiedPath(anchored("a", "MockDeployable"), "MockDeployable");
    }

    function testRefusesAnEmptyArtifactPath() external {
        checkRefusesUnqualifiedPath(anchored("a", "MockDeployable"), "");
    }

    function testRefusesAnArtifactPathQualifiedByCompilerVersionNotSource() external {
        checkRefusesUnqualifiedPath(anchored("a", "MockDeployableV2"), "MockDeployableV2:0.8.25");
    }

    function testRefusesAnUnqualifiedArtifactPathOnAnUnanchorableContract() external {
        checkRefusesUnqualifiedPath(unanchorable("a", "Anything"), "Shared");
    }

    function testRefusesAnUnanchorableContractWhoseArtifactCompiles() external {
        GeneratedContract memory generated =
            atPath(unanchorable("a", "MockDeployable"), "test/concrete/MockDeployable.sol:MockDeployable");
        GeneratedContractsBuildScriptHarness harness = harnessGenerating(one(generated), noRetired());
        vm.expectRevert(
            abi.encodeWithSelector(
                GeneratedSourceCompiles.selector, "MockDeployable", "test/concrete/MockDeployable.sol:MockDeployable"
            )
        );
        harness.externalSnapshotContractNames();
    }

    function testAnUnanchorableContractMayBeGeneratedUnderAnyName() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(one(unanchorable("a", "Anything")), noRetired());
        string[] memory names = harness.externalSnapshotContractNames();
        assertEq(names.length, 1);
        assertEq(names[0], "Anything");
    }

    function testRefusesAnAnchoredContractGeneratedUnderAnotherContractsName() external {
        GeneratedContract memory generated =
            atPath(anchored("a", "Other"), "test/concrete/MockDeployable.sol:MockDeployable");
        GeneratedContractsBuildScriptHarness harness = harnessGenerating(one(generated), noRetired());
        vm.expectRevert(
            abi.encodeWithSelector(
                GeneratedContractNameNotArtifact.selector, "Other", "test/concrete/MockDeployable.sol:MockDeployable"
            )
        );
        harness.externalSnapshotContractNames();
    }

    function testRefusesAnAnchoredContractWhoseArtifactDoesNotResolve() external {
        GeneratedContractsBuildScriptHarness harness = harnessGenerating(one(anchored("a", "Missing")), noRetired());
        vm.expectRevert();
        harness.externalSnapshotContractNames();
    }

    function testRefusesRuntimeCodeOneByteOverEip170() external {
        uint256 length = type(MockRuntimeOverEip170).runtimeCode.length;
        assertEq(length, 0x6001, "fixture is not one byte over the limit");
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(one(anchored("a", "MockRuntimeOverEip170")), noRetired());
        vm.expectRevert(
            abi.encodeWithSelector(GeneratedRuntimeCodeExceedsEip170.selector, "MockRuntimeOverEip170", 0x6001)
        );
        harness.externalSnapshotContractNames();
    }

    function testAcceptsRuntimeCodeExactlyAtEip170() external {
        uint256 length = type(MockRuntimeAtEip170).runtimeCode.length;
        assertEq(length, 0x6000, "fixture is not exactly at the limit");
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(one(anchored("a", "MockRuntimeAtEip170")), noRetired());
        assertEq(harness.externalSnapshotContractNames().length, 1);
    }

    function testRefusesTwoGeneratedContractsUnderOneKey() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(two(unanchorable("a", "A"), unanchorable("a", "B")), noRetired());
        vm.expectRevert(abi.encodeWithSelector(DuplicateDeploySuite.selector, "a"));
        harness.externalSnapshotContractNames();
    }

    function testRefusesTwoGeneratedContractsUnderOneName() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(two(unanchorable("a", "X"), unanchorable("b", "X")), noRetired());
        vm.expectRevert(abi.encodeWithSelector(DuplicateGeneratedContractName.selector, "X"));
        harness.externalSnapshotContractNames();
    }

    function testRefusesARetiredContractUnderAGeneratedContractsName() external {
        RetiredContract[] memory retiredList = new RetiredContract[](1);
        retiredList[0] = retired("MockDeployable");
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(one(anchored("a", "MockDeployable")), retiredList);
        vm.expectRevert(abi.encodeWithSelector(DuplicateGeneratedContractName.selector, "MockDeployable"));
        harness.externalSnapshotContractNames();
    }

    function testRefusesTwoRetiredContractsUnderOneName() external {
        RetiredContract[] memory retiredList = new RetiredContract[](2);
        retiredList[0] = retired("R");
        retiredList[1] = retired("R");
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(one(anchored("a", "MockDeployable")), retiredList);
        vm.expectRevert(abi.encodeWithSelector(DuplicateGeneratedContractName.selector, "R"));
        harness.externalSnapshotContractNames();
    }

    function testRefusesTwoAliasLibsUnderOnePrefix() external {
        GeneratedContractsBuildScriptHarness harness = harnessGenerating(
            two(prefixed(anchored("a", "MockDeployable"), "P"), prefixed(anchored("b", "MockDeployableV2"), "P")),
            noRetired()
        );
        vm.expectRevert(abi.encodeWithSelector(DuplicateConstantPrefix.selector, "P"));
        harness.externalSnapshotContractNames();
    }

    function testSeveralContractsMayHaveNoAliasLib() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(two(anchored("a", "MockDeployable"), anchored("b", "MockDeployableV2")), noRetired());
        assertEq(harness.externalSnapshotContractNames().length, 2);
    }

    function testRunRefusesARefusedGeneratedContract() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(two(unanchorable("a", "A"), unanchorable("a", "B")), noRetired());
        vm.expectRevert(abi.encodeWithSelector(DuplicateDeploySuite.selector, "a"));
        harness.run();
    }

    function testCutReleaseRefusesARefusedGeneratedContract() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(two(unanchorable("a", "A"), unanchorable("a", "B")), noRetired());
        vm.expectRevert(abi.encodeWithSelector(DuplicateDeploySuite.selector, "a"));
        harness.cutRelease();
    }

    function testSnapshotContractNamesAreTheGeneratedNamesInOrder() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(two(anchored("b", "MockDeployableV2"), anchored("a", "MockDeployable")), noRetired());
        string[] memory names = harness.externalSnapshotContractNames();
        assertEq(names.length, 2);
        assertEq(names[0], "MockDeployableV2");
        assertEq(names[1], "MockDeployable");
    }

    /// An unreleased contract has nothing to alias, whatever its prefix.
    function testRegenerateLibsWritesNoAliasLibForAnUnreleasedContract() external {
        string memory dir = "fixture-lib/buildscript-generated-contracts-unreleased-alias";
        freshDir(dir);
        GeneratedContractsBuildScriptHarness harness =
            harnessGeneratingAt(ROOT, dir, one(prefixed(anchored("a", "MockDeployable"), "MOCK")), noRetired());
        harness.externalRegenerateLibs();

        bool aliasExists = vm.exists(LibRainDeploySnapshot.pathForLib(dir, "LibMockDeployableDeploy"));
        bool released = vm.exists(LibRainDeploySnapshot.pathForLib(dir, "LibMockDeployableReleased"));
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(dir, true);

        assertFalse(aliasExists);
        assertFalse(released);
    }

    /// A released contract's alias lib points at its newest frozen release.
    function testRegenerateLibsWritesTheAliasLibOfAReleasedContractFromItsNewestRelease() external {
        string memory dir = "fixture-lib/buildscript-generated-contracts-released-alias";
        freshDir(dir);
        GeneratedContractsBuildScriptHarness harness = harnessGeneratingAt(
            ZOLTU_RECORD_ROOT,
            dir,
            one(prefixed(unanchorable("address-registry", "AddressRegistry"), "ADDRESS_REGISTRY")),
            noRetired()
        );
        harness.externalRegenerateLibs();

        string memory aliasPath = LibRainDeploySnapshot.pathForLib(dir, "LibAddressRegistryDeploy");
        bool aliasExists = vm.exists(aliasPath);
        string memory aliasLib = aliasExists ? vm.readFile(aliasPath) : "";
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(dir, true);

        assertTrue(aliasExists);
        assertTrue(vm.contains(aliasLib, "/0_0_2/AddressRegistry.sol\""));
        assertTrue(vm.contains(aliasLib, "ADDRESS_REGISTRY_ADDR"));
    }

    /// What `run()` declares and what `regenerateLibs` writes are the same
    /// files, so an unreleased contract's alias lib is not declared.
    function testGeneratedPathsDeclareNoAliasLibForAnUnreleasedContract() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(one(prefixed(anchored("a", "MockDeployable"), "MOCK")), noRetired());
        string[] memory paths = harness.externalGeneratedPaths();
        string memory aliasPath = LibRainDeploySnapshot.pathForLib(ROOT, "LibMockDeployableDeploy");
        for (uint256 i = 0; i < paths.length; i++) {
            assertNotEq(paths[i], aliasPath);
        }
    }

    /// A record root holding one release of each of `names`.
    function recordRootReleasing(string memory root, string[] memory names) internal {
        freshDir(string.concat(root, "/0_0_1"));
        for (uint256 i = 0; i < names.length; i++) {
            //forge-lint: disable-next-line(unsafe-cheatcode)
            vm.copyFile(
                string.concat(ZOLTU_RECORD_ROOT, "/0_0_1/AddressRegistry.sol"),
                string.concat(root, "/0_0_1/", names[i], ".sol")
            );
        }
    }

    /// A contract with no frozen record gets no released lib and no aggregate entry.
    function testRegenerateLibsWritesNoReleasedLibOrAggregateEntryForARecordlessContract() external {
        string memory dir = "fixture-lib/buildscript-generated-contracts-recordless";
        freshDir(dir);
        GeneratedContractsBuildScriptHarness harness = harnessGeneratingAt(
            ZOLTU_RECORD_ROOT,
            dir,
            two(unanchorable("address-registry", "AddressRegistry"), anchored("a", "MockDeployable")),
            noRetired()
        );
        harness.externalRegenerateLibs();

        bool releasedRecorded = vm.exists(LibRainDeploySnapshot.pathForLib(dir, "LibAddressRegistryReleased"));
        bool releasedRecordless = vm.exists(LibRainDeploySnapshot.pathForLib(dir, "LibMockDeployableReleased"));
        string memory aggregate =
            vm.readFile(LibRainDeploySnapshot.pathForLib(dir, LibRainDeploySnapshot.RELEASED_SUITES_LIBRARY));
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(dir, true);

        assertTrue(releasedRecorded);
        assertFalse(releasedRecordless);
        assertTrue(vm.contains(aggregate, "new DeploySuite[][](1)"));
        assertTrue(vm.contains(aggregate, "released[0] = LibAddressRegistryReleased.releasedSuites(networks);"));
        assertFalse(vm.contains(aggregate, "LibMockDeployableReleased"));
    }

    /// The aggregate lists the retired contracts before the generated ones.
    function testRegenerateLibsAggregatesRetiredBeforeGenerated() external {
        string memory dir = "fixture-lib/buildscript-generated-contracts-libs";
        string memory root = "fixture-lib/buildscript-generated-contracts-libs-record";
        freshDir(dir);
        string[] memory names = new string[](3);
        names[0] = "R";
        names[1] = "MockDeployable";
        names[2] = "MockDeployableV2";
        recordRootReleasing(root, names);
        RetiredContract[] memory retiredList = new RetiredContract[](1);
        retiredList[0] = retired("R");
        GeneratedContractsBuildScriptHarness harness = harnessGeneratingAt(
            root, dir, two(anchored("a", "MockDeployable"), anchored("b", "MockDeployableV2")), retiredList
        );
        harness.externalRegenerateLibs();

        bool releasedR = vm.exists(LibRainDeploySnapshot.pathForLib(dir, "LibRReleased"));
        string memory aggregate =
            vm.readFile(LibRainDeploySnapshot.pathForLib(dir, LibRainDeploySnapshot.RELEASED_SUITES_LIBRARY));
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(dir, true);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);

        assertTrue(releasedR);
        assertTrue(vm.contains(aggregate, "new DeploySuite[][](3)"));
        assertTrue(vm.contains(aggregate, "released[0] = LibRReleased.releasedSuites(networks);"));
        assertTrue(vm.contains(aggregate, "released[1] = LibMockDeployableReleased.releasedSuites(networks);"));
        assertTrue(vm.contains(aggregate, "released[2] = LibMockDeployableV2Released.releasedSuites(networks);"));
    }

    function testGeneratedPathsEndWithTheRepoOwnPaths() external {
        GeneratedContractsBuildScriptHarness harness =
            harnessGenerating(one(anchored("a", "MockDeployable")), noRetired());
        string[] memory own = new string[](2);
        own[0] = "src/lib/LibOwnOne.sol";
        own[1] = "src/lib/LibOwnTwo.sol";
        harness.declareOwnPaths(own);

        string[] memory paths = harness.externalGeneratedPaths();

        assertGt(paths.length, 3);
        assertEq(paths[paths.length - 3], LibRainDeployConfig.ENV_EXAMPLE_NAME);
        assertEq(paths[paths.length - 2], own[0]);
        assertEq(paths[paths.length - 1], own[1]);
    }

    function testRegenerateLibsWritesEachRetiredLibFromItsOwnTemplate() external {
        string memory dir = "fixture-lib/buildscript-generated-contracts-retired-templates";
        freshDir(dir);
        RetiredContract[] memory retiredList = new RetiredContract[](2);
        retiredList[0] = retired("Other");
        retiredList[1] = retired("AddressRegistry");
        GeneratedContractsBuildScriptHarness harness =
            harnessGeneratingAt(ZOLTU_RECORD_ROOT, dir, one(anchored("a", "MockDeployable")), retiredList);
        harness.externalRegenerateLibs();

        string memory released = vm.readFile(LibRainDeploySnapshot.pathForLib(dir, "LibAddressRegistryReleased"));
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(dir, true);

        assertTrue(vm.contains(released, "suite: \"retired-AddressRegistry@"));
        assertFalse(vm.contains(released, "retired-Other"));
    }
}
