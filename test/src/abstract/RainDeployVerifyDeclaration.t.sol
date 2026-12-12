// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    DependencyRuntimeCodeMismatch,
    DispatchChoiceNotDeclared,
    DispatchChoiceRepeated,
    DispatchChoicesUnreadable,
    RepeatedDependency,
    SuiteNotDispatchable,
    UndeclaredDependency,
    ZeroDependency
} from "../../../src/abstract/RainDeployDeclarationChecks.sol";
import {RainDeployVerifyDeclaration} from "../../../src/abstract/RainDeployVerifyDeclaration.sol";
import {DeployDeclaration, UnknownDependency} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {
    DeclarationDefect,
    MOCK_EXTERNAL_RUNTIME_CODE,
    ReachingDeploySuites
} from "../../abstract/ReachingDeploySuites.sol";
import {DefectiveReleaseDeploySuites} from "../../abstract/DefectiveReleaseDeploySuites.sol";
import {UndeclaredSiblingReleaseDeploySuites} from "../../concrete/UndeclaredSiblingReleaseDeploySuites.sol";
import {UnknownDependencyReleaseDeploySuites} from "../../concrete/UnknownDependencyReleaseDeploySuites.sol";
import {ZeroDependencyReleaseDeploySuites} from "../../concrete/ZeroDependencyReleaseDeploySuites.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {
    MOCK_DEPLOYABLE_ADDRESS,
    MOCK_EXTERNAL_ADDRESS,
    MockReachingDeployable
} from "../../concrete/MockReachingDeployable.sol";

