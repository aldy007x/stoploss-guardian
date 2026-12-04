#!/usr/bin/env python3
"""
Local end-to-end simulation for StopLoss Guardian (Reactive Omni Buildathon).

Topology (mirrors the real deployment):
  anvil A  (chain 11155111, "Sepolia") : PriceOracle, GuardedVault, SimProxy
  anvil B  (chain 5318007,  "Lasna")   : StopLossReactive, SimSystem code at 0x8888...

The Python relayer plays the Reactive Network's delivery role faithfully:
it reads the REAL AnswerUpdated log from the origin transaction receipt,
delivers it to react() through the system address, reads the callback the
reactive contract requests, rewrites the payload's first argument with the
reactive contract's address (exactly what the network does), and delivers it
through the callback proxy. All contract logic under test is the production
code; only the transport between chains is simulated.

Run:  python3 scripts/simulate.py    (writes sim-log.txt next to this script's project root)
"""
import json
import os
import re
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
FOUNDRY = os.path.join(HOME, ".foundry", "bin")
PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOG_PATH = os.path.join(PROJECT, "sim-log.txt")

RPC_A = "http://127.0.0.1:18545"  # "Sepolia"
RPC_B = "http://127.0.0.1:18546"  # "Lasna"
SYSTEM = "0x8888888888888888888888888888888888888888"
# Anvil's well-known default account 0 (local simulation only).
PK0 = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
USER = "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266"

PRICE_INIT = 300_000_000_000   # $3,000.00 (8 decimals)
PRICE_OK = 250_000_000_000     # $2,500.00 — above threshold, must NOT fire
PRICE_CRASH = 150_000_000_000  # $1,500.00 — below threshold, MUST fire
THRESHOLD = 200_000_000_000    # $2,000.00
POSITION = "0.01ether"

log_lines = []
failures = []


def log(msg=""):
    print(msg, flush=True)
    log_lines.append(str(msg))


def check(name, cond, detail=""):
    status = "PASS" if cond else "FAIL"
    log(f"[{status}] {name} {detail}")
    if not cond:
        failures.append(name)
    return cond


def run(cmd, expect_fail=False, cwd=PROJECT):
    env = dict(os.environ)
    env["PATH"] = FOUNDRY + ":" + env["PATH"]
    p = subprocess.run(cmd, capture_output=True, text=True, cwd=cwd, env=env)
    if expect_fail:
        return p
    if p.returncode != 0:
        raise RuntimeError(f"command failed: {' '.join(cmd)}\nstdout: {p.stdout}\nstderr: {p.stderr}")
    return p


def cast(*args):
    return run(["cast", *args]).stdout.strip()


def keccak(text):
    return cast("keccak", text)


def send(rpc, to, sig, *args, value=None, expect_fail=False):
    cmd = ["cast", "send", to, sig, *args, "--rpc-url", rpc, "--private-key", PK0, "--json"]
    if value:
        cmd += ["--value", value]
    p = run(cmd, expect_fail=expect_fail)
    if expect_fail:
        return p
    return json.loads(p.stdout)["transactionHash"]


def receipt(rpc, tx):
    return json.loads(cast("receipt", tx, "--rpc-url", rpc, "--json"))


def call(rpc, to, sig, *args):
    """cast call with a typed signature; returns the first output token."""
    return cast("call", to, sig, *args, "--rpc-url", rpc).split()[0]


ARTIFACTS = {
    "SimSystem": ("out/SimSystem.sol/SimSystem.json", None),
    "SimProxy": ("out/SimProxy.sol/SimProxy.json", None),
    "PriceOracle": ("out/PriceOracle.sol/PriceOracle.json", None),
    "StopLossReactive": ("out/StopLossReactive.sol/StopLossReactive.json", "constructor(address,int256)"),
    "GuardedVault": ("out/GuardedVault.sol/GuardedVault.json", "constructor(address,address)"),
}


