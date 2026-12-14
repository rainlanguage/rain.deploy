// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {
    DeployDependency,
    EncodedDeployDependency,
    LibRainDeploy,
    NetworkDependency
} from "../../../src/lib/LibRainDeploy.sol";
import {
    DEPENDENCIES_COMMENT,
    FrozenSnapshotUnreadable,
    LibRainDeploySnapshot,
    RecordedNetworkDependency
} from "../../../src/lib/LibRainDeploySnapshot.sol";

contract LibRainDeploySnapshotCanonicalDependenciesTest is Test {
    string constant PATH = "Record.sol";
    string constant REWRITE_ROOT = "fixture-lib/canonical-dependencies/rewrite";
    string constant CANONICAL_ROOT = "fixture-lib/canonical-dependencies/canonical";
    string constant IDEMPOTENT_ROOT = "fixture-lib/canonical-dependencies/idempotent";
    string constant MEMORY_ROOT = "fixture-lib/canonical-dependencies/memory";

    string constant HEAD = "// SPDX-" "License-Identifier: LicenseRef-DCL-1.0\npragma solidity ^0.8.25;\n\n"
        "/// @dev The runtime bytecode of the contract.\nbytes constant RUNTIME_CODE = hex\"aabb\";\n\n";
    string constant TAIL = "\n/// @dev The meta.\nbytes constant DESCRIBED_BY_META = hex\"cc\";\n";

    string constant OLD_COMMENT = "/// @dev The addresses that MUST already have code on a network before\n"
        "/// this release can be broadcast there, `abi.encode`d as an `address[]`\n"
        "/// because Solidity has no file-scope constant of dynamic array type.\n";
    string constant PER_NETWORK_COMMENT = "/// @dev What MUST already be on each network before this release can be\n"
        "/// broadcast there: a network, an address, and the runtime code that belongs at it.\n"
        "/// `abi.encode`d as a `NetworkDependency[]` because Solidity has no\n"
        "/// file-scope constant of dynamic array type.\n";

    address constant A = address(0xA);
    address constant B = address(0xB);

    function digits(bytes memory data) internal pure returns (string memory) {
        return vm.replace(vm.toString(data), "0x", "");
    }

    function declared(string memory name, bytes memory value) internal pure returns (string memory) {
        return string.concat("bytes constant ", name, " =\n    hex\"", digits(value), "\";\n");
    }

    function parallel(NetworkDependency[] memory dependencies) internal pure returns (bytes memory) {
        string[][] memory networks = new string[][](dependencies.length);
        EncodedDeployDependency[] memory deps = new EncodedDeployDependency[](dependencies.length);
        for (uint256 i = 0; i < dependencies.length; i++) {
            networks[i] = dependencies[i].networks;
            deps[i] = EncodedDeployDependency(
                dependencies[i].dependency.deployedAddress, codeOf(dependencies[i].dependency.codeHash)
            );
        }
        return abi.encode(networks, deps);
    }

    function canonicalBlock(NetworkDependency[] memory dependencies) internal pure returns (string memory) {
        return string.concat(DEPENDENCIES_COMMENT, "\n", declared("DEPENDENCIES", parallel(dependencies)));
    }

    function canonicalRecord(NetworkDependency[] memory dependencies) internal pure returns (string memory) {
        return string.concat(HEAD, canonicalBlock(dependencies), TAIL);
    }

    function canonical(string memory record, string[] memory networks) internal pure returns (string memory) {
        return LibRainDeploySnapshot.canonicalDependencies(vm, PATH, record, networks);
    }

    function recordedDependencies(string memory record) internal pure returns (NetworkDependency[] memory) {
        string[] memory afterName = vm.split(record, "bytes constant DEPENDENCIES =");
        assertEq(afterName.length, 2);
        string[] memory afterOpen = vm.split(afterName[1], "hex\"");
        return LibRainDeploy.decodedDependencies(vm.parseBytes(string.concat("0x", vm.split(afterOpen[1], "\"")[0])));
    }

    function names(string memory a) internal pure returns (string[] memory) {
        string[] memory out = new string[](1);
        out[0] = a;
        return out;
    }

    function names(string memory a, string memory b) internal pure returns (string[] memory) {
        string[] memory out = new string[](2);
        out[0] = a;
        out[1] = b;
        return out;
    }

    function dependency(address deployedAddress, bytes memory runtimeCode)
        internal
        pure
        returns (DeployDependency memory)
    {
        return DeployDependency({deployedAddress: deployedAddress, codeHash: keccak256(runtimeCode)});
    }

    function encoded(address deployedAddress, bytes memory runtimeCode)
        internal
        pure
        returns (EncodedDeployDependency memory)
    {
        return EncodedDeployDependency({deployedAddress: deployedAddress, runtimeCode: runtimeCode});
    }

    function codeOf(bytes32 codeHash) internal pure returns (bytes memory) {
        bytes[3] memory codes = [bytes(hex"01"), hex"02", hex"03"];
        for (uint256 i = 0; i < codes.length; i++) {
            if (keccak256(codes[i]) == codeHash) {
                return codes[i];
            }
        }
        revert("unknown code");
    }

    function onNetwork(string memory network, address deployedAddress, bytes memory runtimeCode)
        internal
        pure
        returns (RecordedNetworkDependency memory)
    {
        return RecordedNetworkDependency({network: network, dependency: encoded(deployedAddress, runtimeCode)});
    }

    function perNetworkRecord() internal pure returns (string memory) {
        RecordedNetworkDependency[] memory recorded = new RecordedNetworkDependency[](6);
        recorded[0] = onNetwork("arbitrum", A, hex"01");
        recorded[1] = onNetwork("arbitrum", B, hex"02");
        recorded[2] = onNetwork("polygon", A, hex"01");
        recorded[3] = onNetwork("polygon", A, hex"03");
        recorded[4] = onNetwork("base", B, hex"02");
        recorded[5] = onNetwork("base", A, hex"02");
        return string.concat(HEAD, PER_NETWORK_COMMENT, declared("NETWORK_DEPENDENCIES", abi.encode(recorded)), TAIL);
    }

    function mergedPerNetwork() internal pure returns (NetworkDependency[] memory) {
        NetworkDependency[] memory expected = new NetworkDependency[](4);
        expected[0] = NetworkDependency({networks: names("arbitrum", "polygon"), dependency: dependency(A, hex"01")});
        expected[1] = NetworkDependency({networks: names("arbitrum", "base"), dependency: dependency(B, hex"02")});
        expected[2] = NetworkDependency({networks: names("polygon"), dependency: dependency(A, hex"03")});
        expected[3] = NetworkDependency({networks: names("base"), dependency: dependency(A, hex"02")});
        return expected;
    }

    function oldRecord(EncodedDeployDependency[] memory dependencies) internal pure returns (string memory) {
        return string.concat(HEAD, OLD_COMMENT, declared("DEPENDENCIES", abi.encode(dependencies)), TAIL);
    }

    function twoOld() internal pure returns (EncodedDeployDependency[] memory) {
        EncodedDeployDependency[] memory old = new EncodedDeployDependency[](2);
        old[0] = encoded(A, hex"01");
        old[1] = encoded(B, hex"02");
        return old;
    }

    function testAPerNetworkRecordBecomesCanonicalMergedPerAddressAndCode() external pure {
        string memory out = canonical(perNetworkRecord(), names("flare"));
        assertEq(out, canonicalRecord(mergedPerNetwork()));
        assertEq(abi.encode(recordedDependencies(out)), abi.encode(mergedPerNetwork()));
        assertFalse(vm.contains(out, "NETWORK_DEPENDENCIES"));
    }

    function testAnOldRecordsDependenciesLandOnTheGivenNetworks() external pure {
        string[] memory networks = names("arbitrum", "polygon");
        NetworkDependency[] memory expected = new NetworkDependency[](2);
        expected[0] = NetworkDependency({networks: networks, dependency: dependency(A, hex"01")});
        expected[1] = NetworkDependency({networks: networks, dependency: dependency(B, hex"02")});
        string memory out = canonical(oldRecord(twoOld()), networks);
        assertEq(out, canonicalRecord(expected));
        assertEq(abi.encode(recordedDependencies(out)), abi.encode(expected));
    }

    function testAnEmptyOldRecordIsUnchangedInValue() external pure {
        string memory record = oldRecord(new EncodedDeployDependency[](0));
        string memory out = canonical(record, names("arbitrum", "polygon"));
        assertEq(out, canonicalRecord(new NetworkDependency[](0)));
        assertEq(recordedDependencies(out).length, 0);
    }

    function testCanonicalDependenciesLeavesACanonicalRecordByteIdentical() external pure {
        string memory record = canonicalRecord(mergedPerNetwork());
        assertEq(canonical(record, names("flare")), record);
        assertEq(canonical(record, new string[](0)), record);
    }

    function testACanonicalValueUnderOtherNatSpecKeepsItsValueAndGetsTheCanonicalNatSpec() external pure {
        string memory declaration = declared("DEPENDENCIES", parallel(mergedPerNetwork()));
        string memory reworded = vm.replace(DEPENDENCIES_COMMENT, "MUST already", "must already");
        string[3] memory natSpecs = [OLD_COMMENT, string.concat(reworded, "\n"), ""];
        for (uint256 i = 0; i < natSpecs.length; i++) {
            string memory out = canonical(string.concat(HEAD, natSpecs[i], declaration, TAIL), names("flare"));
            assertEq(out, canonicalRecord(mergedPerNetwork()));
            assertEq(abi.encode(recordedDependencies(out)), abi.encode(mergedPerNetwork()));
        }
    }

    function testAnEmptyCanonicalValueUnderOldNatSpecStaysEmptyAndCanonical() external pure {
        string memory record =
            string.concat(HEAD, OLD_COMMENT, declared("DEPENDENCIES", parallel(new NetworkDependency[](0))), TAIL);
        assertEq(canonical(record, names("arbitrum")), canonicalRecord(new NetworkDependency[](0)));
    }

    function testAnOldValueUnderTheCanonicalNatSpecIsStillConverted() external pure {
        string[] memory networks = names("arbitrum", "polygon");
        NetworkDependency[] memory expected = new NetworkDependency[](2);
        expected[0] = NetworkDependency({networks: networks, dependency: dependency(A, hex"01")});
        expected[1] = NetworkDependency({networks: networks, dependency: dependency(B, hex"02")});
        string memory record =
            string.concat(HEAD, DEPENDENCIES_COMMENT, "\n", declared("DEPENDENCIES", abi.encode(twoOld())), TAIL);
        string memory out = canonical(record, networks);
        assertEq(out, canonicalRecord(expected));
        assertEq(abi.encode(recordedDependencies(out)), abi.encode(expected));
    }

    function testAnEmptyPerNetworkRecordIsUnchangedInValue() external pure {
        string memory record = string.concat(
            HEAD,
            PER_NETWORK_COMMENT,
            declared("NETWORK_DEPENDENCIES", abi.encode(new RecordedNetworkDependency[](0))),
            TAIL
        );
        assertEq(canonical(record, names("arbitrum")), canonicalRecord(new NetworkDependency[](0)));
    }

    function testEveryByteOutsideTheDependencyDeclarationIsKept(
        bytes memory runtimeCode,
        bytes memory meta,
        bool atEndOfFile
    ) external pure {
        string memory head = string.concat(
            "// SPDX-" "License-Identifier: LicenseRef-DCL-1.0\npragma solidity ^0.8.25;\n\n",
            "/// @dev The runtime bytecode of the contract.\nbytes constant RUNTIME_CODE =\n    hex\"",
            digits(runtimeCode),
            "\";\n\n// not NatSpec\n"
        );
        string memory tail = atEndOfFile
            ? string("")
            : string.concat("\n/// @dev The meta.\nbytes constant DESCRIBED_BY_META = hex\"", digits(meta), "\";\n");
        string memory record = string.concat(head, OLD_COMMENT, declared("DEPENDENCIES", abi.encode(twoOld())), tail);
        string[] memory networks = names("base");
        NetworkDependency[] memory expected = new NetworkDependency[](2);
        expected[0] = NetworkDependency({networks: networks, dependency: dependency(A, hex"01")});
        expected[1] = NetworkDependency({networks: networks, dependency: dependency(B, hex"02")});
        assertEq(canonical(record, networks), string.concat(head, canonicalBlock(expected), tail));
    }

    function testADeclarationAtEndOfFileWithoutANewlineIsReplacedWhole() external pure {
        string memory declaration = declared("DEPENDENCIES", abi.encode(twoOld()));
        bytes memory unterminated = bytes(declaration);
        assembly ("memory-safe") {
            mstore(unterminated, sub(mload(unterminated), 1))
        }
        string memory out = canonical(string.concat(HEAD, OLD_COMMENT, string(unterminated)), names("base"));
        NetworkDependency[] memory expected = new NetworkDependency[](2);
        expected[0] = NetworkDependency({networks: names("base"), dependency: dependency(A, hex"01")});
        expected[1] = NetworkDependency({networks: names("base"), dependency: dependency(B, hex"02")});
        assertEq(out, string.concat(HEAD, canonicalBlock(expected)));
    }

    function testAOneLineDeclarationIsReplaced() external pure {
        string memory record = string.concat(
            HEAD,
            OLD_COMMENT,
            "bytes constant DEPENDENCIES = hex\"",
            digits(abi.encode(new EncodedDeployDependency[](0))),
            "\";\n",
            TAIL
        );
        assertEq(canonical(record, names("base")), canonicalRecord(new NetworkDependency[](0)));
    }

    function testARecordWithoutADependencyDeclarationIsUnchanged() external pure {
        string memory record = string.concat(HEAD, TAIL);
        assertEq(canonical(record, names("arbitrum")), record);
    }

    function testNatSpecStartIsTheFirstLineOfTheUnbrokenRunAbove() external pure {
        bytes memory data = bytes("x;\n// plain\n/// one\n/// two\nbytes constant DEPENDENCIES =");
        assertEq(LibRainDeploySnapshot.natSpecStart(data, 28), 12);
    }

    function testNatSpecStartIsTheDeclarationWithoutNatSpecAbove() external pure {
        bytes memory data = bytes("x;\n\nbytes constant DEPENDENCIES =");
        assertEq(LibRainDeploySnapshot.natSpecStart(data, 4), 4);
        bytes memory plain = bytes("// two\nbytes");
        assertEq(LibRainDeploySnapshot.natSpecStart(plain, 7), 7);
    }

    function testNatSpecStartReachesTheStartOfTheRecord() external pure {
        bytes memory data = bytes("/// one\n///\nbytes");
        assertEq(LibRainDeploySnapshot.natSpecStart(data, 12), 0);
    }

    function testNatSpecStartStopsAtAShortLine() external pure {
        bytes memory data = bytes("/// one\n//\nbytes");
        assertEq(LibRainDeploySnapshot.natSpecStart(data, 11), 11);
    }

    function externalDeclarationEnd(bytes memory data, uint256 declaration) external pure returns (uint256) {
        return LibRainDeploySnapshot.declarationEnd(PATH, data, declaration);
    }

    function externalDeclaredHex(bytes memory data, uint256 declaration, uint256 end)
        external
        pure
        returns (bytes memory)
    {
        return LibRainDeploySnapshot.declaredHex(vm, PATH, data, declaration, end);
    }

    function testDeclarationEndIsPastTheNewlineAfterTheFirstClosingQuoteSemicolon() external view {
        bytes memory data = bytes("a\nbytes constant D =\n    hex\"ab\";\nbytes constant E = hex\"cd\";\n");
        assertEq(this.externalDeclarationEnd(data, 2), 34);
    }

    function testDeclarationEndSkipsAQuoteSemicolonNotEndingALine() external view {
        bytes memory data = bytes("bytes constant D = hex\"ab\";x\nbytes constant E = hex\"cd\";\n");
        assertEq(this.externalDeclarationEnd(data, 0), data.length);
    }

    function testDeclarationEndIsTheEndOfFileWithoutANewline() external view {
        bytes memory data = bytes("bytes constant D = hex\"ab\";");
        assertEq(this.externalDeclarationEnd(data, 0), data.length);
    }

    function testDeclarationEndRevertsWithoutAClosingQuoteSemicolon() external {
        vm.expectRevert(abi.encodeWithSelector(FrozenSnapshotUnreadable.selector, PATH));
        this.externalDeclarationEnd(bytes("bytes constant D = hex\"ab\"\n"), 0);
    }

    function testDeclarationEndIgnoresAQuoteSemicolonBeforeTheDeclaration() external view {
        bytes memory data = bytes("x = \"\";\nbytes constant D = hex\"ab\";\n");
        assertEq(this.externalDeclarationEnd(data, 8), data.length);
    }

    function testDeclaredHexIsTheLastHexLiteralInTheRange() external view {
        bytes memory data = bytes("x hex\"ff\";\nbytes constant D /* hex\"ee\" */ =\n    hex\"abcd\";\nhex\"11\";\n");
        assertEq(this.externalDeclaredHex(data, 11, 59), hex"abcd");
    }

    function testDeclaredHexIsEmptyForAnEmptyLiteral() external view {
        bytes memory data = bytes("bytes constant D = hex\"\";\n");
        assertEq(this.externalDeclaredHex(data, 0, data.length), "");
    }

    function testDeclaredHexRevertsWithoutAHexLiteral() external {
        bytes memory data = bytes("x hex\"ff\";\nbytes constant D = \"ab\";\n");
        vm.expectRevert(abi.encodeWithSelector(FrozenSnapshotUnreadable.selector, PATH));
        this.externalDeclaredHex(data, 11, data.length);
    }

    function testSplicedReplacesTheRangeWithTheBlockLessItsLeadingByte(
        bytes memory prefix,
        bytes memory replaced,
        bytes memory block_,
        bytes memory suffix
    ) external pure {
        bytes memory data = bytes.concat(prefix, replaced, suffix);
        bytes memory withLeading = bytes.concat("\n", block_);
        assertEq(
            LibRainDeploySnapshot.spliced(data, prefix.length, prefix.length + replaced.length, withLeading),
            string(bytes.concat(prefix, block_, suffix))
        );
    }

    function writeRecord(string memory root, string memory tag, string memory record) internal returns (string memory) {
        string memory dir = string.concat(root, "/", tag);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.createDir(dir, true);
        string memory path = string.concat(dir, "/Record.sol");
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.writeFile(path, record);
        return path;
    }

    function testCanonicaliseFrozenDependenciesRewritesEveryFrozenRecordAndNothingElse() external {
        string[] memory networks = names("arbitrum", "polygon");
        string memory perNetworkPath = writeRecord(REWRITE_ROOT, "0_1_57", perNetworkRecord());
        string memory oldPath = writeRecord(REWRITE_ROOT, "0_1_8", oldRecord(twoOld()));
        string memory candidatePath = writeRecord(REWRITE_ROOT, "candidate", perNetworkRecord());

        LibRainDeploySnapshot.canonicaliseFrozenDependencies(vm, REWRITE_ROOT, networks);

        string memory perNetworkOut = vm.readFile(perNetworkPath);
        string memory oldOut = vm.readFile(oldPath);
        string memory candidateOut = vm.readFile(candidatePath);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(REWRITE_ROOT, true);

        NetworkDependency[] memory expectedOld = new NetworkDependency[](2);
        expectedOld[0] = NetworkDependency({networks: networks, dependency: dependency(A, hex"01")});
        expectedOld[1] = NetworkDependency({networks: networks, dependency: dependency(B, hex"02")});
        assertEq(perNetworkOut, canonicalRecord(mergedPerNetwork()));
        assertEq(oldOut, canonicalRecord(expectedOld));
        assertEq(candidateOut, perNetworkRecord());
    }

    function testCanonicaliseFrozenDependenciesLeavesACanonicalRecordUnchanged() external {
        string memory record = canonicalRecord(mergedPerNetwork());
        string memory path = writeRecord(CANONICAL_ROOT, "0_1_58", record);
        LibRainDeploySnapshot.canonicaliseFrozenDependencies(vm, CANONICAL_ROOT, names("flare"));
        string memory out = vm.readFile(path);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(CANONICAL_ROOT, true);
        assertEq(out, record);
    }

    function testCanonicaliseFrozenDependenciesIsIdempotent() external {
        string memory perNetworkPath = writeRecord(IDEMPOTENT_ROOT, "0_1_57", perNetworkRecord());
        string memory oldPath = writeRecord(IDEMPOTENT_ROOT, "0_1_8", oldRecord(twoOld()));
        LibRainDeploySnapshot.canonicaliseFrozenDependencies(vm, IDEMPOTENT_ROOT, names("arbitrum"));
        string memory perNetworkOnce = vm.readFile(perNetworkPath);
        string memory oldOnce = vm.readFile(oldPath);
        LibRainDeploySnapshot.canonicaliseFrozenDependencies(vm, IDEMPOTENT_ROOT, names("polygon"));
        string memory perNetworkTwice = vm.readFile(perNetworkPath);
        string memory oldTwice = vm.readFile(oldPath);
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(IDEMPOTENT_ROOT, true);
        assertEq(perNetworkTwice, perNetworkOnce);
        assertEq(oldTwice, oldOnce);
    }

    function testCanonicaliseFrozenDependenciesFreesEveryRecord() external {
        writeRecord(MEMORY_ROOT, "0_1_57", perNetworkRecord());
        writeRecord(MEMORY_ROOT, "0_1_8", oldRecord(twoOld()));
        writeRecord(MEMORY_ROOT, "0_1_58", canonicalRecord(mergedPerNetwork()));
        string[] memory networks = names("arbitrum");
        string[] memory paths = LibRainDeploySnapshot.frozenSnapshotPaths(vm, MEMORY_ROOT);
        uint256 listing;
        assembly ("memory-safe") {
            listing := mload(0x40)
        }
        LibRainDeploySnapshot.frozenSnapshotPaths(vm, MEMORY_ROOT);
        uint256 start;
        assembly ("memory-safe") {
            listing := sub(mload(0x40), listing)
            start := mload(0x40)
        }
        LibRainDeploySnapshot.canonicaliseFrozenDependencies(vm, MEMORY_ROOT, networks);
        uint256 end;
        assembly ("memory-safe") {
            end := mload(0x40)
        }
        //forge-lint: disable-next-line(unsafe-cheatcode)
        vm.removeDir(MEMORY_ROOT, true);

        assertEq(paths.length, 3);
        assertEq(end - start, listing);
    }
}