contract RainDeployVerifyDeclarationTest is ReachingDeploySuites, RainDeployVerifyDeclaration {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        LibRainDeployDeclaration.addReleased(d, reachingReleased());
        LibRainDeployDeclaration.addReleased(d, reachingDeclared());
        extendReaching(d);
        return d;
    }

    function externalCheckDispatchChoicesAreTheSuiteKeys() external view {
        checkDispatchChoicesAreTheSuiteKeys(declaration());
    }

    function externalCheckDependenciesAreNonZeroAndUnique() external view {
        checkDependenciesAreNonZeroAndUnique(declaration());
    }

    function externalCheckEmbeddedDeploymentsAreDependencies() external view {
        checkEmbeddedDeploymentsAreDependencies(declaration());
    }

    function externalCheckDependencyRuntimeCodeIsKnown() external view {
        checkDependencyRuntimeCodeIsKnown(declaration());
    }

    function testMockDeployableAddressIsItsZoltuAddress() external pure {
        assertEq(MOCK_DEPLOYABLE_ADDRESS, LibRainDeploy.zoltuAddress(type(MockDeployable).creationCode));
    }

    function testDispatchDefaultsToTheManualArtifactsWorkflow() external {
        sWorkflow = LibRainDeployDeclaration.DISPATCH_WORKFLOW;
        string[] memory choices = dispatchChoices(declaration());
        // `RegistryDeploySuitesTest.testEverySuiteKeyIsADispatchOption` holds the full list to the declared keys.
        assertGt(choices.length, 0);
        assertEq(choices[0], "address-registry@0_1_7");
        for (uint256 i = 0; i < choices.length; i++) {
            assertTrue(vm.contains(choices[i], "@"), choices[i]);
        }
    }

    function testDispatchChoicesAreReadPastCommentsAndBlankLines() external view {
        string[] memory choices = dispatchChoices(declaration());
        assertEq(choices.length, 3);
        assertEq(choices[0], "mock-deployable");
        assertEq(choices[1], "mock-reaching-deployable");
        assertEq(choices[2], "mock-deployable@0_0_1");
    }

    function testDispatchChoiceNotDeclared() external {
        sWorkflow = "test/fixture-dispatch/undeclared-choice.yaml";
        vm.expectRevert(abi.encodeWithSelector(DispatchChoiceNotDeclared.selector, "mock-undeclared"));
        this.externalCheckDispatchChoicesAreTheSuiteKeys();
    }

    function testDispatchChoiceRepeated() external {
        sWorkflow = "test/fixture-dispatch/repeated-choice.yaml";
        vm.expectRevert(abi.encodeWithSelector(DispatchChoiceRepeated.selector, "mock-deployable"));
        this.externalCheckDispatchChoicesAreTheSuiteKeys();
    }

    function testReleasedSuiteNotDispatchable() external {
        sWorkflow = "test/fixture-dispatch/missing-release.yaml";
        vm.expectRevert(abi.encodeWithSelector(SuiteNotDispatchable.selector, "mock-deployable@0_0_1"));
        this.externalCheckDispatchChoicesAreTheSuiteKeys();
    }

    function checkUnreadable(string memory workflow) internal {
        sWorkflow = workflow;
        vm.expectRevert(abi.encodeWithSelector(DispatchChoicesUnreadable.selector, workflow));
        this.externalCheckDispatchChoicesAreTheSuiteKeys();
    }

    function testDispatchWithoutSuiteInputIsUnreadable() external {
        checkUnreadable("test/fixture-dispatch/no-suite-input.yaml");
    }

    function testDispatchWithoutOptionsIsUnreadable() external {
        checkUnreadable("test/fixture-dispatch/no-options.yaml");
    }

    function testDispatchWithEmptyOptionsIsUnreadable() external {
        checkUnreadable("test/fixture-dispatch/empty-options.yaml");
    }

    function testDispatchNeverReadsAnotherInputsOptions() external {
        checkUnreadable("test/fixture-dispatch/options-of-another-input.yaml");
    }

    function testZeroDependency() external {
        sDefect = DeclarationDefect.ZeroDependency;
        vm.expectRevert(abi.encodeWithSelector(ZeroDependency.selector, "mock-deployable"));
        this.externalCheckDependenciesAreNonZeroAndUnique();
    }

    function testRepeatedDependency() external {
        sDefect = DeclarationDefect.RepeatedDependency;
        vm.expectRevert(
            abi.encodeWithSelector(RepeatedDependency.selector, "mock-reaching-deployable", MOCK_DEPLOYABLE_ADDRESS)
        );
        this.externalCheckDependenciesAreNonZeroAndUnique();
    }

    function testAdjacentRepeatedDependency() external {
        sDefect = DeclarationDefect.AdjacentRepeatedDependency;
        vm.expectRevert(
            abi.encodeWithSelector(RepeatedDependency.selector, "mock-reaching-deployable", MOCK_EXTERNAL_ADDRESS)
        );
        this.externalCheckDependenciesAreNonZeroAndUnique();
    }

    /// One address declared twice on disjoint networks, with different code on each, is not a repeat.
    function testSameDependencyOnDisjointNetworksPasses() external {
        sDefect = DeclarationDefect.DisjointNetworksRepeatedDependency;
        this.externalCheckDependenciesAreNonZeroAndUnique();
    }

    /// One address declared twice whose networks share one network is a repeat, whatever the code.
    function testSameDependencyOnOverlappingNetworksReverts() external {
        sDefect = DeclarationDefect.OverlappingNetworksRepeatedDependency;
        vm.expectRevert(
            abi.encodeWithSelector(RepeatedDependency.selector, "mock-reaching-deployable", MOCK_DEPLOYABLE_ADDRESS)
        );
        this.externalCheckDependenciesAreNonZeroAndUnique();
    }

    function testUndeclaredSibling() external {
        sDefect = DeclarationDefect.UndeclaredSibling;
        vm.expectRevert(
            abi.encodeWithSelector(UndeclaredDependency.selector, "mock-reaching-deployable", MOCK_DEPLOYABLE_ADDRESS)
        );
        this.externalCheckEmbeddedDeploymentsAreDependencies();
    }

    function testUndeclaredExternalWithALeadingZeroByte() external {
        sDefect = DeclarationDefect.UndeclaredExternal;
        vm.expectRevert(
            abi.encodeWithSelector(UndeclaredDependency.selector, "mock-reaching-deployable", MOCK_EXTERNAL_ADDRESS)
        );
        this.externalCheckEmbeddedDeploymentsAreDependencies();
    }

    function testOverDeclaredDependencyPasses() external {
        sDefect = DeclarationDefect.OverDeclaredDependency;
        this.externalCheckEmbeddedDeploymentsAreDependencies();
    }

    function testUnknownDependency() external {
        sDefect = DeclarationDefect.UnknownDependency;
        vm.expectRevert(abi.encodeWithSelector(UnknownDependency.selector, "mock-deployable", address(0xdead)));
        this.externalCheckDependencyRuntimeCodeIsKnown();
    }

    function testSiblingDependencyRuntimeCodeMismatch() external {
        sDefect = DeclarationDefect.SiblingRuntimeCode;
        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector,
                "mock-reaching-deployable",
                MOCK_DEPLOYABLE_ADDRESS,
                keccak256(type(MockReachingDeployable).runtimeCode),
                keccak256(type(MockDeployable).runtimeCode)
            )
        );
        this.externalCheckDependencyRuntimeCodeIsKnown();
    }

    function testExternalDependencyRuntimeCodeMismatch() external {
        sDefect = DeclarationDefect.ExternalRuntimeCode;
        vm.expectRevert(
            abi.encodeWithSelector(
                DependencyRuntimeCodeMismatch.selector,
                "mock-reaching-deployable",
                MOCK_EXTERNAL_ADDRESS,
                keccak256(hex"00"),
                keccak256(MOCK_EXTERNAL_RUNTIME_CODE)
            )
        );
        this.externalCheckDependencyRuntimeCodeIsKnown();
    }

    function testReleasedZeroDependency() external {
        DefectiveReleaseDeploySuites defective = new ZeroDependencyReleaseDeploySuites();
        vm.expectRevert(abi.encodeWithSelector(ZeroDependency.selector, "mock-deployable@0_0_1"));
        defective.externalCheckDependenciesAreNonZeroAndUnique();
    }

    function testReleasedUndeclaredSibling() external {
        DefectiveReleaseDeploySuites defective = new UndeclaredSiblingReleaseDeploySuites();
        vm.expectRevert(
            abi.encodeWithSelector(
                UndeclaredDependency.selector, "mock-reaching-deployable@0_0_1", MOCK_DEPLOYABLE_ADDRESS
            )
        );
        defective.externalCheckEmbeddedDeploymentsAreDependencies();
    }

    function testReleasedUnknownDependency() external {
        DefectiveReleaseDeploySuites defective = new UnknownDependencyReleaseDeploySuites();
        vm.expectRevert(abi.encodeWithSelector(UnknownDependency.selector, "mock-deployable@0_0_1", address(0xdead)));
        defective.externalCheckDependencyRuntimeCodeIsKnown();
    }

    function testBlankAndCommentLinesAreInert() external pure {
        assertTrue(isInert(""));
        assertTrue(isInert("      "));
        assertTrue(isInert("          # Frozen releases."));
        assertFalse(isInert("          - mock-deployable"));
    }

    function testContainsAddressFindsTheStrippedPushImmediate() external pure {
        bytes memory stripped = hex"c0ffee0000000000000000000000000000c0de";
        assertTrue(containsAddress(stripped, MOCK_EXTERNAL_ADDRESS));
        assertTrue(containsAddress(abi.encodePacked(hex"5f72", stripped), MOCK_EXTERNAL_ADDRESS));
        assertTrue(containsAddress(abi.encodePacked(hex"72", stripped, hex"5f"), MOCK_EXTERNAL_ADDRESS));
        assertFalse(containsAddress(hex"c0ffee0000000000000000000000000000c0", MOCK_EXTERNAL_ADDRESS));
        assertFalse(containsAddress(hex"c0ffee0000000000000000000000000000c0df", MOCK_EXTERNAL_ADDRESS));
        assertFalse(containsAddress(abi.encodePacked(MOCK_EXTERNAL_ADDRESS), address(0)));
        assertFalse(containsAddress("", MOCK_EXTERNAL_ADDRESS));
    }

    function testEveryEntryPointRunsItsCheck() external {
        sWorkflow = "test/fixture-dispatch/undeclared-choice.yaml";
        vm.expectRevert(abi.encodeWithSelector(DispatchChoiceNotDeclared.selector, "mock-undeclared"));
        this.testDispatchChoicesAreTheSuiteKeys();
        sWorkflow = "test/fixture-dispatch/dispatchable.yaml";

        sDefect = DeclarationDefect.ZeroDependency;
        vm.expectPartialRevert(ZeroDependency.selector);
        this.testDependenciesAreNonZeroAndUnique();

        sDefect = DeclarationDefect.UndeclaredSibling;
        vm.expectPartialRevert(UndeclaredDependency.selector);
        this.testEmbeddedDeploymentsAreDependencies();

        sDefect = DeclarationDefect.UnknownDependency;
        vm.expectPartialRevert(UnknownDependency.selector);
        this.testDependencyRuntimeCodeIsKnown();
    }
}
