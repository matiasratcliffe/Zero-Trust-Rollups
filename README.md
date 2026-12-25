# Zero Trust Rollups

Source code of the Computer Engineering thesis *Zero Trust Rollups: Off-chain delegated execution
with on-chain result settlement* (Matías Ratcliffe, Pontificia Universidad Católica Argentina, 2024)
and of the short paper condensed from it.

The thesis asks whether Ethereum can coordinate and pay for a decentralized computing network in
which the work is done off-chain and only coordination, incentives and results touch the chain. It
proposes three protocols, implements each one in Solidity and measures its gas cost on a local chain.
This repository holds those three implementations, with the Python scripts and tests used to take the
measurements.

Both documents are in [`ZTR_revised_documents.zip`](ZTR_revised_documents.zip) (Word and PDF), and
the slides of the thesis defence are in `Zero trust rollups.pptx`.

## The three protocols

| Folder | Protocol | Thesis section | How a result is trusted |
|---|---|---|---|
| [`DelegatedExecution`](DelegatedExecution) | Optimistic Execution | 5.1 | One executor publishes the result. Anyone can challenge it during a guarantee period by re-running the logic on-chain. |
| [`OpenNetworkComputing`](OpenNetworkComputing) | Open Chain Computing | 5.2 | Several staked executors, assigned pseudo-randomly, commit to a salted hash of their result and then reveal it. The majority result wins. |
| [`ZeroTrustRollups`](ZeroTrustRollups) | Zero Trust Rollups | 5.3 | The client contract verifies every result on-chain the moment it is published. For problems that are hard to solve and cheap to verify. |

Usage examples implemented here:

- **Prime numbers** (Optimistic Execution, section 5.1.5): `PrimeFinder` delegates the search for
  primes; `OnChainPrimeFinder` does the same search on-chain, for comparison.
- **API registration** (Zero Trust Rollups, section 5.3.5): `APIProvider` maps an API to its signing
  address and `APIConsumer` verifies on-chain that a response was signed by it.
- **TS3000** (Zero Trust Rollups, section 5.3.5): a key split into chained fragments, each one found
  by brute force off-chain and verified on-chain. `OnchainTS3000` is the simplified all-on-chain
  version used for the cost comparison.

Open Chain Computing has no usage example: as section 5.2.5 explains, its execution environment is
outside the scope of the thesis, and the tests measure the cost of distributing requests.

## Layout

