// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/*//////////////////////////////////////////////////////////////
                        ROTATIONAL POOL
//////////////////////////////////////////////////////////////*/

contract BaseSafeRotational is Ownable, ReentrancyGuard {
    address[] public members;
    mapping(address => bool) public hasDeposited;

    uint256 public totalMembers;
    uint256 public depositAmount;
    uint256 public currentRound;
    uint256 public treasuryFeeBps;
    uint256 public relayerFeeBps;
    address public treasury;
    uint256 public nextPayoutTime;
    uint256 public roundDuration;
    bool public active;

    IERC20 public immutable token;

    uint256 private constant BPS = 10_000;

    event Deposit(address indexed user, uint256 amount);
    event Payout(address indexed beneficiary, uint256 amount, uint256 treasuryCut, uint256 relayerCut);
    event Slashed(address indexed offender, uint256 penalty);
    event PoolCompleted();

    constructor(
        address _token,
        address[] memory _members,
        uint256 _depositAmount,
        uint256 _roundDuration,
        uint256 _treasuryFeeBps,
        uint256 _relayerFeeBps,
        address _treasury
    ) Ownable(msg.sender) {
        require(_token != address(0), "token 0");
        require(_members.length >= 2, "need >=2 members");
        require(_depositAmount > 0, "deposit 0");
        require(_roundDuration > 0, "roundDuration 0");
        require(_treasury != address(0), "treasury 0");

        token = IERC20(_token);
        members = _members;
        totalMembers = _members.length;
        depositAmount = _depositAmount;
        roundDuration = _roundDuration;
        treasuryFeeBps = _treasuryFeeBps;
        relayerFeeBps = _relayerFeeBps;
        treasury = _treasury;

        nextPayoutTime = block.timestamp + roundDuration;
        active = true;
    }

    function deposit() external nonReentrant {
        require(active, "inactive");
        require(isMember(msg.sender), "not member");
        require(!hasDeposited[msg.sender], "already deposited");

        token.transferFrom(msg.sender, address(this), depositAmount);
        hasDeposited[msg.sender] = true;

        emit Deposit(msg.sender, depositAmount);
    }

    function triggerPayout() external nonReentrant {
        require(active, "inactive");
        require(block.timestamp >= nextPayoutTime, "too early");

        uint256 depositCount;
        for (uint256 i; i < totalMembers; i++) {
            if (hasDeposited[members[i]]) depositCount++;
        }

        require(depositCount > 0, "no deposits");

        uint256 totalCollected = depositAmount * depositCount;
        uint256 treasuryCut = (totalCollected * treasuryFeeBps) / BPS;
        uint256 relayerCut = (totalCollected * relayerFeeBps) / BPS;
        uint256 payoutAmount = totalCollected - treasuryCut - relayerCut;

        address beneficiary = members[currentRound];

        if (treasuryCut > 0) token.transfer(treasury, treasuryCut);
        if (relayerCut > 0) token.transfer(msg.sender, relayerCut);
        token.transfer(beneficiary, payoutAmount);

        emit Payout(beneficiary, payoutAmount, treasuryCut, relayerCut);

        for (uint256 i; i < totalMembers; i++) {
            hasDeposited[members[i]] = false;
        }

        currentRound++;
        if (currentRound >= totalMembers) {
            active = false;
            emit PoolCompleted();
        } else {
            nextPayoutTime = block.timestamp + roundDuration;
        }
    }

    function isMember(address who) public view returns (bool) {
        for (uint256 i; i < totalMembers; i++) {
            if (members[i] == who) return true;
        }
        return false;
    }
}

/*//////////////////////////////////////////////////////////////
                        TARGET POOL
//////////////////////////////////////////////////////////////*/

contract BaseSafeTarget is Ownable, ReentrancyGuard {
    address[] public members;
    mapping(address => uint256) public contributions;

    uint256 public totalMembers;
    uint256 public targetAmount;
    uint256 public deadline;
    uint256 public totalContributed;
    bool public completed;
    address public treasury;
    uint256 public treasuryFeeBps;

    IERC20 public immutable token;

    uint256 private constant BPS = 10_000;

    event Contributed(address indexed user, uint256 amount);
    event TargetReached();
    event Withdrawal(address indexed user, uint256 amount);

    constructor(
        address _token,
        address[] memory _members,
        uint256 _targetAmount,
        uint256 _deadline,
        uint256 _treasuryFeeBps,
        address _treasury
    ) Ownable(msg.sender) {
        require(_token != address(0), "token 0");
        require(_members.length >= 2, "need >=2 members");
        require(_targetAmount > 0, "target 0");
        require(_deadline > block.timestamp, "deadline past");
        require(_treasury != address(0), "treasury 0");

        token = IERC20(_token);
        members = _members;
        totalMembers = _members.length;
        targetAmount = _targetAmount;
        deadline = _deadline;
        treasuryFeeBps = _treasuryFeeBps;
        treasury = _treasury;
    }

    function contribute(uint256 amount) external nonReentrant {
        require(block.timestamp <= deadline, "deadline passed");
        require(amount > 0, "amount 0");

        token.transferFrom(msg.sender, address(this), amount);
        contributions[msg.sender] += amount;
        totalContributed += amount;

        emit Contributed(msg.sender, amount);

        if (totalContributed >= targetAmount) {
            completed = true;
            emit TargetReached();
        }
    }

    function withdraw() external nonReentrant {
        require(completed || block.timestamp > deadline, "not ready");

        uint256 share = contributions[msg.sender];
        require(share > 0, "no contribution");

        contributions[msg.sender] = 0;

        uint256 fees = (totalContributed * treasuryFeeBps) / BPS;
        uint256 net = totalContributed - fees;
        uint256 payout = (share * net) / totalContributed;

        token.transfer(msg.sender, payout);
        emit Withdrawal(msg.sender, payout);
    }
}

