// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/*
  DigitalWill (no constructor, no imports)
  - Owner (testator) must call initialize() once to become owner.
  - Owner defines a releaseTime (unix timestamp) and allocations:
      * Ether allocations: mapping beneficiary => wei
      * Token allocations: per token address, mapping beneficiary => amount
  - Owner or anyone can fund the contract with Ether (payable deposit).
  - Tokens must be transferred to the contract address by the token holder (approve+transfer).
    The contract does not pull tokens; it only attempts to transfer tokens out to beneficiaries on claim.
  - Beneficiaries can claim after releaseTime.
  - Owner can update/cancel allocations before releaseTime.
  - Simple reentrancy guard included.
*/

contract DigitalWill {
    // --- State ---
    address public owner;              // testator (set once via initialize)
    uint256 public releaseTime;        // unix timestamp when assets are claimable
    bool public initialized;

    // Ether allocations (in wei)
    mapping(address => uint256) public etherAllocation;
    mapping(address => bool) public hasClaimedEther;

    // Token allocations: token => beneficiary => amount
    mapping(address => mapping(address => uint256)) public tokenAllocation;
    mapping(address => mapping(address => bool))   public hasClaimedToken;

    // Basic reentrancy guard
    bool private locked;

    // Events
    event Initialized(address indexed owner, uint256 releaseTime);
    event EtherAllocated(address indexed beneficiary, uint256 amount);
    event TokenAllocated(address indexed token, address indexed beneficiary, uint256 amount);
    event EtherDeposited(address indexed from, uint256 amount);
    event EtherClaimed(address indexed beneficiary, uint256 amount);
    event TokenClaimed(address indexed token, address indexed beneficiary, uint256 amount);
    event AllocationCancelled(address indexed beneficiary);
    event TokenAllocationCancelled(address indexed token, address indexed beneficiary);

    // --- Modifiers ---
    modifier onlyOwner() {
        require(msg.sender == owner, "only owner");
        _;
    }

    modifier onlyAfterRelease() {
        require(block.timestamp >= releaseTime, "not yet releasable");
        _;
    }

    modifier noReentrancy() {
        require(!locked, "reentrant");
        locked = true;
        _;
        locked = false;
    }

    // --- Initialization (no constructor) ---
    // Must be called exactly once by the testator after deployment.
    function initialize(uint256 _releaseTime) external {
        require(!initialized, "already initialized");
        require(_releaseTime > block.timestamp, "releaseTime must be in future");
        owner = msg.sender;
        releaseTime = _releaseTime;
        initialized = true;
        emit Initialized(owner, releaseTime);
    }

    // --- Funding functions ---
    // Owner or anyone can send Ether to the contract to fund the will.
    receive() external payable {
        emit EtherDeposited(msg.sender, msg.value);
    }

    fallback() external payable {
        if (msg.value > 0) {
            emit EtherDeposited(msg.sender, msg.value);
        }
    }

    // Explicit deposit
    function depositEther() external payable {
        require(msg.value > 0, "no Ether sent");
        emit EtherDeposited(msg.sender, msg.value);
    }

    // --- Owner: manage allocations (only before releaseTime) ---
    // Allocate Ether to a beneficiary (adds to existing allocation)
    function allocateEther(address beneficiary, uint256 amountWei) external onlyOwner {
        require(block.timestamp < releaseTime, "cannot allocate after releaseTime");
        require(beneficiary != address(0), "zero beneficiary");
        require(amountWei > 0, "zero amount");
        etherAllocation[beneficiary] += amountWei;
        emit EtherAllocated(beneficiary, amountWei);
    }

    // Cancel Ether allocation for beneficiary (only before release)
    function cancelEtherAllocation(address beneficiary) external onlyOwner {
        require(block.timestamp < releaseTime, "cannot cancel after releaseTime");
        etherAllocation[beneficiary] = 0;
        emit AllocationCancelled(beneficiary);
    }

    // Allocate token to a beneficiary for a specific ERC20 token
    // Note: This function records allocation only; the token balance must be present in the contract when claiming.
    function allocateToken(address token, address beneficiary, uint256 amount) external onlyOwner {
        require(block.timestamp < releaseTime, "cannot allocate after releaseTime");
        require(token != address(0), "invalid token");
        require(beneficiary != address(0), "zero beneficiary");
        require(amount > 0, "zero amount");
        tokenAllocation[token][beneficiary] += amount;
        emit TokenAllocated(token, beneficiary, amount);
    }

    // Cancel token allocation before release
    function cancelTokenAllocation(address token, address beneficiary) external onlyOwner {
        require(block.timestamp < releaseTime, "cannot cancel after releaseTime");
        tokenAllocation[token][beneficiary] = 0;
        emit TokenAllocationCancelled(token, beneficiary);
    }

    // Owner can update the releaseTime before it happens
    function updateReleaseTime(uint256 newReleaseTime) external onlyOwner {
        require(block.timestamp < releaseTime, "already released");
        require(newReleaseTime > block.timestamp, "newTime must be future");
        releaseTime = newReleaseTime;
    }

    // --- Claiming (after releaseTime) ---
    // Beneficiary claims their Ether allocation
    function claimEther() external onlyAfterRelease noReentrancy {
        uint256 amount = etherAllocation[msg.sender];
        require(amount > 0, "no allocation");
        require(!hasClaimedEther[msg.sender], "already claimed");
        // Check contract balance
        uint256 contractBal = address(this).balance;
        require(contractBal >= amount, "insufficient contract Ether");
        // Mark claimed before transfer (prevents reentrancy)
        hasClaimedEther[msg.sender] = true;
        etherAllocation[msg.sender] = 0;

        (bool sent, ) = payable(msg.sender).call{value: amount}("");
        require(sent, "Ether transfer failed");
        emit EtherClaimed(msg.sender, amount);
    }

    // Beneficiary claims tokens for a specified token contract
    // Uses low-level call to token contract's transfer function:
    // transfer(address,uint256) -> returns (bool) in standard tokens
    function claimToken(address token) external onlyAfterRelease noReentrancy {
        require(token != address(0), "invalid token");
        uint256 amount = tokenAllocation[token][msg.sender];
        require(amount > 0, "no token allocation");
        require(!hasClaimedToken[token][msg.sender], "already claimed");

        // Mark claimed first
        hasClaimedToken[token][msg.sender] = true;
        tokenAllocation[token][msg.sender] = 0;

        // Prepare call data for transfer(address,uint256)
        bytes memory data = abi.encodeWithSignature("transfer(address,uint256)", msg.sender, amount);
        (bool ok, bytes memory ret) = token.call(data);

        // Many ERC20 return bool; some don't return value. Accept both:
        if (!ok) revert("token transfer call failed");

        if (ret.length > 0) {
            // If token returns a bool, ensure it's true
            require(abi.decode(ret, (bool)), "token transfer returned false");
        }
        emit TokenClaimed(token, msg.sender, amount);
    }

    // --- View helpers ---
    // Check token balance of contract (read-only)
    function tokenBalance(address token) external view returns (uint256) {
        (bool ok, bytes memory ret) = token.staticcall(abi.encodeWithSignature("balanceOf(address)", address(this)));
        if (!ok || ret.length == 0) return 0;
        return abi.decode(ret, (uint256));
    }

    // --- Owner emergency: withdraw Ether before release (if needed) ---
    function ownerWithdrawEther(uint256 amountWei, address payable to) external onlyOwner {
        require(block.timestamp < releaseTime, "cannot withdraw after releaseTime");
        require(to != address(0), "invalid to");
        require(address(this).balance >= amountWei, "insufficient balance");
        (bool sent, ) = to.call{value: amountWei}("");
        require(sent, "withdraw failed");
    }

    // --- Notes / Safety ---
    // - The contract does NOT automatically pull tokens; token owners must transfer tokens to this contract address.
    // - Because there is no constructor, initialize() must be called once by the testator after deployment.
    // - This is a minimal example; for production:
    //    * Consider stronger access controls, multi-signature for owner actions, and more robust token handling.
    //    * Consider verifying token amounts present before allocating.
}
