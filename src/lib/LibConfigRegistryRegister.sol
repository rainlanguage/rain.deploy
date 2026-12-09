// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";

import {IConfigRegistryV5} from "../interface/IConfigRegistryV5.sol";
import {LibConfigRegistry} from "./LibConfigRegistry.sol";
import {LibConfigRegistryDeploy} from "../generated/LibConfigRegistryDeploy.sol";
import {LibRainDeploy, SupportedNetwork} from "./LibRainDeploy.sol";
import {LibRegistryDelegates} from "./LibRegistryDelegates.sol";

/// @dev One bind's inputs, as an authority writes them.
struct ConfigBinding {
    /// The name as a consumer writes it before hashing.
    string name;
    /// The normalized ABI type of `value`, e.g. `address`.
    string valueType;
    /// The ABI-encoded value.
    bytes value;
    /// Rain metadata emitted with the bind, or empty for none.
    bytes meta;
}

/// @dev The first input refusal of a `ConfigBinding`, or `None`.
enum BindingRefusal {
    None,
    NonCanonicalName,
    EmptyValue,
    NonCanonicalValue,
    EmptyValueType
}

/// @title LibConfigRegistryRegister
/// @notice An authority's side of `ConfigRegistry`: binds one name to one
/// ABI-encoded value under that authority on every network it is given, signed
/// by the authority or a delegate it approved, and reads the binding back.
/// `script/RegisterConfig.sol` is the entry point and says how it is run;
/// everything with behaviour is here.
///
/// ## The value
///
/// Taken as the bytes the registry stores, already ABI-encoded, and compared
/// byte for byte. Nothing here decodes it or checks it against its value type;
/// an address is `abi.encode(account)` with value type `address`, which is
/// `cast abi-encode "f(address)" <account>`.
///
/// ## The value type and metadata
///
/// The value type is the normalized ABI type string the registry hashes and
/// stores the hash of, and consumers resolve with the hash of the type they
/// decode as. A network already bound to the value as another type is
/// rebound. Metadata is passed through to the registry as given.
///
/// ## The name
///
/// Taken as the string a consumer hashes, never as a `bytes32`. Every consumer
/// derives its name as `keccak256("<org>.<name>")` — st0x's token-owner Safe
/// is `keccak256("st0x.token-owner-safe")` — and the registry cannot tell one
/// derivation from another, so a binding under any other encoding of the same
/// words is a binding no consumer ever resolves. Hashing here leaves no other
/// encoding to type.
///
/// The string is held to the alphabet those names are written in: lowercase
/// letters, digits, and `.` or `-` between non-empty runs of them, starting
/// with a letter, and qualified by its `<org>.`. Everything outside it is a
/// near miss of a real name rather than a name of its own — a capital, a
/// trailing space or newline from a paste, an already-hashed `0x…` that would
/// be hashed a second time, `token-owner-safe` with its `st0x.` dropped — and
/// each hashes to a name nobody resolves, while the bind succeeds.
///
/// ## The guards
///
/// Everything a signature commits to is checked on the chain it will land on
/// before anything is broadcast, and a script that reverts signs nothing: forge
/// signs what a script recorded only once the script has returned. Per network,
/// the chain id is the one the catalogue states for the alias, and the
/// registry at the pinned address holds the pinned code hash — the check
/// `LibConfigRegistry.resolve` makes before every read, so the binding written
/// is in the registry consumers read. `checkInputs` checks the inputs before
/// any fork: the name is canonical, the value is not empty and is a
/// whole number of 32-byte words, the value type is not empty, and the networks are a non-empty,
/// duplicate-free subset of the declared ones. An approval is per-chain state,
/// so `checkSender` is made per network once it is forked, before anything is
/// recorded: the sender is the authority or a delegate the authority approved
/// on that chain.
/// Forge is a second layer: `forge script --broadcast`, without `--unlocked`,
/// stops with `No associated wallet for addresses: [...]` before sending on any
/// chain when no key, Trezor or Ledger it was given is the sender
/// (`BundledState::broadcast` in foundry-rs/foundry
/// `crates/script/src/broadcast.rs`).
/// `registerOnNetworks` runs it and logs the inputs record before creating
/// the forks; `registerOnForks` runs it again for a caller with its own forks,
/// and logs no record.
///
/// ## Simulation and confirmation
///
/// The same split as `LibRainDeploy`'s `checkResolved*OnForks` and
/// `checkResolved*OnNetworks` pairs. `registerOnNetworks` returns the forks
/// it simulated on, and `checkRegisteredOnForks` reads those; nothing is mined
/// while the script that registers is running, so the binding exists there and
/// nowhere else. `checkRegisteredOnNetworks` forks every network fresh, as a
/// run of its own once the transactions have been mined, and is the check that
/// the binding is on chain.
library LibConfigRegistryRegister {
    /// Thrown when a name is outside the alphabet consumers write names in.
    /// @param name The name as given.
    error NonCanonicalName(string name);

    /// Thrown when a value is not a whole number of 32-byte words, which every
    /// `abi.encode` output is: a bare 20-byte address pasted in place of its
    /// ABI encoding, most likely. The registry binds any non-empty value; this
    /// refuses it before a device is asked to sign a value that is not the
    /// output of any `abi.encode`. This script binds ABI-encoded values only.
    ///
    /// It is the only check on what a value holds. Nothing checks it against
    /// its value type, and any whole-word value can
    /// be correct for some name: a zero word is a threshold or delay of 0.
    /// Checking that the bytes encode what consumers decode is on whoever
    /// builds them, and `checkRegisteredOnNetworks` proves only that the chain
    /// holds those bytes.
    /// @param value The value as given.
    error NonCanonicalValue(bytes value);

    /// Thrown when the account that would sign is neither the authority the
    /// run binds under nor a delegate the authority approved on the network.
    /// The registry would refuse the bind with `NotApproved`; this refuses it
    /// before a device is asked to sign it: a wrong derivation path, or a
    /// delegate not yet approved on that chain, most likely.
    /// @param network The network the sender is not approved on.
    /// @param sender The account that would sign.
    /// @param authority The authority the run binds under.
    /// @param name The name the run binds.
    error SenderNotApproved(string network, address sender, address authority, bytes32 name);

    /// Thrown when a selected network is not one the declaration supports.
    /// @param network The selected name.
    error NetworkNotDeclared(string network);

    /// Thrown when a network is selected twice. Each selection is its own fork,
    /// and a second fork of a chain does not see the first one's bind, so it
    /// would record a second transaction to the same chain.
    /// @param network The repeated name.
    error DuplicateNetwork(string network);

    /// Thrown when the chain an alias forks is not the chain the catalogue
    /// states for it. A signature carries its chain id, so this is a bind sent
    /// to a chain nobody named.
    /// @param network The alias.
    /// @param expected The chain id the catalogue states.
    /// @param actual The chain id the fork reports.
    error UnexpectedChainId(string network, uint256 expected, uint256 actual);

    /// Thrown when a network's registry binds the name under the authority to
    /// a value other than the one expected.
    /// @param network The network read.
    /// @param authority The authority the name was read under.
    /// @param name The hashed name.
    /// @param expected The value it should be bound to.
    /// @param actual The value it is bound to.
    error UnexpectedBinding(string network, address authority, bytes32 name, bytes expected, bytes actual);

    /// The `bytes32` a consumer resolves for `name`, refusing a non-canonical
    /// name.
    /// @param name The name as a consumer writes it.
    /// @return The name as the registry keys it.
    function nameHash(string memory name) internal pure returns (bytes32) {
        checkName(name);
        return keccak256(bytes(name));
    }

    /// Reverts `NonCanonicalName` unless `isCanonicalName(name)`.
    /// @param name The name as given.
    function checkName(string memory name) internal pure {
        if (!isCanonicalName(name)) {
            revert NonCanonicalName(name);
        }
    }

    /// Whether `name` is lowercase letters, digits, and single `.` or `-`
    /// separators between them, starting with a letter, not ending with a
    /// separator, and holding at least one `.`: the one after the `<org>` every
    /// consumer's name is qualified by.
    /// @param name The name as given.
    /// @return True when `name` is canonical.
    function isCanonicalName(string memory name) internal pure returns (bool) {
        bytes memory raw = bytes(name);
        if (raw.length == 0) {
            return false;
        }
        bool afterSeparator = false;
        bool qualified = false;
        for (uint256 i = 0; i < raw.length; i++) {
            bytes1 c = raw[i];
            bool letter = c >= "a" && c <= "z";
            if (i == 0 && !letter) {
                return false;
            }
            if (c == "." || c == "-") {
                if (afterSeparator) {
                    return false;
                }
                afterSeparator = true;
                if (c == ".") {
                    qualified = true;
                }
            } else if (letter || (c >= "0" && c <= "9")) {
                afterSeparator = false;
            } else {
                return false;
            }
        }
        return !afterSeparator && qualified;
    }

    /// The first refusal of `binding` — the name, the value, then the value
    /// type — or `None`.
    /// @param binding The binding to make.
    /// @return The refusal.
    function bindingRefusal(ConfigBinding memory binding) internal pure returns (BindingRefusal) {
        if (!isCanonicalName(binding.name)) {
            return BindingRefusal.NonCanonicalName;
        }
        if (binding.value.length == 0) {
            return BindingRefusal.EmptyValue;
        }
        if (binding.value.length % 32 != 0) {
            return BindingRefusal.NonCanonicalValue;
        }
        if (bytes(binding.valueType).length == 0) {
            return BindingRefusal.EmptyValueType;
        }
        return BindingRefusal.None;
    }

    /// Reverts with the typed error of `bindingRefusal(binding)`, if any.
    /// @param binding The binding to make.
    function checkBinding(ConfigBinding memory binding) internal pure {
        BindingRefusal refusal = bindingRefusal(binding);
        if (refusal == BindingRefusal.NonCanonicalName) {
            revert NonCanonicalName(binding.name);
        }
        if (refusal == BindingRefusal.EmptyValue) {
            revert IConfigRegistryV5.EmptyValue(keccak256(bytes(binding.name)));
        }
        if (refusal == BindingRefusal.NonCanonicalValue) {
            revert NonCanonicalValue(binding.value);
        }
        if (refusal == BindingRefusal.EmptyValueType) {
            revert IConfigRegistryV5.EmptyValueType(keccak256(bytes(binding.name)));
        }
    }

    /// The catalogue entries for the selected networks, in selection order,
    /// refusing an empty selection, a network the declaration does not support
    /// and a repeated one.
    /// @param selected The networks to act on.
    /// @param declared The networks the declaration supports.
    /// @return The catalogue entry of each selected network.
    function selectNetworks(string[] memory selected, string[] memory declared)
        internal
        pure
        returns (SupportedNetwork[] memory)
    {
        if (selected.length == 0) {
            revert LibRainDeploy.NoNetworks();
        }
        for (uint256 i = 0; i < selected.length; i++) {
            bytes32 network = keccak256(bytes(selected[i]));
            bool found = false;
            for (uint256 j = 0; j < declared.length; j++) {
                if (network == keccak256(bytes(declared[j]))) {
                    found = true;
                    break;
                }
            }
            if (!found) {
                revert NetworkNotDeclared(selected[i]);
            }
            for (uint256 j = 0; j < i; j++) {
                if (network == keccak256(bytes(selected[j]))) {
                    revert DuplicateNetwork(selected[i]);
                }
            }
        }
        return LibRainDeploy.declaredNetworkConfigs(selected);
    }

    /// Reverts `SenderNotApproved` unless `sender` is `authority` or approved
    /// by it for `name` or unscoped in the selected chain's registry.
    /// @param network The catalogue entry of the selected chain.
    /// @param sender The account that would sign.
    /// @param authority The authority the run binds under.
    /// @param name The name the run binds.
    function checkSender(SupportedNetwork memory network, address sender, address authority, bytes32 name)
        internal
        view
    {
        if (!LibRegistryDelegates.approved(
                IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS), authority, name, sender
            )) {
            revert SenderNotApproved(network.name, sender, authority, name);
        }
    }

    /// Reverts unless the selected chain is the network's and its registry is
    /// the pinned one.
    /// @param vm The Vm the chain id is read through, so the read follows the
    /// selected fork.
    /// @param network The catalogue entry of the selected chain.
    function checkChain(Vm vm, SupportedNetwork memory network) internal view {
        uint256 chainId = vm.getChainId();
        if (chainId != network.chainId) {
            revert UnexpectedChainId(network.name, network.chainId, chainId);
        }
        LibConfigRegistry.checkCodeHash();
    }

    /// The selected chain's current binding of `name` under `authority`, an
    /// empty value, a moment of zero and a type hash of zero when it is
    /// unbound. Only the registry's own `NameNotRegistered` for this authority
    /// and name reads as unbound; any other revert is re-raised.
    /// @param authority The authority to read under.
    /// @param name The hashed name.
    /// @return The bound value, or empty.
    /// @return The moment it was bound, or zero.
    /// @return The hash of the type it was bound as, or zero.
    function currentBinding(address authority, bytes32 name) internal view returns (bytes memory, uint256, bytes32) {
        try IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS).getV5(authority, name) returns (
            bytes memory value, uint256 registeredAt, bytes32 valueTypeHash
        ) {
            return (value, registeredAt, valueTypeHash);
        } catch (bytes memory reason) {
            if (
                keccak256(reason)
                    == keccak256(abi.encodeWithSelector(IConfigRegistryV5.NameNotRegistered.selector, authority, name))
            ) {
                return ("", 0, bytes32(0));
            }
            assembly ("memory-safe") {
                revert(add(reason, 0x20), mload(reason))
            }
        }
    }

    /// The calldata of the bind of `binding` under `authority`: what the
    /// device signs, and what `registerOnSelectedChain` sends.
    /// @param authority The authority to bind under.
    /// @param name The hashed name.
    /// @param binding The binding; its `name` is not read.
    /// @return The `registerV5` calldata.
    function registerCalldata(address authority, bytes32 name, ConfigBinding memory binding)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodeCall(
            IConfigRegistryV5.registerV5, (authority, name, binding.valueType, binding.value, binding.meta)
        );
    }

    /// The record of a run's inputs, printed before any network: everything the
    /// sender's device is asked to sign, exactly as it will be signed.
    /// @param vm The Vm instance to format with.
    /// @param binding The binding to make.
    /// @param sender The account that signs: the authority or a delegate it
    /// approved.
    /// @param authority The authority the name is bound under.
    /// @return The record, one field per line.
    function describeInputs(Vm vm, ConfigBinding memory binding, address sender, address authority)
        internal
        pure
        returns (string memory)
    {
        bytes32 hashed = nameHash(binding.name);
        return string.concat(
            string.concat(
                "Name: ",
                binding.name,
                "\nName hash (keccak256 of the name): ",
                vm.toString(hashed),
                "\nValue type: ",
                binding.valueType,
                "\nValue type hash (keccak256 of the value type): ",
                vm.toString(keccak256(bytes(binding.valueType))),
                "\nValue: ",
                vm.toString(binding.value),
                "\nMeta: ",
                vm.toString(binding.meta)
            ),
            "\nAuthority: ",
            vm.toString(authority),
            "\nSender: ",
            vm.toString(sender),
            "\nRegistry: ",
            vm.toString(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS),
            "\nCalldata: ",
            vm.toString(registerCalldata(authority, hashed, binding))
        );
    }

    /// Whether the current binding already is `binding`: the same value bound
    /// as the same type.
    /// @param bound The value the name is bound to, or empty.
    /// @param boundTypeHash The hash of the type it is bound as, or zero.
    /// @param binding The binding to make.
    /// @return True when there is nothing to bind.
    function isBound(bytes memory bound, bytes32 boundTypeHash, ConfigBinding memory binding)
        internal
        pure
        returns (bool)
    {
        return keccak256(bound) == keccak256(binding.value) && boundTypeHash == keccak256(bytes(binding.valueType));
    }

    /// The record of one network: its chain id, the current binding, and what
    /// the run does to it — `SKIP` when it is bound to `binding`'s value as
    /// its type already, `BIND` when it is unbound, `REBIND` otherwise.
    /// @param vm The Vm instance to format with.
    /// @param network The network's name.
    /// @param chainId The chain the network forked.
    /// @param bound The value the name is bound to, or empty.
    /// @param registeredAt The moment it was bound, or zero.
    /// @param boundTypeHash The hash of the type it is bound as, or zero.
    /// @param binding The binding to make.
    /// @return The record, one field per line.
    function describeNetwork(
        Vm vm,
        string memory network,
        uint256 chainId,
        bytes memory bound,
        uint256 registeredAt,
        bytes32 boundTypeHash,
        ConfigBinding memory binding
    ) internal pure returns (string memory) {
        string memory current = bound.length == 0
            ? "unbound"
            : string.concat(
                vm.toString(bound),
                " (type hash ",
                vm.toString(boundTypeHash),
                ", bound at ",
                vm.toString(registeredAt),
                ")"
            );
        string memory target = string.concat(vm.toString(binding.value), " as ", binding.valueType);
        string memory action;
        if (isBound(bound, boundTypeHash, binding)) {
            action = string.concat("SKIP: already bound to ", target);
        } else {
            action = string.concat(bound.length == 0 ? "BIND" : "REBIND", ": -> ", target);
        }
        return string.concat(
            "Network: ", network, "\n  chain id: ", vm.toString(chainId), "\n  current: ", current, "\n  ", action
        );
    }

    /// Binds `binding` under `authority` on the selected chain, signed by
    /// `sender`, unless it is bound there already. Logs the current binding
    /// and what is about to happen to it.
    /// @param vm The Vm instance to broadcast with.
    /// @param network The catalogue entry of the selected chain.
    /// @param sender The account that signs: `authority` or a delegate it
    /// approved on this chain.
    /// @param authority The authority to bind under.
    /// @param name The hashed name.
    /// @param binding The binding to make; its `name` is not read.
    /// @return Whether a bind was broadcast.
    /// @return The record logged.
    function registerOnSelectedChain(
        Vm vm,
        SupportedNetwork memory network,
        address sender,
        address authority,
        bytes32 name,
        ConfigBinding memory binding
    ) internal returns (bool, string memory) {
        checkChain(vm, network);
        checkSender(network, sender, authority, name);
        (bytes memory bound, uint256 registeredAt, bytes32 boundTypeHash) = currentBinding(authority, name);

        string memory record =
            describeNetwork(vm, network.name, network.chainId, bound, registeredAt, boundTypeHash, binding);
        console2.log(record);
        bool binds = !isBound(bound, boundTypeHash, binding);
        if (binds) {
            vm.startBroadcast(sender);
            IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS)
                .registerV5(authority, name, binding.valueType, binding.value, binding.meta);
            vm.stopBroadcast();
        }
        return (binds, record);
    }

    /// Every input refusal of `registerOnNetworks`, in order — the name, the
    /// value, the value type, then the networks — and the inputs record it
    /// logs. The sender is checked per network, by `registerOnSelectedChain`.
    /// @param vm The Vm instance to format with.
    /// @param selected The networks to bind on.
    /// @param declared The networks the declaration supports.
    /// @param sender The account that signs.
    /// @param authority The authority to bind under.
    /// @param binding The binding to make.
    /// @return The hashed name.
    /// @return The selected networks' catalogue entries.
    /// @return The `describeInputs` record of the inputs.
    function checkInputs(
        Vm vm,
        string[] memory selected,
        string[] memory declared,
        address sender,
        address authority,
        ConfigBinding memory binding
    ) internal pure returns (bytes32, SupportedNetwork[] memory, string memory) {
        checkBinding(binding);
        bytes32 hashed = keccak256(bytes(binding.name));
        SupportedNetwork[] memory networks = selectNetworks(selected, declared);
        return (hashed, networks, describeInputs(vm, binding, sender, authority));
    }

    /// Binds `binding` under `authority` on every selected network, signed by
    /// `sender`.
    ///
    /// Every input refusal comes before the first fork, and every network is
    /// forked before any is selected, as `LibRainDeploy.createForks` requires.
    /// @param vm The Vm instance to fork and broadcast with.
    /// @param selected The networks to bind on.
    /// @param declared The networks the declaration supports.
    /// @param sender The account that signs: `authority` or a delegate it
    /// approved on every selected network.
    /// @param authority The authority to bind under.
    /// @param binding The binding to make.
    /// @return The fork each selected network was simulated on, for
    /// `checkRegisteredOnForks`.
    /// @return The `describeInputs` record logged.
    function registerOnNetworks(
        Vm vm,
        string[] memory selected,
        string[] memory declared,
        address sender,
        address authority,
        ConfigBinding memory binding
    ) internal returns (uint256[] memory, string memory) {
        (,, string memory record) = checkInputs(vm, selected, declared, sender, authority, binding);
        console2.log(record);

        uint256[] memory forkIds = LibRainDeploy.createForks(vm, selected);
        registerOnForks(vm, selected, declared, forkIds, sender, authority, binding);
        return (forkIds, record);
    }

    /// Binds `binding` under `authority`, signed by `sender`, on every given
    /// fork, after the input refusals of `checkInputs`.
    /// @param vm The Vm instance to select forks and broadcast with.
    /// @param selected The networks the forks are of.
    /// @param declared The networks the declaration supports.
    /// @param forkIds The fork of each selected network, positionally paired.
    /// @param sender The account that signs: `authority` or a delegate it
    /// approved on every selected network.
    /// @param authority The authority to bind under.
    /// @param binding The binding to make.
    function registerOnForks(
        Vm vm,
        string[] memory selected,
        string[] memory declared,
        uint256[] memory forkIds,
        address sender,
        address authority,
        ConfigBinding memory binding
    ) internal {
        (bytes32 hashed, SupportedNetwork[] memory networks,) =
            checkInputs(vm, selected, declared, sender, authority, binding);
        if (forkIds.length != networks.length) {
            revert LibRainDeploy.ForkIdsLengthMismatch(networks.length, forkIds.length);
        }
        for (uint256 i = 0; i < networks.length; i++) {
            vm.selectFork(forkIds[i]);
            registerOnSelectedChain(vm, networks[i], sender, authority, hashed, binding);
        }
    }

    /// Reverts unless every given fork's registry binds `binding`'s name under
    /// `authority` to its value as its type, read through
    /// `LibConfigRegistry.resolve` exactly as a consumer reads it, logging the
    /// moment each was bound.
    /// @param vm The Vm instance to select forks with.
    /// @param selected The networks the forks are of.
    /// @param declared The networks the declaration supports.
    /// @param forkIds The fork of each selected network, positionally paired.
    /// @param authority The authority to read under.
    /// @param binding The binding expected; its `meta` is not read.
    function checkRegisteredOnForks(
        Vm vm,
        string[] memory selected,
        string[] memory declared,
        uint256[] memory forkIds,
        address authority,
        ConfigBinding memory binding
    ) internal {
        bytes32 hashed = nameHash(binding.name);
        SupportedNetwork[] memory networks = selectNetworks(selected, declared);
        if (forkIds.length != networks.length) {
            revert LibRainDeploy.ForkIdsLengthMismatch(networks.length, forkIds.length);
        }
        for (uint256 i = 0; i < networks.length; i++) {
            vm.selectFork(forkIds[i]);
            uint256 registeredAt = checkRegisteredOnSelectedChain(vm, networks[i], authority, hashed, binding);
            console2.log(string.concat("Bound on ", networks[i].name, " at ", vm.toString(registeredAt)));
        }
    }

    /// Reverts unless the selected chain is the network's and its registry
    /// binds `name` under `authority` to `binding`'s value as its type, read
    /// through `LibConfigRegistry.resolve` exactly as a consumer reads it.
    /// @param vm The Vm the chain id is read through.
    /// @param network The catalogue entry of the selected chain.
    /// @param authority The authority to read under.
    /// @param name The hashed name.
    /// @param binding The binding expected; its `name` and `meta` are not read.
    /// @return The moment it was bound.
    function checkRegisteredOnSelectedChain(
        Vm vm,
        SupportedNetwork memory network,
        address authority,
        bytes32 name,
        ConfigBinding memory binding
    ) internal view returns (uint256) {
        checkChain(vm, network);
        (bytes memory actual, uint256 registeredAt) =
            LibConfigRegistry.resolve(authority, name, keccak256(bytes(binding.valueType)));
        if (keccak256(actual) != keccak256(binding.value)) {
            revert UnexpectedBinding(network.name, authority, name, binding.value, actual);
        }
        return registeredAt;
    }

    /// `checkRegisteredOnForks` on a fresh fork of every selected network: the
    /// confirmed check, run on its own once the binds have been mined.
    /// @param vm The Vm instance to fork with.
    /// @param selected The networks to check.
    /// @param declared The networks the declaration supports.
    /// @param authority The authority to read under.
    /// @param binding The binding expected; its `meta` is not read.
    function checkRegisteredOnNetworks(
        Vm vm,
        string[] memory selected,
        string[] memory declared,
        address authority,
        ConfigBinding memory binding
    ) internal {
        // Refused before anything is forked.
        nameHash(binding.name);
        selectNetworks(selected, declared);
        checkRegisteredOnForks(vm, selected, declared, LibRainDeploy.createForks(vm, selected), authority, binding);
    }
}
