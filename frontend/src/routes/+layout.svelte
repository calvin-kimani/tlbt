<script lang="ts">
	import './layout.css';
	import { wallet, shortAddr } from '$lib/wallet.svelte';
	import { addresses } from '$lib/contracts';

	let { children } = $props();
	const w = wallet();
</script>

<svelte:head>
	<title>TimeLock Vault</title>
	<link rel="preconnect" href="https://fonts.googleapis.com" />
	<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin="anonymous" />
	<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&display=swap" rel="stylesheet" />
</svelte:head>

<div class="min-h-screen bg-vault-950 text-vault-300">
	<header class="sticky top-0 z-50 border-b border-vault-700 bg-vault-950/95 backdrop-blur-sm">
		<div class="mx-auto flex max-w-5xl items-center justify-between px-6 py-3">
			<div class="flex items-center gap-2.5">
				<div class="flex h-8 w-8 items-center justify-center rounded-lg bg-vault-accent">
					<span class="text-xs font-bold text-white">TLV</span>
				</div>
				<div>
					<span class="text-sm font-semibold text-white">TimeLock Vault</span>
				</div>
			</div>

			{#if w.account}
				<div class="flex items-center gap-3">
					{#if w.isOwner}
						<span class="rounded-md bg-vault-yellow/10 px-2 py-0.5 text-[11px] font-medium text-vault-yellow">
							Owner
						</span>
					{/if}
					<div class="flex items-center gap-2 rounded-lg border border-vault-700 bg-vault-800 px-3 py-1.5">
						<div class="h-1.5 w-1.5 rounded-full bg-vault-green"></div>
						<span class="text-xs font-mono text-vault-200">{shortAddr(w.account)}</span>
					</div>
					<button
						class="rounded-lg border border-vault-700 px-3 py-1.5 text-xs text-vault-400 hover:border-vault-600 hover:text-vault-200 transition-colors cursor-pointer"
						onclick={() => w.disconnect()}
					>
						Disconnect
					</button>
				</div>
			{:else}
				<button
					class="rounded-lg bg-vault-accent px-4 py-2 text-sm font-medium text-white hover:opacity-90 transition-opacity disabled:opacity-50 cursor-pointer"
					disabled={w.isConnecting}
					onclick={() => w.connect()}
				>
					{w.isConnecting ? 'Connecting...' : 'Connect Wallet'}
				</button>
			{/if}
		</div>
	</header>

	<main class="mx-auto max-w-5xl px-6 py-8">
		{@render children()}
	</main>

	<footer class="border-t border-vault-700 mt-12">
		<div class="mx-auto max-w-5xl px-6 py-8">
			<div class="grid gap-6 sm:grid-cols-2">
				<div>
					<p class="text-xs text-vault-500 font-medium uppercase tracking-wider mb-3">Contracts</p>
					<div class="space-y-1.5">
						<div class="flex items-center gap-2 text-xs">
							<span class="text-vault-500 w-12">Vault</span>
							<span class="font-mono text-vault-400">{shortAddr(addresses.vault)}</span>
						</div>
						<div class="flex items-center gap-2 text-xs">
							<span class="text-vault-500 w-12">TLBT</span>
							<span class="font-mono text-vault-400">{shortAddr(addresses.tlbt)}</span>
						</div>
						<div class="flex items-center gap-2 text-xs">
							<span class="text-vault-500 w-12">TLB</span>
							<span class="font-mono text-vault-400">{shortAddr(addresses.tlb)}</span>
						</div>
					</div>
				</div>
				<div class="sm:text-right">
					<p class="text-xs text-vault-500 font-medium uppercase tracking-wider mb-3">Links</p>
					<div class="space-y-1.5">
						<a href="https://github.com/calvin-kimani/tlbt" target="_blank" rel="noopener noreferrer" class="text-xs text-vault-400 hover:text-vault-200 transition-colors block">
							GitHub
						</a>
					</div>
				</div>
			</div>
			<div class="mt-6 pt-4 border-t border-vault-700/50 text-center">
				<p class="text-[11px] text-vault-600">TimeLock Vault Protocol</p>
			</div>
		</div>
	</footer>
</div>
