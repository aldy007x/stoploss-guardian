# Live run — StopLoss Guardian (testnets)

Run completed: 2026-12-04T20:41:42Z (initial pass + continuation; see live-run.log)

## Contract addresses
- PriceOracle (Ethereum Sepolia): 0x9b2a234f031a6e0aceba1178f3c9fe931d6e97ff
- StopLossReactive (Reactive Lasna): 0x11741f3dd6c500285a27897cdceb7e4eb8caf2fe
- GuardedVault (Ethereum Sepolia): 0xb750cf4989e555cfca868020d9e518fb39c07eed

## Full-loop transaction hashes
- Origin event — price crash $2,500 -> $1,500 (Sepolia): 0x3eea516a0fa8dd361f74265118a7202f7f6c0e5ade9d05f76548a2fe38b2e7c8
- Reactive transaction (Lasna): 0xa3687f85a05a1481f1eb44ba5ec2be9c623eb67a5afecf0803a1711806bc6e0f
- Callback — position closed, ETH returned (Sepolia): 0xf7855235197e5feea3d691556c0752890e856436d9e2308dde06f5e92093ab3b

## Supporting transactions
- Faucet swap 0.05 Sepolia ETH -> lREACT: 0x7498f6aace714b74e42be6cd7285367abe6e52a5987d67545ab463e5714667ac
- Oracle deploy: 0xcf9b4ee65f90ad9572a5952877156cff3c00da9991118936aeacbf14571db6b5 | initial price $3,000: 0x8865e90e5afce265d5f7b81dec49ede90c7cb8bb6bfbc2a65c90d658c080da0f
- RSC deploy (Lasna): 0x5de59a10aa7f5602726a8307bf61a54c20e7a8f1c3bd5dbe153bd1629ebcdee9
- Vault deploy: 0x63f34cc5d2d82d5730eaaaf7e7a0ccc88657673424740ec56d3d2459c3751554
- Position opened (0.01 ETH deposit): 0xd55efebedb98c17d579d9564524c83c364a1a55751641d6fdce2751c3b61eb45
- Benign update $2,500 (delivered, correctly did NOT fire): 0x232509fd79b2581e8f2ca9fa7467b7aba37d28792cb3bdd6b12fed85449b1cc8

## Negative-case evidence
- Benign $2,500 update: RSC reactions incremented, triggered stayed false,
  positionOpen stayed true (see live-run.log polling lines).

## Explorers
- https://sepolia.etherscan.io/address/0x9b2a234f031a6e0aceba1178f3c9fe931d6e97ff
- https://lasna.reactscan.net/address/0x11741f3dd6c500285a27897cdceb7e4eb8caf2fe
- https://sepolia.etherscan.io/address/0xb750cf4989e555cfca868020d9e518fb39c07eed
- Crash tx: https://sepolia.etherscan.io/tx/0x3eea516a0fa8dd361f74265118a7202f7f6c0e5ade9d05f76548a2fe38b2e7c8
- Callback tx: https://sepolia.etherscan.io/tx/0xf7855235197e5feea3d691556c0752890e856436d9e2308dde06f5e92093ab3b
