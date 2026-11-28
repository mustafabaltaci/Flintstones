import { Pool } from "pg"

let accountPool: Pool | undefined

export function getAccountPool() {
  const connectionString = process.env.DATABASE_URL
  if (!connectionString) throw new Error("DATABASE_URL is required.")

  if (!accountPool) {
    accountPool = new Pool({
      connectionString,
      options: "-c search_path=auth,pg_catalog",
      max: 5,
      connectionTimeoutMillis: 5000,
    })
    accountPool.on("error", (error) => console.error("PostgreSQL idle connection error", error.name))
  }
  return accountPool
}