def create(rpc, name, *ctor_args, value=None):
    """Deploy from the compiled artifact via `cast send --create`.

    (This sandbox's `forge create --json` does not leave code on-chain at the
    address it reports, so deployments go through raw creation bytecode.)
    Returns (address, tx_hash).
    """
    path, ctor_sig = ARTIFACTS[name]
    with open(os.path.join(PROJECT, path)) as f:
        bc = json.load(f)["bytecode"]["object"]
    if ctor_sig:
        bc = bc + cast("abi-encode", ctor_sig, *ctor_args)[2:]
    cmd = ["cast", "send", "--rpc-url", rpc, "--private-key", PK0, "--json"]
    if value:
        cmd += ["--value", value]
    cmd += ["--create", bc]
    d = json.loads(run(cmd).stdout)
    if d.get("status") != "0x1":
        raise RuntimeError(f"deployment of {name} failed on-chain: {d.get('transactionHash')}")
    return d["contractAddress"], d["transactionHash"]


def find_log(rcpt, address, topic0):
    for lg in rcpt["logs"]:
        if lg["address"].lower() == address.lower() and lg["topics"] and lg["topics"][0].lower() == topic0.lower():
            return lg
    return None


def wait_rpc(rpc, name):
    for _ in range(60):
        p = subprocess.run(
            ["cast", "chain-id", "--rpc-url", rpc],
            capture_output=True, text=True,
            env={**os.environ, "PATH": FOUNDRY + ":" + os.environ["PATH"]},
        )
        if p.returncode == 0:
            log(f"{name} anvil up, chain id {p.stdout.strip()}")
            return
        time.sleep(0.5)
    raise RuntimeError(f"{name} anvil did not start")


def deliver_react(rcpt_log, rsc):
    """Feed one real AnswerUpdated log into react() via the system address."""
    rec = "({},{},{},{},{},{},{},{},{},{},{},{})".format(
        "11155111", rcpt_log["address"],
        rcpt_log["topics"][0], rcpt_log["topics"][1], rcpt_log["topics"][2], "0",
        rcpt_log["data"], int(rcpt_log["blockNumber"], 16), "3",
        rcpt_log["blockHash"], rcpt_log["transactionHash"], int(rcpt_log["logIndex"], 16),
    )
    tx = send(RPC_B, SYSTEM, "deliverReact(address,(uint256,address,uint256,uint256,uint256,uint256,bytes,uint256,uint256,uint256,uint256,uint256))",
              rsc, rec)
    return receipt(RPC_B, tx), tx


