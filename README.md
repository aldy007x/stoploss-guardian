# StopLoss Guardian

**A set-and-forget stop-loss that watches prices by itself — no keeper, no bot, no server.**

Built for the **Reactive Omni Buildathon** (DoraHacks), track **Set It and Forget It**.

## The problem

A stop-loss is a promise you make to yourself: *if the price falls below X, get me out.*
On-chain, that promise is surprisingly hard to keep. A contract sitting on Ethereum cannot
watch prices and cannot wake itself up. The usual fix is an off-chain keeper bot — a server
someone must run, fund, and trust, forever. If the laptop sleeps, the stop-loss doesn't exist.

## The fix: a reactive contract is the keeper

StopLoss Guardian splits the job across two chains, connected only by the Reactive Network:

```
 Ethereum Sepolia                                    Lasna (Reactive testnet)
 ┌──────────────────┐   AnswerUpdated($1,500)   ┌───────────────────────┐
 │  PriceOracle     │ ────── event ───────────▶ │  StopLossReactive     │
 │  (Chainlink-     │                           │  subscribed to the    │
 │   shaped feed)   │                           │  oracle; threshold    │
 └──────────────────┘                           │  $2,000; one-shot     │
                                                └──────────┬────────────┘
                                                           │ authenticated
                                                           │ callback
 Ethereum Sepolia                                          ▼
 ┌──────────────────┐   ETH returned   ┌───────────────────────┐
 │  User            │ ◀──────────────── │  GuardedVault         │
 │                  │   atomically      │  position closed by   │
 └──────────────────┘                   │  the callback only    │
                                        └───────────────────────┘
```

1. The user deposits ETH into **GuardedVault** (Sepolia) and walks away.
2. **StopLossReactive** (Lasna) subscribes to the oracle's `AnswerUpdated` event. It is woken
   by the Reactive Network's system contract for every price update — and only by it.
3. When an answer lands below the threshold, it requests exactly one callback.
4. The callback lands on Sepolia through the official callback proxy. The vault verifies
   *both* the proxy (caller) and the reactive contract (the sender address the network
   injects into the payload), then closes the position and returns the ETH in the same
   transaction.

## Contracts

| Contract | Chain | Role |
|---|---|---|
| `src/PriceOracle.sol` | Ethereum Sepolia | Chainlink-shaped feed: emits `AnswerUpdated(int256,uint256,uint256)`. In production, point the subscription at the real ETH/USD aggregator (`0x694AA1769357215DE4FAC081bf1f309aDC325306`) — nothing else changes. A settable oracle makes the demo's crash deterministic. |
| `src/StopLossReactive.sol` | Lasna (5318007) | The watcher. Subscribes in its constructor, filters in `react()` (never reverts — a reverting reaction is still billed), one-shot latch, requests the V_1_0 callback with `address(0)` as the payload's first argument. |
| `src/GuardedVault.sol` | Ethereum Sepolia | The position. `executeStopLoss` is reachable only via the Sepolia callback proxy (`0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4`) with this build's reactive contract as injected sender. |
| `src/reactive/` | — | Minimal, self-contained implementations of the documented Reactive interfaces (system contract, `LogRecord`, payer/callback bases) so the repo builds with zero external dependencies. Semantics follow dev.reactive.network and the official reactive-lib-omni. |

Deployment order matters and is enforced by construction: oracle → reactive contract
(it needs the oracle address) → vault (it needs the reactive contract's address,
immutably) → `setVault()` wires the callback recipient → both sides are funded with fee
reserves via `depositTo()` (any outstanding debt would halt execution).

**Honest demo scope:** the exit leg returns the position to the owner's wallet. In
production the same callback would execute a DEX swap (ETH → stablecoin) at that exact
point; the trigger, the dual authentication, and the atomicity are identical.

## Live deployment (testnets, 2026-12-04)

Deployed and run end-to-end on the real networks — the full loop fired live.
Complete record: [`deployments/live-run.md`](deployments/live-run.md).

| Contract | Chain | Address |
|---|---|---|
| PriceOracle | Ethereum Sepolia | [`0x9b2a234f031a6e0aceba1178f3c9fe931d6e97ff`](https://sepolia.etherscan.io/address/0x9b2a234f031a6e0aceba1178f3c9fe931d6e97ff) |
| StopLossReactive | Reactive Lasna | [`0x11741f3dd6c500285a27897cdceb7e4eb8caf2fe`](https://lasna.reactscan.net/address/0x11741f3dd6c500285a27897cdceb7e4eb8caf2fe) |
| GuardedVault | Ethereum Sepolia | [`0xb750cf4989e555cfca868020d9e518fb39c07eed`](https://sepolia.etherscan.io/address/0xb750cf4989e555cfca868020d9e518fb39c07eed) |

The full loop, as mined:

| Step | Tx |
|---|---|
| Origin event — price crash $2,500 → $1,500 (Sepolia) | [`0x3eea516a…e7c8`](https://sepolia.etherscan.io/tx/0x3eea516a0fa8dd361f74265118a7202f7f6c0e5ade9d05f76548a2fe38b2e7c8) |
| Reactive transaction — `StopLossTriggered` (Lasna) | [`0xa3687f85…6e0f`](https://lasna.reactscan.net/tx/0xa3687f85a05a1481f1eb44ba5ec2be9c623eb67a5afecf0803a1711806bc6e0f) |
| Callback — `StopLossExecuted`, position closed, ETH returned (Sepolia) | [`0xf7855235…ab3b`](https://sepolia.etherscan.io/tx/0xf7855235197e5feea3d691556c0752890e856436d9e2308dde06f5e92093ab3b) |

Negative case, also live: a benign $2,500 update
([tx](https://sepolia.etherscan.io/tx/0x232509fd79b2581e8f2ca9fa7467b7aba37d28792cb3bdd6b12fed85449b1cc8))
was delivered to the reactive contract (reactions = 1) and correctly did **not**
fire — the position stayed open.

## Run the local end-to-end simulation

The full loop is proven locally by `scripts/simulate.py`: two anvil chains (Sepolia and
Lasna chain ids), the production contracts, a mock system contract placed at the real
`0x8888…8888` address, and a relayer that delivers the *real* event log from the crash
transaction through `react()` and carries the requested callback back — including the
network's signature move of overwriting the payload's first argument with the reactive
contract's address. It also verifies the negative cases: no fire above the threshold, and
forged callbacks (direct call, and proxy-delivered with a wrong injected sender) revert.

```bash
forge build
python3 scripts/simulate.py   # writes sim-log.txt — 24 checks, all passing
```

## Run it live (testnets)

The throwaway deployer needs ≥ 0.12 Sepolia ETH (0.05 is swapped to ~5 lREACT through the
Reactive faucet contract `0x9b9BB25f1A81078C544C829c5EB7822d747Cf434`; the rest funds the
Sepolia side). Then:

```bash
scripts/deploy-and-run.sh     # addresses + full-loop tx hashes land in deployments/live-run.md
```

## Layout

- `src/` — production contracts
- `test/mocks/` — simulation-only stand-ins for the system contract and callback proxy
  (never deployed to a real network)
- `scripts/simulate.py` — local end-to-end proof
- `scripts/deploy-and-run.sh` — live testnet deployment and demonstration
- `scripts/continue-run.sh` — continuation used to finish the live run after an RPC outage
- `deployments/live-run.md` — the recorded live deployment: addresses, hashes, evidence
- `sim-log.txt` — the recorded simulation run

## License

MIT — see [`LICENSE`](LICENSE).
