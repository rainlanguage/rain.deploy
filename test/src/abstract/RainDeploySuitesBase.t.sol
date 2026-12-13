// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {LibEncodableDeploySuite} from "../../lib/LibEncodableDeploySuite.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";

import {
    DeploySuite,
    DuplicateDeploySuite,
    InvalidDeploySuiteKey,
    UnknownDeploymentSuite
} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {ExampleDeploy} from "../../concrete/ExampleDeploy.sol";
import {DuplicateDeploySuites} from "../../concrete/DuplicateDeploySuites.sol";
import {EmptyKeyDeploySuites} from "../../concrete/EmptyKeyDeploySuites.sol";
import {SameLengthKeyDeploySuites} from "../../concrete/SameLengthKeyDeploySuites.sol";
import {SeparatorKeyDeploySuites} from "../../concrete/SeparatorKeyDeploySuites.sol";
import {ShortestKeyDeploySuites} from "../../concrete/ShortestKeyDeploySuites.sol";
import {MockDeployableV2} from "../../concrete/MockDeployableV2.sol";
import {LibRainDeploy} from "../../../src/lib/LibRainDeploy.sol";

/// @title RainDeploySuitesBaseTest
/// @notice The registry itself: one declaration, keyed lookup, and the two ways
/// a key can be wrong.
///
/// The registry is what replaces a chain of `else if` arms. `st0x.deploy`'s
/// production script is ten such arms of identical shape, and it restates its
/// valid keys in a revert string that nothing keeps in step with the arms —
/// so the failure message and the actual set of suites are free to drift. Here
/// they are the same array, which is what these tests pin.
contract RainDeploySuitesBaseTest is Test {
    ExampleDeploy internal sSuites;

    /// The fixture declaration, as a deploy script would inherit it.
    function setUp() external {
        sSuites = new ExampleDeploy();
    }

    /// The registry MUST be the released suites, in
    /// declaration order. Both sides of the repo read this one array, which is
    /// what makes deploying one thing and verifying another unrepresentable
    /// rather than merely unlikely.
    function testAllSuitesIsTheReleasedSuitesInOrder() external view {
        DeploySuite[] memory suites = LibEncodableDeploySuite.lazy(sSuites.externalAllSuites());

        assertEq(suites.length, 4);
        assertEq(suites[0].suite, "config-registry@0_0_1");
        assertEq(suites[1].suite, "second-address");
        assertEq(suites[2].suite, "config-registry@0_0_2");
        assertEq(suites[3].suite, "second-address@0_0_2");
    }

    /// Every declared key MUST select its own suite. A deploy is dispatched per
    /// suite, so each has to be individually selectable — including a frozen
    /// release, which is how an old snapshot reaches a chain added after it.
    function testEverySuiteIsSelectableByKey() external view {
        DeploySuite[] memory suites = LibEncodableDeploySuite.lazy(sSuites.externalAllSuites());

        for (uint256 i = 0; i < suites.length; i++) {
            DeploySuite memory selected = LibEncodableDeploySuite.lazy(sSuites.externalSuiteByName(suites[i].suite));
            assertEq(selected.suite, suites[i].suite);
            assertEq(keccak256(selected.creationCode.get()), keccak256(suites[i].creationCode.get()));
            assertEq(selected.storedDeployedAddress, suites[i].storedDeployedAddress);
            assertEq(selected.artifactPath, suites[i].artifactPath);
        }
    }

    /// Two suites that record the SAME creation code MUST still be selectable
    /// apart: they are separately deployable records, so the key is the only
    /// thing that distinguishes them.
    function testSuitesSharingCreationCodeSelectApart() external view {
        DeploySuite memory released = LibEncodableDeploySuite.lazy(sSuites.externalSuiteByName("config-registry@0_0_1"));
        DeploySuite memory rereleased =
            LibEncodableDeploySuite.lazy(sSuites.externalSuiteByName("config-registry@0_0_2"));

        assertEq(keccak256(released.creationCode.get()), keccak256(rereleased.creationCode.get()));
        assertEq(released.storedDeployedAddress, rereleased.storedDeployedAddress);
        assertNotEq(keccak256(bytes(released.suite)), keccak256(bytes(rereleased.suite)));
    }

    /// An unknown key MUST fail naming EVERY valid key. Not one hardcoded
    /// string: the list is built from the registry, so it cannot fall behind
    /// the suites it describes.
    function testUnknownSuiteNamesEveryValidSuite() external {
        vm.expectRevert(
            abi.encodeWithSelector(
                UnknownDeploymentSuite.selector,
                "mock-deployable",
                "config-registry@0_0_1, second-address, config-registry@0_0_2, second-address@0_0_2"
            )
        );
        sSuites.externalSuiteByName("mock-deployable");
    }

    function testSuiteIndexIsEachKeysPositionAndTheLengthForAnUnknownKey() external view {
        DeploySuite[] memory suites = LibEncodableDeploySuite.lazy(sSuites.externalAllSuites());
        for (uint256 i = 0; i < suites.length; i++) {
            assertEq(sSuites.externalSuiteIndex(suites[i].suite), i);
        }
        assertEq(sSuites.externalSuiteIndex("mock-deployable"), suites.length);
        assertEq(sSuites.externalSuiteIndex(""), suites.length);
    }

    /// `resolveReleased` searches `releasedSuites()` as declared, where nothing has refused a repeated key yet.
    function testSuiteIndexIsTheFirstOfARepeatedKey() external view {
        DeploySuite[] memory declared = LibEncodableDeploySuite.lazy(sSuites.externalAllSuites());
        DeploySuite[] memory suites = new DeploySuite[](3);
        suites[0] = declared[0];
        suites[1] = declared[1];
        suites[2] = declared[0];
        assertEq(sSuites.externalSuiteIndexIn(LibEncodableDeploySuite.encodable(suites), declared[0].suite), 0);
        assertEq(sSuites.externalSuiteIndexIn(LibEncodableDeploySuite.encodable(suites), declared[1].suite), 1);
    }

    /// An empty key is just another unknown key, so an unset `DEPLOYMENT_SUITE`
    /// reports the valid set rather than silently taking a default.
    function testEmptySuiteIsUnknown() external {
        vm.expectRevert(
            abi.encodeWithSelector(
                UnknownDeploymentSuite.selector,
                "",
                "config-registry@0_0_1, second-address, config-registry@0_0_2, second-address@0_0_2"
            )
        );
        sSuites.externalSuiteByName("");
    }

    /// A declaration that KEYS a suite on the empty string MUST be refused, on
    /// every reader.
    ///
    /// `testEmptySuiteIsUnknown` above says the empty key is unknown to the
    /// fixture registry. It says nothing about a registry that declares it, and
    /// the empty string is not an ordinary key: it is the value
    /// `RainDeployBroadcast.run()` substitutes for an absent
    /// `DEPLOYMENT_SUITE`, so a declaration allowed to answer it is a dispatch
    /// with the suite input left blank selecting a real contract and putting it
    /// at its permanent `CREATE2` address on every chain that dispatch reached.
    ///
    /// Refused where the key rules already are rather than at the substitution,
    /// so the guarantee holds for every `suiteByName` caller and not only for
    /// `run()`. It is
    /// the key ALPHABET that refuses it, which admits no key of no bytes; a
    /// length check beside that alphabet would be a second rule for one
    /// property, and the two could disagree.
    ///
    /// The reported index is asserted, not just the refusal. It is 1, the
    /// second suite, behind one that is keyed properly: a check that
    /// looked only at the head of the registry would answer this declaration as
    /// if nothing were wrong, and with the key empty the position is the only
    /// thing that can name which entry is at fault.
    function testEmptySuiteKeyReverts() external {
        EmptyKeyDeploySuites empty = new EmptyKeyDeploySuites();

        vm.expectRevert(abi.encodeWithSelector(InvalidDeploySuiteKey.selector, 1, ""));
        empty.externalAllSuites();

        vm.expectRevert(abi.encodeWithSelector(InvalidDeploySuiteKey.selector, 1, ""));
        empty.externalSuiteNames();

        // The selection an unset `DEPLOYMENT_SUITE` makes. Without the refusal
        // this returns the second suite — `MockDeployableV2`, a real deployable
        // entry — rather than reporting the valid set.
        vm.expectRevert(abi.encodeWithSelector(InvalidDeploySuiteKey.selector, 1, ""));
        empty.externalSuiteByName("");

        // And for a key that IS spelled: one bad entry makes the whole registry
        // unreadable, exactly as a duplicate does, rather than leaving the
        // sibling entries quietly selectable out of a declaration nobody can
        // safely dispatch from.
        vm.expectRevert(abi.encodeWithSelector(InvalidDeploySuiteKey.selector, 1, ""));
        empty.externalSuiteByName("config-registry@0_0_1");
    }

    /// A ONE BYTE key MUST be an ordinary key.
    ///
    /// The alphabet is about what a key may SAY, and carries no length floor
    /// above the one byte it takes to say anything. Every other declaration in
    /// this repo spells its keys at six bytes or more, so a refusal written
    /// against any other short-key threshold passes all of them while refusing
    /// a declaration that is entirely legal — and the repo would find that out
    /// from the consumer that chose short keys, at the point it could no longer
    /// deploy.
    function testShortestKeysSelectApart() external {
        ShortestKeyDeploySuites shortest = new ShortestKeyDeploySuites();

        DeploySuite[] memory suites = LibEncodableDeploySuite.lazy(shortest.externalAllSuites());
        assertEq(suites.length, 2);
        assertEq(suites[0].suite, "a");
        assertEq(suites[1].suite, "z");
        assertEq(shortest.externalSuiteNames(), "a, z");

        DeploySuite memory released = LibEncodableDeploySuite.lazy(shortest.externalSuiteByName("a"));
        assertEq(released.artifactPath, "src/concrete/ConfigRegistry.sol:ConfigRegistry");

        DeploySuite memory second = LibEncodableDeploySuite.lazy(shortest.externalSuiteByName("z"));
        assertEq(second.artifactPath, "test/concrete/MockDeployableV2.sol:MockDeployableV2");
        assertEq(second.storedDeployedAddress, LibRainDeploy.zoltuAddress(type(MockDeployableV2).creationCode));
    }

    /// The reported key list MUST be exactly the registry, in order.
    function testSuiteNamesIsTheRegistry() external view {
        assertEq(
            sSuites.externalSuiteNames(),
            "config-registry@0_0_1, second-address, config-registry@0_0_2, second-address@0_0_2"
        );
    }

    /// Two suites under one key MUST fail, on BOTH paths that read the
    /// registry. A duplicate makes selection ambiguous and leaves one record
    /// unreachable, and it is checked where both the deploy side and the verify
    /// side pay for it rather than in either one of them.
    function testDuplicateSuiteKeyReverts() external {
        DuplicateDeploySuites duplicates = new DuplicateDeploySuites();

        vm.expectRevert(abi.encodeWithSelector(DuplicateDeploySuite.selector, "collides"));
        duplicates.externalAllSuites();

        vm.expectRevert(abi.encodeWithSelector(DuplicateDeploySuite.selector, "collides"));
        duplicates.externalSuiteByName("collides");
    }

    /// A key is the whole string, not its length. Two DIFFERENT keys of the
    /// SAME length MUST be two suites: both declared, each selecting its own
    /// record, and a third key of that length still unknown.
    ///
    /// A registry that compared how long a key is would call these two a
    /// duplicate and refuse the declaration, hand the first record back for the
    /// second key, and answer a key nobody declared with a real suite — which
    /// on the deploy side is the wrong contract broadcast under a key that
    /// looks right. Every other declaration here happens to spell its keys at
    /// differing lengths, so nothing else can tell the two rules apart.
    function testSameLengthKeysSelectApart() external {
        SameLengthKeyDeploySuites sameLength = new SameLengthKeyDeploySuites();

        DeploySuite[] memory suites = LibEncodableDeploySuite.lazy(sameLength.externalAllSuites());
        assertEq(suites.length, 2);
        assertEq(suites[0].suite, "same-length-aaa");
        assertEq(suites[1].suite, "same-length-zzz");
        assertEq(bytes(suites[0].suite).length, bytes(suites[1].suite).length);

        DeploySuite memory first = LibEncodableDeploySuite.lazy(sameLength.externalSuiteByName("same-length-aaa"));
        assertEq(first.suite, "same-length-aaa");
        assertEq(first.storedDeployedAddress, suites[0].storedDeployedAddress);
        assertEq(keccak256(first.creationCode.get()), keccak256(suites[0].creationCode.get()));

        DeploySuite memory second = LibEncodableDeploySuite.lazy(sameLength.externalSuiteByName("same-length-zzz"));
        assertEq(second.suite, "same-length-zzz");
        assertEq(second.storedDeployedAddress, suites[1].storedDeployedAddress);
        assertEq(keccak256(second.creationCode.get()), keccak256(suites[1].creationCode.get()));

        assertNotEq(first.storedDeployedAddress, second.storedDeployedAddress);

        vm.expectRevert(
            abi.encodeWithSelector(
                UnknownDeploymentSuite.selector, "same-length-qqq", "same-length-aaa, same-length-zzz"
            )
        );
        sameLength.externalSuiteByName("same-length-qqq");
    }

    /// A key carrying the comma the key list is joined on MUST be refused, on
    /// every reader.
    ///
    /// That list exists so a caller who does NOT already know the valid keys is
    /// told them. Joined on `", "`, the TWO suite registry keyed `a,b` and `c`
    /// renders `a,b, c` — which is what a THREE suite registry keyed `a`, `b`
    /// and `c` says. The reader is told a different number of suites exist than
    /// do, and `b`, declared nowhere, is handed to them as valid. The
    /// declaration is refused rather than rendered, because a list that reads
    /// back as a different set than the one it names is the hardcoded string
    /// this registry replaces, spelled differently.
    function testSeparatorKeyIsRefused() external {
        SeparatorKeyDeploySuites separated = new SeparatorKeyDeploySuites();

        vm.expectRevert(abi.encodeWithSelector(InvalidDeploySuiteKey.selector, 0, "a,b"));
        separated.externalAllSuites();

        vm.expectRevert(abi.encodeWithSelector(InvalidDeploySuiteKey.selector, 0, "a,b"));
        separated.externalSuiteNames();

        // The key this declaration DOES name, refused with it: what is wrong is
        // the declaration, not any one lookup against it.
        vm.expectRevert(abi.encodeWithSelector(InvalidDeploySuiteKey.selector, 0, "a,b"));
        separated.externalSuiteByName("c");

        // And the phantom the rendering invents. A registry that rendered this
        // answers `b` with a list that names `b` as valid.
        vm.expectRevert(abi.encodeWithSelector(InvalidDeploySuiteKey.selector, 0, "a,b"));
        separated.externalSuiteByName("b");
    }

    /// A table rather than a declaration contract apiece: a fixture is sixty
    /// lines to say one string, and the fixtures are what pin that the rule
    /// runs on every reader. What is left to pin is WHICH keys it decides which
    /// way, and the accepting half is what keeps the rule from being narrowed
    /// into refusing the release keys `LibRainDeploySnapshot` generates.
    function testSuiteKeyAlphabetAccepts() external view {
        string[7] memory accepted =
            ["address-registry", "a", "a-b-c", "address-registry@0_1_10", "tofu-token-decimals@0_1_0", "a@z", "a@-_9"];

        for (uint256 i = 0; i < accepted.length; i++) {
            sSuites.externalCheckSuiteKey(i, accepted[i]);
        }
    }

    /// The index is asserted with the key on every entry. It is the only handle
    /// on which suite is at fault when the key itself is empty, and a refusal
    /// reporting a fixed position would still pass a test that only asked
    /// whether it reverted.
    function testSuiteKeyAlphabetRefuses() external {
        string[14] memory refused = [
            "",
            "@",
            "@0_1_10",
            "address-registry@",
            "address-registry@0_1_10@0_1_11",
            "Address-Registry",
            "address registry",
            "address,registry",
            "address_registry",
            "address-registry-0-0-1",
            "address-registry@0_1_7-RC",
            "address.registry",
            "address/registry",
            unicode"addréss-registry"
        ];

        for (uint256 i = 0; i < refused.length; i++) {
            vm.expectRevert(abi.encodeWithSelector(InvalidDeploySuiteKey.selector, i, refused[i]));
            sSuites.externalCheckSuiteKey(i, refused[i]);
        }
    }

    /// The declared network set MUST default to every network Rain supports, in
    /// order, so a repo deploying to all of them declares nothing and only a
    /// repo deploying to fewer writes a list.
    ///
    /// Asserted on the declaration because this one answer is what the
    /// broadcast targets and what every network-scoped assertion is made over:
    /// a default that drifted from the library's list would move where a
    /// dispatch goes and what the chain id check forks together, and silently,
    /// because the two would go on agreeing with each other.
    ///
    /// Position as well as membership, because the deploy and the chain id check both
    /// walk it in order and the last entry is what each leaves selected.
    function testSupportedNetworksDefaultsToEveryRainNetwork() external view {
        string[] memory declared = sSuites.externalNetworks();
        string[] memory supported = LibRainDeploy.supportedNetworks();

        assertEq(declared.length, supported.length);
        for (uint256 i = 0; i < supported.length; i++) {
            assertEq(declared[i], supported[i]);
        }
    }

    /// A suite declared without networks takes every declared network.
    function testUnlistedSuitesTakeEveryDeclaredNetwork() external view {
        string[] memory declared = sSuites.externalNetworks();
        DeploySuite[] memory suites = LibEncodableDeploySuite.lazy(sSuites.externalAllSuites());
        for (uint256 i = 0; i < suites.length; i++) {
            assertEq(suites[i].networks.length, declared.length);
            for (uint256 j = 0; j < declared.length; j++) {
                assertEq(suites[i].networks[j], declared[j]);
            }
        }
    }
}
