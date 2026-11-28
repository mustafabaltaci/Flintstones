import { randomUUID } from "node:crypto"

import sharp from "sharp"

import { getCurrentSession } from "@/lib/auth"
import { getAccountPool } from "@/lib/database/account-pool"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const maxBytes = 5 * 1024 * 1024
const maxDimension = 2400

async function readImage(body: ReadableStream<Uint8Array>) {
  const reader = body.getReader()
  const chunks: Uint8Array[] = []
  let length = 0
  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) return Buffer.concat(chunks, length)
      length += value.byteLength
      if (length > maxBytes) {
        await reader.cancel()
        return null
      }
      chunks.push(value)
    }
  } finally {
    reader.releaseLock()
  }
}

export async function POST(request: Request) {
  if (!isSameOriginRequest(request)) return Response.json({ error: "Invalid request origin." }, { status: 403 })
  const session = await getCurrentSession()
  if (!session) return Response.json({ error: "Sign in to upload a banner." }, { status: 401 })
  if (request.headers.get("Content-Type") !== "image/webp" || !request.body) {
    return Response.json({ error: "The banner must be a WebP image." }, { status: 415 })
  }
  const tooLarge = () => Response.json({ error: "The converted banner must be under 5 MB." }, { status: 413 })
  if (Number(request.headers.get("Content-Length")) > maxBytes) return tooLarge()
  const source = await readImage(request.body)
  if (!source) return tooLarge()

  let content: Buffer
  try {
    const image = sharp(source, { limitInputPixels: maxDimension ** 2, failOn: "warning" })
    const metadata = await image.metadata()
    if (metadata.format !== "webp" || (metadata.pages ?? 1) > 1 ||
      metadata.width > maxDimension || metadata.height > maxDimension) throw new Error("Invalid image")
    content = await image.webp({ quality: 85 }).toBuffer()
  } catch {
    return Response.json({ error: "Choose a still image with dimensions up to 2400 × 2400." }, { status: 415 })
  }
  if (content.length > maxBytes) return tooLarge()

  const id = randomUUID()
  const owner = session.user.id
  await getAccountPool().query("insert into auth.community_assets (id, owner_id, content) values ($1, $2, $3)", [id, owner, content])
  return Response.json({ path: `${owner}/${id}.webp` }, { status: 201 })
}

