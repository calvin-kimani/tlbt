<script lang="ts">
	import { wallet, fmt, parse, shortAddr, formatDate, isMature } from '$lib/wallet.svelte';
	import { addresses } from '$lib/contracts';
	import type { Address } from 'viem';

	const w = wallet();

	// Form state
	let depositToken = $state<'usdc' | 'usdt'>('usdc');
	let depositAmount = $state('');
	let lockDays = $state('');
	let depositing = $state(false);

	let bondRecipient = $state('');
	let bondAmount = $state('');
	let issuing = $state(false);

	let withdrawAmount = $state('');
	let withdrawing = $state(false);

	let extendDate = $state('');
	let extending = $state(false);

	let transferFeeInput = $state('');
	let settingFee = $state(false);

	let claimingUsdc = $state(false);
	let claimingUsdt = $state(false);

	let redeemingId = $state<bigint | null>(null);
	let buyingBackId = $state<bigint | null>(null);

	let txError = $state('');

	// Tab state
	let activeTab = $state<'deposit' | 'bond' | 'withdraw' | 'extend'>('deposit');

	function clearError() {
		txError = '';
	}

	async function handleDeposit() {
		if (!depositAmount) return;
		const isFirstDeposit = w.unlockTimestamp === 0n;
		if (isFirstDeposit && !lockDays) return;
		depositing = true;
		clearError();
		try {
			const days = isFirstDeposit ? BigInt(lockDays) : 0n;
			await w.deposit(depositToken, parse(depositAmount), days);
			depositAmount = '';
			lockDays = '';
		} catch (e: any) {
			txError = e.shortMessage || e.message || 'Deposit failed';
		} finally {
			depositing = false;
		}
	}

	async function handleIssueBond() {
		if (!bondRecipient || !bondAmount) return;
		issuing = true;
		clearError();
		try {
			await w.issueBond(bondRecipient as Address, parse(bondAmount));
			bondRecipient = '';
			bondAmount = '';
		} catch (e: any) {
			txError = e.shortMessage || e.message || 'Issue bond failed';
		} finally {
			issuing = false;
		}
	}

	async function handleRedeem(bondId: bigint) {
		redeemingId = bondId;
		clearError();
		try {
			await w.redeemBond(bondId);
		} catch (e: any) {
			txError = e.shortMessage || e.message || 'Redeem failed';
		} finally {
			redeemingId = null;
		}
	}

	async function handleBuyBack(bondId: bigint) {
		buyingBackId = bondId;
		clearError();
		try {
			await w.buyBackBond(bondId);
		} catch (e: any) {
			txError = e.shortMessage || e.message || 'Buy back failed';
		} finally {
			buyingBackId = null;
		}
	}

	async function handleWithdraw() {
		if (!withdrawAmount) return;
		withdrawing = true;
		clearError();
		try {
			await w.withdraw(parse(withdrawAmount));
			withdrawAmount = '';
		} catch (e: any) {
			txError = e.shortMessage || e.message || 'Withdraw failed';
		} finally {
			withdrawing = false;
		}
	}

	async function handleExtend() {
		if (!extendDate) return;
		extending = true;
		clearError();
		try {
			const ts = BigInt(Math.floor(new Date(extendDate).getTime() / 1000));
			await w.extendUnlock(ts);
			extendDate = '';
		} catch (e: any) {
			txError = e.shortMessage || e.message || 'Extend failed';
		} finally {
			extending = false;
		}
	}

	async function handleSetFee() {
		if (!transferFeeInput) return;
		settingFee = true;
		clearError();
		try {
			await w.setTransferFee(parse(transferFeeInput));
			transferFeeInput = '';
		} catch (e: any) {
			txError = e.shortMessage || e.message || 'Set fee failed';
		} finally {
			settingFee = false;
		}
	}

	async function handleClaimFees(token: 'usdc' | 'usdt') {
		if (token === 'usdc') claimingUsdc = true;
		else claimingUsdt = true;
		clearError();
		try {
			await w.claimFees(token);
		} catch (e: any) {
			txError = e.shortMessage || e.message || 'Claim fees failed';
		} finally {
			claimingUsdc = false;
			claimingUsdt = false;
		}
	}

	function tokenName(addr: string): string {
		const lower = addr.toLowerCase();
		if (lower === addresses.usdc.toLowerCase()) return 'USDC';
		if (lower === addresses.usdt.toLowerCase()) return 'USDT';
		return shortAddr(addr);
	}

	function setMax(field: 'deposit' | 'withdraw' | 'bond') {
		if (field === 'deposit') {
			const bal = depositToken === 'usdc' ? w.usdcBalance : w.usdtBalance;
			depositAmount = fmt(bal);
		} else if (field === 'withdraw' || field === 'bond') {
			const val = fmt(w.freeBalance);
			if (field === 'withdraw') withdrawAmount = val;
			else bondAmount = val;
		}
	}

	const tabs = [
		{ id: 'deposit' as const, label: 'Deposit' },
		{ id: 'bond' as const, label: 'Issue Bond' },
		{ id: 'withdraw' as const, label: 'Withdraw' },
		{ id: 'extend' as const, label: 'Extend Lock' }
	];
