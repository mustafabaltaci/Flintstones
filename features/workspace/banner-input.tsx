"use client"

import { ImagePlusIcon, XIcon } from "lucide-react"
import { useId, useState } from "react"

import { Button } from "@/components/ui/button"
import { assetPathPattern } from "@/lib/community-input"

async function uploadBanner(file: File) {
  if (file.size > 50 * 1024 * 1024 || !["image/webp", "image/jpeg", "image/png"].includes(file.type)) {
    throw new Error("Choose a PNG, JPEG or WebP image under 50 MB.")
  }

  const bitmap = await createImageBitmap(file)
  const scale = Math.min(1, 2400 / Math.max(bitmap.width, bitmap.height))
  const canvas = document.createElement("canvas")
  canvas.width = Math.max(1, Math.round(bitmap.width * scale))
  canvas.height = Math.max(1, Math.round(bitmap.height * scale))
  const context = canvas.getContext("2d")
  try {
    if (!context) throw new Error("This browser could not prepare the image.")
    context.drawImage(bitmap, 0, 0, canvas.width, canvas.height)
  } finally {
    bitmap.close()
  }

  const image = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/webp", 0.8))
  if (image?.type !== "image/webp" || image.size > 5 * 1024 * 1024) {
    throw new Error("The converted banner must be a WebP file under 5 MB.")
  }
  const response = await fetch("/api/community-assets", { method: "POST", headers: { "Content-Type": "image/webp" }, body: image })
  const result = await response.json() as { path?: string; error?: string }
  if (!response.ok || !result.path || !assetPathPattern.test(result.path)) throw new Error(result.error || "The image could not be saved.")
  return result.path
}

export function BannerInput({ label, path, onChange, onUploading }: {
  label: string
  path?: string
  onChange: (path?: string) => void
  onUploading: (uploading: boolean) => void
}) {
  const id = useId()
  const [uploading, setUploading] = useState(false)
  const [error, setError] = useState("")

  async function select(file: File) {
    setUploading(true)
    onUploading(true)
    setError("")
    try {
      onChange(await uploadBanner(file))
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Choose another image and try again.")
    } finally {
      setUploading(false)
      onUploading(false)
    }
  }

  return (
    <div className="grid gap-2">
      <label htmlFor={id} className="text-sm font-medium">{label}</label>
      {path && <Banner path={path} />}
      <div className="flex flex-wrap items-center gap-2">
        <label className="flex min-h-9 cursor-pointer items-center gap-2 rounded-lg border px-3 text-sm has-focus-visible:outline-2 has-focus-visible:outline-ring">
          <ImagePlusIcon className="size-4" aria-hidden />
          {uploading ? "Preparing image…" : path ? "Replace image" : "Choose image"}
          <input id={id} type="file" className="sr-only" accept="image/png,image/jpeg,image/webp" disabled={uploading}
            onChange={(event) => {
              const file = event.currentTarget.files?.[0]
              event.currentTarget.value = ""
              if (file) void select(file)
            }} />
        </label>
        {path && <Button type="button" variant="ghost" disabled={uploading} onClick={() => onChange(undefined)}><XIcon /> Remove</Button>}
      </div>
      {error && <p className="text-sm text-destructive" role="status">{error}</p>}
    </div>
  )
}

export function Banner({ path }: { path: string }) {
  return <div aria-hidden className="aspect-[5/1] min-h-20 rounded-lg bg-muted bg-cover bg-center"
    style={{ backgroundImage: `url("/api/community-assets/${path}")` }} />
}

