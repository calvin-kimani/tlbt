import {
	createPublicClient,
	createWalletClient,
	custom,
	http,
	formatUnits,
	parseUnits,
	type PublicClient,
	type WalletClient,
	type Address,
	type Chain
} from 'viem';
import { mainnet, sepolia, foundry } from 'viem/chains';
import { abis, addresses, CHAIN_ID } from './contracts';

const chains: Record<number, Chain> = {
	1: mainnet,
	11155111: sepolia,
	31337: foundry
};

function getChain(): Chain {
	return chains[CHAIN_ID] ?? foundry;
}

// ──────────────────── State ────────────────────

// Read-only client for protocol stats (available before wallet connect)
const _readClient = createPublicClient({ chain: getChain(), transport: http() });

let _account = $state<Address | null>(null);
let _publicClient = $state<PublicClient | null>(null);
let _walletClient = $state<WalletClient | null>(null);
let _isConnecting = $state(false);
let _chainId = $state<number | null>(null);
let _isOwner = $state(false);

// Balances
let _usdcBalance = $state(0n);
let _usdtBalance = $state(0n);
let _tlbtBalance = $state(0n);
let _tlbBalance = $state(0n);
let _freeBalance = $state(0n);
let _unlockTimestamp = $state(0n);
let _bondedAmount = $state(0n);
let _accumulatedFeesUsdc = $state(0n);
let _accumulatedFeesUsdt = $state(0n);

// Protocol-wide stats
let _tlbtTotalSupply = $state(0n);
let _tlbTotalSupply = $state(0n);

// Bonds
interface Bond {
	id: bigint;
	depositor: Address;
	owner: Address;
	amount: bigint;
	maturityTimestamp: bigint;
	depositToken: Address;
}
let _userBonds = $state<Bond[]>([]);

