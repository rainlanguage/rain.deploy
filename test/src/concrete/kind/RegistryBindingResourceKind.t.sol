// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {ConfigRegistry} from "../../../../src/concrete/ConfigRegistry.sol";
import {IConfigRegistryV5} from "../../../../src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistryDeploy} from "../../../../src/generated/LibConfigRegistryDeploy.sol";
import {
    BindingRefusal,
    ConfigBinding,
    LibConfigRegistryRegister
} from "../../../../src/lib/LibConfigRegistryRegister.sol";
import {LibRainDeploy} from "../../../../src/lib/LibRainDeploy.sol";
import {CallOrdering, PlannedCall, Resource} from "../../../../src/interface/IResourceKind.sol";
import {
    RegistryBindingDeclaration,
    RegistryBindingResourceKind
} from "../../../../src/concrete/kind/RegistryBindingResourceKind.sol";

contract RegistryBindingResourceKindTest is Test {
    address internal constant AUTHORITY = address(0xA11CE);
    string internal constant NAME = "rain.declared-owner";
    address internal constant DECLARED_VALUE = address(0xD0);
    address internal constant OTHER_VALUE = address(0x0E);

    RegistryBindingResourceKind internal kind;
    IConfigRegistryV5 internal registry;

    function setUp() public {
        kind = new RegistryBindingResourceKind();
        LibRainDeploy.etchZoltuFactory(vm);
        registry = IConfigRegistryV5(LibRainDeploy.deployZoltu(type(ConfigRegistry).creationCode));
        assertEq(address(registry), LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
    }

    function binding(string memory name, string memory valueType, bytes memory value)
        internal
        pure
        returns (ConfigBinding memory)
    {
        return ConfigBinding({name: name, valueType: valueType, value: value, meta: ""});
    }

    function declared() internal pure returns (ConfigBinding memory) {
        return binding(NAME, "address", abi.encode(DECLARED_VALUE));
    }

    function data(address authority, ConfigBinding memory configBinding) internal pure returns (bytes memory) {
        return abi.encode(RegistryBindingDeclaration({authority: authority, binding: configBinding}));
    }

    function bind(ConfigBinding memory configBinding) internal {
        vm.prank(AUTHORITY);
        registry.registerV5(
            AUTHORITY, keccak256(bytes(configBinding.name)), configBinding.valueType, configBinding.value, ""
        );
    }

    function expectedDescription() internal pure returns (string memory) {
        return string.concat(
            "bind rain.declared-owner under 0x00000000000000000000000000000000000a11ce as address ",
            vm.toString(abi.encode(DECLARED_VALUE))
        );
    }

    function assertOneBind(PlannedCall[] memory calls) internal pure {
        assertEq(calls.length, 1);
        assertEq(uint256(calls[0].ordering), uint256(CallOrdering.Bind));
        assertFalse(calls[0].timelocked);
        assertEq(calls[0].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(
            calls[0].data,
            abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (AUTHORITY, keccak256(bytes(NAME)), "address", abi.encode(DECLARED_VALUE), bytes(""))
            )
        );
        assertEq(calls[0].description, expectedDescription());
    }

    function testResourceLabelIsBindingName() external view {
        Resource memory resource =
            kind.resource(RegistryBindingDeclaration({authority: AUTHORITY, binding: declared()}));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, NAME);
        assertEq(resource.data, data(AUTHORITY, declared()));
    }

    function testNameIsRegistryBinding() external view {
        assertEq(kind.name(), "registry-binding");
    }

    function testObserveUnboundIsEmpty() external view {
        assertEq(kind.observe(data(AUTHORITY, declared())), abi.encode(bytes(""), uint256(0), bytes32(0)));
    }

    function testObserveBoundReadsValueMomentAndTypeHash() external {
        vm.warp(1000);
        bind(declared());
        assertEq(
            kind.observe(data(AUTHORITY, declared())),
            abi.encode(abi.encode(DECLARED_VALUE), uint256(1000), keccak256("address"))
        );
    }

    function testPlanMatchedBindingPlansNoCalls() external {
        bind(declared());
        assertEq(kind.plan(NAME, data(AUTHORITY, declared())).length, 0);
    }

    function testPlanUnboundPlansOneBind() external view {
        assertOneBind(kind.plan(NAME, data(AUTHORITY, declared())));
    }

    function testPlanOtherValuePlansOneBind() external {
        bind(binding(NAME, "address", abi.encode(OTHER_VALUE)));
        assertOneBind(kind.plan(NAME, data(AUTHORITY, declared())));
    }

    function testPlanSameValueOtherTypePlansOneBind() external {
        bind(binding(NAME, "uint256", abi.encode(DECLARED_VALUE)));
        assertOneBind(kind.plan(NAME, data(AUTHORITY, declared())));
    }

    function testPlanBindingUnderOtherAuthorityPlansOneBind() external {
        vm.prank(address(0xB0B));
        registry.registerV5(address(0xB0B), keccak256(bytes(NAME)), "address", abi.encode(DECLARED_VALUE), "");
        assertOneBind(kind.plan(NAME, data(AUTHORITY, declared())));
    }

    function testPlannedBindConvergesToNoCalls() external {
        PlannedCall[] memory calls = kind.plan(NAME, data(AUTHORITY, declared()));
        vm.warp(1000);
        vm.prank(AUTHORITY);
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(kind.plan(NAME, data(AUTHORITY, declared())).length, 0);
    }

    function testDescribeIsBindDescription() external view {
        assertEq(kind.describe(NAME, data(AUTHORITY, declared())), expectedDescription());
    }

    function testCheckRefusesZeroAuthority() external view {
        assertEq(kind.check(data(address(0), declared())), "zero authority");
    }

    function testCheckRefusesNonCanonicalName() external view {
        assertEq(
            kind.check(data(AUTHORITY, binding("Rain.Owner", "address", abi.encode(DECLARED_VALUE)))),
            "non-canonical name"
        );
    }

    function testCheckRefusesUnqualifiedName() external view {
        assertEq(
            kind.check(data(AUTHORITY, binding("owner", "address", abi.encode(DECLARED_VALUE)))), "non-canonical name"
        );
    }

    function testCheckRefusesEmptyValue() external view {
        assertEq(kind.check(data(AUTHORITY, binding(NAME, "address", ""))), "empty value");
    }

    function testCheckRefusesPartialWordValue() external view {
        assertEq(
            kind.check(data(AUTHORITY, binding(NAME, "address", abi.encodePacked(DECLARED_VALUE)))),
            "non-canonical value"
        );
    }

    function testCheckRefusesEmptyValueType() external view {
        assertEq(kind.check(data(AUTHORITY, binding(NAME, "", abi.encode(DECLARED_VALUE)))), "empty value type");
    }

    function testCheckRefusesZeroAuthorityBeforeName() external view {
        assertEq(kind.check(data(address(0), binding("Bad", "", ""))), "zero authority");
    }

    function testCheckAcceptsCanonicalBinding() external view {
        assertEq(kind.check(data(AUTHORITY, declared())), "");
    }

    function reasonFor(BindingRefusal refusal) internal pure returns (string memory) {
        if (refusal == BindingRefusal.NonCanonicalName) {
            return "non-canonical name";
        }
        if (refusal == BindingRefusal.EmptyValue) {
            return "empty value";
        }
        if (refusal == BindingRefusal.NonCanonicalValue) {
            return "non-canonical value";
        }
        if (refusal == BindingRefusal.EmptyValueType) {
            return "empty value type";
        }
        return "";
    }

    function nameFrom(bytes memory seed) internal pure returns (string memory) {
        bytes memory alphabet = "ab0.-A";
        bytes memory name = new bytes(seed.length);
        for (uint256 i = 0; i < seed.length; i++) {
            name[i] = alphabet[uint8(seed[i]) % alphabet.length];
        }
        return string(name);
    }

    function testCheckReasonIsTheBindingRefusal(
        address authority,
        bytes memory nameSeed,
        bool emptyValueType,
        uint8 valueLength
    ) external view {
        vm.assume(authority != address(0));
        ConfigBinding memory configBinding =
            binding(nameFrom(nameSeed), emptyValueType ? "" : "address", new bytes(valueLength));
        assertEq(
            kind.check(data(authority, configBinding)),
            reasonFor(LibConfigRegistryRegister.bindingRefusal(configBinding))
        );
    }

    function testCheckReasonForEveryRefusal() external view {
        assertEq(kind.check(data(AUTHORITY, binding("A", "", ""))), reasonFor(BindingRefusal.NonCanonicalName));
        assertEq(kind.check(data(AUTHORITY, binding(NAME, "", ""))), reasonFor(BindingRefusal.EmptyValue));
        assertEq(
            kind.check(data(AUTHORITY, binding(NAME, "", new bytes(1)))), reasonFor(BindingRefusal.NonCanonicalValue)
        );
        assertEq(
            kind.check(data(AUTHORITY, binding(NAME, "", new bytes(32)))), reasonFor(BindingRefusal.EmptyValueType)
        );
        assertEq(kind.check(data(AUTHORITY, binding(NAME, "address", new bytes(32)))), reasonFor(BindingRefusal.None));
    }
}
