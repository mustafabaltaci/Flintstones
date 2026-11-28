import Image from "next/image"
import { toDataURL } from "qrcode"

export async function InviteQr({ href }: { href: string }) {
  const image = await toDataURL(href, { width: 240, margin: 3, errorCorrectionLevel: "M" })
  return (
    <details>
      <summary className="cursor-pointer text-sm font-medium">Show QR code</summary>
      <Image src={image} alt="Invitation QR code" width={160} height={160} unoptimized className="mt-2 rounded-lg border" />
    </details>
  )
}

