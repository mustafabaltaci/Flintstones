import Image from "next/image"

import biraradaIcon from "@/app/icon.png"
import { cn } from "@/lib/utils"

export function BiraradaMark({ className }: { className?: string }) {
  return <Image src={biraradaIcon} alt="" unoptimized className={cn("size-4 shrink-0", className)} />
}
