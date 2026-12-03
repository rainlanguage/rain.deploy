// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DerivedDeploy} from "../../../src/abstract/RainDeployVerifyBase.sol";
import {DeployDeclaration, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {RainDeployVerifyChain} from "../../../src/abstract/RainDeployVerifyChain.sol";
import {LibRainDeploy, SupportedNetwork} from "../../../src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "../../../src/lib/LibRainDeployZoltuMechanism.sol";
import {ExampleDeploySuites} from "../../abstract/ExampleDeploySuites.sol";
import {LocalForkVm} from "../../concrete/LocalForkVm.sol";
import {MockDeployableV2} from "../../concrete/MockDeployableV2.sol";
import {
    BYTECODE_HASH as CONFIG_REGISTRY_BYTECODE_HASH,
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_DEPLOYED_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "../../../src/generated/candidate/ConfigRegistry.sol";

/// @title RainDeployVerifyChainTest
/// @notice `RainDeployVerifyChain` inherited by a exemplar repo whose versions
/// are made live on every network by `setUp`, so the inherited
/// `checkReleasedLive` is the passing case: it forks
/// every network `declaration().networks` returns and finds both released suites.
/// The candidate is etched too, so nothing here depends on whether the matrix
/// happens to reach it — `RainDeployVerifyChainCandidateTest`, in
/// `RainDeployVerifyChainCandidate.t.sol`, is what says it does not.
///
/// `setUp` places the code with a persistent `vm.etch` rather than pointing the
/// exemplar at some real deployment in another repo. A real one would make this
/// suite fail whenever that unrelated deployment moved — which is precisely the
/// signal this group exists to raise for its own repo, and precisely the wrong
/// thing to import into this one.
///
/// ## Absence is CONSTRUCTED here, never assumed
///
/// Every state this contract puts the matrix in is one it etches: present, wrong
/// code, and — the case below — absent. Absent is `vm.etch(addr, hex"")` on an
/// account that STAYS persistent, so each fork the matrix creates carries the
/// empty account no matter what that network holds.
///
/// Revoking persistence instead hands the matrix the real network, which turns
/// "nothing is deployed at this address" from something the fixture arranged
/// into a claim about the world. That claim is false here: the exemplar's
/// addresses come from `src/generated/candidate/`, which is exactly what
/// `Manual sol artifacts` broadcasts, and the Zoltu factory lets anyone deploy
/// the `ConfigRegistry` candidate there. A negative case resting on its absence
/// asserts nothing once it lands and reports `next call did not revert as
/// expected` — a fixture that only worked while the repo had not yet done the
/// thing it exists to do.
///
/// Pointing the fixture at a mock nobody deploys would move that dependency
/// rather than remove it: the Zoltu factory is permissionless, so no address is
/// structurally unoccupiable. Etching the state the assertion is about is what
/// removes it.
///
/// The etch does not make the passing case circular. It writes the runtime code
/// the compiler emits, while the expectation is derived independently by running
/// the recorded CREATION code through the Zoltu factory. That the two agree is
/// the assertion. `testChainCodeHashMismatchReverts` is what proves it: it
/// leaves the etch in place and changes only the code, and the check still
/// fails, which it could not do if the expectation were read from the etch.
contract RainDeployVerifyChainTest is ExampleDeploySuites, RainDeployVerifyChain {
    function declaration() internal view override returns (DeployDeclaration memory) {
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        LibRainDeployZoltuMechanism.extend(d);
        addExample(d);
        return d;
    }

    /// The second suite's address, derived from `MockDeployableV2`'s creation
    /// code by the same derivation `ExampleDeploySuites` declares, so the etch
    /// in `setUp` lands on the address the matrix reads.
    /// @return The address.
    function secondDeployedAddress() internal pure returns (address) {
        return LibRainDeploy.zoltuAddress(type(MockDeployableV2).creationCode);
    }

    /// The second suite's runtime code.
    /// @return The runtime code.
    function secondRuntimeCode() internal pure returns (bytes memory) {
        return type(MockDeployableV2).runtimeCode;
    }

    /// Makes every exemplar version live on every fork, which is what the
    /// inherited test then verifies. Persistent so it survives each
    /// `createSelectFork` inside the loop.
    function setUp() external {
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, CONFIG_REGISTRY_RUNTIME_CODE);
        vm.makePersistent(CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        vm.etch(secondDeployedAddress(), secondRuntimeCode());
        vm.makePersistent(secondDeployedAddress());
    }

    /// A version that is not on a network MUST fail, naming the network and the address.
    function testChainNotDeployedReverts() external {
        // Emptied, and left persistent, so every fork carries an empty account
        // here rather than whatever the network holds.
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, hex"");

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.NotDeployedOnNetwork.selector,
                LibRainDeploy.ARBITRUM_ONE,
                CONFIG_REGISTRY_DEPLOYED_ADDRESS
            )
        );
        this.checkReleasedLive();
    }

    /// The matrix MUST create every fork BEFORE it checks anything on any of
    /// them, for the reason `LibRainDeploy.createForks` gives: a fork created
    /// after the first select is seeded with whatever was read before it, so a
    /// deployed address the caller touched first would read as absent on every
    /// network but the one the matrix reaches first.
    ///
    /// A run that fails on that FIRST network is what makes the order visible.
    /// The matrix never reached the last supported network, so a fork of it
    /// exists only if it was created up front.
    function testChainMatrixCreatesEveryForkFirst() external {
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, hex"");

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.NotDeployedOnNetwork.selector,
                LibRainDeploy.ARBITRUM_ONE,
                CONFIG_REGISTRY_DEPLOYED_ADDRESS
            )
        );
        this.checkReleasedLive();

        // This test forks nothing of its own, so the matrix's forks are ids 0
        // upwards in `declaration().networks` order. Selecting the last of them at
        // all is the assertion; the chain ids say it is a different network
        // from the one the failure named, rather than another fork of it.
        uint256 lastNetwork = LibRainDeploy.supportedNetworks().length - 1;
        vm.selectFork(0);
        uint256 firstChainId = block.chainid;
        vm.selectFork(lastNetwork);
        assertNotEq(block.chainid, firstChainId);
    }

    /// EVERY suite MUST be checked, not just the first one the matrix
    /// reaches. The version missing here is the LAST one, so a matrix that
    /// stopped after the first version would pass.
    function testChainNotDeployedRevertsForALaterSuite() external {
        vm.etch(secondDeployedAddress(), hex"");

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.NotDeployedOnNetwork.selector, LibRainDeploy.ARBITRUM_ONE, secondDeployedAddress()
            )
        );
        this.checkReleasedLive();
    }

    /// EVERY network MUST be forked, not just the first. A completed matrix
    /// leaves the LAST supported network selected, which a matrix that stopped
    /// early cannot do — and unlike a missing deployment, nothing about the
    /// passing case itself distinguishes the two.
    function testChainMatrixReachesTheLastSupportedNetwork() external {
        string[] memory networks = LibRainDeploy.supportedNetworks();

        uint256 lastForkId = vm.createSelectFork(networks[networks.length - 1]);
        (lastForkId);
        uint256 lastChainId = block.chainid;

        // Start somewhere the matrix does not end, so arriving at `lastChainId`
        // means the matrix moved rather than that it never forked at all.
        uint256 firstForkId = vm.createSelectFork(networks[0]);
        (firstForkId);
        assertNotEq(block.chainid, lastChainId);

        this.checkReleasedLive();

        assertEq(block.chainid, lastChainId);
    }

    /// A bad cell ends the run AT that cell. The matrix does not run the rest
    /// of itself out and report the first failure once it gets to the end,
    /// which is a different contract with identical revert data: the same
    /// error, after every remaining fork has been selected and read.
    ///
    /// The selected fork is what separates them, and it is the failing-case
    /// half of `testChainMatrixReachesTheLastSupportedNetwork`. A run that
    /// stopped is still on the network its error names; one that ran to the
    /// end is on the last supported network. Starting on the last network is
    /// what makes staying an observation rather than an accident: arriving at
    /// the first network says the matrix moved, and the assertion says that is
    /// where it stopped.
    function testChainFailureEndsTheRunAtThatCell() external {
        // Emptied before anything forks, and left persistent, so every fork the
        // matrix creates carries an empty account here.
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, hex"");

        string[] memory networks = LibRainDeploy.supportedNetworks();

        uint256 firstForkId = vm.createSelectFork(networks[0]);
        (firstForkId);
        uint256 firstChainId = block.chainid;

        uint256 lastForkId = vm.createSelectFork(networks[networks.length - 1]);
        (lastForkId);
        assertNotEq(block.chainid, firstChainId);

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.NotDeployedOnNetwork.selector,
                LibRainDeploy.ARBITRUM_ONE,
                CONFIG_REGISTRY_DEPLOYED_ADDRESS
            )
        );
        this.checkReleasedLive();

        assertEq(block.chainid, firstChainId);
    }

    /// The early return for an empty set is about having NOTHING to check, not about the networks.
    function testChainWithASingleSubjectDoesFork() external {
        (bool activeBefore,) = address(vm).call(abi.encodeWithSignature("activeFork()"));
        assertFalse(activeBefore, "a fork was selected before the call");

        // One subject, and `setUp` left it etched persistently, so it is live
        // with its recorded hash on whichever forks the matrix creates and the
        // check itself passes on all of them.
        DeploySuite[] memory suites = new DeploySuite[](1);
        suites[0] = declaration().released[0];
        assertEq(suites[0].storedDeployedAddress, CONFIG_REGISTRY_DEPLOYED_ADDRESS);

        checkDeployedOnSupportedNetworks(declaration(), suites);

        (bool activeAfter,) = address(vm).call(abi.encodeWithSignature("activeFork()"));
        assertTrue(activeAfter, "the matrix checked a subject without forking");
    }

    /// Code on a network that is not the code the version's creation code
    /// produces MUST fail hard, naming the network and BOTH hashes.
    ///
    /// This is also the shape of a chain-dependent runtime — a constructor that
    /// reads `block.chainid` deploys different code per network — which is a
    /// defect in the contract rather than something to record a hash per chain
    /// for.
    ///
    /// It doubles as the proof that the expectation is derived rather than
    /// observed: the wrong code is etched at the address the check reads, so if
    /// the derivation took its expectation from there this would pass.
    function testChainCodeHashMismatchReverts() external {
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, hex"6001");

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                LibRainDeploy.ARBITRUM_ONE,
                CONFIG_REGISTRY_DEPLOYED_ADDRESS,
                CONFIG_REGISTRY_BYTECODE_HASH,
                keccak256(hex"6001")
            )
        );
        this.checkReleasedLive();
    }

    /// A deploy step whose factory reports the address in its step data and leaves no code there.
    /// @param stepData The address to report, abi-encoded.
    /// @return The reported address.
    function codelessDeployStep(Vm, string memory, address, bytes memory stepData) internal pure returns (address) {
        return abi.decode(stepData, (address));
    }

    /// Broadcasts the config registry over the declaration's networks through
    /// `codelessDeployStep`.
    /// @return The fork of each network.
    function externalBroadcastConfigRegistry() external returns (uint256[] memory) {
        SupportedNetwork[] memory networks = LibRainDeploy.declaredNetworkConfigs(declaration().networks);
        return LibRainDeploy.deployStepToNetworks(
            vm,
            networks,
            address(this),
            codelessDeployStep,
            LibRainDeploy.everyNetwork(
                networks.length,
                abi.encode(CONFIG_REGISTRY_DEPLOYED_ADDRESS),
                CONFIG_REGISTRY_DEPLOYED_ADDRESS,
                CONFIG_REGISTRY_DEPLOYED_ADDRESS
            ),
            CONFIG_REGISTRY_BYTECODE_HASH,
            declaration().released[0].dependencies
        );
    }

    function testChainGroupAndBroadcastRefuseMissingCodeAlike() external {
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, hex"");
        bytes memory refusal = abi.encodeWithSelector(
            LibRainDeploy.NotDeployedOnNetwork.selector, LibRainDeploy.ARBITRUM_ONE, CONFIG_REGISTRY_DEPLOYED_ADDRESS
        );

        vm.expectRevert(refusal);
        this.checkReleasedLive();

        vm.expectRevert(refusal);
        this.externalBroadcastConfigRegistry();
    }

    function testChainGroupAndBroadcastRefuseAWrongHashAlike() external {
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, hex"6001");
        bytes memory refusal = abi.encodeWithSelector(
            LibRainDeploy.CodeHashMismatchOnNetwork.selector,
            LibRainDeploy.ARBITRUM_ONE,
            CONFIG_REGISTRY_DEPLOYED_ADDRESS,
            CONFIG_REGISTRY_BYTECODE_HASH,
            keccak256(hex"6001")
        );

        vm.expectRevert(refusal);
        this.checkReleasedLive();

        vm.expectRevert(refusal);
        this.externalBroadcastConfigRegistry();
    }

    /// Deriving MUST leave the derived address exactly as it found it. The
    /// derivation clears that address to run the creation code there, so if it
    /// did not put things back, a persistent deployment would be destroyed
    /// before the networks were ever read — and the matrix would report every
    /// suite missing everywhere.
    ///
    /// The nonce is checked as well as the code, and it is the part that
    /// discriminates. A local deploy that survived would leave the SAME runtime
    /// code sitting there, so comparing code alone cannot tell "put back" from
    /// "deployed over the top" — but a `CREATE2` deploy leaves the account at
    /// nonce 1, while a restored etch is at nonce 0.
    function testDerivationRestoresCodeAtDerivedAddress() external {
        assertEq(CONFIG_REGISTRY_DEPLOYED_ADDRESS.code, CONFIG_REGISTRY_RUNTIME_CODE);
        assertEq(secondDeployedAddress().code, secondRuntimeCode());
        assertEq(vm.getNonce(CONFIG_REGISTRY_DEPLOYED_ADDRESS), 0);
        assertEq(vm.getNonce(secondDeployedAddress()), 0);

        DerivedDeploy[] memory derived = deriveDeployments(declaration(), allSuites(declaration()));
        assertEq(derived.length, 4);

        assertEq(CONFIG_REGISTRY_DEPLOYED_ADDRESS.code, CONFIG_REGISTRY_RUNTIME_CODE);
        assertEq(secondDeployedAddress().code, secondRuntimeCode());
        assertEq(vm.getNonce(CONFIG_REGISTRY_DEPLOYED_ADDRESS), 0);
        assertEq(vm.getNonce(secondDeployedAddress()), 0);
    }

    /// The derivations MUST be computed before anything forks, which is why
    /// the matrix takes them as an argument rather than computing them: a
    /// derivation is a local deploy at the very address the checks read, so one
    /// that happened with a fork selected would either collide with the
    /// deployment under test or read it back as its own expectation.
    ///
    /// "Before anything forks" is observable as a COUNT. The whole run opens
    /// exactly one fork per supported network and not one more, so a fork
    /// opened to derive on is an extra one. Fork ids are handed out in creation
    /// order from zero and this test creates none of its own, so the run's ids
    /// are exactly `0 .. declaration().networks.length - 1`: selecting the last of
    /// them says the matrix really did open one per network, and the id past
    /// the end not existing is what says nothing else opened one. `selectFork`
    /// reverts on an id that was never created, so the low-level call failing
    /// IS "there is no such fork".
    ///
    /// The empty-set case cannot say this. It asserts that a matrix with
    /// nothing to check forks nothing at all, which a derivation over an empty
    /// list satisfies however it is ordered — this contract is where there are
    /// suites to derive.
    function testChainDerivationOpensNoForkOfItsOwn() external {
        uint256 networkCount = LibRainDeploy.supportedNetworks().length;

        this.checkReleasedLive();

        vm.selectFork(networkCount - 1);

        (bool extraFork,) = address(vm).call(abi.encodeWithSignature("selectFork(uint256)", networkCount));
        assertFalse(extraFork, "the run opened a fork that is not one of the supported networks");
    }

    /// External wrapper for `LibRainDeploy.checkNetworkChainId` so `vm.expectRevert` works at the
    /// correct call depth.
    /// @param network The catalogue entry the selected chain is checked against.
    function externalCheckNetworkChainId(SupportedNetwork memory network) external view {
        LibRainDeploy.checkNetworkChainId(network);
    }

    /// External wrapper for `checkNetworkChainIds` so `vm.expectRevert` works
    /// at the correct call depth.
    /// @param networks The roster to check.
    function externalCheckNetworkChainIds(SupportedNetwork[] memory networks) external {
        checkNetworkChainIds(networks);
    }

    /// External wrapper for `checkDeployedOnNetworks`.
    /// @param networks The networks to check on.
    /// @param suites The suites to check.
    function externalCheckDeployedOnNetworks(SupportedNetwork[] memory networks, DeploySuite[] memory suites) external {
        checkDeployedOnNetworks(declaration(), networks, suites);
    }

    /// The chain group checks the chain id before any suite.
    function testChainGroupRefusesAMisboundEndpoint() external {
        vm.etch(CONFIG_REGISTRY_DEPLOYED_ADDRESS, hex"");
        string[] memory names = new string[](1);
        names[0] = LibRainDeploy.ARBITRUM_ONE;
        SupportedNetwork[] memory networks = LibRainDeploy.declaredNetworkConfigs(names);
        networks[0].chainId = 137;

        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.NetworkChainIdMismatch.selector, LibRainDeploy.ARBITRUM_ONE, 137, 42161
            )
        );
        this.externalCheckDeployedOnNetworks(networks, declaration().released);
    }

    /// The chain group forks through `vm`: a network whose name is neither an alias nor a URL is refused by the
    /// `createFork` cheatcode itself.
    function testChainGroupForksThroughTheVm() external {
        DeploySuite[] memory suites = new DeploySuite[](1);
        suites[0] = declaration().released[0];
        // Derivation resolves the suite's own networks before forking, so only the forked roster holds the bad name.
        SupportedNetwork[] memory networks = new SupportedNetwork[](2);
        networks[0] = SupportedNetwork({name: "no-such-alias", chainId: 1, explorerUrl: "", defaultRpcUrl: ""});
        networks[1] = LibRainDeploy.declaredNetworkConfigs(suites[0].networks)[0];

        vm.expectRevert(
            abi.encodeWithSignature("CheatcodeError(string)", "vm.createFork: invalid rpc url: no-such-alias")
        );
        this.externalCheckDeployedOnNetworks(networks, suites);
    }

    /// PROPERTY: a declared chain id that is not the reported one fails hard,
    /// naming the network and BOTH ids.
    ///
    /// Exact values rather than a bare revert: the two ids are what tells a
    /// reader whether the declaration is wrong or the alias is bound to a
    /// different network, and those are opposite fixes.
    function testChainIdMismatchReverts() external {
        vm.chainId(22);
        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.NetworkChainIdMismatch.selector, "alpha", 11, 22));
        this.externalCheckNetworkChainId(
            SupportedNetwork({name: "alpha", chainId: 11, explorerUrl: "", defaultRpcUrl: ""})
        );
    }

    /// PROPERTY: a declared chain id that IS the reported one passes.
    ///
    /// The other half of the discrimination: without it a check that reverted
    /// on every pair would satisfy the case above.
    function testChainIdMatchPasses() external {
        vm.chainId(11);
        this.externalCheckNetworkChainId(
            SupportedNetwork({name: "alpha", chainId: 11, explorerUrl: "", defaultRpcUrl: ""})
        );
    }

    /// PROPERTY: the chain id read is the one the ENDPOINT reports, on a fork
    /// that really was created.
    ///
    /// The roster's own pass is the inherited
    /// `testSupportedNetworkChainIdsAreBound`, which cannot say where the
    /// number came from — a check reading `block.chainid` off the unforked
    /// 31337 EVM would fail there for every network, but so would one reading
    /// it off the wrong fork, and neither is distinguishable from the other by
    /// a green run. This declares a chain id no network has for an alias that
    /// really resolves, and the id in the revert is the one that endpoint
    /// answers with: `1`, which is Ethereum's and not 31337.
    function testChainIdIsReadFromTheForkedEndpoint() external {
        SupportedNetwork[] memory networks = new SupportedNetwork[](1);
        networks[0] =
            SupportedNetwork({name: LibRainDeploy.ETHEREUM, chainId: 987654, explorerUrl: "", defaultRpcUrl: ""});

        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.NetworkChainIdMismatch.selector, LibRainDeploy.ETHEREUM, 987654, 1)
        );
        this.externalCheckNetworkChainIds(networks);
    }

    /// PROPERTY: EVERY entry in the roster is checked, not just the first.
    ///
    /// The wrong id is on the LAST entry, behind one that is right, so a loop
    /// that stopped at the first agreement would pass.
    function testChainIdChecksEveryEntry() external {
        SupportedNetwork[] memory networks = new SupportedNetwork[](2);
        networks[0] = SupportedNetwork({name: LibRainDeploy.ETHEREUM, chainId: 1, explorerUrl: "", defaultRpcUrl: ""});
        networks[1] = SupportedNetwork({name: LibRainDeploy.BASE, chainId: 987654, explorerUrl: "", defaultRpcUrl: ""});

        vm.expectRevert(
            abi.encodeWithSelector(LibRainDeploy.NetworkChainIdMismatch.selector, LibRainDeploy.BASE, 987654, 8453)
        );
        this.externalCheckNetworkChainIds(networks);
    }

    /// PROPERTY: an empty roster fails rather than passing having forked
    /// nothing.
    ///
    /// The one shape of roster that satisfies every loop here without a
    /// subject, and the shape a repo that narrowed the list all the way down
    /// would be in.
    function testChainIdEmptyRosterReverts() external {
        vm.expectRevert(LibRainDeploy.NoNetworks.selector);
        this.externalCheckNetworkChainIds(new SupportedNetwork[](0));
    }

    /// The matrix over both released suites on local forks.
    function externalCheckOnLocalForks() external {
        checkDeployedOnNetworks(
            declaration(),
            Vm(address(new LocalForkVm())),
            LibRainDeploy.declaredNetworkConfigs(declaration().networks),
            declaration().released
        );
    }

    /// Each suite is held to its own derived code hash: both suites, with different code, pass on local forks.
    function testLocalMatrixPassesEachSuiteAtItsOwnHash() external {
        assertNotEq(keccak256(secondRuntimeCode()), CONFIG_REGISTRY_BYTECODE_HASH);
        this.externalCheckOnLocalForks();
    }

    /// The later suite holding other code is refused naming its own code hash, not the first suite's.
    function testLocalMatrixRefusesALaterSuiteNamingItsOwnHash() external {
        vm.etch(secondDeployedAddress(), hex"6001");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibRainDeploy.CodeHashMismatchOnNetwork.selector,
                declaration().networks[0],
                secondDeployedAddress(),
                keccak256(secondRuntimeCode()),
                keccak256(hex"6001")
            )
        );
        this.externalCheckOnLocalForks();
    }

    /// External wrapper for `checkDeployedOnSupportedNetworks` over the released suites.
    function checkReleasedLive() external {
        checkDeployedOnSupportedNetworks(declaration(), declaration().released);
    }
}
