// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DependencyCycle,
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    ExternalDeployment,
    UnknownDependency
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, NetworkDependency} from "../../../src/lib/LibRainDeploy.sol";
import {
    DeploySuiteIndex,
    LibRainDeployDeclaration,
    LocalDeployContext
} from "../../../src/lib/LibRainDeployDeclaration.sol";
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
        d.externalDeployments[0] = ExternalDeployment({
            deployedAddress: EXTERNAL, codeHash: keccak256(hex"ee"), runtimeCode: LibLazyBytes.inlined(hex"ee")
        });
        return d;
    }

    /// Releases `released` followed by `more`.
    function declarationOf(DeploySuite[] memory released, DeploySuite[] memory more)
        internal
        pure
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d = declaration();
        d.released = new DeploySuite[](released.length + more.length);
        for (uint256 i = 0; i < released.length; i++) {
            d.released[i] = released[i];
        }
        for (uint256 i = 0; i < more.length; i++) {
            d.released[released.length + i] = more[i];
        }
        return d;
    }

    function closureOf(
        EncodableDeploySuite[] memory encodedReleased,
        EncodableDeploySuite[] memory encodedMore,
        EncodableDeploySuite memory encodedSuite
    ) public view returns (DeployDependency[] memory) {
        DeploySuite[] memory released = LibEncodableDeploySuite.lazy(encodedReleased);
        DeploySuite[] memory more = LibEncodableDeploySuite.lazy(encodedMore);
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declarationOf(released, more);
        return LibRainDeployDeclaration.dependencyClosure(
            LocalDeployContext({
                d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: LibRainDeploy.ARBITRUM_ONE
            }),
            suite,
            LibRainDeployDeclaration.recordedOnly(d, suite)
        );
    }

    function closureOn(
        string memory network,
        EncodableDeploySuite[] memory encodedReleased,
        EncodableDeploySuite[] memory encodedMore,
        EncodableDeploySuite memory encodedSuite
    ) public view returns (DeployDependency[] memory) {
        DeploySuite[] memory released = LibEncodableDeploySuite.lazy(encodedReleased);
        DeploySuite[] memory more = LibEncodableDeploySuite.lazy(encodedMore);
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declarationOf(released, more);
        return LibRainDeployDeclaration.dependencyClosure(
            LocalDeployContext({d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: network}),
            suite,
            LibRainDeployDeclaration.recordedOnly(d, suite)
        );
    }

    function deployLocallyOf(
        EncodableDeploySuite[] memory encodedReleased,
        EncodableDeploySuite memory encodedSuite,
        string memory network
    ) external returns (address) {
        DeploySuite[] memory released = LibEncodableDeploySuite.lazy(encodedReleased);
        DeploySuite memory suite = encodedSuite.lazy();
        DeployDeclaration memory d = declarationOf(new DeploySuite[](0), released);
        return LibMockCreate2Mechanism.deployLocally(
            LocalDeployContext({d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: network}), suite
        );
    }

    function dep(address at, bytes memory code) internal pure returns (DeployDependency memory) {
        return DeployDependency({deployedAddress: at, codeHash: keccak256(code)});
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
        suite.networks = new string[](1);
        suite.networks[0] = LibRainDeploy.ARBITRUM_ONE;
        suite.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(dependencies, suite.networks));
        return suite;
    }

    function leafAt(string memory key, address at) internal pure returns (DeploySuite memory) {
        return suiteAt(key, at, new DeployDependency[](0));
    }

    function releaseDependingOn(DeployDependency[] memory dependencies) internal view returns (DeploySuite memory) {
        DeploySuite memory release = mockRelease();
        release.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(dependencies, release.networks));
        return release;
    }

    function uncatalogued() internal pure returns (DeploySuite memory) {
        DeploySuite memory suite = leafAt("uncatalogued", A);
        suite.networks[0] = "not-a-network";
        return suite;
    }

    function copy(DeploySuite memory suite) internal view returns (DeploySuite memory) {
        return LibEncodableDeploySuite.lazy(
            abi.decode(abi.encode(LibEncodableDeploySuite.encodable(suite)), (EncodableDeploySuite))
        );
    }

    function assertClosure(DeployDependency[] memory actual, DeployDependency[] memory expected) internal pure {
        assertEq(abi.encode(actual), abi.encode(expected));
    }

    function checkRefused(
        bytes memory err,
        DeploySuite[] memory released,
        DeploySuite[] memory more,
        DeploySuite memory suite
    ) internal {
        vm.expectRevert(err);
        this.closureOf(
            LibEncodableDeploySuite.encodable(released),
            LibEncodableDeploySuite.encodable(more),
            LibEncodableDeploySuite.encodable(suite)
        );
    }

    function testClosureAppendsTransitiveDependenciesThroughEveryHopEndingAtAnExternal() external view {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(A, hex"aa")));
        DeploySuite memory a = suiteAt("a", A, deps(dep(B, hex"bb")));
        DeploySuite memory b = suiteAt("b", B, deps(dep(EXTERNAL, hex"ee")));

        assertClosure(
            closureOf(
                LibEncodableDeploySuite.encodable(suites(a, b)),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            ),
            deps(dep(A, hex"aa"), dep(B, hex"bb"), dep(EXTERNAL, hex"ee"))
        );
    }

    function testClosureTakesEverySuiteAtOneAddressInDeclaredOrder() external view {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(A, hex"aa")));
        DeploySuite memory earlier = suiteAt("a@0_0_1", A, deps(dep(B, hex"bb")));
        DeploySuite memory later = suiteAt("a@0_0_2", A, deps(dep(EXTERNAL, hex"ee")));

        assertClosure(
            closureOf(
                LibEncodableDeploySuite.encodable(suites(earlier, leafAt("b", B))),
                LibEncodableDeploySuite.encodable(suites(subject, later)),
                LibEncodableDeploySuite.encodable(subject)
            ),
            deps(dep(A, hex"aa"), dep(B, hex"bb"), dep(EXTERNAL, hex"ee"))
        );
    }

    function testClosureKeepsTheFirstEntryAtEachAddressInDeclaredOrder() external view {
        DeploySuite memory subject =
            suiteAt("subject", SUBJECT, deps(dep(A, hex"a1"), dep(B, hex"b1"), dep(A, hex"a2")));
        DeploySuite memory a = suiteAt("a", A, deps(dep(B, hex"b2")));

        assertClosure(
            closureOf(
                LibEncodableDeploySuite.encodable(suites(a, leafAt("b", B))),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            ),
            deps(dep(A, hex"a1"), dep(B, hex"b1"))
        );
    }

    function testClosureReachesAPerNetworkSuiteThroughTheAddressItRecordsOnEachNetwork() external view {
        address first = mockNetwork(42161).deployedAddress;
        address later = mockNetwork(137).deployedAddress;
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(first, hex"70"), dep(later, hex"71")));

        assertClosure(
            closureOf(
                LibEncodableDeploySuite.encodable(suites(releaseDependingOn(deps(dep(B, hex"bb"))), leafAt("b", B))),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            ),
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
        suite.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(dependencies, suite.networks));
        return suite;
    }

    function testClosureSkipsTheNetworksAnUnreachedSuiteRecordsNothingOn() external view {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(B, hex"bb")));

        assertClosure(
            closureOf(
                LibEncodableDeploySuite.encodable(
                    suites(partlyRecorded("p@0_0_1", deps(dep(A, hex"aa"))), leafAt("b", B))
                ),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            ),
            deps(dep(B, hex"bb"))
        );
    }

    function testClosureReachesAPartlyRecordedSuiteThroughTheNetworkItRecords() external view {
        address first = mockNetwork(42161).deployedAddress;
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(dep(first, hex"70")));

        assertClosure(
            closureOf(
                LibEncodableDeploySuite.encodable(
                    suites(partlyRecorded("p@0_0_1", deps(dep(B, hex"bb"))), leafAt("b", B))
                ),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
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
            closureOf(
                LibEncodableDeploySuite.encodable(suites(zero, leafAt("b", B))),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            ),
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

        assertEq(
            closureOf(
                LibEncodableDeploySuite.encodable(suites(uncatalogued())),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            )
            .length,
            0
        );
        this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(suites(uncatalogued(), subject)),
            LibEncodableDeploySuite.encodable(subject),
            LibRainDeploy.ARBITRUM_ONE
        );
        assertEq(subject.storedDeployedAddress.code, subject.storedRuntimeCode.get());

        subject.dependencies =
            LibLazyBytes.inlined(LibRainDeploy.onNetworks(deps(dep(EXTERNAL, hex"ee")), subject.networks));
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
            LocalDeployContext({d: d, index: index, vm: vm, network: LibRainDeploy.ARBITRUM_ONE}),
            suite,
            LibRainDeployDeclaration.recordedOnly(d, suite)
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

        for (uint256 i = 1; i < d.released.length; i++) {
            assertEq(closureOver(d, index, d.released[i]).length, 0);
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
                LocalDeployContext({
                    d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: LibRainDeploy.ARBITRUM_ONE
                }),
                subject,
                LibRainDeployDeclaration.recordedOnly(d, subject)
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
        suite.creationCode = LibLazyBytes.inlined(chainedCreationCode(key));
        suite.storedRuntimeCode = LibLazyBytes.inlined(type(MockDeployable).runtimeCode);
        suite.storedBytecodeHash = keccak256(type(MockDeployable).runtimeCode);
        return suite;
    }

    /// `subject` reaches `a`, whose dependency reaches release `b`, whose dependency is release `c`: past the
    /// subject's own, every closure entry is one of the declaration's own dependencies.
    function chainedDeclaration() internal pure returns (DeployDeclaration memory) {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, deps(chainedDep("a")));
        subject.creationCode = LibLazyBytes.inlined(type(MockDeployable).creationCode);
        return declarationOf(
            suites(
                chainedSuite("b@0_0_1", deps(chainedDep("c@0_0_1"))), chainedSuite("c@0_0_1", new DeployDependency[](0))
            ),
            suites(subject, chainedSuite("a", deps(chainedDep("b@0_0_1"))))
        );
    }

    function declaredSuites(DeployDeclaration memory d) internal view returns (bytes memory) {
        return abi.encode(LibEncodableDeploySuite.encodable(d.released));
    }

    function testClosureLeavesTheDeclaredSuitesUnchanged() external view {
        DeployDeclaration memory d = chainedDeclaration();
        bytes memory declared = declaredSuites(d);
        DeploySuite memory subject = d.released[2];

        assertClosure(
            LibRainDeployDeclaration.dependencyClosure(
                LocalDeployContext({
                    d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: LibRainDeploy.ARBITRUM_ONE
                }),
                subject,
                LibRainDeployDeclaration.recordedOnly(d, subject)
            ),
            deps(chainedDep("a"), chainedDep("b@0_0_1"), chainedDep("c@0_0_1"))
        );
        assertEq(declaredSuites(d), declared);
    }

    function testPlacingTheClosureLeavesTheDeclaredSuitesUnchanged() external {
        DeployDeclaration memory d = chainedDeclaration();
        bytes memory declared = declaredSuites(d);
        DeploySuite memory subject = d.released[2];

        LibRainDeployDeclaration.etchDependencyClosure(
            LocalDeployContext({
                d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: LibRainDeploy.ARBITRUM_ONE
            }),
            subject,
            LibRainDeployDeclaration.recordedOnly(d, subject)
        );

        assertEq(chainedAt("a").code, type(MockDeployable).runtimeCode);
        assertEq(chainedAt("b@0_0_1").code, type(MockDeployable).runtimeCode);
        assertEq(chainedAt("c@0_0_1").code, type(MockDeployable).runtimeCode);
        assertEq(declaredSuites(d), declared);
    }

    function testZoltuLocalDeployLeavesTheDeclaredSuitesUnchanged() external {
        DeployDeclaration memory d = chainedDeclaration();
        bytes memory declared = declaredSuites(d);
        DeploySuite memory subject = d.released[2];

        address deployed = LibRainDeployZoltuMechanism.deployLocally(
            LocalDeployContext({
                d: d, index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: LibRainDeploy.ARBITRUM_ONE
            }),
            subject
        );

        assertEq(deployed.code, type(MockDeployable).runtimeCode);
        assertEq(chainedAt("c@0_0_1").code, type(MockDeployable).runtimeCode);
        assertEq(declaredSuites(d), declared);
    }

    function testLocalPerNetworkDeployOccupiesNoAddressOnANetworkItRecordsNothingOn() external {
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](1);
        recorded[0] = mockNetwork(42161);
        DeploySuite memory declared = mockSuite("p", recorded);
        declared.dependencies =
            LibLazyBytes.inlined(LibRainDeploy.onNetworks(deps(dep(address(0), hex"00")), mockRelease().networks));
        DeploySuite memory local = copy(declared);
        local.networks = mockRelease().networks;

        assertEq(
            this.deployLocallyOf(
                LibEncodableDeploySuite.encodable(suites(declared)),
                LibEncodableDeploySuite.encodable(local),
                LibRainDeploy.POLYGON
            ),
            address(0)
        );

        vm.expectRevert(abi.encodeWithSelector(UnknownDependency.selector, "p", address(0)));
        this.deployLocallyOf(
            LibEncodableDeploySuite.encodable(suites(declared)),
            LibEncodableDeploySuite.encodable(local),
            LibRainDeploy.ARBITRUM_ONE
        );
    }

    function onNetwork(string memory network, DeployDependency[] memory dependencies)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        string[] memory one = new string[](1);
        one[0] = network;
        return LibRainDeploy.onNetworks(dependencies, one);
    }

    function testClosureTakesOnlyTheNetworksOwnEntries() external view {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, new DeployDependency[](0));
        NetworkDependency[] memory declared = new NetworkDependency[](2);
        declared[0] = onNetwork(LibRainDeploy.ARBITRUM_ONE, deps(dep(EXTERNAL, hex"ee")))[0];
        declared[1] = onNetwork(LibRainDeploy.POLYGON, deps(dep(B, hex"bb")))[0];
        subject.dependencies = LibLazyBytes.inlined(declared);

        assertClosure(
            closureOn(
                LibRainDeploy.ARBITRUM_ONE,
                LibEncodableDeploySuite.encodable(suites(leafAt("b", B))),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            ),
            deps(dep(EXTERNAL, hex"ee"))
        );
        assertClosure(
            closureOn(
                LibRainDeploy.POLYGON,
                LibEncodableDeploySuite.encodable(suites(leafAt("b", B))),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            ),
            deps(dep(B, hex"bb"))
        );
        assertEq(
            closureOn(
                LibRainDeploy.BASE,
                LibEncodableDeploySuite.encodable(suites(leafAt("b", B))),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            )
            .length,
            0
        );
    }

    function testClosureFollowsAReachedSuiteOnlyThroughItsEntriesOnTheSameNetwork() external view {
        DeploySuite memory subject = suiteAt("subject", SUBJECT, new DeployDependency[](0));
        string[] memory both = new string[](2);
        both[0] = LibRainDeploy.ARBITRUM_ONE;
        both[1] = LibRainDeploy.POLYGON;
        subject.networks = both;
        subject.dependencies = LibLazyBytes.inlined(LibRainDeploy.onNetworks(deps(dep(A, hex"aa")), both));
        DeploySuite memory a = suiteAt("a", A, new DeployDependency[](0));
        a.networks = both;
        a.dependencies = LibLazyBytes.inlined(onNetwork(LibRainDeploy.POLYGON, deps(dep(B, hex"bb"))));

        assertClosure(
            closureOn(
                LibRainDeploy.ARBITRUM_ONE,
                LibEncodableDeploySuite.encodable(suites(a, leafAt("b", B))),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            ),
            deps(dep(A, hex"aa"))
        );
        assertClosure(
            closureOn(
                LibRainDeploy.POLYGON,
                LibEncodableDeploySuite.encodable(suites(a, leafAt("b", B))),
                LibEncodableDeploySuite.encodable(suites(subject)),
                LibEncodableDeploySuite.encodable(subject)
            ),
            deps(dep(A, hex"aa"), dep(B, hex"bb"))
        );
    }
}
