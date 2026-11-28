import { ClipboardListIcon, LayoutDashboardIcon, SettingsIcon, UsersRoundIcon } from "lucide-react"

import type { NavGroup, NavLink } from "@/kit/shell/types"

export const NAV: NavGroup[] = [
  {
    items: [
      { title: "Overview", href: "/dashboard", icon: LayoutDashboardIcon, shortcut: "o" },
      { title: "Communities", href: "/communities", icon: UsersRoundIcon, shortcut: "c" },
      { title: "Task boards", href: "/tasks", icon: ClipboardListIcon, shortcut: "t" },
    ],
  },
]

export const SECONDARY_NAV: NavLink[] = [
  { title: "Account", href: "/settings", icon: SettingsIcon, shortcut: "s" },
]
