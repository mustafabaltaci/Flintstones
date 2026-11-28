import { redirect } from "next/navigation"

import { BiraradaShell } from "@/features/shell/chronicle-shell"
import { getCurrentSession } from "@/lib/auth"

export default async function ShellLayout({ children }: { children: React.ReactNode }) {
  const session = await getCurrentSession()
  if (!session) redirect("/sign-in")

  return <BiraradaShell user={{ name: session.user.name, email: session.user.email }}>{children}</BiraradaShell>
}