Each folder is an independent [Brownie](https://eth-brownie.readthedocs.io) project:

- `contracts/`: the Solidity contracts. `ExecutionBroker` manages requests, executors and payments;
  `BaseClient` is the base of the contracts that create requests and process their results
  (`OpenNetworkComputing` has no client contract).
- `scripts/classes/`: Python classes that play the roles of the protocol (requestor, executor, miner,
  oracle) against the contracts.
- `tests/`: the tests, including the cost tests whose printouts appear as figures in the thesis.
- `build/contracts/`: the compiled contracts.

## Running the tests

Requirements: Python 3.11, [eth-brownie](https://pypi.org/project/eth-brownie/) 1.22,
`pycryptodome`, `colorama`, and Node.js with [Ganache](https://www.npmjs.com/package/ganache) 7.

```
pip install eth-brownie pycryptodome colorama
npm install --global ganache
```

Brownie 1.22 starts Anvil for its `development` network. The measurements were taken on Ganache
with the Istanbul rules, so point that network at Ganache once:

```
brownie networks modify development cmd=ganache-cli evm_version=istanbul
```

Then, inside any of the three folders:

```
cp .env.example .env
brownie test -s
```

`-s` shows what the tests print, including the gas cost of each operation. Brownie starts and stops
the local chain by itself.

`test_onchain_ts3000` brute-forces thirty fragments on-chain. A single transaction of that test can
use about 15 million gas, so it is skipped unless the local chain has a block gas limit of at least
16 million, and it takes several minutes:

```
brownie networks modify development gas_limit=20000000
```

## Compiler

The contracts are compiled with Solidity 0.8.23, the optimizer at 200 runs and the Istanbul EVM
version, the settings used for the measurements in the thesis. `OpenNetworkComputing` and
`ZeroTrustRollups` pin them in `brownie-config.yaml`. `DelegatedExecution` does not: the `PrimeFinder`
artifact in `build/contracts/` was compiled by Solidity 0.8.19, the figures of the prime-number
example were measured on it, and it is kept as it is. Gas consumption is deterministic for a given
compiler and EVM version, so recompiling with other settings changes the figures.

## Status and known limitations

This is a research prototype written to measure costs. It has not been audited and must not be
deployed with real funds.

The contracts are kept as they were measured in 2023, including the defects found since, except
for the four changes listed below. The tests that hit a defect are marked as expected failures, and
the tests of behaviour that this version of the contracts does not have are skipped, each with its
reason. Section 5.5 of the thesis lists the assumptions and limitations of the three protocols.

Changes since the measurements, with their effect on the figures of the thesis:

- `OpenNetworkComputing`: the result commitment includes a salt, so that a result with few possible
  values cannot be guessed from its hash. Each result liberation uses about 550 gas more.
- `OpenNetworkComputing`: `liberateResult` emits the event `resultLiberated`, which the thesis
  describes and the contract did not have. Each result liberation uses about 1,400 gas more.
- `ZeroTrustRollups`: each TS3000 key fragment is chained to the previous one, so that the fragments
  cannot be mined in parallel. Deploying a TS3000 request and mining its fragments use about 1 % more
  gas in total, the next change included (the thirty-fragment test: deployment 2,442,982 against
  2,417,677, mining 14,925,124 against 14,768,008).
- `DelegatedExecution` and `ZeroTrustRollups`: the broker itself checks that a request has a
  submission (or an executor) and is not yet solidified (or closed) before it pays. These checks
  were made only by `BaseClient`, which a client contract is not forced to extend, so such a client
  could be paid more than once, out of the funds of other requests. Each payment claim, challenge and
  result submission uses 3,497 gas more. `tests/test_foreign_client.py` covers it in both projects,
  in `ZeroTrustRollups` with the test-only contract `ForeignClient`.

None of them changes a comparison made in the thesis.

The prime-number example of the thesis was measured without result processing
(`test_find_first_primes_with_gas_offchain` in `DelegatedExecution`): the primes stay stored once, in
the broker. `test_find_first_primes_with_gas_offchain_and_post_processing` measures the same request
with the client also storing them in its own contract: 9,739,148 gas in total, against 9,227,694 for
the on-chain version.

The figures of the thesis follow the Istanbul gas rules, not those of the public network at the
time. To measure under later rules, pass another `evm_version` (for example `shanghai`) to the
command above and set a `gas_price` for the `development` network in the project's
`brownie-config.yaml`.

The on-chain mining of five fragments that Figures XXIV to XXVI of the thesis compare TS3000 with
used a `resolveOnChain` override in `TS3000.sol` that was removed afterwards. It is in commit
`f6ff261` (24 November 2023).

Figures VIII, XIII and XXVII of the thesis show simplified versions of the code. The trivial client
of Figure VIII is not in the repository; `DummyClient` is the closest contract.

Known defects:

- `DelegatedExecution`
  - `ExecutionBroker.cancelAcceptance` clears the acceptor before refunding it, so the insurance
    refund goes to the zero address.
  - `ExecutionBroker._solidify` does not stop after refunding the unused confirmer fees, so a request
    solidified without confirmers refunds its client three fees for the two it paid.
  - `ExecutionBroker.challengeSubmission` gives the confirmers' deposits to a successful challenger
    only when a confirmer slot is empty; with every slot taken they stay in the broker.
  - `BaseClient.challengeSubmission` post-processes the result as it was before the challenge, even
    when the challenge replaced it.
  - `OnChainPrimeFinder.findPrimes` stores the last prime again when it is called a second time.
  - The broker cannot check that a client contract was built from `BaseClient`, so nothing
    guarantees that its `clientLogic` is `pure`. A client written by hand can answer differently
    when a submission is challenged and take the executor's insurance, so an executor has to read
    the code of a client before accepting its requests.
- `OpenNetworkComputing`
  - `ExecutionBroker.getActiveExecutorsList` reverts when more than one category has active
    executors.
  - `ExecutionBroker.getActiveExecutorByAbsolutePosition` reverts for a position equal to the number
    of executors in the highest category when the standard one is not empty, so `submitRequest` can
    revert depending on its seed.
  - `ExecutionBroker.registerExecutor` lets an executor that has left the lowest category register a
    second time.
  - `rotateExecutors`, `truncateExecutors` and `forceResultLiberation` are disabled, so a request
    waits for all its executors.
- `ZeroTrustRollups`
  - `ExecutionBroker.submitResult` clears the executor of a rejected result before refunding its
    stake, so the refund goes to the zero address.

## Citing

> M. Ratcliffe, "Zero Trust Rollups: Off-chain delegated execution with on-chain result settlement,"
> Computer Engineering thesis, Pontificia Universidad Católica Argentina, 2024.
> Revised English edition, 2026. https://doi.org/10.5281/zenodo.25616753

> M. Ratcliffe, "Zero Trust Rollups: Off-chain delegated execution with on-chain result settlement,"
> short paper condensed from the thesis, 2026. https://doi.org/10.5281/zenodo.25621121

To cite the code, cite a release tag of this repository.

## License

[GNU General Public License v3.0](LICENSE).
