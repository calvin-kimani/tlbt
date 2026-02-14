import TimeLockVaultAbi from './abi/TimeLockVault.json';
import TLBTAbi from './abi/TLBT.json';
import TLBAbi from './abi/TLB.json';
import ERC20Abi from './abi/ERC20.json';

export const abis = {
	vault: TimeLockVaultAbi,
	tlbt: TLBTAbi,
	tlb: TLBAbi,
	erc20: ERC20Abi
} as const;

// Default addresses — override via environment or UI
export const addresses = {
	vault: (import.meta.env.VITE_VAULT_ADDRESS ?? '0x') as `0x${string}`,
	tlbt: (import.meta.env.VITE_TLBT_ADDRESS ?? '0x') as `0x${string}`,
	tlb: (import.meta.env.VITE_TLB_ADDRESS ?? '0x') as `0x${string}`,
	usdc: (import.meta.env.VITE_USDC_ADDRESS ?? '0x') as `0x${string}`,
	usdt: (import.meta.env.VITE_USDT_ADDRESS ?? '0x') as `0x${string}`
} as const;

export const CHAIN_ID = Number(import.meta.env.VITE_CHAIN_ID ?? 1);
