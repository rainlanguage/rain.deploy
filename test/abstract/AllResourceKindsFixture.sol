// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {ConfigRegistry} from "../../src/concrete/ConfigRegistry.sol";
import {LibConfigRegistryDeploy} from "../../src/generated/LibConfigRegistryDeploy.sol";
import {ConfigBinding} from "../../src/lib/LibConfigRegistryRegister.sol";
import {LibRainDeploy} from "../../src/lib/LibRainDeploy.sol";
import {Resource} from "../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState} from "../../src/lib/LibDeclaredState.sol";
import {OwnerDeclaration, OwnerResourceKind} from "../../src/concrete/kind/OwnerResourceKind.sol";
import {
    BeaconImplementationDeclaration,
    BeaconImplementationResourceKind
} from "../../src/concrete/kind/BeaconImplementationResourceKind.sol";
import {
    RegistryBindingDeclaration,
    RegistryBindingResourceKind
} from "../../src/concrete/kind/RegistryBindingResourceKind.sol";
import {RoleSetDeclaration, RoleSetResourceKind} from "../../src/concrete/kind/RoleSetResourceKind.sol";
import {MockOwnable} from "../concrete/MockOwnable.sol";
import {MockAccessControl} from "../concrete/MockAccessControl.sol";
import {MockImplementation} from "../concrete/MockImplementation.sol";
import {SubgraphSourceVm} from "../concrete/SubgraphSourceVm.sol";

/// @title AllResourceKindsFixture
/// @notice One local target per resource kind, every one drifted from the
/// declaration `driftedState` makes, declared transfer first and upgrade last.
abstract contract AllResourceKindsFixture is Test {
    address internal constant ADMIN = address(0xAD);
    address internal constant ROOT_SAFE = address(0x5AFE);
    address internal constant AUTHORITY = address(0xA11CE);
    address internal constant DECLARED_OWNER = address(0xD0);
    address internal constant MEMBER_A = address(0xA1);
    address internal constant MEMBER_B = address(0xB2);
    bytes32 internal constant ROLE = keccak256("MINTER");
    string internal constant BINDING_NAME = "rain.declared-owner";
    address internal constant ACCESS_CONTROL = address(0x1111);
    string internal constant SUBGRAPH = "test/fixture-subgraph/subgraph.json";

    OwnerResourceKind internal ownerKind;
    BeaconImplementationResourceKind internal beaconKind;
    RegistryBindingResourceKind internal bindingKind;
    RoleSetResourceKind internal roleSetKind;

    MockOwnable internal ownable;
    UpgradeableBeacon internal beacon;
    MockAccessControl internal accessControl;
    address internal declaredImplementation;
    Vm internal subgraphVm;

    function setUp() public virtual {
        ownerKind = new OwnerResourceKind();
        beaconKind = new BeaconImplementationResourceKind();
        bindingKind = new RegistryBindingResourceKind();
        roleSetKind = new RoleSetResourceKind();

        ownable = new MockOwnable(ADMIN);
        beacon = new UpgradeableBeacon(address(new MockImplementation()), ADMIN);
        declaredImplementation = address(new MockImplementation());
        deployCodeTo("MockAccessControl.sol:MockAccessControl", abi.encode(ADMIN), ACCESS_CONTROL);
        accessControl = MockAccessControl(ACCESS_CONTROL);
        subgraphVm = Vm(address(new SubgraphSourceVm(SUBGRAPH)));

        LibRainDeploy.etchZoltuFactory(vm);
        assertEq(
            LibRainDeploy.deployZoltu(type(ConfigRegistry).creationCode),
            LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS
        );
    }

    function members() internal pure returns (address[] memory) {
        address[] memory list = new address[](2);
        list[0] = MEMBER_A;
        list[1] = MEMBER_B;
        return list;
    }

    function ownerResource(string memory label) internal view returns (Resource memory) {
        return ownerKind.resource(label, OwnerDeclaration({target: address(ownable), owner: DECLARED_OWNER}));
    }

    function roleSetResource(string memory label) internal view returns (Resource memory) {
        return roleSetKind.resource(
            label,
            RoleSetDeclaration({target: address(accessControl), roleName: "MINTER", role: ROLE, members: members()})
        );
    }

    function bindingResource() internal view returns (Resource memory) {
        return bindingKind.resource(
            RegistryBindingDeclaration({
                authority: AUTHORITY,
                binding: ConfigBinding({
                    name: BINDING_NAME, valueType: "address", value: abi.encode(DECLARED_OWNER), meta: ""
                })
            })
        );
    }

    function beaconResource(string memory label) internal view returns (Resource memory) {
        return beaconKind.resource(
            label, BeaconImplementationDeclaration({beacon: address(beacon), implementation: declaredImplementation})
        );
    }

    function driftedState() internal view returns (DeclaredState memory) {
        Resource[] memory resources = new Resource[](4);
        resources[0] = ownerResource("vault");
        resources[1] = roleSetResource("token");
        resources[2] = bindingResource();
        resources[3] = beaconResource("vault-beacon");
        return DeclaredState({
            chainId: block.chainid, rootSafe: ROOT_SAFE, resources: resources, dataSources: new DataSource[](0)
        });
    }
}
