# 💼 Digital Will Smart Contract

A Solidity-based **digital inheritance system** that locks Ether and ERC-20 tokens until a specified **future date**, after which beneficiaries can claim their assets.

---

## 📋 Contract Info
- **Name:** DigitalWill  
- **Solidity:** ^0.8.19  
- **License:** MIT  
- **Network:** Flow EVM  
- **Deployed Address:**  

---

## ⚙️ Key Features
- No constructor or imports (fully self-contained)
- Owner sets `releaseTime` using `initialize()`
- Allocates Ether & ERC-20 tokens to beneficiaries
- Assets claimable only after `releaseTime`
- Basic reentrancy protection

---

## 🧩 Main Functions

| Function | Description |
|-----------|-------------|
| `initialize(uint releaseTime)` | Set owner and release date |
| `depositEther()` | Fund contract with Ether |
| `allocateEther(address, uint)` | Assign Ether to beneficiary |
| `allocateToken(address token, address beneficiary, uint amount)` | Assign tokens |
| `claimEther()` | Beneficiary claims Ether post-release |
| `claimToken(address token)` | Beneficiary claims tokens post-release |

---

## 🚀 Usage Steps

1. **Deploy** the contract (no constructor).  
2. **Initialize:**  
 ```solidity
 initialize(<future_unix_timestamp>);
depolyed contarct address 0x09cB79579ac1eA44e94E6a92F4534f940f315f4d
