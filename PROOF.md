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

## Live testnet status: NOT yet deployed — one human step blocks it

Everything live is scripted and ready (`scripts/deploy-and-run.sh`, ~15 minutes
including the callback wait). The single blocker is **funding the throwaway deployer
with Sepolia ETH**:

- lREACT exists only by sending Sepolia/Base Sepolia ETH to the Reactive faucet
  contract (1 ETH → 100 lREACT), so Sepolia ETH is needed first either way.
- The only permissionless Sepolia faucet (pk910, https://sepolia-faucet.pk910.de)
  requires an **interactive captcha before a mining session can start** — verified
  from its public config API on 2026-12-04 (captcha module, `requiredForStart: true`).
  That is a human step; it was not automated or bypassed.
- Every other Sepolia faucet requires a personal account (Google, Alchemy, Coinbase,
  GitHub OAuth) that only Aldiyawan can sign into.

### The exact human step (any ONE of these)
Send **≥ 0.1 Sepolia ETH** (0.12+ is comfortable) to the throwaway project wallet:

**`0x925e3c3CB03053FB3075e2a4111E2a12BACA7030`**

Easiest route: open https://sepolia-faucet.pk910.de in the phone browser, paste that
address, complete the captcha, let it mine to at least 0.1 ETH, and claim. Alternatives:
Google Cloud Web3 faucet (Sepolia) or the Alchemy Sepolia faucet, signed in with his own
account, same destination address.

The moment the balance lands, `scripts/deploy-and-run.sh` produces the real contract
addresses and the real full-loop tx hashes (written to `deployments/live-run.md`) —
those, and only those, go into the DoraHacks submission.

## Real-network facts already verified from the sandbox (2026-12-04)
- Lasna RPC `https://lasna-rpc.rnk.dev/` answers; block height ~9,940,070; the system
  contract at `0x8888…8888` has code on Lasna.
- Sepolia RPC (publicnode) answers; the official Sepolia callback proxy
  `0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4` has code.
- Throwaway wallet balances on both networks: 0 (funding step above is the only gap).
