// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployCandidate, DeployDeclaration, DeploySuite} from "../../../src/abstract/RainDeploySuitesBase.sol";
import {DeployDependency} from "../../../src/lib/LibRainDeploy.sol";
import {LibDeploySuiteCopy} from "../../../src/lib/LibDeploySuiteCopy.sol";
import {LibRainDeployDeclaration} from "../../../src/lib/LibRainDeployDeclaration.sol";

contract LibDeploySuiteCopyTest is Test {
    function pointer(bytes memory b) internal pure returns (uint256 p) {
        assembly ("memory-safe") {
            p := b
        }
    }

    function freePointer() internal pure returns (uint256 p) {
        assembly ("memory-safe") {
            p := mload(0x40)
        }
    }

    function suiteWith(bytes memory code) internal pure returns (DeploySuite memory suite) {
        suite.suite = "suite";
        suite.creationCode = hex"6001";
        suite.storedDeployedAddress = address(0x1234);
        suite.storedBytecodeHash = keccak256(hex"02");
        suite.storedRuntimeCode = hex"02";
        suite.artifactPath = "src/A.sol:A";
        suite.dependencies = new DeployDependency[](1);
        suite.dependencies[0] = DeployDependency({deployedAddress: address(0xD0), runtimeCode: code});
        suite.mechanismData = hex"03";
        suite.networks = new string[](1);
        suite.networks[0] = "base";
        suite.describedByMeta = hex"04";
    }

    /// Every field is carried, and the dependency code is the original's memory, not a copy of it.
    function testCopyCarriesEveryFieldAndSharesTheCode() external pure {
        DeploySuite memory suite = suiteWith(new bytes(0x6000));
        DeploySuite memory copied = LibDeploySuiteCopy.copy(suite);
        assertEq(abi.encode(copied), abi.encode(suite), "fields");
        assertEq(pointer(copied.dependencies[0].runtimeCode), pointer(suite.dependencies[0].runtimeCode), "shared code");
        assertEq(pointer(copied.creationCode), pointer(suite.creationCode), "shared creation code");
    }

    /// Writing the copy's structs and arrays leaves the original as it was.
    function testCopyOwnsItsStructsAndArrays() external pure {
        DeploySuite memory suite = suiteWith(hex"05");
        bytes memory before = abi.encode(suite);
        DeploySuite memory copied = LibDeploySuiteCopy.copy(suite);
        copied.storedDeployedAddress = address(0xBEEF);
        copied.dependencies[0].deployedAddress = address(0xBEEF);
        copied.networks[0] = "arbitrum";
        copied.networks = new string[](0);
        assertEq(abi.encode(suite), before, "original");
    }

    function testCopyCandidatesCarriesEveryCandidate() external pure {
        DeployCandidate[] memory candidates = new DeployCandidate[](2);
        candidates[0] = DeployCandidate({snapshot: suiteWith(hex"06"), unanchorableReason: ""});
        candidates[1] = DeployCandidate({snapshot: suiteWith(hex"07"), unanchorableReason: "reason"});
        DeployCandidate[] memory copied = LibDeploySuiteCopy.copy(candidates);
        assertEq(abi.encode(copied), abi.encode(candidates), "candidates");
        copied[1].snapshot.dependencies[0].deployedAddress = address(0xBEEF);
        assertEq(candidates[1].snapshot.dependencies[0].deployedAddress, address(0xD0), "original");
    }

    function addCandidatesAllocation(uint256 codeLength) internal pure returns (uint256) {
        bytes memory code = new bytes(codeLength);
        DeployCandidate[] memory candidates = new DeployCandidate[](50);
        for (uint256 i = 0; i < candidates.length; i++) {
            candidates[i] = DeployCandidate({snapshot: suiteWith(code), unanchorableReason: ""});
        }
        DeployDeclaration memory d;
        LibRainDeployDeclaration.extend(d);
        uint256 start = freePointer();
        LibRainDeployDeclaration.addCandidates(d, candidates);
        return freePointer() - start;
    }

    /// Adding candidates that share a dependency allocates the same whatever the size of its code, so no candidate
    /// holds its own copy of it.
    function testAddCandidatesAllocationIsIndependentOfSharedCodeLength() external pure {
        assertEq(addCandidatesAllocation(0x6000), addCandidatesAllocation(0x20));
    }
}
