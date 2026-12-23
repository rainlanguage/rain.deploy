// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {ConfigRegistry} from "../../../../src/concrete/ConfigRegistry.sol";
import {IConfigRegistryV5} from "../../../../src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistryDeploy} from "../../../../src/generated/LibConfigRegistryDeploy.sol";
import {LibConfigRegistry} from "../../../../src/lib/LibConfigRegistry.sol";
import {
    BindingRefusal,
    ConfigBinding,
    LibConfigRegistryRegister
} from "../../../../src/lib/LibConfigRegistryRegister.sol";
import {LibRainDeploy} from "../../../../src/lib/LibRainDeploy.sol";
import {
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {
    RegistryBindingDeclaration,
    RegistryBindingResourceKind
} from "../../../../src/concrete/kind/RegistryBindingResourceKind.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract RegistryBindingResourceKindTest is Test {
    address internal constant ROOT_SAFE = address(0x5AFE);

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
        assertEq(calls[0].timelock, address(0));
        assertEq(calls[0].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(
            calls[0].data,
            abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (AUTHORITY, keccak256(bytes(NAME)), "address", abi.encode(DECLARED_VALUE), bytes(""))
            )
        );
        assertEq(calls[0].description, expectedDescription());
        assertEq(
            calls[0].uses,
            LibEdge.two(
                LibEdge.controls(ROOT_SAFE, AUTHORITY, LibEdge.REGISTRY_BIND), LibEdge.initialised(DECLARED_VALUE)
            )
        );
        assertEq(calls[0].creates.length, 0);
        assertEq(calls[0].destroys.length, 0);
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

    function testDeclaredTimelockIsZeroForAnyData(bytes memory anyData) external view {
        assertEq(kind.declares(anyData).timelock, address(0));
    }

    function testDeclaredSafeIsZeroForAnyData(bytes memory anyData) external view {
        assertEq(kind.declares(anyData).safe, address(0));
    }

    function planObserved(string memory label, bytes memory declaration) internal view returns (PlannedCall[] memory) {
        return kind.plan(ROOT_SAFE, label, declaration, LibDeclaredState.observe(vm, kind.observe(declaration)));
    }

    function getV5Call() internal pure returns (bytes memory) {
        return abi.encodeCall(IConfigRegistryV5.getV5, (AUTHORITY, keccak256(bytes(NAME))));
    }

    function revertedResult(bytes memory returnData) internal pure returns (ObservationResult[] memory) {
        ObservationResult[] memory results = new ObservationResult[](1);
        results[0] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            data: getV5Call(),
            success: false,
            returnData: returnData
        });
        return results;
    }

    function expectObservationReverted(bytes memory returnData) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
                getV5Call(),
                returnData
            )
        );
    }

    function testObserveIsOneGetV5OnRegistry() external view {
        Observation[] memory observations = kind.observe(data(AUTHORITY, declared()));
        assertEq(observations.length, 1);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StaticCall));
        assertEq(observations[0].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(observations[0].data, getV5Call());
    }

    function testObservedUnboundIsNameNotRegisteredRevert() external view {
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(data(AUTHORITY, declared())));
        assertFalse(results[0].success);
        assertEq(
            results[0].returnData,
            abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, keccak256(bytes(NAME)))
        );
    }

    function testObservedBoundReadsValueMomentAndTypeHash() external {
        vm.warp(1000);
        bind(declared());
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(data(AUTHORITY, declared())));
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(abi.encode(DECLARED_VALUE), uint256(1000), keccak256("address")));
    }

    function testPlanNameNotRegisteredForDeclaredAuthorityAndNamePlansOneBind() external view {
        assertOneBind(
            kind.plan(
                ROOT_SAFE,
                NAME,
                data(AUTHORITY, declared()),
                revertedResult(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, keccak256(bytes(NAME))
                    )
                )
            )
        );
    }

    function testPlanNameNotRegisteredForOtherAuthorityRaisesObservationReverted() external {
        bytes memory returnData = abi.encodeWithSelector(
            IConfigRegistryV5.NameNotRegistered.selector, address(0xB0B), keccak256(bytes(NAME))
        );
        expectObservationReverted(returnData);
        kind.plan(ROOT_SAFE, NAME, data(AUTHORITY, declared()), revertedResult(returnData));
    }

    function testPlanNameNotRegisteredForOtherNameRaisesObservationReverted() external {
        bytes memory returnData =
            abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, keccak256("rain.other"));
        expectObservationReverted(returnData);
        kind.plan(ROOT_SAFE, NAME, data(AUTHORITY, declared()), revertedResult(returnData));
    }

    function testPlanNameNotRegisteredWithTrailingBytesRaisesObservationReverted() external {
        bytes memory returnData = abi.encodePacked(
            abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, keccak256(bytes(NAME))),
            hex"00"
        );
        expectObservationReverted(returnData);
        kind.plan(ROOT_SAFE, NAME, data(AUTHORITY, declared()), revertedResult(returnData));
    }

    function testPlanEmptyRevertRaisesObservationReverted() external {
        expectObservationReverted("");
        kind.plan(ROOT_SAFE, NAME, data(AUTHORITY, declared()), revertedResult(""));
    }

    function testPlanAnyOtherRevertRaisesObservationReverted(bytes memory returnData) external {
        vm.assume(
            keccak256(returnData)
                != keccak256(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, keccak256(bytes(NAME))
                    )
                )
        );
        expectObservationReverted(returnData);
        kind.plan(ROOT_SAFE, NAME, data(AUTHORITY, declared()), revertedResult(returnData));
    }

    function testPlanRegistryRevertingForeignErrorRaisesObservationReverted() external {
        bytes memory returnData = abi.encodeWithSignature("Error(string)", "paused");
        vm.etch(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS, address(new MockScriptedAnswer()).code);
        MockScriptedAnswer(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS).setAnswer(true, returnData);
        bytes memory declaration = data(AUTHORITY, declared());
        ObservationResult[] memory results = LibDeclaredState.observe(vm, kind.observe(declaration));
        expectObservationReverted(returnData);
        kind.plan(ROOT_SAFE, NAME, declaration, results);
    }

    function testPlanMatchedBindingPlansNoCalls() external {
        bind(declared());
        assertEq(planObserved(NAME, data(AUTHORITY, declared())).length, 0);
    }

    function testPlanUnboundPlansOneBind() external view {
        assertOneBind(planObserved(NAME, data(AUTHORITY, declared())));
    }

    function testPlanOtherValuePlansOneBind() external {
        bind(binding(NAME, "address", abi.encode(OTHER_VALUE)));
        assertOneBind(planObserved(NAME, data(AUTHORITY, declared())));
    }

    function testPlanSameValueOtherTypePlansOneBind() external {
        bind(binding(NAME, "uint256", abi.encode(DECLARED_VALUE)));
        assertOneBind(planObserved(NAME, data(AUTHORITY, declared())));
    }

    function testPlanBindingUnderOtherAuthorityPlansOneBind() external {
        vm.prank(address(0xB0B));
        registry.registerV5(address(0xB0B), keccak256(bytes(NAME)), "address", abi.encode(DECLARED_VALUE), "");
        assertOneBind(planObserved(NAME, data(AUTHORITY, declared())));
    }

    function testPlannedBindConvergesToNoCalls() external {
        PlannedCall[] memory calls = planObserved(NAME, data(AUTHORITY, declared()));
        vm.warp(1000);
        vm.prank(AUTHORITY);
        (bool success,) = calls[0].target.call(calls[0].data);
        assertTrue(success);
        assertEq(planObserved(NAME, data(AUTHORITY, declared())).length, 0);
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

    function testPlanNonAddressBindUsesOnlyTheBindAuthority() external view {
        PlannedCall[] memory calls =
            planObserved(NAME, data(AUTHORITY, binding(NAME, "uint256", abi.encode(DECLARED_VALUE))));
        assertEq(calls.length, 1);
        assertEq(calls[0].uses, LibEdge.one(LibEdge.controls(ROOT_SAFE, AUTHORITY, LibEdge.REGISTRY_BIND)));
        assertEq(calls[0].creates.length, 0);
        assertEq(calls[0].destroys.length, 0);
    }

    function expectUnexpectedRegistryCode(bytes32 actual) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                LibConfigRegistry.UnexpectedConfigRegistryCodeHash.selector,
                LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_CODEHASH,
                actual
            )
        );
    }

    function testCheckAcceptsBindingWhileRegistryHoldsPinnedCode() external view {
        assertEq(keccak256(address(registry).code), LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_CODEHASH);
        assertEq(kind.check(data(AUTHORITY, declared())), "");
    }

    function testCheckRegistryWithCodeRemovedRaisesUnexpectedConfigRegistryCodeHash() external {
        assertEq(kind.check(data(AUTHORITY, declared())), "");
        vm.etch(address(registry), "");
        expectUnexpectedRegistryCode(keccak256(address(registry).code));
        kind.check(data(AUTHORITY, declared()));
    }

    function testCheckRegistryWithOtherCodeRaisesUnexpectedConfigRegistryCodeHash(bytes memory code) external {
        vm.assume(code.length != 0);
        // EIP-3541: no deployed code starts with 0xEF, and vm.etch refuses an 0xEF01 prefix.
        vm.assume(code[0] != 0xEF);
        vm.assume(keccak256(code) != LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_CODEHASH);
        vm.etch(address(registry), code);
        expectUnexpectedRegistryCode(keccak256(address(registry).code));
        kind.check(data(AUTHORITY, declared()));
    }

    function testCheckReturnsTheDeclarationRefusalBeforeReadingReplacedRegistryCode(
        address authority,
        bytes memory nameSeed,
        bool emptyValueType,
        uint8 valueLength
    ) external {
        ConfigBinding memory configBinding =
            binding(nameFrom(nameSeed), emptyValueType ? "" : "address", new bytes(valueLength));
        BindingRefusal refusal = LibConfigRegistryRegister.bindingRefusal(configBinding);
        vm.etch(address(registry), hex"fe");
        if (authority != address(0) && refusal == BindingRefusal.None) {
            expectUnexpectedRegistryCode(keccak256(address(registry).code));
            kind.check(data(authority, configBinding));
        } else {
            assertEq(
                kind.check(data(authority, configBinding)),
                authority == address(0) ? "zero authority" : reasonFor(refusal)
            );
        }
    }
}
