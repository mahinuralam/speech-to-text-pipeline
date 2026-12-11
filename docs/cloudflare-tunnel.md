# Public access through Cloudflare

Two ways to give people **without** an account on server 045 a link to the mic page.
Neither opens a port on the server: `cloudflared` connects *out* to Cloudflare.

| | Quick tunnel (in use now) | Named tunnel + Cloudflare Access |
|---|---|---|
| Cost | Free, no account | Free account + a domain (~$10/year) |
| Link | Random `https://<words>.trycloudflare.com`, **changes when the tunnel restarts** | Fixed, e.g. `https://stt.example.com` |
| Login | One shared username + password | Each person's email (one-time code), only addresses you allow |
| Uptime | No guarantee (Cloudflare calls it a testing feature) | Production |

> Server 045 is a university machine. Check with your department or IT that giving outside
> access this way is allowed.

## Quick tunnel (free, no domain)

On server 045:

```bash
cd ~/speech-to-text-server
./scripts/stt.sh set-password       # choose the username (default: stt) and a password (10+ characters)
./scripts/stt.sh quick-tunnel on    # prints the public https://….trycloudflare.com address
```

Share the address, username and password. Visitors get the browser's login box, then the mic page.

- **See the current address:** `./scripts/stt.sh tunnel`. It changes whenever the tunnel
  container or the server restarts, so check it after a reboot and re-share it.
- **Change the password:** `./scripts/stt.sh set-password` again (the address stays the same).
  Everyone using the old one is logged out.
- **Turn it off:** `./scripts/stt.sh quick-tunnel off`. Your SSH-tunnel access keeps working.
- Only a bcrypt hash of the password is stored (in `.env`, permissions 600).
- With no password set, everyone coming through Cloudflare is refused.
- `/v1` (the API for apps) works through the link too, and still needs the API key.

## Named tunnel with your own domain

Gives people **without** an account on server 045 a normal link, e.g. `https://stt.example.com`.
They sign in with their email (a one-time code), then see the mic page.

```
Browser ──HTTPS──▶ Cloudflare (Access login) ◀── outbound tunnel ── cloudflared on server 045 ──▶ web:8080 ──▶ Speaches (GPU)
```

- **No port is opened on the server.** `cloudflared` connects *out* to Cloudflare.
- **Only emails you allow can use the page.** Everyone else is stopped at Cloudflare's login.
- **The API** (`/v1`) can stay usable for apps, protected by the API key.
- **Safety net:** a request that comes through Cloudflare without an Access login (for example
  because you forgot step 4) gets the password prompt instead of the page.


## What you need
- A free **Cloudflare account**.
- A **domain on Cloudflare**: either move an existing domain's nameservers to Cloudflare, or buy one
  in the dashboard (Domain Registration, ~$10/year for `.com`).
  The free `trycloudflare.com` quick tunnels can't be used: they have no login, so the page would be public.

Dashboard menu names change from time to time. If a label differs, look for the closest match.

## Step 1: Zero Trust (one time)
1. In the Cloudflare dashboard open **Zero Trust**.
2. Pick a team name and the **Free** plan (up to 50 users). Cloudflare may ask for a payment
   method even on the free plan.

## Step 2: Create the tunnel
1. **Zero Trust → Networks → Tunnels → Create a tunnel**.
2. Type: **Cloudflared**. Name: `stt-server-045`.
3. On the "Install and run a connector" screen choose **Docker**. Copy **only the token**: the
   long string after `--token` in the command shown. **Don't run that command**; this project
   starts the connector for you.

## Step 3: Point a public hostname at the page
Still in the tunnel (tab **Public Hostname / Published application routes → Add**):

| Field | Value |
|---|---|
| Subdomain | `stt` |
| Domain | your domain |
| Path | *(empty)* |
| Service type | `HTTP` |
| URL | `web:8080` |

Save. (`web` is the name of the front-end container on the server's Docker network.)

## Step 4: Require a login (Cloudflare Access)
**Zero Trust → Access → Applications → Add an application → Self-hosted**:

| Field | Value |
|---|---|
| Application name | `Transcribe` |
| Domain | `stt.<your domain>` (path empty) |
| Session duration | e.g. `24 hours` |

Add a policy:

| Field | Value |
|---|---|
| Policy name | `Allowed people` |
| Action | **Allow** |
| Include → Emails | the addresses you want to allow (or **Emails ending in** `@umbc.edu`) |

Login method: **One-time PIN** (on by default; people get a code by email). Save.

### Optional: let apps use the API from outside
Only needed if scripts or dictation apps outside server 045 should call `/v1`.
Add a second **Self-hosted** application:

| Field | Value |
|---|---|
| Application name | `Transcribe API` |
| Domain | `stt.<your domain>`, path `v1` |
| Policy | Action **Bypass**, Include **Everyone** |

The API key still protects `/v1`, and the page stays behind the email login.

## Step 5: Turn it on (on server 045)
```bash
cd ~/speech-to-text-server
./scripts/stt.sh set-tunnel      # paste the token (hidden), then the address, e.g. https://stt.example.com
./scripts/stt.sh tunnel          # should show "Registered tunnel connection"
```

The token is saved only in `.env` (permissions 600, never in git). `set-tunnel` also turns the
quick tunnel off and lets visitors who passed the Access login skip the page password.

## Step 6: Test
1. Open the address in a **private window**. You should see Cloudflare's sign-in page.
2. Enter an allowed email, then the code. The mic page opens: click, speak, click.
3. Try an email that is **not** allowed. It must be refused.

## Managing access
- **Add or remove people:** edit the policy in Zero Trust → Access → Applications → Transcribe.
- **See who used it:** Zero Trust → Logs → Access.
- **Turn the public link off:** `./scripts/stt.sh set-tunnel` and press Enter with an empty token.
  Your own SSH-tunnel access keeps working.
- **Rotate the tunnel token:** in the tunnel's settings in the dashboard, then `set-tunnel` again.
