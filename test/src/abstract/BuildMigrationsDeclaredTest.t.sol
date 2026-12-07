// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

// Rendering reads build artifacts, and forge test builds only what a test imports.
import {ALineGenesisFixture} from "../../fixture-declarations/line/ALineGenesisFixture.s.sol";
import {BLineFixture} from "../../fixture-declarations/line/BLineFixture.s.sol";
import {CLineFixture} from "../../fixture-declarations/line/CLineFixture.s.sol";
import {BuildMigrationsDeclaredTest} from "../../../src/abstract/BuildMigrationsDeclaredTest.sol";
import {SupportedNetwork} from "../../../src/lib/LibRainDeploy.sol";
import {
    BuildMigrationsScriptHarness,
    FIXTURE_LINE_NAMESPACE,
    FIXTURE_LINE_WRITER,
    fixtureLineNetworks
} from "../../concrete/BuildMigrationsScriptHarness.sol";

/// @dev The declared-migrations checks over the fixture line's committed
/// manifest, and over broken copies of it.
contract BuildMigrationsDeclaredLineTest is BuildMigrationsDeclaredTest {
    string internal constant FIXTURES = "test/fixture-manifest/";

    string internal sManifest;

    function setUp() external {
        sManifest = string.concat(FIXTURES, "line.json");
    }

    function storedManifestPath() internal view returns (string memory) {
        return sManifest;
    }

    function manifestPath() internal pure override returns (string memory) {
        function() internal view returns (string memory) read = storedManifestPath;
        function() internal pure returns (string memory) pureRead;
        assembly ("memory-safe") {
            pureRead := read
        }
        return pureRead();
    }

    function writer() internal pure override returns (address) {
        return FIXTURE_LINE_WRITER;
    }

    function namespace() internal pure override returns (bytes32) {
        return FIXTURE_LINE_NAMESPACE;
    }

    function lineNetworks() internal pure override returns (SupportedNetwork[] memory) {
        return fixtureLineNetworks();
    }

    function use(string memory name) internal {
        sManifest = string.concat(FIXTURES, name, ".json");
    }

    function testTheCommittedManifestIsTheLineRender() external {
        assertEq(
            keccak256(vm.parseJson(vm.readFile(manifestPath()))),
            keccak256(vm.parseJson(new BuildMigrationsScriptHarness().renderDir("test/fixture-declarations/line")))
        );
    }

    function testAnotherVersionFails() external {
        use("wrong-version");
        vm.expectRevert(bytes("assertion failed: 3 != 2"));
        this.testTheManifestIsTheLine();
    }

    function testAnotherGenesisFails() external {
        use("wrong-genesis");
        vm.expectRevert(
            bytes(
                "assertion failed: 0x00000000000000000000000000000000000000000000000000000000000000ff != 0xd85a7f14bb19a07649810ac09029cc9c29667e4059cb83e258bc52e213365d3f"
            )
        );
        this.testTheManifestIsTheLine();
    }

    function testAnotherWriterFails() external {
        use("wrong-writer");
        vm.expectRevert(
            bytes(
                "assertion failed: 0x0000000000000000000000000000000000000B0C != 0x0000000000000000000000000000000000000B0B"
            )
        );
        this.testTheManifestIsTheLine();
    }

    function testAnotherNamespaceFails() external {
        use("wrong-namespace");
        vm.expectRevert(
            bytes(
                "assertion failed: 0x00000000000000000000000000000000000000000000000000000000000000ff != 0x9a0e1a080d87dc5ac7f77e44e8396961114c2e1f8ed4322cca6db97543a99c10"
            )
        );
        this.testTheManifestIsTheLine();
    }

    function testAMissingScriptFails() external {
        use("missing-script");
        vm.expectRevert(bytes("test/fixture-manifest/NoSuchScript.s.sol"));
        this.testEveryRowIsAScriptKeyedByItsPath();
    }

    function testARowIdThatIsNotItsScriptFails() external {
        use("id-not-script");
        vm.expectRevert(
            bytes(
                "test/fixture-declarations/line/BLineFixture.s.sol: 0x00000000000000000000000000000000000000000000000000000000000000ff != 0xfda059cf0e5ba3992e31f3b6b60f199e8a0cd189a8d48412cf40dad97786719a"
            )
        );
        this.testEveryRowIsAScriptKeyedByItsPath();
    }

    function testAMissingNetworkFails() external {
        use("missing-network");
        vm.expectRevert(bytes("assertion failed: 1 != 2"));
        this.testTheNetworksAreEveryChainWithALine();
    }

    function testAnotherNetworkNameFails() external {
        use("wrong-network-name");
        vm.expectRevert(bytes(".networks.2: three != two"));
        this.testTheNetworksAreEveryChainWithALine();
    }

    function testAnotherRegistryFails() external {
        use("wrong-registry");
        vm.expectRevert(
            bytes(
                ".networks.2: 0x0000000000000000000000000000000000000B0B != 0xd708186f68D527B64c001398550627508205EE31"
            )
        );
        this.testTheNetworksAreEveryChainWithALine();
    }

    function testARowMissingAChainFails() external {
        use("missing-chain");
        vm.expectRevert(bytes(".migrations[1]: 1 != 2"));
        this.testEveryRowIsDeclaredOnEveryChainWithALine();
    }

    function testARowOnAnotherChainFails() external {
        use("other-chain");
        vm.expectRevert(bytes(".migrations[1].chains.2"));
        this.testEveryRowIsDeclaredOnEveryChainWithALine();
    }

    function testAForkedLineFails() external {
        use("forked-line");
        vm.expectRevert(
            bytes(
                ".migrations[2].chains.1: 1 != 115792089237316195423570985008687907853269984665640564039457584007913129639935"
            )
        );
        this.testEachChainIsOneLineFromGenesis();
    }

    function testALineEndingEarlyFails() external {
        use("line-ends-early");
        vm.expectRevert(
            bytes(
                "1: line ends early: 115792089237316195423570985008687907853269984665640564039457584007913129639935 == 115792089237316195423570985008687907853269984665640564039457584007913129639935"
            )
        );
        this.testEachChainIsOneLineFromGenesis();
    }

    function testARepeatedRecordFails() external {
        use("repeated-record");
        vm.expectRevert(bytes(".migrations[1].chains.1"));
        this.testEachChainIsOneLineFromGenesis();
    }
}
