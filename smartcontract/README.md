## Foundry

**Foundry is a blazing fast, portable and modular toolkit for Ethereum application development written in Rust.**

Foundry consists of:

- **Forge**: Ethereum testing framework (like Truffle, Hardhat and DappTools).
- **Cast**: Swiss army knife for interacting with EVM smart contracts, sending transactions and getting chain data.
- **Anvil**: Local Ethereum node, akin to Ganache, Hardhat Network.
- **Chisel**: Fast, utilitarian, and verbose solidity REPL.

## Documentation

https://book.getfoundry.sh/

## Usage

### Build

```shell
$ forge build
```

### Test

```shell
$ forge test
```

### Format

```shell
$ forge fmt
```

### Gas Snapshots

```shell
$ forge snapshot
```

### Anvil

```shell
$ anvil
```

### Deploy

```shell
$ forge script script/Counter.s.sol:CounterScript --rpc-url <your_rpc_url> --private-key <your_private_key>
```

### Cast

```shell
$ cast <subcommand>
```

### Help

```shell
$ forge --help
$ anvil --help
$ cast --help
```

forge script script/DeployAll.s.sol:DeployAll \
    --rpc-url $SCROLL_SEPOLIA_RPC_URL \
    --broadcast \
    --verify \
    --verifier-url https://api-sepolia.scrollscan.com/api \
    --etherscan-api-key $SCROLLSCAN_API_KEY \
    -vvvv

    == Logs ==
  Deploying BaseToken...
  BaseToken deployed at: 0x5b73C5498c1E3b4dbA84de0F1833c4a029d90519
  Deploying BaseSafeFactory...
  Using Treasury address: 0x2c3b2B2325610a6814f2f822D0bF4DAB8CF16e16
  BaseSafeFactory deployed at: 0x7FA9385bE102ac3EAc297483Dd6233D62b3e1496
  
=== Deployment Summary ===
  Token Address: 0x5b73C5498c1E3b4dbA84de0F1833c4a029d90519
  Factory Address: 0x7FA9385bE102ac3EAc297483Dd6233D62b3e1496
  Treasury Address: 0x2c3b2B2325610a6814f2f822D0bF4DAB8CF16e16
  Token Name: Base Safe Token
  Token Symbol: BST