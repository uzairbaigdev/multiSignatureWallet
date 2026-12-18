# MultiSigWallet

A Solidity multisignature wallet built with Foundry. Authorized owners submit transactions, approve or revoke them, and execute them only after the configured approval threshold is met.

## Build and test

```sh
forge fmt --check
forge build
forge test
```

## Deploy locally with Anvil

Start a local chain in one terminal:

```sh
anvil
```

In a second WSL terminal, set the wallet owners using Anvil's printed account addresses. This example uses three owners and requires two approvals:

```sh
export OWNERS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266,0x70997970C51812dc3A010C7d01b50e0d17dc79C8,0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC
export REQUIRED_APPROVALS=2
forge script script/Deploy.s.sol:Deploy --rpc-url http://127.0.0.1:8545 --private-key <ANVIL_PRIVATE_KEY> --broadcast
```

Forge prints the wallet address and saves deployment records under `broadcast/Deploy.s.sol/31337/`.

## Submit, approve, and execute

Use the wallet address printed by Forge. Submit a 1 ETH transfer (use an authorized owner's private key):

```sh
cast send <WALLET_ADDRESS> "submitTransaction(address,uint256,bytes)" <RECIPIENT_ADDRESS> 1000000000000000000 0x --rpc-url http://127.0.0.1:8545 --private-key <OWNER_PRIVATE_KEY>
```

Approve the transaction from two distinct owners, then execute it from any authorized owner:

```sh
cast send <WALLET_ADDRESS> "approveTransaction(uint256)" 0 --rpc-url http://127.0.0.1:8545 --private-key <OWNER_1_PRIVATE_KEY>
cast send <WALLET_ADDRESS> "approveTransaction(uint256)" 0 --rpc-url http://127.0.0.1:8545 --private-key <OWNER_2_PRIVATE_KEY>
cast send <WALLET_ADDRESS> "executeTransaction(uint256)" 0 --rpc-url http://127.0.0.1:8545 --private-key <OWNER_PRIVATE_KEY>
```

Use Anvil development keys only on the local chain. For a public network, use a trusted RPC endpoint and protect private keys; never commit secrets to the repository.
