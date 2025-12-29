"use client";

import { createAppKit } from "@reown/appkit/react";
import { WagmiProvider } from "wagmi";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { WagmiAdapter } from "@reown/appkit-adapter-wagmi";
import type { ReactNode } from "react";
import { defineChain } from "viem";

// 1. Get projectId from https://cloud.reown.com
const projectId = "80ad617c75ff0a3e14ee2636f4bbfe56";

// 2. Create metadata object
const metadata = {
  name: "AjoDAO",
  description: "Decentralized Community Savings Platform on Scroll",
  url:
    typeof window !== "undefined"
      ? window.location.origin
      : "https://ajodao.app",
  icons: [
    typeof window !== "undefined"
      ? `${window.location.origin}/icon.svg`
      : "https://ajodao.app/icon.svg",
  ],
};

// 3. Define Scroll Sepolia Testnet
const scrollSepolia = defineChain({
  id: 534351,
  name: "Scroll Sepolia",
  nativeCurrency: {
    name: "ETH",
    symbol: "ETH",
    decimals: 18,
  },
  rpcUrls: {
    default: {
      http: ["https://sepolia-rpc.scroll.io"],
    },
    public: {
      http: ["https://sepolia-rpc.scroll.io"],
    },
  },
  blockExplorers: {
    default: {
      name: "ScrollScan",
      url: "https://sepolia.scrollscan.com",
    },
  },
  testnet: true,
});

// 4. Define Scroll Mainnet (for future use)
const scrollMainnet = defineChain({
  id: 534352,
  name: "Scroll",
  nativeCurrency: {
    name: "ETH",
    symbol: "ETH",
    decimals: 18,
  },
  rpcUrls: {
    default: {
      http: ["https://rpc.scroll.io"],
    },
    public: {
      http: ["https://rpc.scroll.io"],
    },
  },
  blockExplorers: {
    default: {
      name: "ScrollScan",
      url: "https://scrollscan.com",
    },
  },
  testnet: false,
});

// 5. Remove Celo and Base networks, add Scroll networks
const networks = [scrollSepolia, scrollMainnet];

// 6. Create Wagmi Adapter
const wagmiAdapter = new WagmiAdapter({
  networks,
  projectId,
  ssr: true,
});

// 7. Create modal
createAppKit({
  adapters: [wagmiAdapter],
  // @ts-expect-error - Networks are Chain[] from viem, but AppKit expects AppKitNetwork[]. 
  // The WagmiAdapter already handles network configuration, so this is a type compatibility issue.
  networks,
  projectId,
  metadata,
  features: {
    analytics: false, // Disabled to prevent analytics errors
  },
  themeMode: "dark",
  themeVariables: {
    "--w3m-accent": "oklch(0.65 0.20 165)",
    "--w3m-border-radius-master": "12px",
  },
});

// 8. Setup queryClient
const queryClient = new QueryClient();

export function Web3Provider({ children }: { children: ReactNode }) {
  return (
    <WagmiProvider config={wagmiAdapter.wagmiConfig}>
      <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
    </WagmiProvider>
  );
}