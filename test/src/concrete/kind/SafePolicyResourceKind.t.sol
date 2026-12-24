// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeProxyFactory} from "safe-global-safe-smart-account-1.4.1-3/contracts/proxies/SafeProxyFactory.sol";
import {SafeProxy} from "safe-global-safe-smart-account-1.4.1-3/contracts/proxies/SafeProxy.sol";
import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {ModuleManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/ModuleManager.sol";
import {GuardManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/GuardManager.sol";
import {FallbackManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/FallbackManager.sol";
import {StorageAccessible} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/StorageAccessible.sol";
import {
    Declared,
    IResourceKind,
    Observation,
    ObservationForm,
    ObservationResult,
    PlannedCall,
    Resource
} from "../../../../src/interface/IResourceKind.sol";
import {DataSource, DeclaredState, LibDeclaredState} from "../../../../src/lib/LibDeclaredState.sol";
import {LibEdge} from "../../../../src/lib/LibEdge.sol";
import {LibSafe} from "../../../../src/lib/LibSafe.sol";
import {SafePolicyDeclaration, SafePolicyResourceKind} from "../../../../src/concrete/kind/SafePolicyResourceKind.sol";
import {AcceptingGuard} from "../../../concrete/AcceptingGuard.sol";
import {MockScriptedAnswer} from "../../../concrete/MockScriptedAnswer.sol";

contract SafePolicyResourceKindTest is Test {
    bytes32 internal constant STATE_HASH = keccak256("expected state");
    address internal constant A = address(0xA1);
    address internal constant B = address(0xB1);
    address internal constant C = address(0xC1);
    address internal constant D = address(0xD1);
    address internal constant M1 = address(0x1001);
    address internal constant M2 = address(0x1002);
    address internal constant M3 = address(0x1003);
    uint160 internal constant SEEDED_HANDLER_BASE = 0xF000;
    address internal constant TEXT_SAFE = 0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed;
    address internal constant TEXT_OWNER = 0xdbF03B407c01E7cD3CBea99509d93f8DDDC8C6FB;
    address internal constant TEXT_GUARD = 0xD1220A0cf47c7B9Be7A2E6BA89F429762e7b9aDb;
    address internal constant TEXT_HANDLER = 0xfB6916095ca1df60bB79Ce92cE3Ea74c37c5d359;
    bytes32 internal constant LEADING_ZERO_HASH = bytes32(uint256(0xc0de));

    SafePolicyResourceKind internal kind;
    Safe internal safe;
    uint256 internal saltNonce;

    function setUp() public {
        kind = new SafePolicyResourceKind();
        vm.etch(LibSafe.SAFE_V1_4_1_L2_SINGLETON, LibSafe.SAFE_V1_4_1_L2_SINGLETON_RUNTIME_CODE);
        vm.etch(LibSafe.SAFE_V1_4_1_PROXY_FACTORY, LibSafe.SAFE_V1_4_1_PROXY_FACTORY_RUNTIME_CODE);
        safe = deploySafe(list(A, B), 1);
    }

    function deploySafe(address[] memory owners, uint256 threshold) internal returns (Safe) {
        bytes memory setup = abi.encodeCall(
            Safe.setup, (owners, threshold, address(0), "", address(0), address(0), 0, payable(address(0)))
        );
        return Safe(
            payable(address(
                    SafeProxyFactory(LibSafe.SAFE_V1_4_1_PROXY_FACTORY)
                        .createProxyWithNonce(LibSafe.SAFE_V1_4_1_L2_SINGLETON, setup, saltNonce++)
                ))
        );
    }

    function list() internal pure returns (address[] memory) {
        return new address[](0);
    }

    function list(address a) internal pure returns (address[] memory) {
        address[] memory l = new address[](1);
        l[0] = a;
        return l;
    }

    function list(address a, address b) internal pure returns (address[] memory) {
        address[] memory l = new address[](2);
        l[0] = a;
        l[1] = b;
        return l;
    }

    function list(address a, address b, address c) internal pure returns (address[] memory) {
        address[] memory l = new address[](3);
        l[0] = a;
        l[1] = b;
        l[2] = c;
        return l;
    }

    function list(address a, address b, address c, address d) internal pure returns (address[] memory) {
        address[] memory l = new address[](4);
        l[0] = a;
        l[1] = b;
        l[2] = c;
        l[3] = d;
        return l;
    }

    function declaration(
        address[] memory owners,
        uint256 threshold,
        address[] memory modules,
        address guard,
        address fallbackHandler
    ) internal view returns (SafePolicyDeclaration memory) {
        return SafePolicyDeclaration({
            safe: payable(address(safe)),
            owners: owners,
            threshold: threshold,
            modules: modules,
            guard: guard,
            fallbackHandler: fallbackHandler,
            fallbackHandlerCodehash: fallbackHandler == address(0) ? bytes32(0) : keccak256(fallbackHandler.code)
        });
    }

    function standUpHandler(address handler) internal {
        vm.etch(handler, LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER_RUNTIME_CODE);
    }

    function handlerData(address account, address handler, bytes32 codehash) internal view returns (bytes memory) {
        SafePolicyDeclaration memory d = declaration(list(A, B), 1, list(), address(0));
        d.safe = payable(account);
        d.fallbackHandler = handler;
        d.fallbackHandlerCodehash = codehash;
        return abi.encode(d);
    }

    function handlerData(address handler, bytes32 codehash) internal view returns (bytes memory) {
        return handlerData(address(safe), handler, codehash);
    }

    function declaration(address[] memory owners, uint256 threshold, address[] memory modules, address guard)
        internal
        view
        returns (SafePolicyDeclaration memory)
    {
        return declaration(owners, threshold, modules, guard, address(0));
    }

    function data(address[] memory owners, uint256 threshold, address[] memory modules, address guard)
        internal
        view
        returns (bytes memory)
    {
        return abi.encode(declaration(owners, threshold, modules, guard));
    }

    function planObserved(bytes memory encoded) internal view returns (PlannedCall[] memory) {
        return kind.plan(
            address(safe),
            STATE_HASH,
            "root",
            encoded,
            new bytes[](0),
            LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(encoded))
        );
    }

    function bundlePlan(bytes memory encoded) internal view returns (PlannedCall[] memory) {
        Resource[] memory resources = new Resource[](1);
        resources[0] = Resource({kind: kind, label: "root", data: encoded});
        DeclaredState memory state = DeclaredState({
            chainId: block.chainid, rootSafe: address(safe), resources: resources, dataSources: new DataSource[](0)
        });
        return LibDeclaredState.plan(vm, state, LibDeclaredState.expectedStateHash(state)).calls;
    }

    function executeAsSafe(PlannedCall[] memory calls) internal {
        for (uint256 i = 0; i < calls.length; i++) {
            assertEq(calls[i].target, address(safe));
            assertEq(calls[i].timelock, address(0));
            vm.prank(address(safe));
            (bool success, bytes memory returnData) = calls[i].target.call(calls[i].data);
            assertTrue(success, string(returnData));
        }
    }

    function guardOf() internal view returns (address) {
        return abi.decode(safe.getStorageAt(uint256(LibSafe.SAFE_GUARD_STORAGE_SLOT), 1), (address));
    }

    function fallbackHandlerOf() internal view returns (address) {
        return abi.decode(safe.getStorageAt(uint256(LibSafe.SAFE_FALLBACK_HANDLER_STORAGE_SLOT), 1), (address));
    }

    function setFallbackHandler(address handler) internal {
        vm.prank(address(safe));
        safe.setFallbackHandler(handler);
    }

    function assertSameSet(address[] memory actual, address[] memory expected) internal pure {
        assertEq(actual.length, expected.length);
        for (uint256 i = 0; i < expected.length; i++) {
            bool found = false;
            for (uint256 j = 0; j < actual.length; j++) {
                if (actual[j] == expected[i]) found = true;
            }
            assertTrue(found);
        }
    }

    /// Executes the bundle-ordered plan as the Safe, then requires the Safe to
    /// match the declaration and the re-plan to be empty.
    function assertConverges(SafePolicyDeclaration memory declared) internal {
        bytes memory encoded = abi.encode(declared);
        executeAsSafe(bundlePlan(encoded));
        assertSameSet(safe.getOwners(), declared.owners);
        assertEq(safe.getThreshold(), declared.threshold);
        (address[] memory modules,) = safe.getModulesPaginated(LibSafe.SAFE_MODULES_SENTINEL, 100);
        assertSameSet(modules, declared.modules);
        assertEq(guardOf(), declared.guard);
        assertEq(fallbackHandlerOf(), declared.fallbackHandler);
        assertEq(planObserved(encoded).length, 0);
    }

    function enableModules(address[] memory modules) internal {
        for (uint256 i = 0; i < modules.length; i++) {
            vm.prank(address(safe));
            safe.enableModule(modules[i]);
        }
    }

    function testResourceWrapsDeclarationUnderThisKind() external view {
        Resource memory resource = kind.resource("root", declaration(list(A, B), 1, list(M1), address(0)));
        assertEq(address(resource.kind), address(kind));
        assertEq(resource.label, "root");
        assertEq(resource.data, data(list(A, B), 1, list(M1), address(0)));
    }

    function testNameIsSafePolicy() external view {
        assertEq(kind.name(), "safe-policy");
    }

    function testDeclaresTheDeclarationsSafeAndNoTimelock(SafePolicyDeclaration memory policy) external view {
        Declared memory declared = kind.declares(abi.encode(policy));
        assertEq(declared.safe, policy.safe);
        assertEq(declared.timelock, address(0));
    }

    function testObserveReadsOwnersThresholdModulesGuardAndFallbackHandlerOnSafe() external view {
        Observation[] memory observations = kind.observe(data(list(A, B), 1, list(), address(0)));
        assertEq(observations.length, 5);
        for (uint256 i = 0; i < 5; i++) {
            assertEq(observations[i].target, address(safe));
            assertEq(uint256(observations[i].form), uint256(ObservationForm.StaticCall));
        }
        assertEq(observations[0].data, abi.encodeCall(OwnerManager.getOwners, ()));
        assertEq(observations[1].data, abi.encodeCall(OwnerManager.getThreshold, ()));
        assertEq(
            observations[2].data, abi.encodeCall(ModuleManager.getModulesPaginated, (LibSafe.SAFE_MODULES_SENTINEL, 64))
        );
        assertEq(
            observations[3].data,
            abi.encodeCall(StorageAccessible.getStorageAt, (uint256(LibSafe.SAFE_GUARD_STORAGE_SLOT), 1))
        );
        assertEq(
            observations[4].data,
            abi.encodeCall(StorageAccessible.getStorageAt, (uint256(LibSafe.SAFE_FALLBACK_HANDLER_STORAGE_SLOT), 1))
        );
    }

    function testCheckRefusesZeroSafe() external view {
        SafePolicyDeclaration memory d = declaration(list(A), 1, list(), address(0));
        d.safe = payable(address(0));
        assertEq(kind.check(abi.encode(d)), "zero safe");
    }

    function testCheckRefusesZeroThreshold() external view {
        assertEq(kind.check(data(list(A), 0, list(), address(0))), "threshold out of range");
    }

    function testCheckRefusesThresholdAboveOwnerCount() external view {
        assertEq(kind.check(data(list(A, B), 3, list(), address(0))), "threshold out of range");
    }

    function testCheckRefusesNoOwners() external view {
        assertEq(kind.check(data(list(), 1, list(), address(0))), "threshold out of range");
    }

    function testCheckRefusesSixtyFourModules() external view {
        address[] memory modules = new address[](64);
        for (uint256 i = 0; i < 64; i++) {
            // forge-lint: disable-next-line(unsafe-typecast)
            modules[i] = address(uint160(0x1000 + i));
        }
        assertEq(kind.check(data(list(A), 1, modules, address(0))), "too many modules");
        address[] memory sixtyThree = new address[](63);
        for (uint256 i = 0; i < 63; i++) {
            sixtyThree[i] = modules[i];
        }
        assertEq(kind.check(data(list(A), 1, sixtyThree, address(0))), "");
    }

    function testCheckRefusesZeroOrSentinelOwner() external view {
        assertEq(kind.check(data(list(A, address(0)), 1, list(), address(0))), "invalid owner");
        assertEq(kind.check(data(list(LibSafe.SAFE_OWNERS_SENTINEL, A), 1, list(), address(0))), "invalid owner");
    }

    function testCheckRefusesDuplicateOwner() external view {
        assertEq(kind.check(data(list(A, B, A), 1, list(), address(0))), "duplicate owner");
    }

    function testCheckRefusesZeroOrSentinelModule() external view {
        assertEq(kind.check(data(list(A), 1, list(address(0)), address(0))), "invalid module");
        assertEq(kind.check(data(list(A), 1, list(M1, LibSafe.SAFE_MODULES_SENTINEL), address(0))), "invalid module");
    }

    function testCheckRefusesDuplicateModule() external view {
        assertEq(kind.check(data(list(A), 1, list(M1, M2, M1), address(0))), "duplicate module");
    }

    function testCheckReasonOrderIsSafeThresholdModuleCountOwnersModules() external view {
        SafePolicyDeclaration memory d = declaration(list(A, A), 0, list(M1, M1), address(0));
        d.safe = payable(address(0));
        assertEq(kind.check(abi.encode(d)), "zero safe");
        d.safe = payable(address(safe));
        assertEq(kind.check(abi.encode(d)), "threshold out of range");
        d.threshold = 1;
        assertEq(kind.check(abi.encode(d)), "duplicate owner");
        d.owners = list(A, B);
        assertEq(kind.check(abi.encode(d)), "duplicate module");
    }

    function testCheckAcceptsValidPolicy() external view {
        assertEq(kind.check(data(list(A, B), 2, list(M1, M2), address(0xBEEF))), "");
    }

    function dataFor(address account) internal view returns (bytes memory) {
        SafePolicyDeclaration memory d = declaration(list(A, B), 1, list(), address(0));
        d.safe = payable(account);
        return abi.encode(d);
    }

    function setupCall() internal pure returns (bytes memory) {
        return
            abi.encodeCall(Safe.setup, (list(A, B), 1, address(0), "", address(0), address(0), 0, payable(address(0))));
    }

    function testCheckAcceptsSafeOnL1Singleton() external {
        vm.etch(LibSafe.SAFE_V1_4_1_L1_SINGLETON, LibSafe.SAFE_V1_4_1_L1_SINGLETON_RUNTIME_CODE);
        address onL1 = address(
            SafeProxyFactory(LibSafe.SAFE_V1_4_1_PROXY_FACTORY)
                .createProxyWithNonce(LibSafe.SAFE_V1_4_1_L1_SINGLETON, setupCall(), saltNonce++)
        );
        assertEq(kind.check(dataFor(onL1)), "");
    }

    function testCheckAccountWithoutCodeRaisesSafeUnknownProxyCodehash() external {
        address account = makeAddr("no code");
        vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeUnknownProxyCodehash.selector, account, bytes32(0)));
        kind.check(dataFor(account));
    }

    function testCheckFundedAccountWithoutCodeRaisesSafeUnknownProxyCodehash() external {
        address account = makeAddr("funded");
        vm.deal(account, 1);
        vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeUnknownProxyCodehash.selector, account, keccak256("")));
        kind.check(dataFor(account));
    }

    function testCheckProxyFromSourceCompiledFactoryRaisesSafeUnknownProxyCodehash() external {
        address proxy = address(
            new SafeProxyFactory().createProxyWithNonce(LibSafe.SAFE_V1_4_1_L2_SINGLETON, setupCall(), saltNonce++)
        );
        assertEq(Safe(payable(proxy)).getThreshold(), 1);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeUnknownProxyCodehash.selector, proxy, keccak256(type(SafeProxy).runtimeCode)
            )
        );
        kind.check(dataFor(proxy));
    }

    function testCheckGenuineProxyOnSourceCompiledSingletonRaisesSafeUnknownSingleton() external {
        address compiled = address(new Safe());
        address proxy = address(
            SafeProxyFactory(LibSafe.SAFE_V1_4_1_PROXY_FACTORY).createProxyWithNonce(compiled, setupCall(), saltNonce++)
        );
        assertEq(proxy.codehash, LibSafe.SAFE_V1_4_1_PROXY_CODEHASH);
        vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeUnknownSingleton.selector, proxy, compiled));
        kind.check(dataFor(proxy));
    }

    function testCheckL2SingletonAddressWithOtherCodeRaisesSafeSingletonCodehashMismatch() external {
        vm.etch(LibSafe.SAFE_V1_4_1_L2_SINGLETON, hex"fe");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeSingletonCodehashMismatch.selector,
                address(safe),
                LibSafe.SAFE_V1_4_1_L2_SINGLETON,
                LibSafe.SAFE_V1_4_1_L2_SINGLETON_CODEHASH,
                keccak256(hex"fe")
            )
        );
        kind.check(dataFor(address(safe)));
    }

    function testCheckL1SingletonAddressWithL2CodeRaisesSafeSingletonCodehashMismatch() external {
        vm.etch(LibSafe.SAFE_V1_4_1_L1_SINGLETON, LibSafe.SAFE_V1_4_1_L2_SINGLETON_RUNTIME_CODE);
        address proxy = address(
            SafeProxyFactory(LibSafe.SAFE_V1_4_1_PROXY_FACTORY)
                .createProxyWithNonce(LibSafe.SAFE_V1_4_1_L1_SINGLETON, setupCall(), saltNonce++)
        );
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeSingletonCodehashMismatch.selector,
                proxy,
                LibSafe.SAFE_V1_4_1_L1_SINGLETON,
                LibSafe.SAFE_V1_4_1_L1_SINGLETON_CODEHASH,
                LibSafe.SAFE_V1_4_1_L2_SINGLETON_CODEHASH
            )
        );
        kind.check(dataFor(proxy));
    }

    function testCheckL2SingletonAddressWithL1CodeRaisesSafeSingletonCodehashMismatch() external {
        vm.etch(LibSafe.SAFE_V1_4_1_L2_SINGLETON, LibSafe.SAFE_V1_4_1_L1_SINGLETON_RUNTIME_CODE);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeSingletonCodehashMismatch.selector,
                address(safe),
                LibSafe.SAFE_V1_4_1_L2_SINGLETON,
                LibSafe.SAFE_V1_4_1_L2_SINGLETON_CODEHASH,
                LibSafe.SAFE_V1_4_1_L1_SINGLETON_CODEHASH
            )
        );
        kind.check(dataFor(address(safe)));
    }

    function testCheckOtherVersionRaisesSafeVersionMismatch(string memory version) external {
        vm.assume(keccak256(bytes(version)) != keccak256(bytes("1.4.1")));
        vm.mockCall(address(safe), abi.encodeCall(safe.VERSION, ()), abi.encode(version));
        vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeVersionMismatch.selector, address(safe), version));
        kind.check(dataFor(address(safe)));
    }

    function testCheckOnNonSafeReturnsEveryDeclarationRefusalBeforeIdentity() external {
        address notASafe = makeAddr("not a safe");
        vm.etch(notASafe, hex"fe");
        SafePolicyDeclaration memory d = declaration(list(A), 0, list(), address(0));
        d.safe = payable(notASafe);
        assertEq(kind.check(abi.encode(d)), "threshold out of range");
        d.threshold = 2;
        assertEq(kind.check(abi.encode(d)), "threshold out of range");
        d.threshold = 1;
        d.modules = new address[](64);
        for (uint256 i = 0; i < 64; i++) {
            // forge-lint: disable-next-line(unsafe-typecast)
            d.modules[i] = address(uint160(0x1000 + i));
        }
        assertEq(kind.check(abi.encode(d)), "too many modules");
        d.modules = list();
        d.owners = list(A, address(0));
        assertEq(kind.check(abi.encode(d)), "invalid owner");
        d.owners = list(LibSafe.SAFE_OWNERS_SENTINEL, A);
        assertEq(kind.check(abi.encode(d)), "invalid owner");
        d.owners = list(A, B, A);
        assertEq(kind.check(abi.encode(d)), "duplicate owner");
        d.owners = list(A, B);
        d.modules = list(address(0));
        assertEq(kind.check(abi.encode(d)), "invalid module");
        d.modules = list(M1, LibSafe.SAFE_MODULES_SENTINEL);
        assertEq(kind.check(abi.encode(d)), "invalid module");
        d.modules = list(M1, M2, M1);
        assertEq(kind.check(abi.encode(d)), "duplicate module");
        d.modules = list(M1, M2);
        vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeUnknownProxyCodehash.selector, notASafe, keccak256(hex"fe")));
        kind.check(abi.encode(d));
    }

    function testCheckIdentityOrderIsProxySingletonCodeVersion() external {
        address compiled = address(new Safe());
        address proxy = address(
            SafeProxyFactory(LibSafe.SAFE_V1_4_1_PROXY_FACTORY).createProxyWithNonce(compiled, setupCall(), saltNonce++)
        );
        vm.mockCall(proxy, abi.encodeCall(safe.VERSION, ()), abi.encode("9.9.9"));
        vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeUnknownSingleton.selector, proxy, compiled));
        kind.check(dataFor(proxy));

        vm.mockCall(address(safe), abi.encodeCall(safe.VERSION, ()), abi.encode("9.9.9"));
        vm.etch(LibSafe.SAFE_V1_4_1_L2_SINGLETON, hex"fe");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeSingletonCodehashMismatch.selector,
                address(safe),
                LibSafe.SAFE_V1_4_1_L2_SINGLETON,
                LibSafe.SAFE_V1_4_1_L2_SINGLETON_CODEHASH,
                keccak256(hex"fe")
            )
        );
        kind.check(dataFor(address(safe)));

        vm.etch(address(safe), hex"fe");
        vm.expectRevert(
            abi.encodeWithSelector(LibSafe.SafeUnknownProxyCodehash.selector, address(safe), keccak256(hex"fe"))
        );
        kind.check(dataFor(address(safe)));
    }

    function assertEdges(PlannedCall memory call, bytes32 created, bytes32 destroyed) internal pure {
        assertEq(call.uses.length, 0);
        assertEq(call.creates, created == bytes32(0) ? new bytes32[](0) : LibEdge.one(created));
        assertEq(call.destroys, destroyed == bytes32(0) ? new bytes32[](0) : LibEdge.one(destroyed));
    }

    function testPlanInStateSafePlansNoCalls() external view {
        assertEq(planObserved(data(list(B, A), 1, list(), address(0))).length, 0);
    }

    function testPlanAddsOwnersAtHeadWithCurrentThreshold() external view {
        PlannedCall[] memory calls = planObserved(data(list(C, A, D, B), 1, list(), address(0)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(OwnerManager.addOwnerWithThreshold, (D, 1)));
        assertEq(calls[0].description, string.concat("add owner ", vm.toLowercase(vm.toString(D)), " to root"));
        assertEq(calls[1].data, abi.encodeCall(OwnerManager.addOwnerWithThreshold, (C, 1)));
        assertEdges(calls[0], LibEdge.controls(D, address(safe), LibEdge.SAFE_OWNER), bytes32(0));
        assertEdges(calls[1], LibEdge.controls(C, address(safe), LibEdge.SAFE_OWNER), bytes32(0));
    }

    function testPlanRemovesOwnersWithLinkedListPredecessors() external {
        safe = deploySafe(list(A, B, C, D), 1);
        PlannedCall[] memory calls = planObserved(data(list(A, C), 1, list(), address(0)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(OwnerManager.removeOwner, (A, B, 1)));
        assertEq(calls[0].description, string.concat("remove owner ", vm.toLowercase(vm.toString(B)), " from root"));
        assertEq(calls[1].data, abi.encodeCall(OwnerManager.removeOwner, (C, D, 1)));
        assertEdges(calls[0], bytes32(0), LibEdge.controls(B, address(safe), LibEdge.SAFE_OWNER));
        assertEdges(calls[1], bytes32(0), LibEdge.controls(D, address(safe), LibEdge.SAFE_OWNER));
        assertConverges(declaration(list(A, C), 1, list(), address(0)));
    }

    function testPlanRemovesHeadOwnerWithSentinelPredecessor() external {
        safe = deploySafe(list(A, B, C), 1);
        PlannedCall[] memory calls = planObserved(data(list(B, C), 1, list(), address(0)));
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(OwnerManager.removeOwner, (LibSafe.SAFE_OWNERS_SENTINEL, A, 1)));
        assertConverges(declaration(list(B, C), 1, list(), address(0)));
    }

    function testPlanClampsThresholdWhenRemovingBelowIt() external {
        safe = deploySafe(list(A, B, C), 3);
        PlannedCall[] memory calls = planObserved(data(list(A), 1, list(), address(0)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(OwnerManager.removeOwner, (A, B, 2)));
        assertEq(calls[1].data, abi.encodeCall(OwnerManager.removeOwner, (A, C, 1)));
        assertConverges(declaration(list(A), 1, list(), address(0)));
    }

    function testPlanClampsThresholdToDeclaredWhileRemoving() external {
        safe = deploySafe(list(A, B, C), 3);
        PlannedCall[] memory calls = planObserved(data(list(D, B), 2, list(), address(0)));
        assertEq(calls.length, 3);
        assertEq(calls[0].data, abi.encodeCall(OwnerManager.addOwnerWithThreshold, (D, 3)));
        assertEq(calls[1].data, abi.encodeCall(OwnerManager.removeOwner, (D, A, 3)));
        assertEq(calls[2].data, abi.encodeCall(OwnerManager.removeOwner, (B, C, 2)));
        assertConverges(declaration(list(D, B), 2, list(), address(0)));
    }

    function testPlanChangesThresholdAfterOwnerRemovals() external {
        safe = deploySafe(list(A, B, C), 1);
        PlannedCall[] memory calls = planObserved(data(list(A, B), 2, list(), address(0)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(OwnerManager.removeOwner, (B, C, 1)));
        assertEq(calls[1].data, abi.encodeCall(OwnerManager.changeThreshold, (2)));
        assertEq(calls[1].description, "set threshold of root to 2");
        assertEdges(calls[1], bytes32(0), bytes32(0));
        assertConverges(declaration(list(A, B), 2, list(), address(0)));
    }

    function testPlanLowersThresholdWithoutOwnerChanges() external {
        safe = deploySafe(list(A, B), 2);
        PlannedCall[] memory calls = planObserved(data(list(A, B), 1, list(), address(0)));
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(OwnerManager.changeThreshold, (1)));
        assertConverges(declaration(list(A, B), 1, list(), address(0)));
    }

    function testPlanAddAndRemoveOwnersConverges() external {
        assertConverges(declaration(list(B, C, D), 3, list(), address(0)));
    }

    function testPlanReplacesEveryOwnerConverges() external {
        safe = deploySafe(list(A, B), 2);
        assertConverges(declaration(list(C, D), 1, list(), address(0)));
    }

    function testPlanEnablesModules() external {
        PlannedCall[] memory calls = planObserved(data(list(A, B), 1, list(M1, M2), address(0)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(ModuleManager.enableModule, (M2)));
        assertEq(calls[0].description, string.concat("enable module ", vm.toLowercase(vm.toString(M2)), " on root"));
        assertEq(calls[1].data, abi.encodeCall(ModuleManager.enableModule, (M1)));
        assertEdges(calls[0], LibEdge.controls(M2, address(safe), LibEdge.SAFE_MODULE), bytes32(0));
        assertEdges(calls[1], LibEdge.controls(M1, address(safe), LibEdge.SAFE_MODULE), bytes32(0));
        assertConverges(declaration(list(A, B), 1, list(M1, M2), address(0)));
    }

    function testPlanDisablesModulesWithLinkedListPredecessors() external {
        enableModules(list(M1, M2, M3));
        (address[] memory observed,) = safe.getModulesPaginated(LibSafe.SAFE_MODULES_SENTINEL, 10);
        assertEq(observed[0], M3);
        assertEq(observed[1], M2);
        assertEq(observed[2], M1);
        PlannedCall[] memory calls = planObserved(data(list(A, B), 1, list(M2), address(0)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(ModuleManager.disableModule, (LibSafe.SAFE_MODULES_SENTINEL, M3)));
        assertEq(calls[0].description, string.concat("disable module ", vm.toLowercase(vm.toString(M3)), " on root"));
        assertEq(calls[1].data, abi.encodeCall(ModuleManager.disableModule, (M2, M1)));
        assertEdges(calls[0], bytes32(0), LibEdge.controls(M3, address(safe), LibEdge.SAFE_MODULE));
        assertEdges(calls[1], bytes32(0), LibEdge.controls(M1, address(safe), LibEdge.SAFE_MODULE));
        assertConverges(declaration(list(A, B), 1, list(M2), address(0)));
    }

    function testPlanEnableAndDisableModulesConverges() external {
        enableModules(list(M1, M2));
        assertConverges(declaration(list(A, B), 1, list(M3, M1), address(0)));
    }

    function testPlanSetsGuard() external {
        address guard = address(new AcceptingGuard());
        PlannedCall[] memory calls = planObserved(data(list(A, B), 1, list(), guard));
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(GuardManager.setGuard, (guard)));
        assertEq(calls[0].description, string.concat("set guard of root to ", vm.toLowercase(vm.toString(guard))));
        assertEdges(calls[0], bytes32(0), bytes32(0));
        assertConverges(declaration(list(A, B), 1, list(), guard));
    }

    function testPlanUnsetsGuard() external {
        address guard = address(new AcceptingGuard());
        vm.prank(address(safe));
        safe.setGuard(guard);
        PlannedCall[] memory calls = planObserved(data(list(A, B), 1, list(), address(0)));
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(GuardManager.setGuard, (address(0))));
        assertConverges(declaration(list(A, B), 1, list(), address(0)));
    }

    function testPlanSetsDifferingFallbackHandler() external {
        address handler = address(0xFA11);
        standUpHandler(handler);
        PlannedCall[] memory calls = planObserved(abi.encode(declaration(list(A, B), 1, list(), address(0), handler)));
        assertEq(calls.length, 1);
        assertEq(calls[0].target, address(safe));
        assertEq(calls[0].data, abi.encodeCall(FallbackManager.setFallbackHandler, (handler)));
        assertEq(
            calls[0].description,
            string.concat("set fallback handler of root to ", vm.toLowercase(vm.toString(handler)))
        );
        assertEdges(calls[0], bytes32(0), bytes32(0));
        assertConverges(declaration(list(A, B), 1, list(), address(0), handler));
    }

    function testPlanMatchingFallbackHandlerPlansNoCalls() external {
        address handler = address(0xFA11);
        setFallbackHandler(handler);
        assertEq(planObserved(abi.encode(declaration(list(A, B), 1, list(), address(0), handler))).length, 0);
    }

    function testPlanUnsetsFallbackHandler() external {
        setFallbackHandler(address(0xFA11));
        PlannedCall[] memory calls = planObserved(data(list(A, B), 1, list(), address(0)));
        assertEq(calls.length, 1);
        assertEq(calls[0].data, abi.encodeCall(FallbackManager.setFallbackHandler, (address(0))));
        assertConverges(declaration(list(A, B), 1, list(), address(0)));
    }

    function testPlanReplacesFallbackHandlerConverges() external {
        setFallbackHandler(address(0xFA11));
        standUpHandler(address(0xFA12));
        assertConverges(declaration(list(A, B), 1, list(), address(0), address(0xFA12)));
    }

    function testPlanSetsGuardBeforeFallbackHandler() external {
        address guard = address(new AcceptingGuard());
        address handler = address(0xFA11);
        PlannedCall[] memory calls = planObserved(abi.encode(declaration(list(A, B), 1, list(), guard, handler)));
        assertEq(calls.length, 2);
        assertEq(calls[0].data, abi.encodeCall(GuardManager.setGuard, (guard)));
        assertEq(calls[1].data, abi.encodeCall(FallbackManager.setFallbackHandler, (handler)));
    }

    function testPlanEveryAspectAtOnceConverges() external {
        safe = deploySafe(list(A, B, C), 2);
        enableModules(list(M1, M2));
        setFallbackHandler(address(0xFA11));
        standUpHandler(address(0xFA12));
        assertConverges(declaration(list(D, B), 2, list(M3), address(new AcceptingGuard()), address(0xFA12)));
    }

    function testPlanSixtyFourObservedModulesIsWithinThePage() external {
        address[] memory modules = new address[](64);
        for (uint256 i = 0; i < 64; i++) {
            // forge-lint: disable-next-line(unsafe-typecast)
            modules[i] = address(uint160(0x2000 + i));
        }
        enableModules(modules);
        PlannedCall[] memory calls = planObserved(data(list(A, B), 1, list(), address(0)));
        assertEq(calls.length, 64);
    }

    function testPlanSixtyFiveObservedModulesRaisesTooManyModules() external {
        address[] memory modules = new address[](65);
        for (uint256 i = 0; i < 65; i++) {
            // forge-lint: disable-next-line(unsafe-typecast)
            modules[i] = address(uint160(0x2000 + i));
        }
        enableModules(modules);
        bytes memory encoded = data(list(A, B), 1, list(), address(0));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(encoded));
        vm.expectRevert(abi.encodeWithSelector(SafePolicyResourceKind.TooManyModules.selector, address(safe)));
        kind.plan(address(safe), STATE_HASH, "root", encoded, new bytes[](0), results);
    }

    function testPlanRevertingSafeRaisesObservationReverted() external {
        MockScriptedAnswer reverting = new MockScriptedAnswer();
        reverting.setAnswer(true, hex"c0ffee");
        SafePolicyDeclaration memory d = declaration(list(A), 1, list(), address(0));
        d.safe = payable(address(reverting));
        bytes memory encoded = abi.encode(d);
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(encoded));
        vm.expectRevert(
            abi.encodeWithSelector(
                IResourceKind.ObservationReverted.selector,
                address(reverting),
                abi.encodeCall(OwnerManager.getOwners, ()),
                hex"c0ffee"
            )
        );
        kind.plan(address(safe), STATE_HASH, "root", encoded, new bytes[](0), results);
    }

    function testPlanObservationRevertedCarriesTheFirstFailedResult(
        uint8 failedIndex,
        bytes memory resultData,
        bytes memory returnData
    ) external {
        bytes memory encoded = data(list(A, B), 1, list(), address(0));
        ObservationResult[] memory results = LibDeclaredState.observe(vm, new DataSource[](0), kind.observe(encoded));
        uint256 index = bound(failedIndex, 0, 4);
        results[index].data = resultData;
        results[index].success = false;
        results[index].returnData = returnData;
        vm.expectRevert(
            abi.encodeWithSelector(IResourceKind.ObservationReverted.selector, address(safe), resultData, returnData)
        );
        kind.plan(address(safe), STATE_HASH, "root", encoded, new bytes[](0), results);
    }

    function pick(address[] memory candidates, uint256 mask, uint256 rotation)
        internal
        pure
        returns (address[] memory)
    {
        address[] memory picked = new address[](candidates.length);
        uint256 length = 0;
        for (uint256 i = 0; i < candidates.length; i++) {
            address candidate = candidates[(i + rotation) % candidates.length];
            // forge-lint: disable-next-line(incorrect-shift)
            if (mask & (1 << ((i + rotation) % candidates.length)) != 0) {
                picked[length++] = candidate;
            }
        }
        assembly ("memory-safe") {
            mstore(picked, length)
        }
        return picked;
    }

    struct PolicySeed {
        uint8 ownerMask;
        uint8 moduleMask;
        uint256 thresholdSeed;
        bool guarded;
        uint8 handlerSeed;
    }

    function pool(uint256 base) internal pure returns (address[] memory) {
        address[] memory addresses = new address[](6);
        for (uint256 i = 0; i < 6; i++) {
            // forge-lint: disable-next-line(unsafe-typecast)
            addresses[i] = address(uint160(base + i));
        }
        return addresses;
    }

    function seededPolicy(PolicySeed memory seed, uint256 rotation, address guard)
        internal
        view
        returns (SafePolicyDeclaration memory)
    {
        address[] memory owners = pick(pool(0xA000), bound(seed.ownerMask, 1, 63), rotation);
        return declaration(
            owners,
            bound(seed.thresholdSeed, 1, owners.length),
            pick(pool(0xB000), seed.moduleMask & 63, 5 - rotation),
            seed.guarded ? guard : address(0),
            seed.handlerSeed % 3 == 0 ? address(0) : address(SEEDED_HANDLER_BASE + seed.handlerSeed % 3)
        );
    }

    function testPlanConvergesFromAnyPolicyToAnyPolicy(
        PolicySeed memory observedSeed,
        PolicySeed memory declaredSeed,
        uint256 rotation
    ) external {
        address guard = address(new AcceptingGuard());
        standUpHandler(address(SEEDED_HANDLER_BASE + 1));
        standUpHandler(address(SEEDED_HANDLER_BASE + 2));
        SafePolicyDeclaration memory observed = seededPolicy(observedSeed, 0, guard);
        safe = deploySafe(observed.owners, observed.threshold);
        enableModules(observed.modules);
        vm.prank(address(safe));
        safe.setGuard(observed.guard);
        setFallbackHandler(observed.fallbackHandler);
        assertConverges(seededPolicy(declaredSeed, bound(rotation, 0, 5), guard));
    }

    function testDescribeIsPolicySummary() external view {
        assertEq(
            kind.describe(
                "root",
                abi.encode(
                    declaration(
                        list(A, B), 2, list(M1), address(0xBEEF), LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER
                    )
                )
            ),
            string.concat(
                "root owned by 2 of [",
                vm.toLowercase(vm.toString(A)),
                ", ",
                vm.toLowercase(vm.toString(B)),
                "], modules [",
                vm.toLowercase(vm.toString(M1)),
                "], guard ",
                vm.toLowercase(vm.toString(address(0xBEEF))),
                ", fallback handler ",
                vm.toLowercase(vm.toString(LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER))
            )
        );
    }

    function testEmitJsonIsChecksummedPolicy() external view {
        SafePolicyDeclaration memory d = declaration(
            list(A, B), 2, list(M1, M2), address(0xBEEF), LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER
        );
        d.fallbackHandlerCodehash = LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER_CODEHASH;
        assertEq(
            kind.emitJson(abi.encode(d)),
            string.concat(
                "\"safe\":\"",
                vm.toString(address(safe)),
                "\",\"owners\":[\"",
                vm.toString(A),
                "\",\"",
                vm.toString(B),
                "\"],\"threshold\":2,\"modules\":[\"",
                vm.toString(M1),
                "\",\"",
                vm.toString(M2),
                "\"],\"guard\":\"",
                vm.toString(address(0xBEEF)),
                "\",\"fallbackHandler\":\"",
                vm.toString(LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER),
                "\",\"fallbackHandlerCodehash\":\"",
                vm.toString(LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER_CODEHASH),
                "\""
            )
        );
        assertEq(
            kind.emitJson(data(list(A), 1, list(), address(0))),
            string.concat(
                "\"safe\":\"",
                vm.toString(address(safe)),
                "\",\"owners\":[\"",
                vm.toString(A),
                "\"],\"threshold\":1,\"modules\":[],\"guard\":\"",
                vm.toString(address(0)),
                "\",\"fallbackHandler\":\"",
                vm.toString(address(0)),
                "\",\"fallbackHandlerCodehash\":\"",
                vm.toString(bytes32(0)),
                "\""
            )
        );
    }

    function testEmitJsonEndsWithChecksummedFallbackHandlerThenPaddedCodehash() external view {
        SafePolicyDeclaration memory d = declaration(list(TEXT_OWNER), 1, list(), TEXT_GUARD);
        d.safe = payable(TEXT_SAFE);
        d.fallbackHandler = TEXT_HANDLER;
        d.fallbackHandlerCodehash = LEADING_ZERO_HASH;
        assertEq(
            kind.emitJson(abi.encode(d)),
            "\"safe\":\"0x5aAeb6053F3E94C9b9A09f33669435E7Ef1BeAed\",\"owners\":[\"0xdbF03B407c01E7cD3CBea99509d93f8DDDC8C6FB\"],\"threshold\":1,\"modules\":[],\"guard\":\"0xD1220A0cf47c7B9Be7A2E6BA89F429762e7b9aDb\",\"fallbackHandler\":\"0xfB6916095ca1df60bB79Ce92cE3Ea74c37c5d359\",\"fallbackHandlerCodehash\":\"0x000000000000000000000000000000000000000000000000000000000000c0de\""
        );
    }

    function testCheckRefusesCodehashOfNoFallbackHandler(bytes32 codehash) external view {
        vm.assume(codehash != bytes32(0));
        assertEq(kind.check(handlerData(address(0), codehash)), "codehash of no fallback handler");
    }

    function testCheckRefusesZeroFallbackHandlerCodehash(address handler) external view {
        vm.assume(handler != address(0));
        assertEq(kind.check(handlerData(handler, bytes32(0))), "zero fallback handler codehash");
    }

    function testCheckReturnsListRefusalsBeforeFallbackHandlerCodehashRefusals(address handler, bytes32 codehash)
        external
        view
    {
        vm.assume(handler != address(0));
        vm.assume(codehash != bytes32(0));
        SafePolicyDeclaration memory d = declaration(list(A, A), 1, list(M1, M1), address(0));
        d.fallbackHandlerCodehash = codehash;
        assertEq(kind.check(abi.encode(d)), "duplicate owner");
        d.owners = list(A, B);
        assertEq(kind.check(abi.encode(d)), "duplicate module");
        d.modules = list(M1);
        assertEq(kind.check(abi.encode(d)), "codehash of no fallback handler");

        d.owners = list(A, A);
        d.modules = list(M1, M1);
        d.fallbackHandler = handler;
        d.fallbackHandlerCodehash = bytes32(0);
        assertEq(kind.check(abi.encode(d)), "duplicate owner");
        d.owners = list(A, B);
        assertEq(kind.check(abi.encode(d)), "duplicate module");
        d.modules = list(M1);
        assertEq(kind.check(abi.encode(d)), "zero fallback handler codehash");
    }

    function testCheckOnUndeployedSafeReturnsFallbackHandlerCodehashRefusalsBeforeIdentity(
        address handler,
        bytes32 codehash
    ) external {
        vm.assume(handler != address(0));
        vm.assume(codehash != bytes32(0));
        address undeployed = makeAddr("undeployed safe");
        assertEq(undeployed.code.length, 0);
        assertEq(kind.check(handlerData(undeployed, address(0), codehash)), "codehash of no fallback handler");
        assertEq(kind.check(handlerData(undeployed, handler, bytes32(0))), "zero fallback handler codehash");
        vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeUnknownProxyCodehash.selector, undeployed, bytes32(0)));
        kind.check(handlerData(undeployed, address(0), bytes32(0)));
    }

    function testCheckFallbackHandlerWithoutCodeRaisesFallbackHandlerNotDeployed(address handler, bytes32 codehash)
        external
    {
        vm.assume(handler != address(0));
        vm.assume(handler.code.length == 0);
        vm.assume(codehash != bytes32(0));
        vm.expectRevert(
            abi.encodeWithSelector(SafePolicyResourceKind.FallbackHandlerNotDeployed.selector, address(safe), handler)
        );
        kind.check(handlerData(handler, codehash));
    }

    function testCheckFundedFallbackHandlerDeclaredAtEmptyCodeHashRaisesFallbackHandlerNotDeployed() external {
        address handler = makeAddr("funded handler");
        vm.deal(handler, 1);
        assertEq(handler.codehash, keccak256(""));
        vm.expectRevert(
            abi.encodeWithSelector(SafePolicyResourceKind.FallbackHandlerNotDeployed.selector, address(safe), handler)
        );
        kind.check(handlerData(handler, keccak256("")));
    }

    function testCheckOtherFallbackHandlerCodehashRaisesSafeCodehashMismatch(bytes32 wrong) external {
        address handler = makeAddr("handler");
        standUpHandler(handler);
        bytes32 actual = keccak256(handler.code);
        vm.assume(wrong != bytes32(0));
        vm.assume(wrong != actual);
        vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeCodehashMismatch.selector, handler, wrong, actual));
        kind.check(handlerData(handler, wrong));
    }

    function testCheckFallbackHandlerWithCodeReplacedRaisesSafeCodehashMismatch() external {
        address handler = makeAddr("handler");
        standUpHandler(handler);
        bytes32 declared = keccak256(handler.code);
        assertEq(kind.check(handlerData(handler, declared)), "");
        vm.etch(handler, hex"60006000fd");
        vm.expectRevert(
            abi.encodeWithSelector(LibSafe.SafeCodehashMismatch.selector, handler, declared, keccak256(handler.code))
        );
        kind.check(handlerData(handler, declared));
    }

    function testCheckOrderIsIdentityThenFallbackHandlerNotDeployedThenCodehashMismatch(bytes32 wrong) external {
        address handler = makeAddr("handler");
        address notASafe = makeAddr("not a safe");
        vm.etch(notASafe, hex"fe");
        bytes memory unknownProxy =
            abi.encodeWithSelector(LibSafe.SafeUnknownProxyCodehash.selector, notASafe, keccak256(notASafe.code));
        vm.assume(wrong != bytes32(0));

        vm.expectRevert(unknownProxy);
        kind.check(handlerData(notASafe, handler, wrong));
        vm.expectRevert(
            abi.encodeWithSelector(SafePolicyResourceKind.FallbackHandlerNotDeployed.selector, address(safe), handler)
        );
        kind.check(handlerData(handler, wrong));

        standUpHandler(handler);
        vm.assume(wrong != keccak256(handler.code));
        vm.expectRevert(unknownProxy);
        kind.check(handlerData(notASafe, handler, wrong));
        vm.expectRevert(
            abi.encodeWithSelector(LibSafe.SafeCodehashMismatch.selector, handler, wrong, keccak256(handler.code))
        );
        kind.check(handlerData(handler, wrong));
    }

    function testCheckAcceptsFallbackHandlerHoldingDeclaredCode(bytes memory code) external {
        vm.assume(code.length != 0);
        // EIP-3541: no deployed code starts with 0xEF, and vm.etch refuses an 0xEF01 prefix.
        vm.assume(code[0] != 0xEF);
        address handler = makeAddr("handler");
        vm.etch(handler, code);
        assertEq(kind.check(handlerData(handler, keccak256(code))), "");
    }

    function testCheckAcceptsCanonicalFallbackHandlerAtItsPinnedCodehash() external {
        vm.etch(
            LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER,
            LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER_RUNTIME_CODE
        );
        assertEq(
            kind.check(
                handlerData(
                    LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER,
                    LibSafe.SAFE_V1_4_1_COMPATIBILITY_FALLBACK_HANDLER_CODEHASH
                )
            ),
            ""
        );
    }

    function codeReadsDuringCheck(address account, bytes memory encoded) internal returns (uint256) {
        vm.startStateDiffRecording();
        kind.check(encoded);
        VmSafe.AccountAccess[] memory accesses = vm.stopAndReturnStateDiff();
        uint256 reads = 0;
        for (uint256 i = 0; i < accesses.length; i++) {
            if (
                accesses[i].account == account
                    && (accesses[i].kind == VmSafe.AccountAccessKind.Extcodesize
                        || accesses[i].kind == VmSafe.AccountAccessKind.Extcodehash
                        || accesses[i].kind == VmSafe.AccountAccessKind.Extcodecopy)
            ) {
                reads++;
            }
        }
        return reads;
    }

    function testCheckZeroFallbackHandlerWithZeroCodehashPassesWithoutReadingHandlerCode() external {
        bytes memory noHandler = handlerData(address(0), bytes32(0));
        assertEq(kind.check(noHandler), "");
        assertEq(codeReadsDuringCheck(address(0), noHandler), 0);

        address handler = makeAddr("handler");
        standUpHandler(handler);
        bytes memory withHandler = handlerData(handler, keccak256(handler.code));
        assertGt(codeReadsDuringCheck(handler, withHandler), 0);
    }
}
