import Image from "next/image"

import { BRAND } from "@/config/brand"
import { cn } from "@/lib/utils"
import wordmark from "@/public/brand/birarada-wordmark.png"

export function BrandLogo({ className }: { className?: string }) {
  return (
    <Image
      src={wordmark}
      alt={BRAND.name}
      sizes="(max-width: 767px) 128px, 138px"
      className={cn("h-auto w-32 shrink-0 dark:brightness-150", className)}
    />
  )
}
