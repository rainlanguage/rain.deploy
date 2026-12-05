// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DependencyCycle,
    DeployCandidate,
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment,
    UnknownDependency
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {DeploySuiteIndex, LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {MockCreate2DeploySuites} from "../../abstract/MockCreate2DeploySuites.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {LibBeaconTest} from "../../lib/LibBeaconTest.sol";
import {LibMockCreate2Mechanism} from "../../lib/LibMockCreate2Mechanism.sol";
import {LibMockNetworkRecord, MockNetworkDeploy} from "../../lib/LibMockNetworkRecord.sol";

contract LibRainDeployDeclarationDependencyClosureTest is MockCreate2DeploySuites, Test {
    address constant SUBJECT = address(0x5);
    address constant A = address(0xa);
    address constant B = address(0xb);
    address constant EXTERNAL = address(0xe);
    address constant UNKNOWN = address(0xf);

    function declaration() internal pure override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployZoltuMechanism.extend(d);
        LibMockCreate2Mechanism.extend(d);
        d.externalDeployments = new ExternalDeployment[](1);
        d.externalDeployments[0] = ExternalDeployment({deployedAddress: EXTERNAL, codeHash: keccak256(hex"ee")});
        return d;
    }

    function declarationOf(DeploySuite[] memory released, DeploySuite[] memory candidates)
        internal
        pure
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d = declaration();
        d.released = released;
        d.candidates = new DeployCandidate[](candidates.length);
        for (uint256 i = 0; i < candidates.length; i++) {
            d.candidates[i] = DeployCandidate({snapshot: candidates[i], unanchorableReason: ""});
        }
        return d;
    }

    function closureOf(DeploySuite[] memory released, DeploySuite[] memory candidates, DeploySuite memory suite)
        public
        view
        returns (DeployDependency[] memory)
    {
        DeployDeclaration memory d = declarationOf(released, candidates);
        return LibRainDeployDeclaration.dependencyClosure(
            d, LibRainDeployDeclaration.emptyIndex(), suite, LibRainDeployDeclaration.recordedOnly(d, suite)
        );
    }

    function deployLocallyOf(DeploySuite[] memory candidates, DeploySuite memory suite) external {
        DeployDeclaration memory d = declarationOf(new DeploySuite[](0), candidates);
        LibMockCreate2Mechanism.deployLocally(d, LibRainDeployDeclaration.emptyIndex(), vm, suite);
    }

    function dep(address at, bytes memory code) internal pure returns (DeployDependency memory) {
        return DeployDependency({deployedAddress: at, runtimeCode: code});
    }

    function deps(DeployDependency memory a) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory list = new DeployDependency[](1);
        list[0] = a;
        return list;
    }

    function deps(DeployDependency memory a, DeployDependency memory b)
        internal
        pure
        returns (DeployDependency[] memory)
    {
        DeployDependency[] memory list = new DeployDependency[](2);
        list[0] = a;
        list[1] = b;
        return list;
    }

    function deps(DeployDependency memory a, DeployDependency memory b, DeployDependency memory c)
        internal
        pure
        returns (DeployDependency[] memory)
    {
        DeployDependency[] memory list = new DeployDependency[](3);
        list[0] = a;
        list[1] = b;
        list[2] = c;
        return list;
    }

    function suites(DeploySuite memory a) internal pure returns (DeploySuite[] memory) {
        DeploySuite[] memory list = new DeploySuite[](1);
        list[0] = a;
        return list;
    }

    function suites(DeploySuite memory a, DeploySuite memory b) internal pure returns (DeploySuite[] memory) {
        DeploySuite[] memory list = new DeploySuite[](2);
        list[0] = a;
        list[1] = b;
        return list;
    }

    function suiteAt(string memory key, address at, DeployDependency[] memory dependencies)
        internal
        pure
        returns (DeploySuite memory)
    {
        DeploySuite memory suite = LibBeaconTest.zoltuSuite(key, "", "", "");
        suite.storedDeployedAddress = at;
        suite.dependencies = dependencies;
        suite.networks = new string[](1);
        suite.networks[0] = LibRainDeploy.ARBITRUM_ONE;
        return suite;
    }

    function leafAt(string memory key, address at) internal pure returns (DeploySuite memory) {
        return suiteAt(key, at, new DeployDependency[](0));
    }

    function releaseDependingOn(DeployDependency[] memory dependencies) internal view returns (DeploySuite memory) {
        DeploySuite memory release = mockRelease();
        release.dependencies = dependencies;
        return release;
    }

    function uncatalogued() internal pure returns (DeploySuite memory) {
        DeploySuite memory suite = leafAt("uncatalogued", A);
        suite.networks[0] = "not-a-network";
        return suite;
    }

    function copy(DeploySuite memory suite) internal pure returns (DeploySuite memory) {
        return abi.decode(abi.encode(suite), (DeploySuite));
    }

    function assertClosure(DeployDependency[] memory actual, DeployDependency[] memory expected) internal pure {
        assertEq(abi.encode(actual), abi.encode(expected));
    }

    function checkRefused(
        bytes memory err,
        DeploySuite[] memory released,
        DeploySuite[] memory candidates,
        DeploySuite memory suite
    ) internal {
        vm.expectRevert(err);
        this.closureOf(released, candidates, suite);
    }

    function testClosureAppendsTransitiveDependenciesThroughEveryHopEndingAtAnExternal() external view {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(A, hex"aa")));
        DeploySuite memory a = suiteAt("a", A, deps(dep(B, hex"bb")));
        DeploySuite memory b = suiteAt("b", B, deps(dep(EXTERNAL, hex"ee")));

        assertClosure(
            closureOf(suites(a, b), suites(subject), subject),
            deps(dep(A, hex"aa"), dep(B, hex"bb"), dep(EXTERNAL, hex"ee"))
        );
    }

    function testClosureTakesTheReleasedThenTheCandidateAtOneAddress() external view {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(A, hex"aa")));
        DeploySuite memory released = suiteAt("a@0_0_1", A, deps(dep(B, hex"bb")));
        DeploySuite memory candidate = suiteAt("a", A, deps(dep(EXTERNAL, hex"ee")));

        assertClosure(
            closureOf(suites(released, leafAt("b", B)), suites(subject, candidate), subject),
            deps(dep(A, hex"aa"), dep(B, hex"bb"), dep(EXTERNAL, hex"ee"))
        );
    }

    function testClosureKeepsTheFirstEntryAtEachAddressInDeclaredOrder() external view {
        DeploySuite memory subject =
            suiteAt("subject", SUBJECT, deps(dep(A, hex"a1"), dep(B, hex"b1"), dep(A, hex"a2")));
        DeploySuite memory a = suiteAt("a", A, deps(dep(B, hex"b2")));

        assertClosure(
            closureOf(suites(a, leafAt("b", B)), suites(subject), subject), deps(dep(A, hex"a1"), dep(B, hex"b1"))
        );
    }

    function testClosureReachesAPerNetworkSuiteThroughTheAddressItRecordsOnEachNetwork() external view {
        address first = mockNetwork(42161).deployedAddress;
        address later = mockNetwork(137).deployedAddress;
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(first, hex"70"), dep(later, hex"71")));

        assertClosure(
            closureOf(suites(releaseDependingOn(deps(dep(B, hex"bb"))), leafAt("b", B)), suites(subject), subject),
            deps(dep(first, hex"70"), dep(later, hex"71"), dep(B, hex"bb"))
        );
    }

    /// A per-network release cut on Arbitrum One alone, listing Polygon too.
    function partlyRecorded(string memory key, DeployDependency[] memory dependencies)
        internal
        view
        returns (DeploySuite memory)
    {
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](1);
        recorded[0] = mockNetwork(42161);
        DeploySuite memory suite = mockSuite(key, recorded);
        suite.networks = mockRelease().networks;
        suite.dependencies = dependencies;
        return suite;
    }

    function testClosureSkipsTheNetworksAnUnreachedSuiteRecordsNothingOn() external view {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(B, hex"bb")));

        assertClosure(
            closureOf(
                suites(partlyRecorded("p@0_0_1", deps(dep(A, hex"aa"))), leafAt("b", B)), suites(subject), subject
            ),
            deps(dep(B, hex"bb"))
        );
    }

    function testClosureReachesAPartlyRecordedSuiteThroughTheNetworkItRecords() external view {
        address first = mockNetwork(42161).deployedAddress;
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(first, hex"70")));

        assertClosure(
            closureOf(
                suites(partlyRecorded("p@0_0_1", deps(dep(B, hex"bb"))), leafAt("b", B)), suites(subject), subject
            ),
            deps(dep(first, hex"70"), dep(B, hex"bb"))
        );
    }

    function testClosureResolvesNoZeroDependencyToANetworkASuiteRecordsNothingOn() external {
        DeploySuite memory zero = suiteAt("subject", SUBJECT, deps(dep(address(0), hex"00")));
        checkRefused(
            abi.encodeWithSelector(UnknownDependency.selector, "subject", address(0)),
            suites(partlyRecorded("p@0_0_1", deps(dep(B, hex"bb"))), leafAt("b", B)),
            suites(zero),
            zero
        );
    }

    function testClosureReachesASuiteRecordingZeroThroughAZeroDependency() external view {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(address(0), hex"00")));
        DeploySuite memory zero = suiteAt("zero", address(0), deps(dep(B, hex"bb")));

        assertClosure(
            closureOf(suites(zero, leafAt("b", B)), suites(subject), subject),
            deps(dep(address(0), hex"00"), dep(B, hex"bb"))
        );
    }

    function testClosureRefusesAnUnknownDependencyNamingItsDeclarer() external {
        DeploySuite memory direct = suiteAt("subject", SUBJECT, deps(dep(A, hex"aa"), dep(UNKNOWN, hex"ff")));
        checkRefused(
            abi.encodeWithSelector(UnknownDependency.selector, "subject", UNKNOWN),
            suites(leafAt("a", A)),
            suites(direct),
            direct
        );

        DeploySuite memory transitive = suiteAt("subject", SUBJECT, deps(dep(A, hex"aa")));
        checkRefused(
            abi.encodeWithSelector(UnknownDependency.selector, "a", UNKNOWN),
            suites(suiteAt("a", A, deps(dep(UNKNOWN, hex"ff")))),
            suites(transitive),
            transitive
        );

        DeploySuite memory zero = suiteAt("subject", SUBJECT, deps(dep(address(0), hex"00")));
        checkRefused(
            abi.encodeWithSelector(UnknownDependency.selector, "subject", address(0)),
            new DeploySuite[](0),
            suites(zero),
            zero
        );
    }

    function testClosureRefusesADependencyOnASuiteWithoutNetworks() external {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(A, hex"aa")));
        DeploySuite memory a = leafAt("a", A);
        a.networks = new string[](0);

        checkRefused(
            abi.encodeWithSelector(UnknownDependency.selector, "subject", A), suites(a), suites(subject), subject
        );
    }

    function testClosureRefusesADependencyAtAnAddressTheSuiteOccupies() external {
        DeploySuite memory self = suiteAt("subject", SUBJECT, deps(dep(SUBJECT, hex"55")));
        checkRefused(
            abi.encodeWithSelector(DependencyCycle.selector, "subject"),
            new DeploySuite[](0),
            new DeploySuite[](0),
            self
        );

        DeploySuite memory a = suiteAt("a", A, deps(dep(B, hex"bb")));
        checkRefused(
            abi.encodeWithSelector(DependencyCycle.selector, "a"),
            suites(suiteAt("b", B, deps(dep(A, hex"aa")))),
            suites(a),
            a
        );

        DeploySuite memory perNetwork = releaseDependingOn(deps(dep(A, hex"aa")));
        checkRefused(
            abi.encodeWithSelector(DependencyCycle.selector, perNetwork.suite),
            suites(perNetwork, suiteAt("a", A, deps(dep(mockNetwork(137).deployedAddress, hex"71")))),
            new DeploySuite[](0),
            perNetwork
        );

        DeploySuite memory zero = suiteAt("zero", address(0), deps(dep(address(0), hex"00")));
        checkRefused(abi.encodeWithSelector(DependencyCycle.selector, "zero"), new DeploySuite[](0), suites(zero), zero);
    }

    function testClosureRefusesACycleThroughTheNetworkAPartlyRecordedSuiteRecords() external {
        DeploySuite memory partly = partlyRecorded("p@0_0_1", deps(dep(A, hex"aa")));
        checkRefused(
            abi.encodeWithSelector(DependencyCycle.selector, partly.suite),
            suites(partly, suiteAt("a", A, deps(dep(mockNetwork(42161).deployedAddress, hex"70")))),
            new DeploySuite[](0),
            partly
        );
    }

    function testSuiteWithoutDependenciesDerivesNoOtherSuite() external {
        DeploySuite memory subject = mockSingleSuite("subject");
        subject.networks = new string[](1);
        subject.networks[0] = LibRainDeploy.ARBITRUM_ONE;

        assertEq(closureOf(suites(uncatalogued()), suites(subject), subject).length, 0);
        this.deployLocallyOf(suites(uncatalogued(), subject), subject);
        assertEq(subject.storedDeployedAddress.code, subject.storedRuntimeCode);

        subject.dependencies = deps(dep(EXTERNAL, hex"ee"));
        checkRefused(
            abi.encodeWithSelector(LibRainDeploy.NetworkNotInCatalogue.selector, "not-a-network"),
            suites(uncatalogued()),
            suites(subject),
            subject
        );
    }

    function closureOver(DeployDeclaration memory d, DeploySuiteIndex memory index, DeploySuite memory suite)
        internal
        view
        returns (DeployDependency[] memory)
    {
        return LibRainDeployDeclaration.dependencyClosure(
            d, index, suite, LibRainDeployDeclaration.recordedOnly(d, suite)
        );
    }

    function pointer(DeploySuite[] memory list) internal pure returns (uint256) {
        uint256 at;
        assembly ("memory-safe") {
            at := list
        }
        return at;
    }

    function pointer(address[][] memory list) internal pure returns (uint256) {
        uint256 at;
        assembly ("memory-safe") {
            at := list
        }
        return at;
    }

    function testPerSuiteLoopOverSuitesWithoutDependenciesDerivesNoOtherSuite() external view {
        DeployDeclaration memory d = declarationOf(suites(uncatalogued()), suites(leafAt("a", A), leafAt("b", B)));
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();

        for (uint256 i = 0; i < d.candidates.length; i++) {
            assertEq(closureOver(d, index, d.candidates[i].snapshot).length, 0);
        }

        assertFalse(index.built);
    }

    function testPerSuiteLoopBuildsTheIndexOnceAtItsFirstDependentSuite() external view {
        DeploySuite memory b = suiteAt("b", B, deps(dep(A, hex"aa")));
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(B, hex"bb")));
        DeployDeclaration memory d = declarationOf(suites(leafAt("a", A)), suites(b, subject));
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();

        assertEq(closureOver(d, index, d.released[0]).length, 0);
        assertFalse(index.built);

        assertClosure(closureOver(d, index, b), deps(dep(A, hex"aa")));
        assertTrue(index.built);
        assertEq(index.suites.length, 3);
        uint256 builtSuites = pointer(index.suites);
        uint256 builtRecorded = pointer(index.recorded);

        assertClosure(closureOver(d, index, subject), deps(dep(B, hex"bb"), dep(A, hex"aa")));
        assertEq(pointer(index.suites), builtSuites);
        assertEq(pointer(index.recorded), builtRecorded);
    }

    function testClosureRefusesACycleThroughAnAddressItsCandidateAddsANetworkAt() external {
        DeploySuite memory frozen = releaseDependingOn(deps(dep(A, hex"aa")));
        DeploySuite memory a = suiteAt("a", A, deps(dep(mockNetwork(8453).deployedAddress, hex"72")));
        DeployDeclaration memory d = declarationOf(suites(frozen, a), suites(mockCandidate()));
        DeploySuite memory broadcast = copy(frozen);
        uint256[] memory chainIds = new uint256[](1);
        chainIds[0] = 8453;
        addCandidateNetworks(d, broadcast, chainIds);

        checkRefused(
            abi.encodeWithSelector(DependencyCycle.selector, frozen.suite),
            d.released,
            suites(mockCandidate()),
            broadcast
        );
    }

    function testClosureRefusesACycleThroughAnAddressItsRecordsAddANetworkAt() external {
        string memory root = "test/generated-snapshot/closure-recorded-cycle";
        sMockRecordRoot = root;
        DeploySuite memory frozen = releaseDependingOn(deps(dep(A, hex"aa")));
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](1);
        recorded[0] = mockNetwork(8453);
        LibMockNetworkRecord.write(vm, root, frozen.suite, recorded);
        DeploySuite memory a = suiteAt("a", A, deps(dep(recorded[0].deployedAddress, hex"72")));
        DeploySuite memory broadcast = copy(frozen);
        addRecordedNetworks(declaration(), broadcast);

        checkRefused(
            abi.encodeWithSelector(DependencyCycle.selector, frozen.suite), suites(frozen), suites(a), broadcast
        );
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);
    }

    function testClosureReachesAReleaseThroughTheAddressItsRecordsAdd() external {
        string memory root = "test/generated-snapshot/closure-recorded-dependency";
        sMockRecordRoot = root;
        DeploySuite memory release = releaseDependingOn(deps(dep(B, hex"bb")));
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](1);
        recorded[0] = mockNetwork(8453);
        LibMockNetworkRecord.write(vm, root, release.suite, recorded);
        DeployDeclaration memory d = declaration();
        LibRainDeployDeclaration.addReleased(d, suites(release, leafAt("b", B)));
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(recorded[0].deployedAddress, hex"72")));

        assertClosure(
            LibRainDeployDeclaration.dependencyClosure(
                d, LibRainDeployDeclaration.emptyIndex(), subject, LibRainDeployDeclaration.recordedOnly(d, subject)
            ),
            deps(dep(recorded[0].deployedAddress, hex"72"), dep(B, hex"bb"))
        );
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);
    }

    function chainedCreationCode(string memory key) internal pure returns (bytes memory) {
        return bytes.concat(type(MockDeployable).creationCode, bytes(key));
    }

    function chainedAt(string memory key) internal pure returns (address) {
        return LibRainDeploy.zoltuAddress(chainedCreationCode(key));
    }

    function chainedDep(string memory key) internal pure returns (DeployDependency memory) {
        return dep(chainedAt(key), type(MockDeployable).runtimeCode);
    }

    function chainedSuite(string memory key, DeployDependency[] memory dependencies)
        internal
        pure
        returns (DeploySuite memory)
    {
        DeploySuite memory suite = suiteAt(key, chainedAt(key), dependencies);
        suite.creationCode = chainedCreationCode(key);
        suite.storedRuntimeCode = type(MockDeployable).runtimeCode;
        suite.storedBytecodeHash = keccak256(type(MockDeployable).runtimeCode);
        return suite;
    }

    /// Candidate `subject` reaches candidate `a`, whose dependency reaches release `b`, whose dependency is release
    /// `c`: past the subject's own, every closure entry is one of the declaration's own dependencies.
    function chainedDeclaration() internal pure returns (DeployDeclaration memory) {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(chainedDep("a")));
        subject.creationCode = type(MockDeployable).creationCode;
        return declarationOf(
            suites(
                chainedSuite("b@0_0_1", deps(chainedDep("c@0_0_1"))), chainedSuite("c@0_0_1", new DeployDependency[](0))
            ),
            suites(subject, chainedSuite("a", deps(chainedDep("b@0_0_1"))))
        );
    }

    function declaredSuites(DeployDeclaration memory d) internal pure returns (bytes memory) {
        return abi.encode(d.released, d.candidates);
    }

    function testClosureLeavesTheDeclaredSuitesUnchanged() external view {
        DeployDeclaration memory d = chainedDeclaration();
        bytes memory declared = declaredSuites(d);
        DeploySuite memory subject = d.candidates[0].snapshot;

        assertClosure(
            LibRainDeployDeclaration.dependencyClosure(
                d, LibRainDeployDeclaration.emptyIndex(), subject, LibRainDeployDeclaration.recordedOnly(d, subject)
            ),
            deps(chainedDep("a"), chainedDep("b@0_0_1"), chainedDep("c@0_0_1"))
        );
        assertEq(declaredSuites(d), declared);
    }

    function testPlacingTheClosureLeavesTheDeclaredSuitesUnchanged() external {
        DeployDeclaration memory d = chainedDeclaration();
        bytes memory declared = declaredSuites(d);
        DeploySuite memory subject = d.candidates[0].snapshot;

        LibRainDeployDeclaration.etchDependencyClosure(
            d, LibRainDeployDeclaration.emptyIndex(), vm, subject, LibRainDeployDeclaration.recordedOnly(d, subject)
        );

        assertEq(chainedAt("a").code, type(MockDeployable).runtimeCode);
        assertEq(chainedAt("b@0_0_1").code, type(MockDeployable).runtimeCode);
        assertEq(chainedAt("c@0_0_1").code, type(MockDeployable).runtimeCode);
        assertEq(declaredSuites(d), declared);
    }

    function testZoltuLocalDeployLeavesTheDeclaredSuitesUnchanged() external {
        DeployDeclaration memory d = chainedDeclaration();
        bytes memory declared = declaredSuites(d);
        DeploySuite memory subject = d.candidates[0].snapshot;

        address[] memory deployed =
            LibRainDeployZoltuMechanism.deployLocally(d, LibRainDeployDeclaration.emptyIndex(), vm, subject);

        assertEq(deployed[0].code, type(MockDeployable).runtimeCode);
        assertEq(chainedAt("c@0_0_1").code, type(MockDeployable).runtimeCode);
        assertEq(declaredSuites(d), declared);
    }

    function testLocalPerNetworkDeployOccupiesNoAddressOnANetworkItRecordsNothingOn() external {
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](1);
        recorded[0] = mockNetwork(42161);
        DeploySuite memory declared = mockSuite("p", recorded);
        declared.dependencies = deps(dep(address(0), hex"00"));
        DeploySuite memory local = copy(declared);
        local.networks = mockRelease().networks;

        vm.expectRevert(abi.encodeWithSelector(UnknownDependency.selector, "p", address(0)));
        this.deployLocallyOf(suites(declared), local);
    }
}
