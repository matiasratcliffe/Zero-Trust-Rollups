// Topics: programming, data structures, security and cryptography, business economics

// Title: Zero Trust Rollups: Off-chain delegated execution with on-chain result settlement

// Objective: to propose an alternative to the direct execution of code on blockchains based on the Ethereum
// protocol, relying on oracles and a system of financial incentives to reduce the cost of executing that code.

// Open question: is this an optimistic rollup? Compare with Optimism and other existing systems (this design
// differs in that it is meant for renting computation, not simply as a cost-saving method for dapps).

// Analyze the execution alternatives available today (local, cloud, blockchain, volunteer computing, ICP?),
// presenting the strengths and weaknesses of each one, and what this work could eventually lead to.
// Propose a model of code execution with on-chain results but off-chain execution, reducing the gas cost.

// The goal is not to create a commercially competitive service, but rather to explore the technical
// possibilities of blockchain technology and smart contracts.

// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;


/// @notice Placeholder contract that holds the early design notes of the Delegated Execution model.
contract DelegatedExecution {

    // NOTE: beware of re-entrancy: https://solidity-by-example.org/hacks/re-entrancy/

    // Function input: both the initial state and the params should be byte strings with the data encoded in
    // them. It is up to the client what goes in each one: it may pack everything into one and leave the other
    // empty, but the idea is that the state encodes a struct stored in the client's contract, and the params
    // are simply parameters proposed by the offerer (the IDs of the sub-functions to run in that execution
    // could be encoded there).
    
    // The client should have a function to make an offer.

    // NOTE: the function cannot keep state, since that would go against the determinism of a pure function.

    // The transaction event is fixed, but review whether it needs to change (persist the initial state so that
    // the check is deterministic?)
	// one event per broker interaction?

	// Client Logic

    // The logic function depends on the client. The client overrides it with a chain of ifs, and places a value
    // in the input data that selects the function to run. It is important to override this function rather than
    // simply use encodeWithSelector, because it has to be a "pure" function.

    // Open question: rename to stateMap?
    // NOTE: not fixed (it lives in the client), since the client may choose to turn it into an empty function
    // and keep an implicit state.
    function funcMap() private {}

    // NOTE: an old execution may turn out to be wrong, or manipulated. If it is wrong and its time window has
    // passed, nothing can be done about it. The only thing that can be verified when solidifying a request is
    // whether the result can be decoded into a given struct.
    // When a request is solidified, a function that is virtual in the base client gets called. It can be used
    // to register another request based on the results; if it fails, the client bears the consequences.
}

// Another mechanism to avoid challenges, based on 100% democratic trust: executors register with the broker and
// the broker dispatches the jobs. For each offer the client provides a public key (from a disposable pair, whose
// private key it keeps until the end of the process), and the broker dispatches the job to 3 executors (or N,
// chosen by the client). The executors submit encrypt(disposablePubKey, concat(result, executorAddress)); the
// concat prevents anyone from copying the ciphertext. Consider a time range after which the client can cancel
// the offer if not all the results are in (this requires limiting the N of executors: if the client asks for
// 1000 executors, they will obviously not all be in and the client could withdraw; alternatively, if at least 3
// executors have submitted, the client cannot withdraw?). Consider a punishment for slow executors. The
// punishment for incorrect executors is the gas they pay to submit (and a reputation that lowers their priority
// of being selected?). Once all the submissions are in, the client reveals the private key (use escrow logic
// with locked funds so that the client cannot withhold payment), the mode of the results is taken as the
// result, and the payment is split among the correct executors.
// A possible improvement is to publish only the hashes of the code and a reference to it, or some highly
// compressed form of it, so that deploying ClientImplementation is not as expensive. A client class might not
// even be needed, and several programming languages could be supported. NOTE: the result has to be
// deterministic, so this needs care.
// Alternatively, it could be up to the executor to determine whether the function is deterministic and accept
// or not based on that, but that would force replacing the dispatch system with a supply and demand system
// (similar to the first model).
// Otherwise, split the execution in 2 parts: first the deterministic part, which is submitted, and second,
// based on the result, the part with calls to APIs, etc., for example with oracles or even submitting another
// job. The return structure of the deterministic part can be:
// { 
//      data: bytes,
//      oracleCalls: [...],
//      contractCalls: [...]
// }
// That is what the executors submit, and it is then up to the client to run the "processResult" function, which
// makes the oracle calls (plug api registration with double key) and the contract calls on-chain. Open
// question: how the contract calls run in "processResult" relate to the native RequestChain of the base client.

// NOTE: the second part removes the need for the gas-intensive challenge.
// NOTE: the third part removes the need for multiple executors, giving rise to the Zero Trust Rollups.