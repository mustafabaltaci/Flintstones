import { redirect } from "next/navigation"

import { LandingPage, landingMetadata } from "@/features/landing/landing-page"
import { getCurrentSession } from "@/lib/auth"

export const metadata = landingMetadata

export default async function HomePage() {
  if (await getCurrentSession()) redirect("/dashboard")
  return <LandingPage />
}
