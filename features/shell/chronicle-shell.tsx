"use client"

import { KeyboardIcon } from "lucide-react"

import { BRAND } from "@/config/brand"
import { NAV, SECONDARY_NAV } from "@/config/nav"
import { CommandMenuProvider } from "@/kit/command/command-menu"
import { AppShell } from "@/kit/shell/app-shell"
import type { ShellUser } from "@/kit/shell/types"
import { ShortcutsProvider, useShortcutsHelp } from "@/kit/shortcuts/shortcuts"

const links = [...NAV.flatMap((group) => group.items), ...SECONDARY_NAV]

function Workspace({ children, user }: { children: React.ReactNode; user: ShellUser }) {
  const shortcuts = useShortcutsHelp()
  return (
    <CommandMenuProvider
      links={links}
      description="Jump to a Birarada page."
      actions={[{ id: "shortcuts", title: "Keyboard shortcuts", icon: KeyboardIcon, shortcut: "?", group: "Preferences", run: () => shortcuts?.openHelp() }]}
    >
      <AppShell config={{ brand: { name: BRAND.name, logo: BRAND.mark }, nav: NAV, secondary: SECONDARY_NAV, user }} badges={{}} homeHref="/dashboard">
        {children}
      </AppShell>
    </CommandMenuProvider>
  )
}

export function BiraradaShell({ children, user }: { children: React.ReactNode; user: ShellUser }) {
  return (
    <ShortcutsProvider links={links} extra={[{ keys: ["⌘", "K"], label: "Search pages" }, { keys: ["?"], label: "Show keyboard shortcuts" }]}>
      <Workspace user={user}>{children}</Workspace>
    </ShortcutsProvider>
  )
}