</script>

{#if !w.account}
	<!-- Landing -->
	<div class="flex flex-col items-center pt-24 pb-16 text-center">
		<div class="flex h-14 w-14 items-center justify-center rounded-2xl bg-vault-accent mb-6">
			<span class="text-lg font-bold text-white">TLV</span>
		</div>
		<h2 class="text-3xl font-semibold text-white tracking-tight mb-3">Time-Locked Savings</h2>
		<p class="text-base text-vault-400 max-w-md mb-8">Lock stablecoins with a fixed time commitment. Bonds mature when your savings unlock.</p>
		<button
			class="rounded-xl bg-vault-accent px-8 py-3 text-sm font-medium text-white hover:opacity-90 transition-opacity cursor-pointer"
			onclick={() => w.connect()}
		>
			Connect Wallet
		</button>

		<div class="mt-16 grid grid-cols-2 gap-4 max-w-sm w-full">
			<div class="card p-4 text-center">
				<p class="text-lg font-semibold text-white">{fmt(w.tlbtTotalSupply)}</p>
				<p class="text-xs text-vault-500 mt-0.5">TLBT Locked</p>
			</div>
			<div class="card p-4 text-center">
				<p class="text-lg font-semibold text-white">{fmt(w.tlbTotalSupply)}</p>
				<p class="text-xs text-vault-500 mt-0.5">TLB Outstanding</p>
			</div>
		</div>

		<div class="mt-10 grid grid-cols-3 gap-12 text-center max-w-md w-full">
			<div>
				<p class="text-lg font-semibold text-white">1%</p>
				<p class="text-xs text-vault-500 mt-1">Deposit fee</p>
			</div>
			<div>
				<p class="text-lg font-semibold text-white">ERC-20</p>
				<p class="text-xs text-vault-500 mt-1">Tradable bonds</p>
			</div>
			<div>
				<p class="text-lg font-semibold text-white">UUPS</p>
				<p class="text-xs text-vault-500 mt-1">Upgradeable</p>
			</div>
		</div>
	</div>
{:else}
	<!-- Error banner -->
	{#if txError}
		<div class="mb-6 flex items-center gap-3 rounded-xl border border-vault-red/20 bg-vault-red/5 px-4 py-3 text-sm">
			<span class="text-vault-red flex-1">{txError}</span>
			<button class="text-vault-500 hover:text-vault-300 transition-colors cursor-pointer" onclick={clearError}>&times;</button>
		</div>
	{/if}

	<!-- Protocol Stats -->
	<section class="mb-8 grid gap-4 sm:grid-cols-2">
		<div class="card p-5">
			<p class="text-xs text-vault-500 font-medium uppercase tracking-wider mb-1">Total TLBT Locked</p>
			<p class="text-2xl font-semibold text-white">{fmt(w.tlbtTotalSupply)}</p>
			<p class="text-xs text-vault-500 mt-1">across all depositors</p>
		</div>
		<div class="card p-5">
			<p class="text-xs text-vault-500 font-medium uppercase tracking-wider mb-1">Total Bonds Outstanding</p>
			<p class="text-2xl font-semibold text-white">{fmt(w.tlbTotalSupply)}</p>
			<p class="text-xs text-vault-500 mt-1">TLB in circulation</p>
		</div>
	</section>

	<!-- Account Overview -->
	<section class="mb-8">
		<h3 class="text-xs text-vault-500 font-medium uppercase tracking-wider mb-3">Your Account</h3>
		<div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
			<div class="card-interactive p-4">
				<p class="text-xs text-vault-500 mb-1">USDC</p>
				<p class="text-lg font-semibold text-white">{fmt(w.usdcBalance)}</p>
			</div>
			<div class="card-interactive p-4">
				<p class="text-xs text-vault-500 mb-1">USDT</p>
				<p class="text-lg font-semibold text-white">{fmt(w.usdtBalance)}</p>
			</div>
			<div class="card-interactive p-4">
				<p class="text-xs text-vault-500 mb-1">TLBT Balance</p>
				<p class="text-lg font-semibold text-vault-accent">{fmt(w.tlbtBalance)}</p>
			</div>
			<div class="card-interactive p-4">
				<p class="text-xs text-vault-500 mb-1">TLB Bonds</p>
				<p class="text-lg font-semibold text-white">{fmt(w.tlbBalance)}</p>
			</div>
		</div>
	</section>

	<!-- Vault Position -->
	<section class="mb-8">
		<h3 class="text-xs text-vault-500 font-medium uppercase tracking-wider mb-3">Savings Position</h3>
		<div class="card p-5">
			<div class="grid gap-6 sm:grid-cols-3">
				<div>
					<p class="text-xs text-vault-500 mb-1">Free Balance</p>
					<p class="text-xl font-semibold text-white">{fmt(w.freeBalance)}</p>
					<p class="text-[11px] text-vault-500 mt-0.5">Available to use</p>
				</div>
				<div>
					<p class="text-xs text-vault-500 mb-1">Bonded</p>
					<p class="text-xl font-semibold text-vault-yellow">{fmt(w.bondedAmount)}</p>
					<p class="text-[11px] text-vault-500 mt-0.5">Committed to bonds</p>
				</div>
				<div>
					<p class="text-xs text-vault-500 mb-1">Unlock Date</p>
					<p class="text-xl font-semibold {w.unlockTimestamp === 0n ? 'text-vault-500' : isMature(w.unlockTimestamp) ? 'text-vault-green' : 'text-white'}">
						{w.unlockTimestamp === 0n ? 'Not set' : formatDate(w.unlockTimestamp)}
					</p>
					<p class="text-[11px] text-vault-500 mt-0.5">
						{#if w.unlockTimestamp === 0n}
							Deposit to set lock period
						{:else if isMature(w.unlockTimestamp)}
							Unlocked
						{:else}
							Locked
						{/if}
					</p>
				</div>
			</div>
			{#if (w.freeBalance + w.bondedAmount) > 0n}
				<div class="mt-5 pt-4 border-t border-vault-700">
					<div class="flex items-center justify-between text-[11px] text-vault-500 mb-2">
						<span>Free</span>
						<span>Bonded</span>
					</div>
					<div class="h-2 rounded-full bg-vault-700 overflow-hidden flex">
						<div class="h-full bg-vault-accent transition-all" style="width: {Number((w.freeBalance * 100n) / (w.freeBalance + w.bondedAmount))}%"></div>
						<div class="h-full bg-vault-yellow transition-all" style="width: {Number((w.bondedAmount * 100n) / (w.freeBalance + w.bondedAmount))}%"></div>
					</div>
				</div>
			{/if}
		</div>
	</section>

	<!-- Actions -->
	<section class="mb-8">
		<div class="card overflow-hidden">
			<!-- Tabs -->
			<div class="flex border-b border-vault-700">
				{#each tabs as tab}
					<button
						class="flex-1 px-4 py-3 text-sm font-medium transition-colors cursor-pointer {activeTab === tab.id ? 'text-white border-b-2 border-vault-accent bg-vault-800/50' : 'text-vault-500 hover:text-vault-300'}"
						onclick={() => activeTab = tab.id}
					>
						{tab.label}
					</button>
				{/each}
			</div>

			<div class="p-5">
				<!-- Deposit Tab -->
				{#if activeTab === 'deposit'}
					<form onsubmit={(e) => { e.preventDefault(); handleDeposit(); }} class="space-y-4 max-w-md">
						<div class="flex gap-2">
							<button
								type="button"
								class="flex-1 rounded-lg py-2 text-sm font-medium transition-colors cursor-pointer {depositToken === 'usdc' ? 'bg-vault-accent/10 text-vault-accent border border-vault-accent/20' : 'bg-vault-800 text-vault-400 border border-vault-700 hover:text-vault-300'}"
								onclick={() => (depositToken = 'usdc')}
							>USDC</button>
							<button
								type="button"
								class="flex-1 rounded-lg py-2 text-sm font-medium transition-colors cursor-pointer {depositToken === 'usdt' ? 'bg-vault-accent/10 text-vault-accent border border-vault-accent/20' : 'bg-vault-800 text-vault-400 border border-vault-700 hover:text-vault-300'}"
								onclick={() => (depositToken = 'usdt')}
							>USDT</button>
						</div>
						<div>
							<div class="flex items-center justify-between mb-1.5">
								<span class="text-xs text-vault-500">Amount</span>
								<button type="button" class="text-[11px] text-vault-accent cursor-pointer hover:text-vault-accent/80" onclick={() => setMax('deposit')}>Max</button>
							</div>
							<input type="text" bind:value={depositAmount} placeholder="0.00" class="input-field" />
							<p class="text-[11px] text-vault-500 mt-1.5">Balance: {fmt(depositToken === 'usdc' ? w.usdcBalance : w.usdtBalance)} {depositToken.toUpperCase()} &middot; 1% fee</p>
						</div>
						{#if w.unlockTimestamp === 0n}
							<div>
								<span class="text-xs text-vault-500 mb-1.5 block">Lock Period (days)</span>
								<input type="number" bind:value={lockDays} min="1" placeholder="e.g. 30, 90, 365" class="input-field" />
								<p class="mt-1.5 text-[11px] text-vault-yellow">Required on first deposit</p>
							</div>
						{/if}
						<button type="submit" disabled={depositing || !depositAmount || (w.unlockTimestamp === 0n && !lockDays)} class="btn-primary">
							{depositing ? 'Confirming...' : 'Deposit'}
						</button>
					</form>

				<!-- Issue Bond Tab -->
				{:else if activeTab === 'bond'}
					<form onsubmit={(e) => { e.preventDefault(); handleIssueBond(); }} class="space-y-4 max-w-md">
						<div>
							<span class="text-xs text-vault-500 mb-1.5 block">Recipient Address</span>
							<input type="text" bind:value={bondRecipient} placeholder="0x..." class="input-field font-mono" />
						</div>
						<div>
							<div class="flex items-center justify-between mb-1.5">
								<span class="text-xs text-vault-500">Amount</span>
								<button type="button" class="text-[11px] text-vault-accent cursor-pointer hover:text-vault-accent/80" onclick={() => setMax('bond')}>Max</button>
							</div>
							<input type="text" bind:value={bondAmount} placeholder="0.00" class="input-field" />
							<p class="text-[11px] text-vault-500 mt-1.5">Free: {fmt(w.freeBalance)} &middot; Maturity: {w.unlockTimestamp === 0n ? '--' : formatDate(w.unlockTimestamp)}</p>
						</div>
						<button type="submit" disabled={issuing || !bondRecipient || !bondAmount} class="btn-primary">
							{issuing ? 'Confirming...' : 'Issue Bond'}
						</button>
					</form>

				<!-- Withdraw Tab -->
				{:else if activeTab === 'withdraw'}
					<form onsubmit={(e) => { e.preventDefault(); handleWithdraw(); }} class="space-y-4 max-w-md">
						<div>
							<div class="flex items-center justify-between mb-1.5">
								<span class="text-xs text-vault-500">Amount</span>
								<button type="button" class="text-[11px] text-vault-accent cursor-pointer hover:text-vault-accent/80" onclick={() => setMax('withdraw')}>Max</button>
							</div>
							<input type="text" bind:value={withdrawAmount} placeholder="0.00" class="input-field" />
							<p class="text-[11px] text-vault-500 mt-1.5">Free: {fmt(w.freeBalance)} &middot; Issues an immediate-maturity TLB</p>
						</div>
						<button type="submit" disabled={withdrawing || !withdrawAmount} class="btn-primary">
							{withdrawing ? 'Confirming...' : 'Withdraw'}
						</button>
					</form>

				<!-- Extend Lock Tab -->
				{:else if activeTab === 'extend'}
					<form onsubmit={(e) => { e.preventDefault(); handleExtend(); }} class="space-y-4 max-w-md">
						<div>
							<span class="text-xs text-vault-500 mb-1.5 block">New Unlock Date</span>
							<input type="datetime-local" bind:value={extendDate} class="input-field" />
							<p class="text-[11px] text-vault-500 mt-1.5">Current: {w.unlockTimestamp === 0n ? 'Not set' : formatDate(w.unlockTimestamp)} &middot; Must be later</p>
						</div>
						<button type="submit" disabled={extending || !extendDate} class="btn-primary">
							{extending ? 'Confirming...' : 'Extend Lock'}
						</button>
					</form>
				{/if}
			</div>
		</div>
	</section>

	<!-- Bonds -->
	<section class="mb-8">
		<div class="flex items-center justify-between mb-3">
			<h3 class="text-xs text-vault-500 font-medium uppercase tracking-wider">Your Bonds</h3>
			<span class="text-xs text-vault-500 font-mono">{w.userBonds.length}</span>
		</div>

		{#if w.userBonds.length === 0}
			<div class="card p-8 text-center">
				<p class="text-sm text-vault-500">No bonds yet</p>
				<p class="text-xs text-vault-600 mt-1">Issue or receive bonds to see them here</p>
			</div>
		{:else}
			<!-- Desktop table -->
			<div class="card overflow-hidden hidden sm:block">
				<table class="w-full text-sm">
					<thead>
						<tr class="border-b border-vault-700 text-left text-[11px] text-vault-500 uppercase tracking-wider">
							<th class="px-4 py-3 font-medium">ID</th>
							<th class="px-4 py-3 font-medium">Amount</th>
							<th class="px-4 py-3 font-medium">Token</th>
							<th class="px-4 py-3 font-medium">Depositor</th>
							<th class="px-4 py-3 font-medium">Maturity</th>
							<th class="px-4 py-3 font-medium">Status</th>
							<th class="px-4 py-3 font-medium">Actions</th>
						</tr>
					</thead>
					<tbody>
						{#each w.userBonds as bond}
							{@const mature = isMature(bond.maturityTimestamp)}
							{@const isDepositor = w.account?.toLowerCase() === bond.depositor.toLowerCase()}
							<tr class="border-b border-vault-700/50 last:border-0">
								<td class="px-4 py-3 font-mono text-vault-400 text-xs">#{bond.id.toString()}</td>
								<td class="px-4 py-3 font-medium text-white">{fmt(bond.amount)}</td>
								<td class="px-4 py-3 text-vault-300">{tokenName(bond.depositToken)}</td>
								<td class="px-4 py-3 font-mono text-xs text-vault-400">{shortAddr(bond.depositor)}</td>
								<td class="px-4 py-3 text-xs text-vault-400">{formatDate(bond.maturityTimestamp)}</td>
								<td class="px-4 py-3">
									{#if mature}
										<span class="inline-flex items-center gap-1 rounded-md bg-vault-green/10 px-2 py-0.5 text-[11px] font-medium text-vault-green">Mature</span>
									{:else}
										<span class="inline-flex items-center gap-1 rounded-md bg-vault-yellow/10 px-2 py-0.5 text-[11px] font-medium text-vault-yellow">Locked</span>
									{/if}
								</td>
								<td class="px-4 py-3">
									<div class="flex gap-2">
										{#if mature}
											<button
												class="rounded-md bg-vault-green/10 px-2.5 py-1 text-xs font-medium text-vault-green hover:bg-vault-green/20 disabled:opacity-50 transition-colors cursor-pointer"
												disabled={redeemingId === bond.id}
												onclick={() => handleRedeem(bond.id)}
											>{redeemingId === bond.id ? '...' : 'Redeem'}</button>
										{/if}
										{#if isDepositor}
											<button
												class="rounded-md bg-vault-accent/10 px-2.5 py-1 text-xs font-medium text-vault-accent hover:bg-vault-accent/20 disabled:opacity-50 transition-colors cursor-pointer"
												disabled={buyingBackId === bond.id}
												onclick={() => handleBuyBack(bond.id)}
											>{buyingBackId === bond.id ? '...' : 'Buy Back'}</button>
										{/if}
									</div>
								</td>
							</tr>
						{/each}
					</tbody>
				</table>
			</div>

			<!-- Mobile cards -->
			<div class="sm:hidden space-y-3">
				{#each w.userBonds as bond}
					{@const mature = isMature(bond.maturityTimestamp)}
					{@const isDepositor = w.account?.toLowerCase() === bond.depositor.toLowerCase()}
					<div class="card p-4 space-y-3">
						<div class="flex items-center justify-between">
							<span class="font-mono text-xs text-vault-400">#{bond.id.toString()}</span>
							{#if mature}
								<span class="rounded-md bg-vault-green/10 px-2 py-0.5 text-[11px] font-medium text-vault-green">Mature</span>
							{:else}
								<span class="rounded-md bg-vault-yellow/10 px-2 py-0.5 text-[11px] font-medium text-vault-yellow">Locked</span>
							{/if}
						</div>
						<div class="flex items-baseline justify-between">
							<p class="text-lg font-medium text-white">{fmt(bond.amount)}</p>
							<p class="text-xs text-vault-400">{tokenName(bond.depositToken)}</p>
						</div>
						<div class="flex items-center justify-between text-xs text-vault-500">
							<span>From: {shortAddr(bond.depositor)}</span>
							<span>{formatDate(bond.maturityTimestamp)}</span>
						</div>
						<div class="flex gap-2 pt-1">
							{#if mature}
								<button
									class="flex-1 rounded-md bg-vault-green/10 py-2 text-xs font-medium text-vault-green hover:bg-vault-green/20 disabled:opacity-50 transition-colors cursor-pointer"
									disabled={redeemingId === bond.id}
									onclick={() => handleRedeem(bond.id)}
								>{redeemingId === bond.id ? '...' : 'Redeem'}</button>
							{/if}
							{#if isDepositor}
								<button
									class="flex-1 rounded-md bg-vault-accent/10 py-2 text-xs font-medium text-vault-accent hover:bg-vault-accent/20 disabled:opacity-50 transition-colors cursor-pointer"
									disabled={buyingBackId === bond.id}
									onclick={() => handleBuyBack(bond.id)}
								>{buyingBackId === bond.id ? '...' : 'Buy Back'}</button>
							{/if}
						</div>
					</div>
				{/each}
			</div>
		{/if}
	</section>

	<!-- Admin -->
	{#if w.isOwner}
		<section class="mb-8">
			<h3 class="text-xs text-vault-500 font-medium uppercase tracking-wider mb-3">Admin</h3>
			<div class="card p-5">
				<div class="grid gap-6 sm:grid-cols-2">
					<div class="space-y-4">
						<p class="text-sm font-medium text-white">Accumulated Fees</p>
						<div class="grid grid-cols-2 gap-3">
							<div class="rounded-lg bg-vault-900 border border-vault-700 p-3 text-center">
								<p class="text-xs text-vault-500 mb-1">USDC</p>
								<p class="text-base font-medium text-white">{fmt(w.accumulatedFeesUsdc)}</p>
							</div>
							<div class="rounded-lg bg-vault-900 border border-vault-700 p-3 text-center">
								<p class="text-xs text-vault-500 mb-1">USDT</p>
								<p class="text-base font-medium text-white">{fmt(w.accumulatedFeesUsdt)}</p>
							</div>
						</div>
						<div class="flex gap-2">
							<button
								class="flex-1 btn-secondary"
								disabled={claimingUsdc || w.accumulatedFeesUsdc === 0n}
								onclick={() => handleClaimFees('usdc')}
							>{claimingUsdc ? '...' : 'Claim USDC'}</button>
							<button
								class="flex-1 btn-secondary"
								disabled={claimingUsdt || w.accumulatedFeesUsdt === 0n}
								onclick={() => handleClaimFees('usdt')}
							>{claimingUsdt ? '...' : 'Claim USDT'}</button>
						</div>
					</div>
					<div class="space-y-4">
						<p class="text-sm font-medium text-white">TLB Transfer Fee</p>
						<form onsubmit={(e) => { e.preventDefault(); handleSetFee(); }} class="space-y-3">
							<div>
								<span class="text-xs text-vault-500 mb-1.5 block">Fee Amount (TLBT)</span>
								<input type="text" bind:value={transferFeeInput} placeholder="e.g. 1.5" class="input-field" />
							</div>
							<button type="submit" disabled={settingFee || !transferFeeInput} class="btn-secondary">
								{settingFee ? 'Confirming...' : 'Update Fee'}
							</button>
						</form>
					</div>
				</div>
			</div>
		</section>
	{/if}
{/if}
