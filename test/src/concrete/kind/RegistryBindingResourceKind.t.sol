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
    Declared,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {SubgraphSetQuery} from "../../../../src/interface/IResourceKind.sol";
import {Strings} from "@openzeppelin-contracts-5.7.0/utils/Strings.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {
    RegistryBindingDeclaration,
    RegistryBindingResourceKind
} from "../../../../src/concrete/kind/RegistryBindingResourceKind.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract RegistryBindingResourceKindTest is Test {
    bytes32 internal constant STATE_HASH = keccak256("expected state");
    address internal constant ROOT_SAFE = address(0x5AFE);

    address internal constant AUTHORITY = address(0xA11CE);
    string internal constant NAME = "rain.declared-owner";
    string internal constant OTHER_NAME = "rain.other-owner";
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

    function testDeclaresNoSafeAndNoTimelockForAnyData(bytes memory anyData) external view {
        Declared memory result = kind.declares(anyData);
        assertEq(result.safe, address(0));
        assertEq(result.timelock, address(0));
    }

    function boundNameSetQuery() internal pure returns (bytes memory) {
        string[] memory fields = new string[](1);
        fields[0] = "name";
        return abi.encode(
            SubgraphSetQuery({
                subgraph: "",
                collection: "configBindings",
                filter: string.concat(
                    "registry: \"",
                    Strings.toHexString(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS),
                    "\", authority: \"",
                    Strings.toHexString(AUTHORITY),
                    "\""
                ),
                fields: fields,
                onDataSource: false
            })
        );
    }

    function boundSet(bytes32[] memory hints) internal pure returns (ObservationResult memory) {
        return ObservationResult({
            form: ObservationForm.SubgraphSet,
            target: LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            data: boundNameSetQuery(),
            success: true,
            returnData: abi.encode(hints)
        });
    }

    function nameHashes(string memory name) internal pure returns (bytes32[] memory) {
        bytes32[] memory list = new bytes32[](1);
        list[0] = keccak256(bytes(name));
        return list;
    }

    function observed(bytes memory declaration, bytes32[] memory hints)
        internal
        view
        returns (ObservationResult[] memory)
    {
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(declaration));
        results[1] = boundSet(hints);
        return results;
    }

    function planObserved(string memory label, bytes memory declaration) internal view returns (PlannedCall[] memory) {
        return
            kind.plan(
                ROOT_SAFE, STATE_HASH, label, declaration, new bytes[](0), observed(declaration, new bytes32[](0))
            );
    }

    function getV5Call() internal pure returns (bytes memory) {
        return abi.encodeCall(IConfigRegistryV5.getV5, (AUTHORITY, keccak256(bytes(NAME))));
    }

    function revertedResult(bytes memory returnData) internal pure returns (ObservationResult[] memory) {
        ObservationResult[] memory results = new ObservationResult[](2);
        results[0] = ObservationResult({
            form: ObservationForm.StaticCall,
            target: LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            data: getV5Call(),
            success: false,
            returnData: returnData
        });
        results[1] = boundSet(new bytes32[](0));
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

    function testObserveIsGetV5ThenTheAuthoritysBoundNameSetOnRegistry() external view {
        Observation[] memory observations = kind.observe(data(AUTHORITY, declared()));
        assertEq(observations.length, 2);
        assertEq(uint256(observations[0].form), uint256(ObservationForm.StaticCall));
        assertEq(observations[0].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(observations[0].data, getV5Call());
        assertEq(uint256(observations[1].form), uint256(ObservationForm.SubgraphSet));
        assertEq(observations[1].target, LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        assertEq(observations[1].data, boundNameSetQuery());
    }

    function planWith(bytes[] memory siblings, bytes32[] memory hints) internal view returns (PlannedCall[] memory) {
        bytes memory declaration = data(AUTHORITY, declared());
        return kind.plan(ROOT_SAFE, STATE_HASH, NAME, declaration, siblings, observed(declaration, hints));
    }

    function sibling(address authority, string memory name) internal pure returns (bytes[] memory) {
        bytes[] memory list = new bytes[](1);
        list[0] = data(authority, binding(name, "address", abi.encode(OTHER_VALUE)));
        return list;
    }

    function bindUnder(address authority, string memory name) internal {
        vm.prank(authority);
        registry.registerV5(authority, keccak256(bytes(name)), "address", abi.encode(OTHER_VALUE), "");
    }

    function assertRefusesTheOtherName(bytes[] memory siblings) internal {
        bytes memory declaration = data(AUTHORITY, declared());
        ObservationResult[] memory results = observed(declaration, nameHashes(OTHER_NAME));
        vm.expectRevert(
            abi.encodeWithSelector(
                RegistryBindingResourceKind.UndeclaredBinding.selector, AUTHORITY, keccak256(bytes(OTHER_NAME))
            )
        );
        kind.plan(ROOT_SAFE, STATE_HASH, NAME, declaration, siblings, results);
    }

    function testPlanRefusesAnUndeclaredBindingUnderTheAuthority() external {
        bindUnder(AUTHORITY, OTHER_NAME);
        assertRefusesTheOtherName(new bytes[](0));
    }

    function testPlanAcceptsABindingASiblingDeclares() external {
        bindUnder(AUTHORITY, OTHER_NAME);
        assertOneBind(planWith(sibling(AUTHORITY, OTHER_NAME), nameHashes(OTHER_NAME)));
    }

    function testPlanRefusesABindingOnlyASiblingUnderAnotherAuthorityDeclares() external {
        bindUnder(AUTHORITY, OTHER_NAME);
        assertRefusesTheOtherName(sibling(address(0xB0B), OTHER_NAME));
    }

    function testPlanAcceptsItsOwnBoundNameAsAHint() external {
        bind(declared());
        assertEq(planWith(new bytes[](0), nameHashes(NAME)).length, 0);
    }

    function testPlanIgnoresAHintBoundOnlyUnderAnotherAuthority() external {
        bindUnder(address(0xB0B), OTHER_NAME);
        assertOneBind(planWith(new bytes[](0), nameHashes(OTHER_NAME)));
    }

    function testPlanIgnoresAnUnboundHint() external view {
        assertOneBind(planWith(new bytes[](0), nameHashes(OTHER_NAME)));
    }

    function testPlanFailedBoundNameSetRaisesObservationReverted(bytes memory returnData) external {
        bytes memory declaration = data(AUTHORITY, declared());
        ObservationResult[] memory results = observed(declaration, new bytes32[](0));
        results[1].success = false;
        results[1].returnData = returnData;
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS,
                boundNameSetQuery(),
                returnData
            )
        );
        kind.plan(ROOT_SAFE, STATE_HASH, NAME, declaration, new bytes[](0), results);
    }

    function testObservedUnboundIsNameNotRegisteredRevert() external view {
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(data(AUTHORITY, declared())));
        assertFalse(results[0].success);
        assertEq(
            results[0].returnData,
            abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, keccak256(bytes(NAME)))
        );
    }

    function testObservedBoundReadsValueMomentAndTypeHash() external {
        vm.warp(1000);
        bind(declared());
        ObservationResult[] memory results =
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(data(AUTHORITY, declared())));
        assertTrue(results[0].success);
        assertEq(results[0].returnData, abi.encode(abi.encode(DECLARED_VALUE), uint256(1000), keccak256("address")));
    }

    function testPlanNameNotRegisteredForDeclaredAuthorityAndNamePlansOneBind() external view {
        assertOneBind(
            kind.plan(
                ROOT_SAFE,
                STATE_HASH,
                NAME,
                data(AUTHORITY, declared()),
                new bytes[](0),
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
        kind.plan(ROOT_SAFE, STATE_HASH, NAME, data(AUTHORITY, declared()), new bytes[](0), revertedResult(returnData));
    }

    function testPlanNameNotRegisteredForOtherNameRaisesObservationReverted() external {
        bytes memory returnData =
            abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, keccak256("rain.other"));
        expectObservationReverted(returnData);
        kind.plan(ROOT_SAFE, STATE_HASH, NAME, data(AUTHORITY, declared()), new bytes[](0), revertedResult(returnData));
    }

    function testPlanNameNotRegisteredWithTrailingBytesRaisesObservationReverted() external {
        bytes memory returnData = abi.encodePacked(
            abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, AUTHORITY, keccak256(bytes(NAME))),
            hex"00"
        );
        expectObservationReverted(returnData);
        kind.plan(ROOT_SAFE, STATE_HASH, NAME, data(AUTHORITY, declared()), new bytes[](0), revertedResult(returnData));
    }

    function testPlanEmptyRevertRaisesObservationReverted() external {
        expectObservationReverted("");
        kind.plan(ROOT_SAFE, STATE_HASH, NAME, data(AUTHORITY, declared()), new bytes[](0), revertedResult(""));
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
        kind.plan(ROOT_SAFE, STATE_HASH, NAME, data(AUTHORITY, declared()), new bytes[](0), revertedResult(returnData));
    }

    function testPlanRegistryRevertingForeignErrorRaisesObservationReverted() external {
        bytes memory returnData = abi.encodeWithSignature("Error(string)", "paused");
        vm.etch(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS, address(new MockScriptedAnswer()).code);
        MockScriptedAnswer(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS).setAnswer(true, returnData);
        bytes memory declaration = data(AUTHORITY, declared());
        ObservationResult[] memory results = observed(declaration, new bytes32[](0));
        expectObservationReverted(returnData);
        kind.plan(ROOT_SAFE, STATE_HASH, NAME, declaration, new bytes[](0), results);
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
