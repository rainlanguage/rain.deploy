// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {EncodableDeploySuite, LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {LibLazyBytes} from "../../../src/lib/LibLazyBytes.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DeploySuite, UnrecordedOnNetwork} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";
import {LibMockNetworkRecord, MockNetworkDeploy} from "../../lib/LibMockNetworkRecord.sol";
import {LibRainDeployZoltuMechanism, ZOLTU_MECHANISM_ID} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {
    LibMockCreate2Mechanism,
    MOCK_CREATE2_FACTORY,
    MOCK_CREATE2_MECHANISM_ID,
    MOCK_CREATE2_SALT,
    MockCreate2Mechanism,
    MockCreate2NetworkUndeclared,
    MockCreate2NetworkUnfrozen
} from "../../lib/LibMockCreate2Mechanism.sol";
import {IMockMechanismProbe, MOCK_MECHANISM_PROBE} from "../../lib/LibMockMechanismProbe.sol";
import {MockCreate2Deploy} from "../../concrete/MockCreate2Deploy.sol";
import {MockCreate2Factory} from "../../concrete/MockCreate2Factory.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";

/// @title RainDeploySuitesBaseMockMechanismTest
/// @notice Every mechanism step dispatches to the claiming non-Zoltu handler, and the base helpers read through it.
contract RainDeploySuitesBaseMockMechanismTest is Test {
    event MockCreate2Verification(string[] networks, string suite, address[] deployed);

    MockCreate2Deploy internal sDeploy;

    function setUp() external {
        sDeploy = new MockCreate2Deploy();
    }

    function create2Address(bytes32 salt) internal pure returns (address) {
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xff), MOCK_CREATE2_FACTORY, salt, keccak256(type(MockDeployable).creationCode)
                        )
                    )
                )
            )
        );
    }

    function networkAddress(uint256 chainId) internal pure returns (address) {
        return create2Address(keccak256(abi.encode(MOCK_CREATE2_SALT, abi.encode(chainId))));
    }

    function network(uint256 chainId, address recorded) internal pure returns (MockNetworkDeploy memory) {
        return MockNetworkDeploy({chainId: chainId, data: abi.encode(chainId), deployedAddress: recorded});
    }

    /// `suite` on exactly `networks`, both in its payload and in `suite.networks`.
    function withNetworks(DeploySuite memory suite, MockNetworkDeploy[] memory networks)
        internal
        view
        returns (DeploySuite memory)
    {
        MockCreate2Mechanism memory mechanism = LibMockCreate2Mechanism.decode(suite);
        mechanism.networks = networks;
        DeploySuite memory changed = LibEncodableDeploySuite.lazy(
            abi.decode(abi.encode(LibEncodableDeploySuite.encodable(suite)), (EncodableDeploySuite))
        );
        changed.mechanismData = LibLazyBytes.inlined(LibMockCreate2Mechanism.encode(mechanism));
        changed.networks = LibMockCreate2Mechanism.networkNames(networks);
        return changed;
    }

    /// The release at one address on each of its networks.
    function singleSuite() internal view returns (DeploySuite memory) {
        DeploySuite memory suite = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        MockCreate2Mechanism memory mechanism = LibMockCreate2Mechanism.decode(suite);
        mechanism.perNetwork = false;
        mechanism.networks = new MockNetworkDeploy[](0);
        suite.mechanismData = LibLazyBytes.inlined(LibMockCreate2Mechanism.encode(mechanism));
        suite.storedDeployedAddress = create2Address(MOCK_CREATE2_SALT);
        return suite;
    }

    function arbitrumAndPolygon() internal pure returns (string[] memory) {
        string[] memory networks = new string[](2);
        networks[0] = LibRainDeploy.ARBITRUM_ONE;
        networks[1] = LibRainDeploy.POLYGON;
        return networks;
    }

    function testDeployedAddressIsTheMechanismsPerNetwork() external view {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        assertEq(
            sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(release), 42161), networkAddress(42161)
        );
        assertEq(sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(release), 137), networkAddress(137));
        assertTrue(networkAddress(42161) != networkAddress(137));
        assertTrue(networkAddress(42161) != LibRainDeploy.zoltuAddress(type(MockDeployable).creationCode));
    }

    function testDeployedAddressRefusesANetworkTheMechanismLacks() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        vm.expectRevert(abi.encodeWithSelector(MockCreate2NetworkUndeclared.selector, release.suite, uint256(8453)));
        sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(release), 8453);
    }

    /// The same suite carrying the Zoltu id goes to Zoltu, declared beside the mock.
    function testZoltuIdDispatchesToZoltuBesideTheMock() external view {
        DeploySuite memory suite = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        suite.mechanismData = LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData());
        suite.storedDeployedAddress = address(0x1234);
        assertEq(sDeploy.externalMechanismOf(sDeploy.externalMockRelease()), MOCK_CREATE2_MECHANISM_ID);
        assertEq(sDeploy.externalMechanismOf(LibEncodableDeploySuite.encodable(suite)), ZOLTU_MECHANISM_ID);
        assertEq(
            sDeploy.externalDeployedAddress(LibEncodableDeploySuite.encodable(suite), 42161),
            LibRainDeploy.zoltuAddress(suite.creationCode.get())
        );
        assertEq(sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(suite), 42161), address(0x1234));
        assertEq(
            sDeploy.externalDeployStepData(LibEncodableDeploySuite.encodable(suite), 42161), suite.creationCode.get()
        );
    }

    /// `deployedAddresses` and `recordedAddresses` are one entry per `suite.networks` entry, in its order, each read
    /// through its own hook.
    function testAddressListsFollowTheSuitesNetworkOrder() external view {
        MockNetworkDeploy[] memory networks = new MockNetworkDeploy[](3);
        networks[0] = network(137, address(0xa1));
        networks[1] = network(8453, address(0xa2));
        networks[2] = network(42161, address(0xa3));
        DeploySuite memory suite = withNetworks(LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease()), networks);
        address[] memory deployed = sDeploy.externalDeployedAddresses(LibEncodableDeploySuite.encodable(suite));
        (bool[] memory isRecorded, address[] memory recorded) =
            sDeploy.externalRecordedAddresses(LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed.length, 3);
        assertEq(isRecorded.length, 3);
        assertEq(recorded.length, 3);
        for (uint256 i = 0; i < 3; i++) {
            assertEq(deployed[i], networkAddress(networks[i].chainId));
            assertTrue(isRecorded[i]);
            assertEq(recorded[i], networks[i].deployedAddress);
        }
    }

    /// A one-address suite answers its one address for every network it lists.
    function testAddressListsOfASingleAddressSuiteRepeatItsAddress() external view {
        DeploySuite memory suite = singleSuite();
        suite.storedDeployedAddress = address(0xb1);
        address[] memory deployed = sDeploy.externalDeployedAddresses(LibEncodableDeploySuite.encodable(suite));
        (bool[] memory isRecorded, address[] memory recorded) =
            sDeploy.externalRecordedAddresses(LibEncodableDeploySuite.encodable(suite));
        assertEq(deployed.length, 2);
        assertEq(isRecorded.length, 2);
        assertEq(recorded.length, 2);
        for (uint256 i = 0; i < 2; i++) {
            assertEq(deployed[i], create2Address(MOCK_CREATE2_SALT));
            assertTrue(isRecorded[i]);
            assertEq(recorded[i], address(0xb1));
        }
    }

    function testRecordedAddressIsTheMechanismsPerNetwork() external view {
        MockNetworkDeploy[] memory networks = new MockNetworkDeploy[](1);
        networks[0] = network(42161, address(0xc1));
        DeploySuite memory suite = withNetworks(LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease()), networks);
        assertEq(sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(suite), 42161), address(0xc1));
    }

    /// The release cut on Arbitrum One alone, listing Polygon too.
    function partlyRecorded() internal view returns (DeploySuite memory) {
        MockNetworkDeploy[] memory networks = new MockNetworkDeploy[](1);
        networks[0] = network(42161, networkAddress(42161));
        DeploySuite memory suite = withNetworks(LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease()), networks);
        suite.networks = arbitrumAndPolygon();
        return suite;
    }

    function testRecordedAddressesFlagAListedNetworkTheMechanismRecordsNothingOn() external view {
        (bool[] memory isRecorded, address[] memory recorded) =
            sDeploy.externalRecordedAddresses(LibEncodableDeploySuite.encodable(partlyRecorded()));
        assertEq(isRecorded.length, 2);
        assertEq(recorded.length, 2);
        assertTrue(isRecorded[0]);
        assertEq(recorded[0], networkAddress(42161));
        assertFalse(isRecorded[1]);
    }

    function testRecordedAddressRefusesANetworkTheMechanismRecordsNothingOn() external {
        DeploySuite memory suite = partlyRecorded();
        assertEq(
            sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(suite), 42161), networkAddress(42161)
        );
        vm.expectRevert(abi.encodeWithSelector(UnrecordedOnNetwork.selector, suite.suite, uint256(137)));
        sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(suite), 137);
    }

    function testDeployStepRunsTheMechanismsStepWithItsData() external {
        vm.etch(MOCK_CREATE2_FACTORY, type(MockCreate2Factory).runtimeCode);
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        bytes memory data = sDeploy.externalDeployStepData(LibEncodableDeploySuite.encodable(release), 137);
        assertEq(
            data,
            abi.encode(
                MOCK_CREATE2_FACTORY,
                keccak256(abi.encode(MOCK_CREATE2_SALT, abi.encode(uint256(137)))),
                release.creationCode.get()
            )
        );
        LocalForkVm forkVm = new LocalForkVm();
        address deployed = sDeploy.externalRunDeployStep(
            Vm(address(forkVm)), LibEncodableDeploySuite.encodable(release), LibRainDeploy.POLYGON, address(this), data
        );
        assertEq(deployed, networkAddress(137));
        assertEq(MockDeployable(deployed).sValue(), 42);
    }

    function testDeployStepLocallyRunsAgainstWhatTheMechanismPlacesForIt() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        assertEq(MOCK_CREATE2_FACTORY.code.length, 0);
        vm.chainId(137);
        address deployed = sDeploy.externalDeployStepDataLocally(
            vm, LibEncodableDeploySuite.encodable(release), LibRainDeploy.POLYGON, 137
        );
        assertEq(deployed, networkAddress(137));
        assertEq(MockDeployable(deployed).sValue(), 42);
        assertEq(MOCK_CREATE2_FACTORY.code, type(MockCreate2Factory).runtimeCode);
    }

    function testDeployLocallyDeploysOnlyThatNetworksAddress() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        uint256 state = vm.snapshotState();
        address arbitrum =
            sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(release), LibRainDeploy.ARBITRUM_ONE);
        assertEq(arbitrum, networkAddress(42161));
        assertEq(MockDeployable(arbitrum).sValue(), 42);
        assertEq(networkAddress(137).code.length, 0);
        assertTrue(vm.revertToState(state));
        address polygon =
            sDeploy.externalDeployLocally(vm, LibEncodableDeploySuite.encodable(release), LibRainDeploy.POLYGON);
        assertEq(polygon, networkAddress(137));
        assertEq(MockDeployable(polygon).sValue(), 42);
        assertEq(networkAddress(42161).code.length, 0);
    }

    function testDeployLocallyOnChainDeploysOnlyThatNetworksAddress() external {
        vm.chainId(137);
        sDeploy.externalDeployLocallyOnChain(vm, sDeploy.externalMockRelease(), LibRainDeploy.POLYGON);
        assertEq(networkAddress(137).code, type(MockDeployable).runtimeCode);
        assertEq(networkAddress(42161).code.length, 0);
    }

    function testDeployLocallyOnChainOfASingleAddressSuiteDeploysItsAddress() external {
        vm.chainId(137);
        sDeploy.externalDeployLocallyOnChain(
            vm, LibEncodableDeploySuite.encodable(singleSuite()), LibRainDeploy.POLYGON
        );
        assertEq(create2Address(MOCK_CREATE2_SALT).code, type(MockDeployable).runtimeCode);
    }

    /// The release under a key the declaration does not hold, so only the call under test probes for it.
    function undeclaredRelease() internal view returns (DeploySuite memory) {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        release.suite = "mock-create-two@0_0_2";
        return release;
    }

    /// The mock reads its own records under the root in its payload, appending them in order.
    function testAddRecordedNetworksAppendsTheMechanismsOwnRecords() external {
        string memory root = "test/generated-snapshot/mock-create2-recorded";
        //forge-lint: disable-next-line(unsafe-cheatcode)
        try vm.removeDir(root, true) {} catch {}
        MockNetworkDeploy[] memory recorded = new MockNetworkDeploy[](2);
        recorded[0] = network(8453, networkAddress(8453));
        recorded[1] = network(56, networkAddress(56));
        sDeploy.setMockRecordRoot(root);
        DeploySuite memory release = undeclaredRelease();
        LibMockNetworkRecord.write(vm, root, release.suite, recorded);
        vm.expectCall(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(IMockMechanismProbe.addRecordedNetworks, (MOCK_CREATE2_MECHANISM_ID, release.suite)),
            1
        );
        DeploySuite memory frozen = LibEncodableDeploySuite.lazy(
            sDeploy.externalAddRecordedNetworks(LibEncodableDeploySuite.encodable(release))
        );
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);
        assertEq(frozen.networks.length, 4);
        assertEq(frozen.networks[2], LibRainDeploy.BASE);
        assertEq(frozen.networks[3], LibRainDeploy.BSC);
        assertEq(sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(frozen), 8453), networkAddress(8453));
        assertEq(sDeploy.externalRecordedAddress(LibEncodableDeploySuite.encodable(frozen), 56), networkAddress(56));
    }

    /// Without a record root the mock adds nothing, but the hook still runs.
    function testAddRecordedNetworksWithoutRecordsAddsNothing() external {
        DeploySuite memory release = undeclaredRelease();
        vm.expectCall(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(IMockMechanismProbe.addRecordedNetworks, (MOCK_CREATE2_MECHANISM_ID, release.suite)),
            1
        );
        DeploySuite memory frozen = LibEncodableDeploySuite.lazy(
            sDeploy.externalAddRecordedNetworks(LibEncodableDeploySuite.encodable(release))
        );
        assertEq(
            keccak256(abi.encode(LibEncodableDeploySuite.encodable(frozen))),
            keccak256(abi.encode(LibEncodableDeploySuite.encodable(release)))
        );
    }

    function testCheckOnChainIsTheMechanisms() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        vm.expectCall(
            MOCK_MECHANISM_PROBE,
            abi.encodeCall(
                IMockMechanismProbe.checkOnChain,
                (MOCK_CREATE2_MECHANISM_ID, release.suite, LibRainDeploy.POLYGON, uint256(137), address(0xbeac))
            ),
            1
        );
        sDeploy.externalCheckOnChain(
            LibEncodableDeploySuite.encodable(release), LibRainDeploy.POLYGON, 137, address(0xbeac)
        );
    }

    function testCheckOnChainRefusalPropagates() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        vm.mockCallRevert(MOCK_MECHANISM_PROBE, abi.encodeWithSelector(IMockMechanismProbe.checkOnChain.selector), "no");
        vm.expectRevert(bytes("no"));
        sDeploy.externalCheckOnChain(
            LibEncodableDeploySuite.encodable(release), LibRainDeploy.POLYGON, 137, address(0xbeac)
        );
    }

    function testCheckNetworkFrozenRefusesANetworkTheReleaseLacks() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        sDeploy.externalCheckNetworkFrozen(
            LibEncodableDeploySuite.encodable(release), LibRainDeploy.POLYGON, 137, address(0xe1)
        );
        vm.expectRevert(
            abi.encodeWithSelector(
                MockCreate2NetworkUnfrozen.selector, release.suite, LibRainDeploy.BASE, address(0xe1)
            )
        );
        sDeploy.externalCheckNetworkFrozen(
            LibEncodableDeploySuite.encodable(release), LibRainDeploy.BASE, 8453, address(0xe1)
        );
    }

    /// `checkNetworksFrozen` checks each broadcast network the suite lists, at its recorded address.
    function testCheckNetworksFrozenNamesTheUnfrozenNetworksRecordedAddress() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        MockNetworkDeploy[] memory networks = new MockNetworkDeploy[](3);
        networks[0] = network(42161, networkAddress(42161));
        networks[1] = network(137, networkAddress(137));
        networks[2] = network(8453, address(0xf1));
        DeploySuite memory onNetworks =
            withNetworks(LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease()), networks);
        string[] memory names = new string[](3);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        names[1] = LibRainDeploy.POLYGON;
        names[2] = LibRainDeploy.BASE;
        vm.expectRevert(
            abi.encodeWithSelector(
                MockCreate2NetworkUnfrozen.selector, release.suite, LibRainDeploy.BASE, address(0xf1)
            )
        );
        sDeploy.externalCheckNetworksFrozen(
            LibEncodableDeploySuite.encodable(release), LibEncodableDeploySuite.encodable(onNetworks), names
        );
    }

    /// A broadcast network the suite does not list is not checked, and the listed ones pass.
    function testCheckNetworksFrozenSkipsNetworksTheSuiteDoesNotList() external view {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        string[] memory names = new string[](3);
        names[0] = LibRainDeploy.BASE;
        names[1] = LibRainDeploy.ARBITRUM_ONE;
        names[2] = LibRainDeploy.POLYGON;
        sDeploy.externalCheckNetworksFrozen(
            LibEncodableDeploySuite.encodable(release), LibEncodableDeploySuite.encodable(release), names
        );
    }

    function testCheckNetworksFrozenOfASingleAddressSuiteChecksNothing() external view {
        string[] memory names = new string[](1);
        names[0] = LibRainDeploy.BASE;
        sDeploy.externalCheckNetworksFrozen(
            sDeploy.externalMockRelease(), LibEncodableDeploySuite.encodable(singleSuite()), names
        );
    }

    function testCheckNetworksFrozenRefusesAListedNetworkTheSuiteRecordsNothingOn() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        DeploySuite memory onNetworks = partlyRecorded();
        vm.expectRevert(abi.encodeWithSelector(UnrecordedOnNetwork.selector, onNetworks.suite, uint256(137)));
        sDeploy.externalCheckNetworksFrozen(
            LibEncodableDeploySuite.encodable(release),
            LibEncodableDeploySuite.encodable(onNetworks),
            arbitrumAndPolygon()
        );
    }

    /// The mechanism's verification log replaces the Zoltu verify commands.
    function testLogVerificationIsTheMechanisms() external {
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        address[] memory deployed = new address[](2);
        deployed[0] = networkAddress(42161);
        deployed[1] = networkAddress(137);
        LocalForkVm forkVm = new LocalForkVm();
        vm.expectCall(address(forkVm), abi.encodeWithSignature("toString(address)", deployed[0]), 0);
        vm.expectEmit(address(sDeploy));
        emit MockCreate2Verification(arbitrumAndPolygon(), release.suite, deployed);
        sDeploy.externalLogVerification(
            Vm(address(forkVm)), arbitrumAndPolygon(), LibEncodableDeploySuite.encodable(release), deployed
        );
    }

    /// The mechanism's snapshot writer runs, and the released-lib expression reads what it wrote.
    function testWriteSuiteSnapshotAndReleasedMechanismDataAreTheMechanisms() external {
        string memory root = "test/generated-snapshot/mock-create2";
        //forge-lint: disable-next-line(unsafe-cheatcode)
        try vm.removeDir(root, true) {} catch {}
        DeploySuite memory release = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        string memory path = sDeploy.externalWriteSuiteSnapshot(
            vm,
            root,
            "0_0_1",
            "MockDeployable",
            "LicenseRef-DCL-1.0",
            "Copyright",
            LibEncodableDeploySuite.encodable(release)
        );
        string memory record = vm.readFile(path);
        string memory expression = sDeploy.externalReleasedMechanismData(vm, path, "V0_0_1");
        DeploySuite memory zoltu = LibEncodableDeploySuite.lazy(sDeploy.externalMockRelease());
        zoltu.mechanismData = LibLazyBytes.inlined(LibRainDeployZoltuMechanism.mechanismData());
        vm.etch(LibRainDeploy.zoltuAddress(zoltu.creationCode.get()), hex"");
        vm.resetNonce(LibRainDeploy.zoltuAddress(zoltu.creationCode.get()));
        string memory zoltuPath = sDeploy.externalWriteSuiteSnapshot(
            vm,
            root,
            "0_0_2",
            "MockDeployable",
            "LicenseRef-DCL-1.0",
            "Copyright",
            LibEncodableDeploySuite.encodable(zoltu)
        );
        string memory zoltuExpression = sDeploy.externalReleasedMechanismData(vm, zoltuPath, "V0_0_2");
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(root, true);
        assertTrue(
            vm.contains(
                record,
                string.concat(
                    "bytes constant MECHANISM_DATA = hex\"",
                    vm.replace(vm.toString(release.mechanismData.get()), "0x", ""),
                    "\";"
                )
            )
        );
        assertEq(expression, "V0_0_1_MECHANISM_DATA");
        assertEq(zoltuExpression, "LibRainDeployZoltuMechanism.mechanismData()");
    }
}