def main():
    anvils = []
    try:
        env = dict(os.environ)
        env["PATH"] = FOUNDRY + ":" + env["PATH"]
        for port, chain in ((18545, 11155111), (18546, 5318007)):
            anvils.append(subprocess.Popen(
                ["anvil", "--port", str(port), "--chain-id", str(chain), "--silent"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env))
        wait_rpc(RPC_A, "Sepolia")
        wait_rpc(RPC_B, "Lasna")

        topic_answer = keccak("AnswerUpdated(int256,uint256,uint256)")
        topic_subscribed = keccak("Subscribed(uint256,address,uint256,address)")
        topic_cb_req = keccak("CallbackRequested(uint256,address,uint64,bytes)")
        topic_executed = keccak("StopLossExecuted(address,uint256,int256,uint256)")
        log(f"AnswerUpdated topic0 = {topic_answer}")

        # --- Deploy simulation infrastructure -------------------------------
        sim_system, _ = create(RPC_B, "SimSystem")
        code = cast("code", sim_system, "--rpc-url", RPC_B)
        run(["cast", "rpc", "anvil_setCode", SYSTEM, code, "--rpc-url", RPC_B])
        log(f"SimSystem deployed at {sim_system}; code copied to system address {SYSTEM} on Lasna anvil")
        proxy, _ = create(RPC_A, "SimProxy")
        log(f"SimProxy (Sepolia callback proxy stand-in) deployed at {proxy}")

        # --- Deploy production contracts ------------------------------------
        oracle, _ = create(RPC_A, "PriceOracle")
        log(f"PriceOracle deployed on Sepolia anvil: {oracle}")
        tx = send(RPC_A, oracle, "setPrice(int256)", str(PRICE_INIT))
        log(f"Initial price $3,000 published: tx {tx}")

        rsc, rsc_deploy_tx = create(RPC_B, "StopLossReactive", oracle, str(THRESHOLD), value="1ether")
        log(f"StopLossReactive deployed on Lasna anvil (funded 1 lREACT): {rsc}")
        # Subscription proof: the constructor called subscribe() on the system
        # address; the Subscribed event must be in the deployment receipt.
        deploy_rcpt = receipt(RPC_B, rsc_deploy_tx)
        sub = find_log(deploy_rcpt, SYSTEM, topic_subscribed)
        check("RSC constructor subscribed via system contract", sub is not None,
              f"(deploy tx {rsc_deploy_tx})")

        vault, _ = create(RPC_A, "GuardedVault", proxy, rsc)
        log(f"GuardedVault deployed on Sepolia anvil: {vault} (proxy={proxy}, authorized RSC={rsc})")
        tx = send(RPC_B, rsc, "setVault(address)", vault)
        log(f"setVault({vault}) on RSC: tx {tx}")

        # --- Fund fee reserves both sides ------------------------------------
        tx = send(RPC_B, SYSTEM, "depositTo(address)", rsc, value="0.5ether")
        log(f"Lasna reserves for RSC via SYSTEM.depositTo: tx {tx}")
        tx = send(RPC_A, proxy, "depositTo(address)", vault, value="0.05ether")
        log(f"Sepolia reserves for vault via proxy.depositTo: tx {tx}")

        # --- Open the position ----------------------------------------------
        tx = send(RPC_A, vault, "deposit()", value=POSITION)
        log(f"User deposited 0.01 ETH position: tx {tx}")
        check("position open", call(RPC_A, vault, "positionOpen()(bool)") == "true")

        # --- Negative test 1: above-threshold update must NOT fire -----------
        tx = send(RPC_A, oracle, "setPrice(int256)", str(PRICE_OK))
        rcpt = receipt(RPC_A, tx)
        lg = find_log(rcpt, oracle, topic_answer)
        check("AnswerUpdated log present for $2,500 update", lg is not None, f"(tx {tx})")
        react_rcpt, react_tx = deliver_react(lg, rsc)
        log(f"react() delivered for $2,500 update: tx {react_tx}")
        check("no callback requested above threshold",
              find_log(react_rcpt, SYSTEM, topic_cb_req) is None)
        check("RSC saw the update (reactions == 1)", int(call(RPC_B, rsc, "reactions()(uint256)")) == 1)
        check("RSC not triggered above threshold", call(RPC_B, rsc, "triggered()(bool)") == "false")
        check("position still open", call(RPC_A, vault, "positionOpen()(bool)") == "true")

        # --- Negative test 2: forged callbacks must revert -------------------
        p = send(RPC_A, vault, "executeStopLoss(address,int256)", rsc, str(PRICE_CRASH), expect_fail=True)
        check("direct EOA call to executeStopLoss reverts (not the proxy)", p.returncode != 0)
        # Build a payload with the WRONG injected sender (the user, not the RSC):
        payload = subprocess.run(
            ["cast", "calldata", "executeStopLoss(address,int256)", USER, str(PRICE_CRASH)],
            capture_output=True, text=True,
            env={**os.environ, "PATH": FOUNDRY + ":" + os.environ["PATH"]}).stdout.strip()
        p = send(RPC_A, proxy, "deliver(address,bytes)", vault, payload, expect_fail=True)
        check("proxy-delivered callback with wrong injected sender reverts", p.returncode != 0)
        check("position still open after forged callbacks", call(RPC_A, vault, "positionOpen()(bool)") == "true")

        # --- The crash: full loop --------------------------------------------
        bal_before = int(cast("balance", USER, "--rpc-url", RPC_A))
        tx = send(RPC_A, oracle, "setPrice(int256)", str(PRICE_CRASH))
        rcpt = receipt(RPC_A, tx)
        lg = find_log(rcpt, oracle, topic_answer)
        check("AnswerUpdated log present for $1,500 crash", lg is not None, f"(tx {tx})")
        log(f"CRASH origin tx (Sepolia anvil): {tx}")

        react_rcpt, react_tx = deliver_react(lg, rsc)
        log(f"Reactive tx (Lasna anvil): {react_tx}")
        check("RSC triggered by crash", call(RPC_B, rsc, "triggered()(bool)") == "true")
        check("RSC reactions == 2", int(call(RPC_B, rsc, "reactions()(uint256)")) == 2)
        cb = find_log(react_rcpt, SYSTEM, topic_cb_req)
        check("callback requested by RSC", cb is not None)
        if cb is None:
            raise RuntimeError("no callback requested; aborting")

        # Decode CallbackRequested data: (uint256 chainId, address recipient, uint64 gasLimit, bytes payload)
        data = bytes.fromhex(cb["data"][2:])
        chain_id = int.from_bytes(data[0:32], "big")
        recipient = "0x" + data[12 + 32:32 + 32].hex()
        off = int.from_bytes(data[96:128], "big")
        plen = int.from_bytes(data[off:off + 32], "big")
        payload = bytearray(data[off + 32:off + 32 + plen])
        check("callback chain id is Sepolia", chain_id == 11155111, f"({chain_id})")
        check("callback recipient is the vault", recipient.lower() == vault.lower(), f"({recipient})")
        check("payload selector is executeStopLoss",
              "0x" + payload[:4].hex() == cast("sig", "executeStopLoss(address,int256)"))
        check("payload first arg is address(0) placeholder", int.from_bytes(payload[4:36], "big") == 0)

        # The network overwrites the first argument with the RSC's address:
        payload[4:36] = int(rsc, 16).to_bytes(32, "big")
        cb_tx = send(RPC_A, proxy, "deliver(address,bytes)", vault, "0x" + bytes(payload).hex())
        cb_rcpt = receipt(RPC_A, cb_tx)
        log(f"Callback delivery tx (Sepolia anvil): {cb_tx}")
        ex = find_log(cb_rcpt, vault, topic_executed)
        check("StopLossExecuted emitted by vault", ex is not None)
        if ex is not None:
            d = bytes.fromhex(ex["data"][2:])
            amount = int.from_bytes(d[0:32], "big")
            price = int.from_bytes(d[32:64], "big", signed=True)
            check("executed amount == 0.01 ETH", amount == 10**16, f"({amount} wei)")
            check("executed at crash price $1,500", price == PRICE_CRASH, f"({price})")
        check("position closed", call(RPC_A, vault, "positionOpen()(bool)") == "false")
        check("vault recorded closedAtPrice",
              int(call(RPC_A, vault, "closedAtPrice()(int256)")) == PRICE_CRASH)
        bal_after = int(cast("balance", USER, "--rpc-url", RPC_A))
        gained = bal_after - bal_before
        check("user got the 0.01 ETH back (minus gas)", gained > 9 * 10**15,
              f"(delta {gained} wei)")

        log("")
        log("FULL LOOP PROVEN LOCALLY: Sepolia price crash -> Lasna react() -> authenticated "
            "callback -> Sepolia position closed and ETH returned.")
    finally:
        for a in anvils:
            a.terminate()
        with open(LOG_PATH, "w") as f:
            f.write("\n".join(log_lines) + "\n")

    if failures:
        print(f"\nSIMULATION FAILURES: {failures}")
        sys.exit(1)
    print("\nSIMULATION: ALL CHECKS PASSED")


if __name__ == "__main__":
    main()