/*//////////////////////////////////////////////////////////////
                        FLEXIBLE POOL
//////////////////////////////////////////////////////////////*/

contract BaseSafeFlexible is Ownable, ReentrancyGuard {
    address[] public members;
    mapping(address => uint256) public balances;

    uint256 public minimumDeposit;
    uint256 public withdrawalFeeBps;
    uint256 public totalBalance;
    address public treasury;

    IERC20 public immutable token;
    uint256 private constant BPS = 10_000;

    event Deposited(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount, uint256 fee);

    constructor(
        address _token,
        address[] memory _members,
        uint256 _minimumDeposit,
        uint256 _withdrawalFeeBps,
        address _treasury
    ) Ownable(msg.sender) {
        require(_token != address(0), "token 0");
        require(_members.length >= 2, "need >=2 members");
        require(_minimumDeposit > 0, "minimum 0");
        require(_treasury != address(0), "treasury 0");

        token = IERC20(_token);
        members = _members;
        minimumDeposit = _minimumDeposit;
        withdrawalFeeBps = _withdrawalFeeBps;
        treasury = _treasury;
    }

    function deposit(uint256 amount) external nonReentrant {
        require(amount >= minimumDeposit, "below minimum");

        token.transferFrom(msg.sender, address(this), amount);
        balances[msg.sender] += amount;
        totalBalance += amount;

        emit Deposited(msg.sender, amount);
    }

    function withdraw(uint256 amount) external nonReentrant {
        require(balances[msg.sender] >= amount, "insufficient");

        uint256 fee = (amount * withdrawalFeeBps) / BPS;
        balances[msg.sender] -= amount;
        totalBalance -= amount;

        if (fee > 0) token.transfer(treasury, fee);
        token.transfer(msg.sender, amount - fee);

        emit Withdrawn(msg.sender, amount - fee, fee);
    }
}

/*//////////////////////////////////////////////////////////////
                        FACTORY CONTRACT
//////////////////////////////////////////////////////////////*/

contract BaseSafeFactory is Ownable {
    address public immutable defaultToken;
    address public treasury;

    address[] private _allRotational;
    address[] private _allTarget;
    address[] private _allFlexible;

    event RotationalPoolCreated(address indexed poolAddress, address indexed creator);
    event TargetPoolCreated(address indexed poolAddress, address indexed creator);
    event FlexiblePoolCreated(address indexed poolAddress, address indexed creator);

    constructor(address _defaultToken, address _treasury) Ownable(msg.sender) {
        require(_defaultToken != address(0), "token 0");
        require(_treasury != address(0), "treasury 0");
        defaultToken = _defaultToken;
        treasury = _treasury;
    }

    /**
     * @notice Deploys a new Rotational (Ajo/Esusu) Pool
     */
    function createRotationalPool(
        address[] memory _members,
        uint256 _depositAmount,
        uint256 _roundDuration,
        uint256 _treasuryFeeBps,
        uint256 _relayerFeeBps
    ) external returns (address) {
        BaseSafeRotational newPool = new BaseSafeRotational(
            defaultToken,
            _members,
            _depositAmount,
            _roundDuration,
            _treasuryFeeBps,
            _relayerFeeBps,
            treasury
        );
        _allRotational.push(address(newPool));
        emit RotationalPoolCreated(address(newPool), msg.sender);
        return address(newPool);
    }

    /**
     * @notice Deploys a new Target Savings Pool
     */
    function createTargetPool(
        address[] memory _members,
        uint256 _targetAmount,
        uint256 _deadline,
        uint256 _treasuryFeeBps
    ) external returns (address) {
        BaseSafeTarget newPool = new BaseSafeTarget(
            defaultToken,
            _members,
            _targetAmount,
            _deadline,
            _treasuryFeeBps,
            treasury
        );
        _allTarget.push(address(newPool));
        emit TargetPoolCreated(address(newPool), msg.sender);
        return address(newPool);
    }

    /**
     * @notice Deploys a new Flexible Savings Pool
     */
    function createFlexiblePool(
        address[] memory _members,
        uint256 _minimumDeposit,
        uint256 _withdrawalFeeBps
    ) external returns (address) {
        BaseSafeFlexible newPool = new BaseSafeFlexible(
            defaultToken,
            _members,
            _minimumDeposit,
            _withdrawalFeeBps,
            treasury
        );
        _allFlexible.push(address(newPool));
        emit FlexiblePoolCreated(address(newPool), msg.sender);
        return address(newPool);
    }

    /**
     * @notice Update treasury address
     */
    function setTreasury(address _treasury) external onlyOwner {
        require(_treasury != address(0), "treasury 0");
        treasury = _treasury;
    }

    /**
     * @notice Get all rotational pools
     */
    function allRotational() external view returns (address[] memory) {
        return _allRotational;
    }

    /**
     * @notice Get all target pools
     */
    function allTarget() external view returns (address[] memory) {
        return _allTarget;
    }

    /**
     * @notice Get all flexible pools
     */
    function allFlexible() external view returns (address[] memory) {
        return _allFlexible;
    }
}