export function wallet() {
	// Fetch protocol stats immediately (no wallet needed)
	refreshProtocolStats();

	async function refreshProtocolStats() {
		try {
			const [tlbtSupply, tlbSupply] = await Promise.all([
				_readClient.readContract({
					address: addresses.tlbt,
					abi: abis.tlbt,
					functionName: 'totalSupply'
				}) as Promise<bigint>,
				_readClient.readContract({
					address: addresses.tlb,
					abi: abis.tlb,
					functionName: 'totalSupply'
				}) as Promise<bigint>
			]);
			_tlbtTotalSupply = tlbtSupply;
			_tlbTotalSupply = tlbSupply;
		} catch {
			// Contracts may not be deployed yet (e.g. wrong chain)
		}
	}

	async function connect() {
		if (!window.ethereum) {
			alert('Please install MetaMask or another wallet');
			return;
		}
		_isConnecting = true;
		try {
			const chain = getChain();
			_publicClient = createPublicClient({ chain, transport: http() });
			_walletClient = createWalletClient({ chain, transport: custom(window.ethereum) });

			const [addr] = await _walletClient.requestAddresses();
			_account = addr;
			_chainId = await _walletClient.getChainId();

			// Switch MetaMask to the correct chain if needed
			if (_chainId !== chain.id) {
				try {
					await window.ethereum!.request({
						method: 'wallet_switchEthereumChain',
						params: [{ chainId: `0x${chain.id.toString(16)}` }]
					});
				} catch (switchError: any) {
					// Chain not added to MetaMask yet — add it
					if (switchError.code === 4902) {
						await window.ethereum!.request({
							method: 'wallet_addEthereumChain',
							params: [
								{
									chainId: `0x${chain.id.toString(16)}`,
									chainName: chain.name,
									rpcUrls: [chain.rpcUrls.default.http[0]],
									nativeCurrency: chain.nativeCurrency
								}
							]
						});
					} else {
						throw switchError;
					}
				}
				_chainId = chain.id;
			}

			await refreshAll();
		} catch (e) {
			console.error('Connect failed:', e);
		} finally {
			_isConnecting = false;
		}
	}

	function disconnect() {
		_account = null;
		_walletClient = null;
		_chainId = null;
		_isOwner = false;
		_usdcBalance = 0n;
		_usdtBalance = 0n;
		_tlbtBalance = 0n;
		_tlbBalance = 0n;
		_freeBalance = 0n;
		_unlockTimestamp = 0n;
		_bondedAmount = 0n;
		_userBonds = [];
	}

	async function refreshAll() {
		if (!_publicClient || !_account) return;
		await Promise.all([refreshBalances(), refreshDepositorInfo(), refreshBonds(), checkOwner(), refreshProtocolStats()]);
	}

	async function refreshBalances() {
		if (!_publicClient || !_account) return;
		const pc = _publicClient;
		const addr = _account;

		const [usdc, usdt, tlbt, tlb, free] = await Promise.all([
			pc.readContract({
				address: addresses.usdc,
				abi: abis.erc20,
				functionName: 'balanceOf',
				args: [addr]
			}) as Promise<bigint>,
			pc.readContract({
				address: addresses.usdt,
				abi: abis.erc20,
				functionName: 'balanceOf',
				args: [addr]
			}) as Promise<bigint>,
			pc.readContract({
				address: addresses.tlbt,
				abi: abis.tlbt,
				functionName: 'balanceOf',
				args: [addr]
			}) as Promise<bigint>,
			pc.readContract({
				address: addresses.tlb,
				abi: abis.tlb,
				functionName: 'balanceOf',
				args: [addr]
			}) as Promise<bigint>,
			pc.readContract({
				address: addresses.vault,
				abi: abis.vault,
				functionName: 'getFreeBalance',
				args: [addr]
			}) as Promise<bigint>
		]);

		_usdcBalance = usdc;
		_usdtBalance = usdt;
		_tlbtBalance = tlbt;
		_tlbBalance = tlb;
		_freeBalance = free;
	}

	async function refreshDepositorInfo() {
		if (!_publicClient || !_account) return;
		const info = (await _publicClient.readContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'getDepositorInfo',
			args: [_account]
		})) as { unlockTimestamp: bigint; bondedAmount: bigint };
		_unlockTimestamp = info.unlockTimestamp;
		_bondedAmount = info.bondedAmount;
	}

	async function refreshBonds() {
		if (!_publicClient || !_account) return;
		const bondIds = (await _publicClient.readContract({
			address: addresses.tlb,
			abi: abis.tlb,
			functionName: 'getUserBondIds',
			args: [_account]
		})) as bigint[];

		const bonds: Bond[] = [];
		for (const id of bondIds) {
			const b = (await _publicClient.readContract({
				address: addresses.tlb,
				abi: abis.tlb,
				functionName: 'getBond',
				args: [id]
			})) as [bigint, Address, Address, bigint, bigint, Address];
			bonds.push({
				id: b[0],
				depositor: b[1],
				owner: b[2],
				amount: b[3],
				maturityTimestamp: b[4],
				depositToken: b[5]
			});
		}
		_userBonds = bonds;
	}

	async function checkOwner() {
		if (!_publicClient || !_account) return;
		const ownerAddr = (await _publicClient.readContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'owner'
		})) as Address;
		_isOwner = ownerAddr.toLowerCase() === _account.toLowerCase();
	}

	async function refreshFees() {
		if (!_publicClient) return;
		const [feesUsdc, feesUsdt] = await Promise.all([
			_publicClient.readContract({
				address: addresses.vault,
				abi: abis.vault,
				functionName: 'accumulatedFees',
				args: [addresses.usdc]
			}) as Promise<bigint>,
			_publicClient.readContract({
				address: addresses.vault,
				abi: abis.vault,
				functionName: 'accumulatedFees',
				args: [addresses.usdt]
			}) as Promise<bigint>
		]);
		_accumulatedFeesUsdc = feesUsdc;
		_accumulatedFeesUsdt = feesUsdt;
	}

	// ──────────────────── Write operations ────────────────────

	async function approve(token: Address, amount: bigint) {
		if (!_walletClient || !_account) return;
		const hash = await _walletClient.writeContract({
			address: token,
			abi: abis.erc20,
			functionName: 'approve',
			args: [addresses.vault, amount],
			account: _account,
			chain: getChain()
		});
		await _publicClient!.waitForTransactionReceipt({ hash });
	}

	async function deposit(token: 'usdc' | 'usdt', amount: bigint, lockDays: bigint) {
		if (!_walletClient || !_account) return;
		const tokenAddr = token === 'usdc' ? addresses.usdc : addresses.usdt;
		await approve(tokenAddr, amount);
		const hash = await _walletClient.writeContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'deposit',
			args: [tokenAddr, amount, lockDays],
			account: _account,
			chain: getChain()
		});
		await _publicClient!.waitForTransactionReceipt({ hash });
		await refreshAll();
	}

	async function issueBond(recipient: Address, amount: bigint) {
		if (!_walletClient || !_account) return;
		const hash = await _walletClient.writeContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'issueBond',
			args: [recipient, amount],
			account: _account,
			chain: getChain()
		});
		await _publicClient!.waitForTransactionReceipt({ hash });
		await refreshAll();
	}

	async function redeemBond(bondId: bigint) {
		if (!_walletClient || !_account) return;
		const hash = await _walletClient.writeContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'redeemBond',
			args: [bondId, _account],
			account: _account,
			chain: getChain()
		});
		await _publicClient!.waitForTransactionReceipt({ hash });
		await refreshAll();
	}

	async function buyBackBond(bondId: bigint) {
		if (!_walletClient || !_account) return;
		const hash = await _walletClient.writeContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'buyBackBond',
			args: [bondId],
			account: _account,
			chain: getChain()
		});
		await _publicClient!.waitForTransactionReceipt({ hash });
		await refreshAll();
	}

	async function withdraw(amount: bigint) {
		if (!_walletClient || !_account) return;
		const hash = await _walletClient.writeContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'withdraw',
			args: [amount],
			account: _account,
			chain: getChain()
		});
		await _publicClient!.waitForTransactionReceipt({ hash });
		await refreshAll();
	}

	async function extendUnlock(timestamp: bigint) {
		if (!_walletClient || !_account) return;
		const hash = await _walletClient.writeContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'extendUnlock',
			args: [timestamp],
			account: _account,
			chain: getChain()
		});
		await _publicClient!.waitForTransactionReceipt({ hash });
		await refreshAll();
	}

	async function claimFees(token: 'usdc' | 'usdt') {
		if (!_walletClient || !_account) return;
		const tokenAddr = token === 'usdc' ? addresses.usdc : addresses.usdt;
		const hash = await _walletClient.writeContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'claimFees',
			args: [tokenAddr],
			account: _account,
			chain: getChain()
		});
		await _publicClient!.waitForTransactionReceipt({ hash });
		await refreshAll();
		await refreshFees();
	}

	async function setTransferFee(fee: bigint) {
		if (!_walletClient || !_account) return;
		const hash = await _walletClient.writeContract({
			address: addresses.vault,
			abi: abis.vault,
			functionName: 'setTransferFee',
			args: [fee],
			account: _account,
			chain: getChain()
		});
		await _publicClient!.waitForTransactionReceipt({ hash });
	}

	return {
		get account() {
			return _account;
		},
		get isConnecting() {
			return _isConnecting;
		},
		get chainId() {
			return _chainId;
		},
		get isOwner() {
			return _isOwner;
		},
		get usdcBalance() {
			return _usdcBalance;
		},
		get usdtBalance() {
			return _usdtBalance;
		},
		get tlbtBalance() {
			return _tlbtBalance;
		},
		get tlbBalance() {
			return _tlbBalance;
		},
		get freeBalance() {
			return _freeBalance;
		},
		get unlockTimestamp() {
			return _unlockTimestamp;
		},
		get bondedAmount() {
			return _bondedAmount;
		},
		get userBonds() {
			return _userBonds;
		},
		get accumulatedFeesUsdc() {
			return _accumulatedFeesUsdc;
		},
		get accumulatedFeesUsdt() {
			return _accumulatedFeesUsdt;
		},
		get tlbtTotalSupply() {
			return _tlbtTotalSupply;
		},
		get tlbTotalSupply() {
			return _tlbTotalSupply;
		},
		connect,
		disconnect,
		refreshAll,
		refreshFees,
		deposit,
		issueBond,
		redeemBond,
		buyBackBond,
		withdraw,
		extendUnlock,
		claimFees,
		setTransferFee
	};
}

export function fmt(value: bigint, decimals = 6): string {
	return formatUnits(value, decimals);
}

export function parse(value: string, decimals = 6): bigint {
	return parseUnits(value, decimals);
}

export function shortAddr(addr: string): string {
	return `${addr.slice(0, 6)}...${addr.slice(-4)}`;
}

export function formatDate(timestamp: bigint): string {
	if (timestamp === 0n) return 'Immediate';
	return new Date(Number(timestamp) * 1000).toLocaleDateString('en-US', {
		year: 'numeric',
		month: 'short',
		day: 'numeric',
		hour: '2-digit',
		minute: '2-digit'
	});
}

export function isMature(maturityTimestamp: bigint): boolean {
	if (maturityTimestamp === 0n) return true;
	return BigInt(Math.floor(Date.now() / 1000)) >= maturityTimestamp;
}
