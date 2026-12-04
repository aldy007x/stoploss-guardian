# PROOF — StopLoss Guardian (as of 2026-12-04 ~22:05 WIB)

## What is proven: the full loop, end-to-end, with the production contracts

`scripts/simulate.py` runs the **unmodified production contracts** on two local anvil
chains carrying the real chain ids (Sepolia 11155111, Lasna 5318007). A mock system
contract's code sits at the real system address `0x8888…8888` on the Lasna anvil, and a
mock callback proxy stands in on Sepolia. The relayer performs only the *transport* the
Reactive Network performs live: it takes the real `AnswerUpdated` log out of the crash
transaction's receipt, delivers it to `react()`, reads the callback the reactive contract
requests, rewrites the payload's first argument with the reactive contract's address
(exactly what the network does), and delivers it through the proxy.

**Result: 24 / 24 checks PASS.** Full log: `sim-log.txt` (regenerable any time with
`python3 scripts/simulate.py`).

Key evidence from the recorded run (local anvil hashes — they prove the logic, they are
NOT submittable testnet evidence):

| Step | Evidence |
|---|---|
| RSC constructor subscribed via the system contract | deploy tx `0x08a302d9a902c35be6acd25eab4f90505b02ef72bb7320fe411681e977538c6f` (Subscribed event from `0x8888…8888`) |
| Position opened (0.01 ETH) | tx `0xfb3682f141c46785b67d38847e3f7f94afe9ff16309fee004fe94b53b2d3e350` |
| Benign update $2,500 (above $2,000 threshold) | origin tx `0x3f4682840571af21d6d3ed7eeabf5b75643fbdf171f3cc756aead399a989b7c5`, reaction delivered, **no callback requested, not triggered** |
| Forged callback, direct EOA call | reverts (caller is not the proxy) |
| Forged callback via proxy, wrong injected sender | reverts (`CallbackNotAuthorized`) |
| **Crash to $1,500** | origin tx `0x22bfc47640f2e322dd4e2480fe79b81e22a6331ed5453043aaef443ab39b46a9` |
| Reactive execution on Lasna | tx `0x48b9eb8139034f7bbe5415a752a807e70435623c923e232d4535ffd6e8806435` — triggered, callback requested to the vault, chain 11155111, payload selector `executeStopLoss`, first arg `address(0)` |
| Callback delivered on Sepolia | tx `0xf9879f99d2290d503c8493b173ed7b274063e1f945a6a781911de8f027fd8b65` — `StopLossExecuted(user, 0.01 ETH, $1,500)` emitted, position closed, user balance +0.00988 ETH (0.01 back minus gas) |

### What the simulation does NOT prove
- Live-network behaviour: real Lasna/Sepolia fee amounts, real delivery latency, and
  Reactscan/Etherscan visibility can only be shown by the live run.
- The mock system/proxy stub fee accounting to zero debt (equivalent to a fully
  reserve-funded deployment, which the live runbook replicates with real `depositTo`
  reserves on both sides).

## Live testnet status: DEPLOYED AND LOOP COMPLETED — 2026-12-04 ~20:41 UTC

The funding step was completed by Aldiyawan (wallet funded to 0.1896 Sepolia ETH)
and the live run executed end-to-end. Full record with every address, hash, and
explorer link: `deployments/live-run.md` (+ raw log `deployments/live-run.log`).

- PriceOracle (Sepolia): `0x9b2a234f031a6e0aceba1178f3c9fe931d6e97ff`
- StopLossReactive (Lasna): `0x11741f3dd6c500285a27897cdceb7e4eb8caf2fe`
- GuardedVault (Sepolia): `0xb750cf4989e555cfca868020d9e518fb39c07eed`
- Full loop: crash tx `0x3eea516a…e7c8` (Sepolia) → reactive tx `0xa3687f85…6e0f`
  (Lasna, `StopLossTriggered`) → callback tx `0xf7855235…ab3b` (Sepolia,
  `StopLossExecuted`, position closed, 0.01 ETH returned; vault balance 0 after).
- Negative case live: benign $2,500 update (tx `0x232509fd…1cc8`) was delivered to
  the RSC (reactions=1) and correctly did NOT fire; position stayed open.
- Run note: the first pass died mid-run when the publicnode Sepolia RPC began
  returning Cloudflare 403s (the vault create was diagnosed as never broadcast —
  deployer nonce stuck at 3); the continuation finished via an alternate RPC
  (`scripts/continue-run.sh`). No transaction was ever re-broadcast blindly.

## Real-network facts already verified from the sandbox (2026-12-04)
- Lasna RPC `https://lasna-rpc.rnk.dev/` answers; block height ~9,940,070; the system
  contract at `0x8888…8888` has code on Lasna.
- Sepolia RPC (publicnode) answers; the official Sepolia callback proxy
  `0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4` has code.
- Throwaway wallet balances on both networks: 0 (funding step above is the only gap).
