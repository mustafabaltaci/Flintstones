Group: Flintstones

Members:

- Mustafa Baltacı (2000003318)
- Umut Berke Şenyayla (2000002240)
- Ezgi Sude Şeker (2100004840)
- Ahmet Enes Çetinkaya (2100005454)
- Yiğit Talha Dinç (2200005202)

# Birarada · Flintstones

Birarada is a community and group coordination app. Organizers can create communities, invite participants, form groups, and manage membership. Groups can collaborate on a shared task board.

The hosted prototype runs at [birarada.sigungames.com](https://birarada.sigungames.com).

## Course reports

The five SEN0421 Software Development with Standards reports are in [`reports/`](reports/):

1. [Project Proposal and Team Introduction](reports/Flintstones_Report1_Project_Proposal.pdf)
2. [Requirements and Acceptance Criteria](reports/Flintstones_Report2_Requirements.pdf)
3. [UX, Architecture and Data Design](reports/Flintstones_Report3_Design_and_Architecture.pdf)
4. [Implementation and Version Control](reports/Flintstones_Report4_Implementation.pdf)
5. [Testing, Quality and Demo](reports/Flintstones_Report5_Testing_Quality_and_Demo.pdf)

Their HTML sources are in [`reports/source/`](reports/source/). To rebuild the PDFs after editing a source, run `bash reports/source/build.sh` with Chrome or Chromium installed.

## Run locally

Clone this repository or open an existing checkout, then run the commands from its root. Use Docker Desktop or Docker Engine with the Compose plugin and an internet connection for the first build. The stack runs Next.js, Better Auth, PostgreSQL, and PostgREST. It generates its own local credentials and applies the database migrations automatically.

**macOS, Linux, or WSL** using a shell with OpenSSL

```bash
if [ ! -f .env ]; then
  (
    set -eu
    umask 077
    {
      printf 'BIRARADA_PORT=3000\n'
      for name in POSTGRES_PASSWORD BIRARADA_ACCOUNT_PASSWORD BIRARADA_REST_PASSWORD BETTER_AUTH_SECRET POSTGREST_JWT_SECRET; do
        value=$(openssl rand -hex 32)
        printf '%s=%s\n' "$name" "$value"
      done
    } > .env.tmp
    mv .env.tmp .env
  ) || exit 1
fi
docker compose up --build --wait
```

**Windows** using PowerShell with Docker Desktop running

```powershell
if (-not (Test-Path -LiteralPath .env)) {
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $settings = foreach ($name in @(
            'POSTGRES_PASSWORD', 'BIRARADA_ACCOUNT_PASSWORD', 'BIRARADA_REST_PASSWORD',
            'BETTER_AUTH_SECRET', 'POSTGREST_JWT_SECRET'
        )) {
            $bytes = New-Object byte[] 32
            $rng.GetBytes($bytes)
            $value = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
            "$name=$value"
        }
        @('BIRARADA_PORT=3000') + @($settings) | Set-Content -LiteralPath .env -Encoding Ascii
    } finally {
        $rng.Dispose()
    }
}
docker compose up --build --wait
```

Open [http://127.0.0.1:3000/sign-up](http://127.0.0.1:3000/sign-up). Use that address as written so the browser origin matches the configured URL. If port 3000 is in use, change `BIRARADA_PORT` in `.env` and use the new port in your browser. If Docker runs on a remote machine, forward the app's loopback port to the same port on your computer.

The `migrate` service exits with status 0 after applying the schema. This is expected. Keep the generated `.env` alongside the local database volume and exclude it from version control.

## Try the main workflow

1. Enter a name, a test email such as `organizer@example.test`, and a password of at least eight characters. Accept the terms and select **Create account**.
2. Open **Communities → Create community**. Set **Community access** to **Open**, choose **Standard**, and finish the setup with the default group size. In the community, expand the default group type under **Create a group**, set **How people join** to **Open**, and click **Create group**.
3. Copy the link under **Community invitation**. In a private browser window, create a second test account, open the link, and click **Accept invitation**. Open the group and click **Join group**.
4. Back in the organizer session, open the group and select **Create task board**. Add a card under **To do**, open it, and change **List** to **In progress**. Open the board as the second account to verify the card is in the new column.

## Troubleshoot or stop

```sh
docker compose ps -a
docker compose logs --tail=80 migrate rest app
docker compose down
```

`docker compose down` stops the stack and preserves the local database volume. Run the startup command again to resume.

## Code checks

With Node.js 22 or 24 and pnpm 11.25.0 installed locally, run these commands from the repository root.

```sh
pnpm install --frozen-lockfile
pnpm lint
pnpm test
pnpm build
pnpm typecheck
```
