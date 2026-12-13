// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {
    DeployDependency,
    NetworkDependency,
    DeployStepRow,
    LibRainDeploy,
    NetworkDeploys,
    SupportedNetwork
} from "../../../src/lib/LibRainDeploy.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockDeployable} from "../../concrete/MockDeployable.sol";

/// @title LibRainDeployDeployStepsToNetworksTest
/// @notice Every row of a batch deploys in order on each network's one fork.
contract LibRainDeployDeployStepsToNetworksTest is Test {
    /// Thrown when a step the batch must not reach is reached.
    error DeployStepWasReached();

    /// The local fork Vm the batch forks with.
    LocalForkVm internal sForkVm;

    /// The network each step call was handed, in call order.
    string[] internal sStepNetworks;

    /// The address each step call etched, in call order.
    address[] internal sStepTargets;

    /// The deployer's nonce on the selected fork as each step call began, in call order.
    uint256[] internal sStepNonces;

    /// Deploys the local fork Vm.
    function setUp() external {
        sForkVm = new LocalForkVm();
    }

    /// A step that reverts if reached.
    /// @return Never returns.
    function unreachableDeployStep(Vm, string memory, address, bytes memory) internal pure returns (address) {
        revert DeployStepWasReached();
    }

    /// Records the network and the step data's address, then etches `hex"00"` there and reports it.
    /// @param network The network the step is handed.
    /// @param stepData The address to etch, encoded.
    /// @return The etched address.
    function recordingEtchingDeployStep(Vm, string memory network, address, bytes memory stepData)
        internal
        returns (address)
    {
        address target = abi.decode(stepData, (address));
        sStepNetworks.push(network);
        sStepTargets.push(target);
        vm.etch(target, hex"00");
        return target;
    }

    /// Records the deployer's nonce on the selected fork, then deploys through the Zoltu step.
    /// @param stepVm The Vm the batch passes.
    /// @param network The network being deployed to.
    /// @param deployer The address to broadcast as.
    /// @param creationCode The step data.
    /// @return The address the Zoltu factory deployed to.
    function nonceRecordingZoltuDeployStep(
        Vm stepVm,
        string memory network,
        address deployer,
        bytes memory creationCode
    ) internal returns (address) {
        sStepNonces.push(stepVm.getNonce(deployer));
        return LibRainDeploy.zoltuDeployStep(stepVm, network, deployer, creationCode);
    }

    /// The named networks' catalogue entries.
    /// @param first The first network.
    /// @param second The second network.
    /// @return Their catalogue entries.
    function twoNetworks(string memory first, string memory second) internal pure returns (SupportedNetwork[] memory) {
        string[] memory names = new string[](2);
        names[0] = first;
        names[1] = second;
        return LibRainDeploy.declaredNetworkConfigs(names);
    }

    /// A row etching at `target` on every network and expecting `code` there.
    /// @param networksLength How many networks.
    /// @param target The expected address.
    /// @param code The code the row expects at `target`.
    /// @return The row.
    function etchingRow(uint256 networksLength, address target, bytes memory code)
        internal
        pure
        returns (DeployStepRow memory)
    {
        return DeployStepRow({
            deploys: LibRainDeploy.everyNetwork(networksLength, abi.encode(target), target, target),
            expectedCodeHash: keccak256(code)
        });
    }

    /// Rows deploying `MockDeployable` through Zoltu, each at its own address by appending the row index to the
    /// creation code.
    /// @param networksLength How many networks.
    /// @param length How many rows.
    /// @return The rows.
    function mockDeployableRows(uint256 networksLength, uint256 length) internal pure returns (DeployStepRow[] memory) {
        DeployStepRow[] memory rows = new DeployStepRow[](length);
        for (uint256 r = 0; r < length; r++) {
            bytes memory creationCode = abi.encodePacked(type(MockDeployable).creationCode, r);
            address target = LibRainDeploy.zoltuAddress(creationCode);
            rows[r] = DeployStepRow({
                deploys: LibRainDeploy.everyNetwork(networksLength, creationCode, target, target),
                expectedCodeHash: keccak256(type(MockDeployable).runtimeCode)
            });
        }
        return rows;
    }

    /// External wrapper for `LibRainDeploy.deployStepsToNetworks` over the local fork Vm on Arbitrum One.
    /// @param rows The rows.
    /// @return The fork of each network.
    function externalLocalEtchingSteps(DeployStepRow[] memory rows) external returns (uint256[] memory) {
        string[] memory names = new string[](1);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        return LibRainDeploy.deployStepsToNetworks(
            Vm(address(sForkVm)),
            LibRainDeploy.declaredNetworkConfigs(names),
            address(this),
            recordingEtchingDeployStep,
            rows,
            new NetworkDependency[](0)
        );
    }

    /// External wrapper for `LibRainDeploy.deployStepsToNetworks` over the local fork Vm on Arbitrum One then Polygon.
    /// @param reachable Whether the step etches and records rather than reverting if reached.
    /// @param rows The rows.
    /// @param dependencies The declared dependencies.
    /// @return The fork of each network.
    function externalLocalTwoNetworkSteps(
        bool reachable,
        DeployStepRow[] memory rows,
        NetworkDependency[] memory dependencies
    ) external returns (uint256[] memory) {
        return LibRainDeploy.deployStepsToNetworks(
            Vm(address(sForkVm)),
            twoNetworks(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON),
            address(this),
            reachable ? recordingEtchingDeployStep : unreachableDeployStep,
            rows,
            dependencies
        );
    }

    /// External wrapper for `LibRainDeploy.deployStepsToNetworks` through the step that cannot run.
    /// @param networks The networks.
    /// @param rows The rows.
    /// @return The fork of each network.
    function externalUnreachableSteps(SupportedNetwork[] memory networks, DeployStepRow[] memory rows)
        external
        returns (uint256[] memory)
    {
        return LibRainDeploy.deployStepsToNetworks(
            vm, networks, address(this), unreachableDeployStep, rows, new NetworkDependency[](0)
        );
    }

    /// Under broadcast, each row MUST be sent at the nonce the row before it left, on one fork per network.
    function testRowsBroadcastAtAdvancingNoncesOnOneForkPerNetwork() external {
        SupportedNetwork[] memory networks = twoNetworks(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.BASE);
        address deployer = makeAddr("deployStepsToNetworks deployer");
        DeployStepRow[] memory rows = mockDeployableRows(networks.length, 3);

        uint256[] memory forkIds = LibRainDeploy.deployStepsToNetworks(
            vm, networks, deployer, nonceRecordingZoltuDeployStep, rows, new NetworkDependency[](0)
        );

        assertEq(sStepNonces.length, networks.length * rows.length);
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 firstNonce = sStepNonces[i * rows.length];
            for (uint256 r = 1; r < rows.length; r++) {
                assertEq(sStepNonces[i * rows.length + r], firstNonce + r, "row broadcast at a stale nonce");
            }
            vm.selectFork(forkIds[i]);
            assertEq(block.chainid, networks[i].chainId);
            assertEq(vm.getNonce(deployer), firstNonce + rows.length);
            for (uint256 r = 0; r < rows.length; r++) {
                assertEq(rows[r].deploys.expectedAddresses[i].codehash, rows[r].expectedCodeHash);
            }
        }
        (bool forkedMore,) = address(vm).call(abi.encodeWithSignature("selectFork(uint256)", networks.length));
        assertFalse(forkedMore, "the batch forked more than once per network");
    }

    /// A row whose expected address already holds code MUST be skipped and checked against its own code hash, while
    /// the rows either side of it still deploy in order.
    function testRowHoldingCodeIsSkippedAndTheOthersDeploy() external {
        address first = address(0xabc);
        address second = address(0xdef);
        address third = address(0x123);
        vm.etch(second, hex"01");
        DeployStepRow[] memory rows = new DeployStepRow[](3);
        rows[0] = etchingRow(1, first, hex"00");
        rows[1] = etchingRow(1, second, hex"01");
        rows[2] = etchingRow(1, third, hex"00");

        this.externalLocalEtchingSteps(rows);

        assertEq(sStepTargets.length, 2);
        assertEq(sStepTargets[0], first);
        assertEq(sStepTargets[1], third);
        assertEq(first.code, hex"00");
        assertEq(second.code, hex"01");
        assertEq(third.code, hex"00");
    }

    /// A skipped row holding other code than its own code hash MUST be refused, naming that row's hash.
    function testSkippedRowHoldingOtherCodeIsRefused() external {
        address first = address(0xabc);
        address second = address(0xdef);
        vm.etch(second, hex"01");
        DeployStepRow[] memory rows = new DeployStepRow[](2);
        rows[0] = etchingRow(1, first, hex"00");
        rows[1] = etchingRow(1, second, hex"02");

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                LibRainDeploy.ARBITRUM_ONE,
                second,
                keccak256(hex"02"),
                keccak256(hex"01")
            )
        );
        this.externalLocalEtchingSteps(rows);
    }

    /// A later row's unpaired lists or mismatched derived address MUST be refused before any network is forked.
    function testLaterRowRefusedBeforeForking() external {
        SupportedNetwork[] memory networks = twoNetworks(LibRainDeploy.ARBITRUM_ONE, LibRainDeploy.POLYGON);
        DeployStepRow[] memory rows = new DeployStepRow[](2);
        rows[0] = DeployStepRow({
            deploys: LibRainDeploy.everyNetwork(2, hex"", address(0xabc), address(0xabc)), expectedCodeHash: bytes32(0)
        });

        rows[1] = DeployStepRow({
            deploys: NetworkDeploys({
                deployStepData: new bytes[](2), expectedAddresses: new address[](1), derivedAddresses: new address[](2)
            }),
            expectedCodeHash: bytes32(0)
        });
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DeployStepNetworksMismatch.selector, 2, 2, 1, 2));
        this.externalUnreachableSteps(networks, rows);

        rows[1] = DeployStepRow({
            deploys: LibRainDeploy.everyNetwork(2, hex"", address(0xdef), address(0xbad)), expectedCodeHash: bytes32(0)
        });
        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.UnexpectedDeployedAddress.selector, address(0xdef), address(0xbad))
        );
        this.externalUnreachableSteps(networks, rows);

        (bool forked,) = address(vm).call(abi.encodeWithSignature("selectFork(uint256)", uint256(0)));
        assertFalse(forked, "the batch forked a network before refusing a later row");
    }

    /// Each network MUST be forked and selected once and deploy every row in order there, each step handed that
    /// network.
    function testEveryRowDeploysInOrderOnEachNetworksOneFork() external {
        address[] memory targets = new address[](3);
        targets[0] = address(0xabc);
        targets[1] = address(0xdef);
        targets[2] = address(0x123);
        uint256 arbitrumFork = sForkVm.createFork(LibRainDeploy.ARBITRUM_ONE);
        uint256 polygonFork = sForkVm.createFork(LibRainDeploy.POLYGON);
        DeployStepRow[] memory rows = new DeployStepRow[](targets.length);
        for (uint256 r = 0; r < targets.length; r++) {
            sForkVm.etchOnSelect(polygonFork, targets[r], hex"");
            rows[r] = etchingRow(2, targets[r], hex"00");
        }
        vm.expectCall(address(sForkVm), abi.encodeCall(LocalForkVm.createFork, (LibRainDeploy.ARBITRUM_ONE)), 1);
        vm.expectCall(address(sForkVm), abi.encodeCall(LocalForkVm.createFork, (LibRainDeploy.POLYGON)), 1);
        vm.expectCall(address(sForkVm), abi.encodeCall(LocalForkVm.selectFork, (arbitrumFork)), 1);
        vm.expectCall(address(sForkVm), abi.encodeCall(LocalForkVm.selectFork, (polygonFork)), 1);

        this.externalLocalTwoNetworkSteps(true, rows, new NetworkDependency[](0));

        assertEq(sStepNetworks.length, 2 * targets.length);
        assertEq(sStepTargets.length, 2 * targets.length);
        for (uint256 r = 0; r < targets.length; r++) {
            assertEq(sStepNetworks[r], LibRainDeploy.ARBITRUM_ONE);
            assertEq(sStepTargets[r], targets[r]);
            assertEq(sStepNetworks[targets.length + r], LibRainDeploy.POLYGON);
            assertEq(sStepTargets[targets.length + r], targets[r]);
        }
    }

    /// An empty network set MUST be refused, with or without rows.
    function testNoNetworksIsRefused() external {
        for (uint256 length = 0; length < 3; length++) {
            vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoNetworks.selector));
            this.externalUnreachableSteps(new SupportedNetwork[](0), new DeployStepRow[](length));
        }
    }

    /// An empty row set MUST be refused before any network is forked, on one network or two.
    function testNoRowsIsRefusedBeforeForking() external {
        vm.expectCall(address(sForkVm), abi.encodeWithSelector(LocalForkVm.createFork.selector), 0);

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoDeploySteps.selector));
        this.externalLocalEtchingSteps(new DeployStepRow[](0));

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NoDeploySteps.selector));
        this.externalLocalTwoNetworkSteps(false, new DeployStepRow[](0), new NetworkDependency[](0));
    }

    /// A later network holding other code at a row's address MUST be refused, naming that network.
    function testOtherCodeOnALaterNetworkIsRefusedNamingIt() external {
        address target = address(0xabc);
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.ARBITRUM_ONE), target, hex"00");
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.POLYGON), target, hex"01");
        DeployStepRow[] memory rows = new DeployStepRow[](1);
        rows[0] = etchingRow(2, target, hex"00");

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                LibRainDeploy.POLYGON,
                target,
                keccak256(hex"00"),
                keccak256(hex"01")
            )
        );
        this.externalLocalTwoNetworkSteps(false, rows, new NetworkDependency[](0));
    }

    /// `dependency` declared with the hash of `hex"00"` on each of `names`.
    /// @param dependency The dependency's address.
    /// @param names The networks it is declared on.
    /// @return The declarations.
    function declaredOn(address dependency, string[] memory names) internal pure returns (NetworkDependency[] memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](1);
        dependencies[0] = DeployDependency(dependency, keccak256(hex"00"));
        return LibRainDeploy.onNetworks(dependencies, names);
    }

    /// `dependency` declared with the hash of `hex"00"` on Arbitrum One and Polygon.
    /// @param dependency The dependency's address.
    /// @return The declarations.
    function declaredOnBoth(address dependency) internal pure returns (NetworkDependency[] memory) {
        string[] memory names = new string[](2);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        names[1] = LibRainDeploy.POLYGON;
        return declaredOn(dependency, names);
    }

    /// `dependency` declared with the hash of `hex"00"` on `network` only.
    /// @param dependency The dependency's address.
    /// @param network The one network it is declared on.
    /// @return The declaration.
    function declaredOnOnly(address dependency, string memory network)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        string[] memory names = new string[](1);
        names[0] = network;
        return declaredOn(dependency, names);
    }

    /// A dependency missing on a later network only MUST be refused, naming that network.
    function testDependencyMissingOnALaterNetworkIsRefusedNamingIt() external {
        address target = address(0xabc);
        address dependency = address(0xdef);
        vm.etch(target, hex"00");
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.ARBITRUM_ONE), dependency, hex"00");
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.POLYGON), dependency, hex"");
        DeployStepRow[] memory rows = new DeployStepRow[](1);
        rows[0] = etchingRow(2, target, hex"00");

        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, LibRainDeploy.POLYGON, dependency)
        );
        this.externalLocalTwoNetworkSteps(false, rows, declaredOnBoth(dependency));
    }

    /// A missing dependency MUST be refused on a network before any of its rows' steps run.
    function testMissingDependencyIsRefusedBeforeAnyRowDeploys() external {
        address dependency = address(0xdef);
        DeployStepRow[] memory rows = new DeployStepRow[](2);
        rows[0] = etchingRow(2, address(0xabc), hex"00");
        rows[1] = etchingRow(2, address(0x123), hex"00");

        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, LibRainDeploy.ARBITRUM_ONE, dependency)
        );
        this.externalLocalTwoNetworkSteps(false, rows, declaredOnBoth(dependency));
    }

    /// A dependency declared on Polygon only MUST NOT be required on Arbitrum One, where it is absent, and MUST be
    /// held on Polygon, where it is present.
    function testDependencyDeclaredOnALaterNetworkIsNotRequiredOnAnEarlierOne() external {
        address target = address(0xabc);
        address dependency = address(0xdef);
        vm.etch(target, hex"00");
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.ARBITRUM_ONE), dependency, hex"");
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.POLYGON), dependency, hex"00");
        DeployStepRow[] memory rows = new DeployStepRow[](1);
        rows[0] = etchingRow(2, target, hex"00");

        this.externalLocalTwoNetworkSteps(false, rows, declaredOnOnly(dependency, LibRainDeploy.POLYGON));
    }

    /// A dependency declared on Arbitrum One only MUST NOT be required on Polygon, where it is absent.
    function testDependencyDeclaredOnAnEarlierNetworkIsNotRequiredOnALaterOne() external {
        address target = address(0xabc);
        address dependency = address(0xdef);
        vm.etch(target, hex"00");
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.ARBITRUM_ONE), dependency, hex"00");
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.POLYGON), dependency, hex"");
        DeployStepRow[] memory rows = new DeployStepRow[](1);
        rows[0] = etchingRow(2, target, hex"00");

        this.externalLocalTwoNetworkSteps(false, rows, declaredOnOnly(dependency, LibRainDeploy.ARBITRUM_ONE));
    }

    /// A dependency declared on Polygon only and absent there MUST be refused naming Polygon, so the two tests above
    /// pass because each network holds only its own entries rather than because none are held.
    function testDependencyDeclaredOnALaterNetworkIsRequiredThere() external {
        address target = address(0xabc);
        address dependency = address(0xdef);
        vm.etch(target, hex"00");
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.ARBITRUM_ONE), dependency, hex"00");
        sForkVm.etchOnSelect(sForkVm.createFork(LibRainDeploy.POLYGON), dependency, hex"");
        DeployStepRow[] memory rows = new DeployStepRow[](1);
        rows[0] = etchingRow(2, target, hex"00");

        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.MissingDependency.selector, LibRainDeploy.POLYGON, dependency)
        );
        this.externalLocalTwoNetworkSteps(false, rows, declaredOnOnly(dependency, LibRainDeploy.POLYGON));
    }
}
